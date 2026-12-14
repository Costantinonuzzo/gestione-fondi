// Funzione Edge "elimina-account": cancella l'account di chi la chiama e tutti i
// suoi dati sul server. Google Play la richiede per pubblicare l'app.
//
//   POST /functions/v1/elimina-account   (Authorization: Bearer <token dell'utente>)
//     -> { eliminato: true, spazi_eliminati: n, spazi_passati: n }
//
// Cosa fa, nell'ordine (ogni passo si puo' ripetere senza danni):
//   1. chiede al database le foto degli scontrini negli spazi che spariranno
//      (file_account_da_eliminare) e le toglie dallo Storage;
//   2. in un'unica transazione (elimina_dati_account): gli spazi di coppia con
//      un'altra persona dentro passano a lei, gli altri vengono cancellati con
//      tutto il contenuto, i riferimenti all'utente si azzerano, i suoi inviti
//      spariscono. O tutto o niente: nessun dato lasciato a meta';
//   3. l'utente viene tolto da Auth: profilo e appartenenze seguono a cascata.
// Se le funzioni SQL non ci sono ancora (migrazione 20261214000017 non
// eseguita) si ripiega sui passi singoli di prima.
// Va pubblicata con verify_jwt = false: controlla il token da se' (le chiavi
// nuove sb_ non passano dal controllo automatico dei JWT).

export interface Ambiente {
  get(nome: string): string | undefined;
}

type Json = Record<string, unknown>;

class Errore extends Error {
  stato: number;
  constructor(stato: number, messaggio: string) {
    super(messaggio);
    this.stato = stato;
  }
}

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const json = (dati: unknown, stato = 200) =>
  new Response(JSON.stringify(dati), { status: stato, headers: { ...CORS, 'Content-Type': 'application/json' } });

/** Bucket delle foto degli scontrini e quanti file togliere per chiamata. */
export const BUCKET_SCONTRINI = 'scontrini';
const LOTTO_FILE = 100;

/** Tabelle con una colonna created_by senza "on delete": va azzerata prima di togliere l'utente. */
export const TABELLE_CREATED_BY = [
  'accounts',
  'recurrences',
  'transactions',
  'import_batches',
  'split_entries',
  'friend_loans',
  'warranties',
  'trips',
];

/** Altre colonne che puntano all'utente e vanno azzerate (tabella, colonna). */
export const COLONNE_UTENTE: [string, string][] = [
  ['transactions', 'pagato_da'],
  ['space_invites', 'accepted_by'],
  ['goal_contributions', 'user_id'],
];

export interface Spazio {
  id: string;
  tipo: string;
}

export interface Membro {
  user_id: string;
  ruolo: string;
}

/** Cosa fare di uno spazio di cui l'utente e' proprietario: passarlo a [nuovoProprietario] o cancellarlo. */
export function destinoSpazio(spazio: Spazio, altri: Membro[], utenteId: string): { passaA: string } | { cancella: true } {
  const candidati = altri.filter((m) => m.user_id !== utenteId);
  if (spazio.tipo !== 'condiviso' || candidati.length === 0) return { cancella: true };
  // prima chi e' gia' proprietario, poi un membro qualsiasi
  const owner = candidati.find((m) => m.ruolo === 'owner');
  return { passaA: (owner ?? candidati[0]).user_id };
}

export function creaGestore(env: Ambiente, fetchFn: typeof fetch = fetch) {
  const supabaseUrl = env.get('SUPABASE_URL') ?? '';
  // chiavi nuove (sb_secret_...) o, nei progetti vecchi, la service_role
  let chiaveSegreta = env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  let chiaveNuova = false;
  const segrete = env.get('SUPABASE_SECRET_KEYS');
  if (segrete) {
    try {
      const k = JSON.parse(segrete)['default'];
      if (typeof k === 'string' && k) {
        chiaveSegreta = k;
        chiaveNuova = true;
      }
    } catch (_) {
      // resta la service_role
    }
  }

  const intestazioniDb = (): Record<string, string> =>
    chiaveNuova ? { apikey: chiaveSegreta } : { apikey: chiaveSegreta, Authorization: `Bearer ${chiaveSegreta}` };

  /** Una chiamata a PostgREST con la chiave segreta; con [tollera404] una tabella che non c'e' da []. */
  async function db(percorsoRest: string, init: RequestInit = {}, tollera404 = false): Promise<unknown> {
    const r = await fetchFn(`${supabaseUrl}/rest/v1/${percorsoRest}`, {
      ...init,
      headers: {
        ...intestazioniDb(),
        'Content-Type': 'application/json',
        Prefer: 'return=representation',
        ...(init.headers as Record<string, string> | undefined),
      },
    });
    const testo = await r.text();
    if (!r.ok) {
      if (tollera404 && r.status === 404) return [];
      throw new Errore(502, `Database (${r.status}) su ${percorsoRest.split('?')[0]}: ${testo.slice(0, 200)}`);
    }
    return testo ? JSON.parse(testo) : [];
  }

  async function utente(req: Request): Promise<string> {
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
    if (!token) throw new Errore(401, 'Accesso richiesto');
    const r = await fetchFn(`${supabaseUrl}/auth/v1/user`, {
      headers: { apikey: chiaveSegreta, Authorization: `Bearer ${token}` },
    });
    if (!r.ok) throw new Errore(401, "Sessione non valida: rientra nell'app");
    const u = (await r.json()) as Json;
    if (typeof u.id !== 'string') throw new Errore(401, 'Sessione non valida');
    return u.id;
  }

  const eq = (v: string) => `eq.${encodeURIComponent(v)}`;

  /** Chiama una funzione SQL; null se non esiste (migrazione non ancora eseguita). */
  async function rpc(nome: string, argomenti: Json): Promise<unknown | null> {
    const r = await fetchFn(`${supabaseUrl}/rest/v1/rpc/${nome}`, {
      method: 'POST',
      headers: { ...intestazioniDb(), 'Content-Type': 'application/json' },
      body: JSON.stringify(argomenti),
    });
    const testo = await r.text();
    if (r.status === 404) return null;
    if (!r.ok) throw new Errore(502, `Database (${r.status}) su ${nome}: ${testo.slice(0, 200)}`);
    return testo ? JSON.parse(testo) : null;
  }

  /** Toglie dallo Storage le foto degli scontrini, a gruppi. */
  async function eliminaFile(percorsi: string[]) {
    for (let i = 0; i < percorsi.length; i += LOTTO_FILE) {
      const r = await fetchFn(`${supabaseUrl}/storage/v1/object/${BUCKET_SCONTRINI}`, {
        method: 'DELETE',
        headers: { ...intestazioniDb(), 'Content-Type': 'application/json' },
        body: JSON.stringify({ prefixes: percorsi.slice(i, i + LOTTO_FILE) }),
      });
      if (!r.ok) throw new Errore(502, `Storage (${r.status}): ${(await r.text()).slice(0, 200)}`);
    }
  }

  /** I passi singoli di prima, se le funzioni SQL non sono ancora state create. */
  async function eliminaPassoPasso(utenteId: string): Promise<{ spazi_eliminati: number; spazi_passati: number }> {
    let eliminati = 0;
    let passati = 0;
    const spazi = (await db(`spaces?owner_id=${eq(utenteId)}&select=id,tipo`)) as Spazio[];
    for (const s of spazi) {
      const altri = (await db(
        `space_members?space_id=${eq(s.id)}&user_id=neq.${encodeURIComponent(utenteId)}&select=user_id,ruolo`,
      )) as Membro[];
      const destino = destinoSpazio(s, altri, utenteId);
      if ('passaA' in destino) {
        await db(`spaces?id=${eq(s.id)}`, { method: 'PATCH', body: JSON.stringify({ owner_id: destino.passaA }) });
        await db(`space_members?space_id=${eq(s.id)}&user_id=${eq(destino.passaA)}`, {
          method: 'PATCH',
          body: JSON.stringify({ ruolo: 'owner' }),
        });
        passati++;
      } else {
        await db(`spaces?id=${eq(s.id)}`, { method: 'DELETE' });
        eliminati++;
      }
    }
    for (const t of TABELLE_CREATED_BY) {
      await db(`${t}?created_by=${eq(utenteId)}`, { method: 'PATCH', body: JSON.stringify({ created_by: null }) }, true);
    }
    for (const [t, c] of COLONNE_UTENTE) {
      await db(`${t}?${c}=${eq(utenteId)}`, { method: 'PATCH', body: JSON.stringify({ [c]: null }) }, true);
    }
    await db(`space_invites?invited_by=${eq(utenteId)}`, { method: 'DELETE' }, true);
    return { spazi_eliminati: eliminati, spazi_passati: passati };
  }

  async function elimina(utenteId: string): Promise<{ spazi_eliminati: number; spazi_passati: number }> {
    const file = (await rpc('file_account_da_eliminare', { p_utente: utenteId })) as string[] | null;
    let esito: { spazi_eliminati: number; spazi_passati: number };
    if (file === null) {
      esito = await eliminaPassoPasso(utenteId);
    } else {
      await eliminaFile(file);
      const r = (await rpc('elimina_dati_account', { p_utente: utenteId })) as typeof esito | null;
      if (r === null) throw new Errore(502, 'Funzione elimina_dati_account mancante nel database');
      esito = { spazi_eliminati: r.spazi_eliminati, spazi_passati: r.spazi_passati };
    }
    // l'utente: profilo e appartenenze agli spazi se ne vanno a cascata
    const r = await fetchFn(`${supabaseUrl}/auth/v1/admin/users/${encodeURIComponent(utenteId)}`, {
      method: 'DELETE',
      headers: { apikey: chiaveSegreta, Authorization: `Bearer ${chiaveSegreta}` },
    });
    // 404: gia' tolto da un tentativo precedente
    if (!r.ok && r.status !== 404) throw new Errore(502, `Auth (${r.status}): ${(await r.text()).slice(0, 200)}`);
    return esito;
  }

  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
    try {
      if (req.method !== 'POST') throw new Errore(405, "Usa POST con il token dell'utente");
      if (!supabaseUrl || !chiaveSegreta) throw new Errore(503, 'Manca la chiave segreta del progetto');
      const id = await utente(req);
      const esito = await elimina(id);
      return json({ eliminato: true, ...esito });
    } catch (e) {
      if (e instanceof Errore) return json({ errore: e.message }, e.stato);
      return json({ errore: `Errore inatteso: ${(e as Error).message ?? e}` }, 500);
    }
  };
}
