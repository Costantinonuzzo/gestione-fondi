// Prove della funzione "banca" senza rete: Supabase (auth e PostgREST) ed Enable Banking
// sono simulati da un fetch finto. Si eseguono con Node:
//   node --experimental-strip-types --test supabase/functions/tests/
import { generateKeyPairSync, createVerify, type KeyObject } from 'node:crypto';
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { creaGestore } from '../banca/gestore.ts';
import { derDaPem, firmaJwt, importaChiave, percorso } from '../banca/logica.ts';

const SUPABASE = 'https://progetto.supabase.co';
const API = 'https://api.enablebanking.com';

const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const pemPkcs8 = privateKey.export({ type: 'pkcs8', format: 'pem' }) as string;
const pemPkcs1 = privateKey.export({ type: 'pkcs1', format: 'pem' }) as string;

// chiavi pubbliche note a "Enable Banking", per id di applicazione (kid)
const pubbliche: Record<string, KeyObject> = { 'app-123': publicKey };

const kidDi = (jwt: string): string => JSON.parse(Buffer.from(jwt.split('.')[0], 'base64url').toString()).kid;

function verificaJwt(jwt: string, kid = 'app-123'): Record<string, unknown> {
  const [h, d, f] = jwt.split('.');
  const v = createVerify('RSA-SHA256');
  v.update(`${h}.${d}`);
  assert.ok(v.verify(pubbliche[kid], Buffer.from(f, 'base64url')), 'firma JWT non valida');
  const intestazione = JSON.parse(Buffer.from(h, 'base64url').toString());
  assert.equal(intestazione.alg, 'RS256');
  assert.equal(intestazione.kid, kid);
  return JSON.parse(Buffer.from(d, 'base64url').toString());
}

test('JWT firmato con chiave PKCS#8 e PKCS#1, anche con \\n scritti come testo', async () => {
  for (const pem of [pemPkcs8, pemPkcs1, pemPkcs1.replace(/\n/g, '\\n')]) {
    const chiave = await importaChiave(pem);
    const dati = verificaJwt(await firmaJwt('app-123', chiave, 1_000_000));
    assert.deepEqual(dati, { iss: 'enablebanking.com', aud: 'api.enablebanking.com', iat: 1_000_000, exp: 1_003_600 });
  }
  assert.throws(() => derDaPem('-----BEGIN PRIVATE KEY-----\n-----END PRIVATE KEY-----'));
});

test('percorso dopo il nome della funzione', () => {
  assert.equal(percorso(new URL('https://x.co/functions/v1/banca/ritorno?code=1')), 'ritorno');
  assert.equal(percorso(new URL('http://localhost/banca/collegamenti')), 'collegamenti');
  assert.equal(percorso(new URL('http://localhost/banca')), '');
});

// --------------------------------------------------------------- simulazione

type Riga = Record<string, unknown>;

class Finto {
  tabelle: Record<string, Riga[]> = {
    space_members: [
      { space_id: 's1', user_id: 'u1', ruolo: 'owner' },
      { space_id: 's1', user_id: 'u3', ruolo: 'viewer' },
    ],
    accounts: [{ id: 'a1', space_id: 's1', deleted_at: null }],
    bank_connections: [],
    bank_credentials: [],
  };
  chiamate: string[] = [];
  kids: string[] = []; // id di applicazione con cui sono state firmate le chiamate
  contatore = 0;
  sessioneScaduta = false;
  ipAtteso: string | undefined = '1.2.3.4';

  filtra(righe: Riga[], q: URLSearchParams): Riga[] {
    return righe.filter((r) => {
      for (const [campo, cond] of q) {
        if (['select', 'order'].includes(campo)) continue;
        const v = r[campo];
        if (cond.startsWith('eq.') && String(v) !== cond.slice(3)) return false;
        if (cond.startsWith('neq.') && String(v) === cond.slice(4)) return false;
        if (cond === 'is.null' && v != null) return false;
        if (cond.startsWith('in.(') && !cond.slice(4, -1).split(',').includes(String(v))) return false;
      }
      return true;
    });
  }

  rest(url: URL, init: RequestInit): Response {
    const intestazioni = init.headers as Record<string, string>;
    assert.equal(intestazioni.apikey, 'sb_secret_prova');
    assert.equal(intestazioni.Authorization, undefined, 'la chiave nuova va solo in apikey');
    const tabella = url.pathname.split('/').pop()!;
    const righe = this.tabelle[tabella];
    const metodo = init.method ?? 'GET';
    if (metodo === 'GET') {
      // come PostgREST: solo le colonne chieste
      const colonne = (url.searchParams.get('select') ?? '*').split(',');
      const trovate = this.filtra(righe, url.searchParams);
      return Response.json(
        colonne[0] === '*' ? trovate : trovate.map((r) => Object.fromEntries(colonne.map((c) => [c, r[c]]))),
      );
    }
    if (metodo === 'POST') {
      const dati = JSON.parse(init.body as string);
      if (tabella === 'bank_credentials') {
        // upsert sulla chiave primaria, come PostgREST con on_conflict + merge-duplicates
        assert.match(url.search, /on_conflict=user_id/);
        assert.match((intestazioni.Prefer as string) ?? '', /merge-duplicates/);
        const i = righe.findIndex((r) => r.user_id === dati.user_id);
        const riga = { created_at: new Date().toISOString(), ...(i >= 0 ? righe[i] : {}), ...dati };
        if (i >= 0) righe[i] = riga;
        else righe.push(riga);
        return Response.json([riga], { status: 201 });
      }
      const nuova = {
        id: `c${++this.contatore}`,
        richiesta: `richiesta-${this.contatore}`,
        stato: 'in_attesa',
        conti: [],
        session_id: null,
        conto_banca: null,
        ultimo_aggiornamento: null,
        errore: null,
        chiave_propria: false,
        created_at: new Date().toISOString(),
        ...dati,
      };
      righe.push(nuova);
      return Response.json([nuova], { status: 201 });
    }
    if (metodo === 'DELETE') {
      const tolte = this.filtra(righe, url.searchParams);
      this.tabelle[tabella] = righe.filter((r) => !tolte.includes(r));
      return Response.json(tolte);
    }
    if (metodo === 'PATCH') {
      const cambiate = this.filtra(righe, url.searchParams);
      for (const r of cambiate) Object.assign(r, JSON.parse(init.body as string));
      return Response.json(cambiate);
    }
    return new Response('metodo', { status: 405 });
  }

  bancaApi(url: URL, init: RequestInit): Response {
    const intestazioni = init.headers as Record<string, string>;
    const jwt = intestazioni.Authorization.replace('Bearer ', '');
    const kid = kidDi(jwt);
    if (!pubbliche[kid]) return Response.json({ message: 'Invalid JWT' }, { status: 401 });
    verificaJwt(jwt, kid);
    this.kids.push(kid);
    const metodo = init.method ?? 'GET';
    const via = url.pathname;
    this.chiamate.push(`${metodo} ${via}${url.search}`);
    if (via === '/aspsps') {
      return Response.json({
        aspsps: [
          { name: 'Revolut', country: 'IT', maximum_consent_validity: 90 * 24 * 3600 },
          { name: 'Banca Esempio', country: 'IT' },
        ],
      });
    }
    if (via === '/auth' && metodo === 'POST') {
      const corpo = JSON.parse(init.body as string);
      assert.equal(corpo.redirect_url, `${SUPABASE}/functions/v1/banca/ritorno`);
      assert.equal(corpo.psu_type, 'personal');
      return Response.json({ url: `https://banca.example/consenso?state=${corpo.state}`, authorization_id: 'x' });
    }
    if (via === '/sessions' && metodo === 'POST') {
      assert.equal(JSON.parse(init.body as string).code, 'codice-ok');
      return Response.json({
        session_id: `sess-${this.contatore}`,
        accounts: [
          { uid: 'uid-gbp', account_id: { iban: 'GB00' }, name: 'Sterline', currency: 'GBP' },
          { uid: 'uid-eur', account_id: { iban: 'LT00' }, name: 'Conto comune', currency: 'EUR' },
        ],
        access: { valid_until: '2027-03-01T00:00:00+00:00' },
      });
    }
    if (via.startsWith('/sessions/') && metodo === 'DELETE') return Response.json({});
    if (via === '/accounts/uid-eur/transactions') {
      if (this.sessioneScaduta) return Response.json({ message: 'Session expired' }, { status: 401 });
      assert.equal(intestazioni['Psu-Ip-Address'], this.ipAtteso);
      const continua = url.searchParams.get('continuation_key');
      return continua
        ? Response.json({ transactions: [{ entry_reference: 't2' }], continuation_key: null })
        : Response.json({ transactions: [{ entry_reference: 't1' }], continuation_key: 'pagina-2' });
    }
    if (via === '/accounts/uid-eur/balances') {
      return Response.json({ balances: [{ balance_type: 'CLBD', balance_amount: { amount: '10.00', currency: 'EUR' } }] });
    }
    return Response.json({ message: `sconosciuto ${via}` }, { status: 404 });
  }

  fetch = async (input: string | URL | Request, init: RequestInit = {}): Promise<Response> => {
    const url = new URL(String(input));
    if (url.href.startsWith(`${SUPABASE}/auth/v1/user`)) {
      const token = (init.headers as Record<string, string>).Authorization;
      if (token === 'Bearer tok-u1') return Response.json({ id: 'u1' });
      if (token === 'Bearer tok-u3') return Response.json({ id: 'u3' });
      return Response.json({ msg: 'invalid' }, { status: 401 });
    }
    if (url.href.startsWith(`${SUPABASE}/rest/v1/`)) return this.rest(url, init);
    if (url.href.startsWith(API)) return this.bancaApi(url, init);
    throw new Error(`rete non prevista: ${url}`);
  };
}

function ambiente(extra: Record<string, string> = {}) {
  const valori: Record<string, string> = {
    SUPABASE_URL: SUPABASE,
    SUPABASE_SECRET_KEYS: JSON.stringify({ default: 'sb_secret_prova' }),
    ENABLE_BANKING_APP_ID: 'app-123',
    ENABLE_BANKING_PRIVATE_KEY: pemPkcs8,
    ...extra,
  };
  return { get: (n: string) => valori[n] };
}

const adesso = () => new Date('2026-12-08T10:00:00Z');

function richiesta(metodo: string, via: string, corpo?: unknown, token = 'tok-u1', extra: Record<string, string> = {}) {
  return new Request(`${SUPABASE}/functions/v1/banca/${via}`, {
    method: metodo,
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      'x-forwarded-for': '1.2.3.4, 10.0.0.1',
      'user-agent': 'GestioneFondi/1.0',
      ...extra,
    },
    body: corpo === undefined ? undefined : JSON.stringify(corpo),
  });
}

test('pagine pubbliche e percorsi sconosciuti', async () => {
  const f = new Finto();
  const gestisci = creaGestore(ambiente(), f.fetch, adesso);
  const privacy = await gestisci(new Request(`${SUPABASE}/functions/v1/banca/privacy`));
  assert.equal(privacy.status, 200);
  assert.match(await privacy.text(), /Enable Banking/);
  const ignoto = await gestisci(richiesta('GET', 'boh'));
  assert.equal(ignoto.status, 404);
});

test('serve l\'accesso, e la configurazione mancante lo dice', async () => {
  const f = new Finto();
  const gestisci = creaGestore(ambiente(), f.fetch, adesso);
  const r = await gestisci(richiesta('GET', 'banche', undefined, 'tok-falso'));
  assert.equal(r.status, 401);

  const senza = creaGestore(ambiente({ ENABLE_BANKING_PRIVATE_KEY: '' }), f.fetch, adesso);
  const r2 = await senza(richiesta('GET', 'banche'));
  assert.equal(r2.status, 503);
  assert.match((await r2.json()).errore, /ENABLE_BANKING_PRIVATE_KEY/);
});

test('stato: la modalità viene dal secret BANCA_MODALITA', async () => {
  const f = new Finto();
  const ristretta = creaGestore(ambiente(), f.fetch, adesso);
  assert.equal((await ristretta(richiesta('GET', 'stato', undefined, 'tok-falso'))).status, 401);
  const ritornoAtteso = `${SUPABASE}/functions/v1/banca/ritorno`;
  assert.deepEqual(await (await ristretta(richiesta('GET', 'stato'))).json(), {
    modalita: 'ristretta',
    configurato: true,
    chiave_propria: null,
    ritorno: ritornoAtteso,
  });
  const aperta = creaGestore(ambiente({ BANCA_MODALITA: ' Aperta ' }), f.fetch, adesso);
  assert.equal((await (await aperta(richiesta('GET', 'stato'))).json()).modalita, 'aperta');
  const senza = creaGestore(ambiente({ ENABLE_BANKING_APP_ID: '' }), f.fetch, adesso);
  assert.equal((await (await senza(richiesta('GET', 'stato'))).json()).configurato, false);
  assert.deepEqual(f.chiamate, [], 'lo stato non interroga Enable Banking');
});

test('chiave propria: salva, parla con la propria applicazione, ritorno e letture, rimozione', async () => {
  const dora = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const APP_DORA = '0f0f0f0f-1111-2222-3333-444444444444';
  pubbliche[APP_DORA] = dora.publicKey;
  const pemDora = dora.privateKey.export({ type: 'pkcs8', format: 'pem' }) as string;
  const f = new Finto();
  // senza l'applicazione di chi gestisce l'app: ogni utente può comunque usare la propria
  const gestisci = creaGestore(
    ambiente({ ENABLE_BANKING_APP_ID: '', ENABLE_BANKING_PRIVATE_KEY: '' }),
    f.fetch,
    adesso,
  );
  let s = await (await gestisci(richiesta('GET', 'stato'))).json();
  assert.deepEqual(s, {
    modalita: 'ristretta',
    configurato: false,
    chiave_propria: null,
    ritorno: `${SUPABASE}/functions/v1/banca/ritorno`,
  });
  assert.equal((await gestisci(richiesta('GET', 'banche'))).status, 503);

  // controlli sui dati, prima di toccare Enable Banking
  let r = await gestisci(richiesta('POST', 'credenziali', { app_id: 'app-dora', chiave: pemDora }));
  assert.equal(r.status, 400);
  assert.match((await r.json()).errore, /ID dell'applicazione/);
  r = await gestisci(richiesta('POST', 'credenziali', { app_id: APP_DORA, chiave: 'ciao' }));
  assert.equal(r.status, 400);
  assert.match((await r.json()).errore, /BEGIN e END/);
  r = await gestisci(
    richiesta('POST', 'credenziali', {
      app_id: APP_DORA,
      chiave: '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----',
    }),
  );
  assert.equal(r.status, 400);
  assert.match((await r.json()).errore, /non è leggibile/);
  assert.deepEqual(f.kids, []);
  // coppia sbagliata: Enable Banking rifiuta la firma
  r = await gestisci(richiesta('POST', 'credenziali', { app_id: '0f0f0f0f-1111-2222-3333-555555555555', chiave: pemDora }));
  assert.equal(r.status, 400);
  assert.match((await r.json()).errore, /non riconosce/);
  assert.deepEqual(f.tabelle.bank_credentials, []);

  // salvataggio: nel database la chiave è cifrata
  r = await gestisci(richiesta('POST', 'credenziali', { app_id: APP_DORA, chiave: pemDora }));
  assert.equal(r.status, 200, await r.text());
  const riga = f.tabelle.bank_credentials[0];
  assert.equal(riga.user_id, 'u1');
  assert.equal(riga.app_id, APP_DORA);
  assert.match(String(riga.chiave), /^v1:/);
  assert.ok(!String(riga.chiave).includes('PRIVATE'));
  s = await (await gestisci(richiesta('GET', 'stato'))).json();
  assert.equal(s.configurato, true);
  assert.equal(s.chiave_propria.app_id, APP_DORA);
  // salvare di nuovo aggiorna la stessa riga
  r = await gestisci(richiesta('POST', 'credenziali', { app_id: APP_DORA, chiave: pemDora }));
  assert.equal(r.status, 200);
  assert.equal(f.tabelle.bank_credentials.length, 1);

  // da qui ogni chiamata è firmata con la chiave di Dora
  f.kids.length = 0;
  assert.equal((await gestisci(richiesta('GET', 'banche'))).status, 200);
  const col = await (
    await gestisci(richiesta('POST', 'collega', { account_id: 'a1', banca: 'Revolut', paese: 'IT' }))
  ).json();
  assert.equal(f.tabelle.bank_connections[0].chiave_propria, true);
  const ritorno = await gestisci(
    new Request(`${SUPABASE}/functions/v1/banca/ritorno?state=richiesta-1&code=codice-ok`),
  );
  assert.equal(ritorno.status, 200, await ritorno.text());
  const mov = await gestisci(richiesta('POST', 'movimenti', { collegamento_id: col.collegamento_id, dal: '2026-12-01' }));
  assert.equal(mov.status, 200, await mov.text());
  assert.ok(f.kids.length >= 5 && f.kids.every((k) => k === APP_DORA), `kid usati: ${f.kids}`);
  const elenco = await (await gestisci(richiesta('GET', 'collegamenti'))).json();
  assert.equal(elenco.collegamenti[0].chiave_propria, true);

  // rimozione: il collegamento fatto con quella applicazione si chiude, la riga sparisce
  f.chiamate.length = 0;
  r = await gestisci(richiesta('POST', 'rimuovi_credenziali'));
  assert.equal(r.status, 200);
  assert.deepEqual(f.tabelle.bank_credentials, []);
  assert.equal(f.tabelle.bank_connections[0].stato, 'revocato');
  assert.ok(f.chiamate.some((c) => c.startsWith('DELETE /sessions/')), f.chiamate.join(', '));
  s = await (await gestisci(richiesta('GET', 'stato'))).json();
  assert.equal(s.chiave_propria, null);
  assert.equal((await gestisci(richiesta('GET', 'banche'))).status, 503);

  // un collegamento rimasto attivo con una chiave che non c'è più: errore chiaro, e si segna scaduto
  f.tabelle.bank_connections.push({
    id: 'c9',
    space_id: 's1',
    account_id: 'a1',
    created_by: 'u1',
    chiave_propria: true,
    stato: 'attivo',
    conti: [{ uid: 'uid-eur' }],
    conto_banca: 'uid-eur',
    session_id: 'sess-9',
    valido_fino: '2027-01-01T00:00:00Z',
    richiesta: 'r9',
  });
  const mov2 = await gestisci(richiesta('POST', 'movimenti', { collegamento_id: 'c9' }));
  assert.equal(mov2.status, 409);
  assert.match((await mov2.json()).errore, /è stata rimossa/);
  assert.equal(f.tabelle.bank_connections.find((c) => c.id === 'c9')!.stato, 'scaduto');
});

test('collegamento completo: banche, collega, ritorno, movimenti, scollega', async () => {
  const f = new Finto();
  const gestisci = creaGestore(ambiente(), f.fetch, adesso);

  const banche = await (await gestisci(richiesta('GET', 'banche?paese=it'))).json();
  assert.deepEqual(
    banche.banche.map((b: Riga) => b.nome),
    ['Revolut', 'Banca Esempio'],
  );

  // chi può solo leggere lo spazio non collega
  const negato = await gestisci(richiesta('POST', 'collega', { account_id: 'a1', banca: 'Revolut' }, 'tok-u3'));
  assert.equal(negato.status, 403);

  const collega = await gestisci(richiesta('POST', 'collega', { account_id: 'a1', banca: 'Revolut', paese: 'IT' }));
  assert.equal(collega.status, 200);
  const { collegamento_id, url } = await collega.json();
  assert.match(url, /state=richiesta-/);
  const riga = f.tabelle.bank_connections[0];
  assert.equal(riga.id, collegamento_id);
  assert.equal(riga.created_by, 'u1');
  // consenso: il massimo della banca (90 giorni), non 180
  assert.equal(riga.valido_fino, new Date(adesso().getTime() + 90 * 24 * 3600 * 1000).toISOString());

  // la banca rimanda indietro
  const ritorno = await gestisci(
    new Request(`${SUPABASE}/functions/v1/banca/ritorno?code=codice-ok&state=${riga.richiesta}`),
  );
  assert.equal(ritorno.status, 200);
  assert.match(await ritorno.text(), /Banca collegata/);
  assert.equal(riga.stato, 'attivo');
  assert.equal(riga.conto_banca, 'uid-eur', 'sceglie il conto in euro');
  assert.equal(riga.valido_fino, '2027-03-01T00:00:00+00:00');

  // lo stesso link non si riusa
  const ancora = await gestisci(
    new Request(`${SUPABASE}/functions/v1/banca/ritorno?code=codice-ok&state=${riga.richiesta}`),
  );
  assert.equal(ancora.status, 400);

  const elenco = await (await gestisci(richiesta('GET', 'collegamenti'))).json();
  assert.equal(elenco.collegamenti.length, 1);
  assert.equal(elenco.collegamenti[0].stato, 'attivo');
  assert.equal(elenco.collegamenti[0].session_id, undefined, 'la sessione non esce dal server');
  assert.equal(elenco.collegamenti[0].richiesta, undefined);

  const mov = await gestisci(richiesta('POST', 'movimenti', { collegamento_id, dal: '2026-11-01' }));
  assert.equal(mov.status, 200);
  const dati = await mov.json();
  assert.deepEqual(
    dati.transazioni.map((t: Riga) => t.entry_reference),
    ['t1', 't2'],
  );
  assert.equal(dati.saldi[0].balance_type, 'CLBD');
  assert.ok(f.chiamate.includes('GET /accounts/uid-eur/transactions?date_from=2026-11-01'));
  assert.ok(f.chiamate.includes('GET /accounts/uid-eur/transactions?date_from=2026-11-01&continuation_key=pagina-2'));
  assert.equal(riga.ultimo_aggiornamento, adesso().toISOString());

  // un secondo collegamento dello stesso conto chiude il primo
  const bis = await (await gestisci(richiesta('POST', 'collega', { account_id: 'a1', banca: 'Revolut' }))).json();
  const riga2 = f.tabelle.bank_connections[1];
  await gestisci(new Request(`${SUPABASE}/functions/v1/banca/ritorno?code=codice-ok&state=${riga2.richiesta}`));
  assert.equal(riga.stato, 'revocato');
  assert.equal(riga2.stato, 'attivo');
  assert.ok(f.chiamate.includes(`DELETE /sessions/${riga.session_id}`));

  const via = await gestisci(richiesta('POST', 'scollega', { collegamento_id: bis.collegamento_id }));
  assert.equal(via.status, 200);
  assert.equal(riga2.stato, 'revocato');
  const vuoto = await (await gestisci(richiesta('GET', 'collegamenti'))).json();
  assert.equal(vuoto.collegamenti.length, 0);
});

test('consenso rifiutato, sessione scaduta e consenso oltre la data', async () => {
  const f = new Finto();
  const gestisci = creaGestore(ambiente(), f.fetch, adesso);
  await gestisci(richiesta('POST', 'collega', { account_id: 'a1', banca: 'Banca Esempio' }));
  const riga = f.tabelle.bank_connections[0];
  // senza massimo della banca: 180 giorni
  assert.equal(riga.valido_fino, new Date(adesso().getTime() + 180 * 24 * 3600 * 1000).toISOString());
  const annullato = await gestisci(
    new Request(`${SUPABASE}/functions/v1/banca/ritorno?error=access_denied&state=${riga.richiesta}`),
  );
  assert.match(await annullato.text(), /annullato/);
  assert.equal(riga.stato, 'errore');

  const { collegamento_id } = await (
    await gestisci(richiesta('POST', 'collega', { account_id: 'a1', banca: 'Revolut' }))
  ).json();
  const riga2 = f.tabelle.bank_connections[1];
  await gestisci(new Request(`${SUPABASE}/functions/v1/banca/ritorno?code=codice-ok&state=${riga2.richiesta}`));
  f.sessioneScaduta = true;
  const r = await gestisci(richiesta('POST', 'movimenti', { collegamento_id, dal: '2026-11-01' }));
  assert.equal(r.status, 409);
  assert.equal(riga2.stato, 'scaduto');

  // consenso oltre la data: l'elenco lo segna scaduto
  riga2.stato = 'attivo';
  riga2.valido_fino = '2026-12-01T00:00:00Z';
  const elenco = await (await gestisci(richiesta('GET', 'collegamenti'))).json();
  const c = elenco.collegamenti.find((x: Riga) => x.id === collegamento_id);
  assert.equal(c.stato, 'scaduto');
  assert.equal(riga2.stato, 'scaduto');
});

test('lettura ad app chiusa: senza i dati dell\'utente presente', async () => {
  const f = new Finto();
  const gestisci = creaGestore(ambiente(), f.fetch, adesso);
  const { collegamento_id } = await (
    await gestisci(richiesta('POST', 'collega', { account_id: 'a1', banca: 'Revolut' }))
  ).json();
  const riga = f.tabelle.bank_connections[0];
  await gestisci(new Request(`${SUPABASE}/functions/v1/banca/ritorno?code=codice-ok&state=${riga.richiesta}`));
  f.ipAtteso = undefined;
  const r = await gestisci(
    richiesta('POST', 'movimenti', { collegamento_id, dal: '2026-11-01' }, 'tok-u1', { 'x-gf-sfondo': '1' }),
  );
  assert.equal(r.status, 200);
});
