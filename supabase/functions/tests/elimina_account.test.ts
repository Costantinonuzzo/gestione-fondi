// Prove della funzione "elimina-account" senza rete: Supabase (auth, PostgREST,
// admin) e' simulato da un fetch finto che registra le chiamate.
//   node --experimental-strip-types --test supabase/functions/tests/elimina_account.test.ts
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { COLONNE_UTENTE, TABELLE_CREATED_BY, creaGestore, destinoSpazio } from '../elimina-account/gestore.ts';

const SUPABASE = 'https://progetto.supabase.co';
const env = { get: (n: string) => ({ SUPABASE_URL: SUPABASE, SUPABASE_SERVICE_ROLE_KEY: 'segreta' })[n] };

interface Chiamata {
  metodo: string;
  url: string;
  corpo: unknown;
  intestazioni: Record<string, string>;
}

/** Un Supabase finto: l'utente u1 ha uno spazio personale, uno di coppia con u2 e uno di coppia da solo. */
function supabaseFinto(
  opzioni: { tokenValido?: string; tabellaMancante?: string; rpc?: boolean; file?: string[]; authGiaTolto?: boolean } = {},
) {
  const chiamate: Chiamata[] = [];
  const fetchFinto: typeof fetch = async (input, init) => {
    const url = String(input);
    const metodo = init?.method ?? 'GET';
    const intestazioni = (init?.headers ?? {}) as Record<string, string>;
    chiamate.push({ metodo, url, corpo: init?.body ? JSON.parse(String(init.body)) : undefined, intestazioni });
    const p = url.replace(SUPABASE, '');
    const risposta = (dati: unknown, stato = 200) => new Response(JSON.stringify(dati), { status: stato });
    if (p === '/auth/v1/user') {
      return intestazioni.Authorization === `Bearer ${opzioni.tokenValido ?? 'tok-u1'}`
        ? risposta({ id: 'u1' })
        : risposta({ msg: 'invalid' }, 401);
    }
    if (p.startsWith('/auth/v1/admin/users/')) return opzioni.authGiaTolto ? risposta({}, 404) : risposta({});
    if (p.startsWith('/rest/v1/rpc/')) {
      // senza la migrazione 20261214000017 PostgREST risponde 404 (PGRST202)
      if (!opzioni.rpc) return risposta({ code: 'PGRST202' }, 404);
      if (p === '/rest/v1/rpc/file_account_da_eliminare') return risposta(opzioni.file ?? []);
      if (p === '/rest/v1/rpc/elimina_dati_account') return risposta({ spazi_eliminati: 2, spazi_passati: 1 });
    }
    if (p.startsWith('/storage/v1/object/')) return risposta([]);
    if (p.startsWith('/rest/v1/spaces?owner_id=eq.u1')) {
      return risposta([
        { id: 's-pers', tipo: 'personale' },
        { id: 's-coppia', tipo: 'condiviso' },
        { id: 's-solo', tipo: 'condiviso' },
      ]);
    }
    if (p.startsWith('/rest/v1/space_members?space_id=eq.s-coppia&user_id=neq.u1')) {
      return risposta([{ user_id: 'u2', ruolo: 'member' }]);
    }
    if (p.startsWith('/rest/v1/space_members?space_id=eq.') && metodo === 'GET') return risposta([]);
    if (opzioni.tabellaMancante && p.startsWith(`/rest/v1/${opzioni.tabellaMancante}?`)) {
      return risposta({ message: `relation "${opzioni.tabellaMancante}" does not exist` }, 404);
    }
    return risposta([]);
  };
  return { chiamate, fetchFinto };
}

const richiesta = (metodo: string, token?: string) =>
  new Request(`${SUPABASE}/functions/v1/elimina-account`, {
    method: metodo,
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });

test('destino di uno spazio: di coppia con altri passa a loro (prima a un owner), altrimenti si cancella', () => {
  assert.deepEqual(destinoSpazio({ id: 'a', tipo: 'personale' }, [{ user_id: 'u2', ruolo: 'owner' }], 'u1'), {
    cancella: true,
  });
  assert.deepEqual(destinoSpazio({ id: 'a', tipo: 'condiviso' }, [], 'u1'), { cancella: true });
  assert.deepEqual(destinoSpazio({ id: 'a', tipo: 'condiviso' }, [{ user_id: 'u1', ruolo: 'owner' }], 'u1'), {
    cancella: true,
  });
  assert.deepEqual(
    destinoSpazio(
      { id: 'a', tipo: 'condiviso' },
      [
        { user_id: 'u3', ruolo: 'member' },
        { user_id: 'u2', ruolo: 'owner' },
      ],
      'u1',
    ),
    { passaA: 'u2' },
  );
  assert.deepEqual(destinoSpazio({ id: 'a', tipo: 'condiviso' }, [{ user_id: 'u3', ruolo: 'member' }], 'u1'), {
    passaA: 'u3',
  });
});

test('senza token o con token sbagliato risponde 401; con GET 405', async () => {
  const { fetchFinto } = supabaseFinto();
  const gestore = creaGestore(env, fetchFinto);
  assert.equal((await gestore(richiesta('POST'))).status, 401);
  const r = await gestore(richiesta('POST', 'tok-altro'));
  assert.equal(r.status, 401);
  assert.match(((await r.json()) as { errore: string }).errore, /rientra/);
  assert.equal((await gestore(richiesta('GET', 'tok-u1'))).status, 405);
  assert.equal((await gestore(richiesta('OPTIONS'))).status, 204);
});

test('senza le funzioni SQL (migrazione non eseguita) ripiega sui passi singoli: spazio personale e di coppia vuoto cancellati, quello con la compagna passa a lei, poi via l\'utente', async () => {
  const { chiamate, fetchFinto } = supabaseFinto({ tabellaMancante: 'warranties' });
  const gestore = creaGestore(env, fetchFinto);
  const r = await gestore(richiesta('POST', 'tok-u1'));
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), { eliminato: true, spazi_eliminati: 2, spazi_passati: 1 });

  const rest = chiamate
    .filter((c) => c.url.includes('/rest/v1/') && !c.url.includes('/rpc/'))
    .map((c) => `${c.metodo} ${c.url.replace(`${SUPABASE}/rest/v1/`, '')}`);
  assert.deepEqual(rest.slice(0, 7), [
    'GET spaces?owner_id=eq.u1&select=id,tipo',
    'GET space_members?space_id=eq.s-pers&user_id=neq.u1&select=user_id,ruolo',
    'DELETE spaces?id=eq.s-pers',
    'GET space_members?space_id=eq.s-coppia&user_id=neq.u1&select=user_id,ruolo',
    'PATCH spaces?id=eq.s-coppia',
    'PATCH space_members?space_id=eq.s-coppia&user_id=eq.u2',
    'GET space_members?space_id=eq.s-solo&user_id=neq.u1&select=user_id,ruolo',
  ]);
  assert.equal(rest[7], 'DELETE spaces?id=eq.s-solo');
  const passaggio = chiamate.find((c) => c.url.endsWith('spaces?id=eq.s-coppia') && c.metodo === 'PATCH');
  assert.deepEqual(passaggio?.corpo, { owner_id: 'u2' });
  // i riferimenti all'utente azzerati in tutte le tabelle, anche se una non esiste (404 tollerato)
  for (const t of TABELLE_CREATED_BY) assert.ok(rest.includes(`PATCH ${t}?created_by=eq.u1`), t);
  for (const [t, c] of COLONNE_UTENTE) assert.ok(rest.includes(`PATCH ${t}?${c}=eq.u1`), `${t}.${c}`);
  assert.ok(rest.includes('DELETE space_invites?invited_by=eq.u1'));
  // per ultimo l'utente, con la chiave segreta
  const ultima = chiamate[chiamate.length - 1];
  assert.equal(ultima.metodo, 'DELETE');
  assert.equal(ultima.url, `${SUPABASE}/auth/v1/admin/users/u1`);
  assert.equal(ultima.intestazioni.Authorization, 'Bearer segreta');
  // tutte le chiamate al database usano la chiave segreta, non il token dell'utente
  for (const c of chiamate.filter((c) => c.url.includes('/rest/v1/'))) assert.equal(c.intestazioni.apikey, 'segreta');
});

test('se il database rifiuta una cancellazione l\'utente NON viene tolto da Auth', async () => {
  const { chiamate, fetchFinto } = supabaseFinto();
  const rotto: typeof fetch = async (input, init) => {
    if (String(input).includes('spaces?id=eq.s-pers') && init?.method === 'DELETE') {
      return new Response('{"message":"permission denied"}', { status: 403 });
    }
    return fetchFinto(input, init);
  };
  const r = await creaGestore(env, rotto)(richiesta('POST', 'tok-u1'));
  assert.equal(r.status, 502);
  assert.match(((await r.json()) as { errore: string }).errore, /Database \(403\) su spaces/);
  assert.ok(!chiamate.some((c) => c.url.includes('/auth/v1/admin/')));
});

test('con le chiavi nuove sb_ il database riceve solo apikey', async () => {
  const { chiamate, fetchFinto } = supabaseFinto();
  const envNuovo = {
    get: (n: string) =>
      ({ SUPABASE_URL: SUPABASE, SUPABASE_SECRET_KEYS: JSON.stringify({ default: 'sb_secret_x' }) })[n],
  };
  const r = await creaGestore(envNuovo, fetchFinto)(richiesta('POST', 'tok-u1'));
  assert.equal(r.status, 200);
  const rest = chiamate.filter((c) => c.url.includes('/rest/v1/'));
  assert.ok(rest.length > 0);
  for (const c of rest) {
    assert.equal(c.intestazioni.apikey, 'sb_secret_x');
    assert.equal(c.intestazioni.Authorization, undefined);
  }
});

test('con le funzioni SQL: prima le foto dallo Storage, poi una sola transazione, poi Auth', async () => {
  const foto = Array.from({ length: 150 }, (_, i) => `s-pers/t${i}/foto.jpg`);
  const { chiamate, fetchFinto } = supabaseFinto({ rpc: true, file: foto });
  const r = await creaGestore(env, fetchFinto)(richiesta('POST', 'tok-u1'));
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), { eliminato: true, spazi_eliminati: 2, spazi_passati: 1 });

  const passi = chiamate
    .filter((c) => !c.url.endsWith('/auth/v1/user'))
    .map((c) => `${c.metodo} ${c.url.replace(SUPABASE, '')}`);
  assert.deepEqual(passi, [
    'POST /rest/v1/rpc/file_account_da_eliminare',
    'DELETE /storage/v1/object/scontrini',
    'DELETE /storage/v1/object/scontrini',
    'POST /rest/v1/rpc/elimina_dati_account',
    'DELETE /auth/v1/admin/users/u1',
  ]);
  const lotti = chiamate.filter((c) => c.url.includes('/storage/')).map((c) => (c.corpo as { prefixes: string[] }).prefixes);
  assert.equal(lotti[0].length, 100);
  assert.equal(lotti[1].length, 50);
  assert.deepEqual(chiamate.find((c) => c.url.endsWith('elimina_dati_account'))?.corpo, { p_utente: 'u1' });
});

test('se lo Storage o la transazione falliscono l\'utente resta (si puo\' riprovare)', async () => {
  for (const guasto of ['/storage/v1/object/scontrini', '/rest/v1/rpc/elimina_dati_account']) {
    const { chiamate, fetchFinto } = supabaseFinto({ rpc: true, file: ['s-pers/t/foto.jpg'] });
    const rotto: typeof fetch = async (input, init) =>
      String(input).endsWith(guasto) ? new Response('{"message":"boom"}', { status: 500 }) : fetchFinto(input, init);
    const r = await creaGestore(env, rotto)(richiesta('POST', 'tok-u1'));
    assert.equal(r.status, 502, guasto);
    assert.ok(!chiamate.some((c) => c.url.includes('/auth/v1/admin/')), guasto);
  }
});

test('nuovo tentativo dopo un utente gia\' tolto da Auth: risponde comunque eliminato', async () => {
  const { fetchFinto } = supabaseFinto({ rpc: true, authGiaTolto: true });
  const r = await creaGestore(env, fetchFinto)(richiesta('POST', 'tok-u1'));
  assert.equal(r.status, 200);
});
