// Ponte tra l'app e Enable Banking (PSD2). L'app chiede di collegare un conto,
// la banca rimanda qui ("ritorno"), poi l'app chiede i movimenti e li importa
// da sé come un estratto conto. La chiave privata resta solo nei secret di Supabase.
//
// Percorsi (sotto /functions/v1/banca/):
//   GET  privacy, termini             pagine richieste da Enable Banking
//   GET  ritorno?code&state           ritorno dalla banca (senza login)
//   GET  banche?paese=IT              banche disponibili          (utente)
//   GET  collegamenti                 collegamenti dei miei spazi (utente)
//   GET  stato                        modalità, credenziali proprie, indirizzo di ritorno (utente)
//   POST credenziali {app_id, chiave} la propria applicazione Enable Banking   (utente)
//   POST rimuovi_credenziali          toglie la propria applicazione          (utente)
//   POST collega {account_id, banca, paese}       -> {url}        (utente)
//   POST movimenti {collegamento_id, dal, conto_banca?}           (utente)
//   POST scollega {collegamento_id}                              (utente)

import {
  chiaveCifratura,
  cifra,
  decifra,
  firmaJwt,
  importaChiave,
  pagina,
  paginaPrivacy,
  paginaTermini,
  percorso,
} from './logica.ts';

export interface Ambiente {
  get(nome: string): string | undefined;
}

type Json = Record<string, unknown>;

/** Con quale applicazione Enable Banking si parla: quella di chi gestisce l'app o quella dell'utente. */
interface Credenziali {
  appId: string;
  pem: string;
  propria: boolean;
}

const API = 'https://api.enablebanking.com';
const CONSENSO_MASSIMO = 180 * 24 * 3600; // secondi

class Errore extends Error {
  stato: number;
  constructor(stato: number, messaggio: string) {
    super(messaggio);
    this.stato = stato;
  }
}

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-gf-sfondo',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
};

const json = (dati: unknown, stato = 200) =>
  new Response(JSON.stringify(dati), { status: stato, headers: { ...CORS, 'Content-Type': 'application/json' } });

const html = (testo: string, stato = 200) =>
  new Response(testo, { status: stato, headers: { 'Content-Type': 'text/html; charset=utf-8' } });

export function creaGestore(env: Ambiente, fetchFn: typeof fetch = fetch, adesso: () => Date = () => new Date()) {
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
  const appId = env.get('ENABLE_BANKING_APP_ID') ?? '';
  const pem = env.get('ENABLE_BANKING_PRIVATE_KEY') ?? '';
  const globali: Credenziali | null = appId && pem ? { appId, pem, propria: false } : null;
  const ritorno = env.get('BANCA_REDIRECT_URL') ?? `${supabaseUrl}/functions/v1/banca/ritorno`;
  // le chiavi private degli utenti stanno nel database cifrate con questo segreto (mai nel database)
  const segretoCifratura = env.get('BANCA_CIFRATURA') || chiaveSegreta;
  let chiaveAes: Promise<CryptoKey> | undefined;
  const aes = () => (chiaveAes ??= chiaveCifratura(segretoCifratura));
  // "aperta": chiunque collega la propria banca dall'app (serve il contratto di produzione con
  // Enable Banking); altrimenti "ristretta": l'uso personale gratuito, che legge solo i conti
  // abilitati nel Control Panel. Si cambia dal secret BANCA_MODALITA, senza ripubblicare nulla.
  const modalita = (env.get('BANCA_MODALITA') ?? '').trim().toLowerCase() === 'aperta' ? 'aperta' : 'ristretta';
  const chiavi = new Map<string, Promise<CryptoKey>>(); // chiavi importate, per applicazione

  const intestazioniDb = (): Record<string, string> =>
    chiaveNuova
      ? { apikey: chiaveSegreta }
      : { apikey: chiaveSegreta, Authorization: `Bearer ${chiaveSegreta}` };

  async function db(percorsoRest: string, init: RequestInit = {}): Promise<unknown> {
    const r = await fetchFn(`${supabaseUrl}/rest/v1/${percorsoRest}`, {
      ...init,
      headers: {
        ...intestazioniDb(),
        'Content-Type': 'application/json',
        Prefer: 'return=representation',
        ...(init.headers as Record<string, string> | undefined),
      },
    });
    if (!r.ok) throw new Errore(500, `Database (${r.status}): ${await r.text()}`);
    const testo = await r.text();
    return testo ? JSON.parse(testo) : null;
  }

  async function banca(
    metodo: string,
    percorsoApi: string,
    corpo?: unknown,
    psu: Record<string, string> = {},
    cred: Credenziali | null = globali,
  ): Promise<Json> {
    if (!cred) {
      throw new Errore(503, 'Collegamento non configurato: mancano ENABLE_BANKING_APP_ID o ENABLE_BANKING_PRIVATE_KEY.');
    }
    let k: CryptoKey;
    try {
      let importata = chiavi.get(cred.appId);
      if (!importata) {
        importata = importaChiave(cred.pem);
        chiavi.set(cred.appId, importata);
      }
      k = await importata;
    } catch (_) {
      chiavi.delete(cred.appId);
      throw new Errore(
        503,
        cred.propria
          ? 'La chiave della tua applicazione Enable Banking non è leggibile: inseriscila di nuovo.'
          : 'La chiave ENABLE_BANKING_PRIVATE_KEY non è leggibile: incolla tutto il file .pem.',
      );
    }
    const jwt = await firmaJwt(cred.appId, k, Math.floor(adesso().getTime() / 1000));
    const r = await fetchFn(`${API}${percorsoApi}`, {
      method: metodo,
      headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json', ...psu },
      body: corpo === undefined ? undefined : JSON.stringify(corpo),
    });
    const testo = await r.text();
    let dati: Json = {};
    try {
      dati = testo ? JSON.parse(testo) : {};
    } catch (_) {
      dati = { message: testo };
    }
    if (!r.ok) {
      const msg = String(dati.message ?? dati.detail ?? dati.error ?? testo).slice(0, 300);
      throw new Errore(r.status === 401 || r.status === 403 ? 409 : 502, `Banca (${r.status}): ${msg}`);
    }
    return dati;
  }

  async function utente(req: Request): Promise<string> {
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
    if (!token) throw new Errore(401, 'Accesso richiesto');
    const r = await fetchFn(`${supabaseUrl}/auth/v1/user`, {
      headers: { apikey: chiaveSegreta, Authorization: `Bearer ${token}` },
    });
    if (!r.ok) throw new Errore(401, 'Sessione non valida: rientra nell\'app');
    const u = (await r.json()) as Json;
    if (typeof u.id !== 'string') throw new Errore(401, 'Sessione non valida');
    return u.id;
  }

  async function ruolo(utenteId: string, spaceId: string): Promise<string | null> {
    const r = (await db(
      `space_members?space_id=eq.${encodeURIComponent(spaceId)}&user_id=eq.${encodeURIComponent(utenteId)}&select=ruolo`,
    )) as Json[];
    return (r[0]?.ruolo as string | undefined) ?? null;
  }

  async function puoScrivere(utenteId: string, spaceId: string) {
    const r = await ruolo(utenteId, spaceId);
    if (r !== 'owner' && r !== 'member') throw new Errore(403, 'Non puoi modificare questo spazio');
  }

  async function collegamento(id: string): Promise<Json> {
    const r = (await db(`bank_connections?id=eq.${encodeURIComponent(id)}&select=*`)) as Json[];
    if (!r[0]) throw new Errore(404, 'Collegamento non trovato');
    return r[0];
  }

  const aggiorna = (id: string, valori: Json) =>
    db(`bank_connections?id=eq.${encodeURIComponent(id)}`, {
      method: 'PATCH',
      body: JSON.stringify({ ...valori, updated_at: adesso().toISOString() }),
    });

  // ------------------------------------------------------------- credenziali

  /** La propria applicazione Enable Banking dell'utente, se l'ha data. */
  async function credenzialiProprie(utenteId: string): Promise<Credenziali | null> {
    const r = (await db(
      `bank_credentials?user_id=eq.${encodeURIComponent(utenteId)}&select=app_id,chiave`,
    )) as Json[];
    if (!r[0]) return null;
    return { appId: r[0].app_id as string, pem: await decifra(r[0].chiave as string, await aes()), propria: true };
  }

  /** Con cosa parla l'utente con Enable Banking: la sua applicazione, altrimenti quella dell'app. */
  async function credenzialiPer(utenteId: string): Promise<Credenziali | null> {
    return (await credenzialiProprie(utenteId)) ?? globali;
  }

  /** Con cosa è stato fatto un collegamento: la stessa applicazione serve per leggerlo e chiuderlo. */
  async function credenzialiDi(c: Json): Promise<Credenziali | null> {
    if (!c.chiave_propria) return globali;
    const cred = c.created_by ? await credenzialiProprie(c.created_by as string) : null;
    if (!cred) throw new Errore(409, 'La tua applicazione Enable Banking è stata rimossa: ricollega la banca');
    return cred;
  }

  /** Chiude la sessione di un collegamento presso Enable Banking; se non si può, pazienza. */
  async function chiudiSessione(c: Json) {
    if (!c.session_id) return;
    try {
      await banca('DELETE', `/sessions/${c.session_id}`, undefined, {}, await credenzialiDi(c));
    } catch (_) {
      // la sessione scade da sola
    }
  }

  function intestazioniPsu(req: Request): Record<string, string> {
    // lettura ad app chiusa: l'utente non c'è, la banca la conta tra le 4 giornaliere
    if (req.headers.get('x-gf-sfondo') === '1') return {};
    // l'utente è presente: la banca non conta la richiesta tra le 4 giornaliere senza utente
    const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim();
    const agente = req.headers.get('user-agent') ?? '';
    return ip ? { 'Psu-Ip-Address': ip, ...(agente ? { 'Psu-User-Agent': agente } : {}) } : {};
  }

  // ------------------------------------------------------------------ percorsi

  async function stato(req: Request) {
    const utenteId = await utente(req);
    const r = (await db(
      `bank_credentials?user_id=eq.${encodeURIComponent(utenteId)}&select=app_id,updated_at`,
    )) as Json[];
    const propria = r[0] ? { app_id: r[0].app_id, dal: r[0].updated_at } : null;
    return json({ modalita, configurato: Boolean(globali) || propria !== null, chiave_propria: propria, ritorno });
  }

  async function salvaCredenziali(req: Request) {
    const utenteId = await utente(req);
    const corpo = (await req.json().catch(() => ({}))) as Json;
    const nuovoAppId = String(corpo.app_id ?? '').trim();
    const nuovoPem = String(corpo.chiave ?? '').trim();
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(nuovoAppId)) {
      throw new Errore(400, 'L\'ID dell\'applicazione non sembra giusto: è il nome del file .pem, senza ".pem".');
    }
    if (!nuovoPem.includes('PRIVATE KEY')) {
      throw new Errore(400, 'Incolla tutto il file .pem, comprese le righe BEGIN e END.');
    }
    try {
      await importaChiave(nuovoPem);
    } catch (_) {
      throw new Errore(400, 'La chiave privata non è leggibile: incolla tutto il file .pem, senza modifiche.');
    }
    const cred: Credenziali = { appId: nuovoAppId, pem: nuovoPem, propria: true };
    chiavi.delete(nuovoAppId);
    // la prova vera: Enable Banking accetta una richiesta firmata con questa coppia?
    try {
      await banca('GET', '/aspsps?country=IT&psu_type=personal', undefined, {}, cred);
    } catch (e) {
      if (e instanceof Errore && e.stato === 409) {
        throw new Errore(
          400,
          'Enable Banking non riconosce questa coppia ID e chiave: controlla che l\'ID sia quello ' +
            'dell\'applicazione e la chiave sia il suo file .pem.',
        );
      }
      throw e;
    }
    await db('bank_credentials?on_conflict=user_id', {
      method: 'POST',
      headers: { Prefer: 'resolution=merge-duplicates,return=representation' },
      body: JSON.stringify({
        user_id: utenteId,
        app_id: nuovoAppId,
        chiave: await cifra(nuovoPem, await aes()),
        updated_at: adesso().toISOString(),
      }),
    });
    return json({ ok: true, app_id: nuovoAppId });
  }

  async function rimuoviCredenziali(req: Request) {
    const utenteId = await utente(req);
    const cred = await credenzialiProprie(utenteId);
    if (cred) {
      // i collegamenti fatti con quella applicazione non si possono più leggere: si chiudono
      const miei = (await db(
        `bank_connections?created_by=eq.${encodeURIComponent(utenteId)}&chiave_propria=eq.true` +
          '&stato=neq.revocato&select=id,session_id,created_by,chiave_propria',
      )) as Json[];
      for (const c of miei) {
        await chiudiSessione(c);
        await aggiorna(c.id as string, { stato: 'revocato' });
      }
      chiavi.delete(cred.appId);
    }
    await db(`bank_credentials?user_id=eq.${encodeURIComponent(utenteId)}`, { method: 'DELETE' });
    return json({ ok: true });
  }

  async function banche(req: Request, url: URL) {
    const cred = await credenzialiPer(await utente(req));
    const paese = (url.searchParams.get('paese') ?? 'IT').toUpperCase().slice(0, 2);
    const r = await banca('GET', `/aspsps?country=${paese}&psu_type=personal`, undefined, {}, cred);
    const elenco = ((r.aspsps as Json[] | undefined) ?? []).map((a) => ({
      nome: a.name,
      paese: a.country,
      logo: a.logo ?? null,
      consenso_secondi: a.maximum_consent_validity ?? null,
    }));
    return json({ banche: elenco });
  }

  async function collega(req: Request) {
    const utenteId = await utente(req);
    const corpo = (await req.json().catch(() => ({}))) as Json;
    const accountId = String(corpo.account_id ?? '');
    const nomeBanca = String(corpo.banca ?? '').trim();
    const paese = String(corpo.paese ?? 'IT').toUpperCase().slice(0, 2);
    if (!accountId || !nomeBanca) throw new Errore(400, 'Servono account_id e banca');
    const conti = (await db(
      `accounts?id=eq.${encodeURIComponent(accountId)}&deleted_at=is.null&select=id,space_id`,
    )) as Json[];
    const conto = conti[0];
    if (!conto) throw new Errore(404, 'Conto non trovato');
    await puoScrivere(utenteId, conto.space_id as string);
    const cred = await credenzialiPer(utenteId);

    // durata del consenso: il massimo della banca, entro 180 giorni
    const elenco = await banca('GET', `/aspsps?country=${paese}&psu_type=personal`, undefined, {}, cred);
    const scelta = ((elenco.aspsps as Json[] | undefined) ?? []).find((a) => a.name === nomeBanca);
    if (!scelta) throw new Errore(404, `Banca "${nomeBanca}" non disponibile per ${paese}`);
    const secondi = Math.min(Number(scelta.maximum_consent_validity ?? CONSENSO_MASSIMO), CONSENSO_MASSIMO);
    const validoFino = new Date(adesso().getTime() + secondi * 1000).toISOString();

    const righe = (await db('bank_connections', {
      method: 'POST',
      body: JSON.stringify({
        space_id: conto.space_id,
        account_id: accountId,
        created_by: utenteId,
        banca: nomeBanca,
        paese,
        valido_fino: validoFino,
        chiave_propria: cred?.propria ?? false,
      }),
    })) as Json[];
    const nuovo = righe[0];
    const auth = await banca(
      'POST',
      '/auth',
      {
        access: { valid_until: validoFino },
        aspsp: { name: nomeBanca, country: paese },
        state: nuovo.richiesta,
        redirect_url: ritorno,
        psu_type: 'personal',
      },
      {},
      cred,
    );
    return json({ collegamento_id: nuovo.id, url: auth.url });
  }

  async function ritornoDallaBanca(url: URL) {
    const stato = url.searchParams.get('state') ?? '';
    const codice = url.searchParams.get('code');
    const errore = url.searchParams.get('error');
    const righe = stato
      ? ((await db(`bank_connections?richiesta=eq.${encodeURIComponent(stato)}&select=*`)) as Json[])
      : [];
    const c = righe[0];
    if (!c || c.stato !== 'in_attesa') {
      return html(pagina('Collegamento non valido', ['Il link è scaduto o è già stato usato. Riprova dall\'app.']), 400);
    }
    if (errore || !codice) {
      await aggiorna(c.id as string, { stato: 'errore', errore: url.searchParams.get('error_description') ?? errore });
      return html(pagina('Collegamento annullato', ['La banca non ha dato il consenso. Puoi riprovare dall\'app.']));
    }
    try {
      const cred = await credenzialiDi(c);
      const s = await banca('POST', '/sessions', { code: codice }, {}, cred);
      const conti = ((s.accounts as Json[] | undefined) ?? []).map((a) => ({
        uid: a.uid,
        iban: (a.account_id as Json | undefined)?.iban ?? null,
        nome: a.name ?? a.product ?? null,
        valuta: a.currency ?? null,
      }));
      const principale = conti.find((x) => x.valuta === 'EUR') ?? conti[0];
      // un solo collegamento attivo per conto: i precedenti si chiudono
      const vecchi = (await db(
        `bank_connections?account_id=eq.${c.account_id}&stato=eq.attivo&id=neq.${c.id}` +
          '&select=id,session_id,created_by,chiave_propria',
      )) as Json[];
      for (const v of vecchi) {
        await chiudiSessione(v);
        await aggiorna(v.id as string, { stato: 'revocato' });
      }
      await aggiorna(c.id as string, {
        stato: 'attivo',
        session_id: s.session_id,
        conti,
        conto_banca: principale?.uid ?? null,
        valido_fino: (s.access as Json | undefined)?.valid_until ?? c.valido_fino,
        errore: null,
      });
      return html(
        pagina('Banca collegata', [
          `${c.banca} è collegata a Gestione Fondi.`,
          'Puoi chiudere questa pagina e tornare all\'app: i movimenti arrivano da soli a ogni apertura.',
        ]),
      );
    } catch (e) {
      await aggiorna(c.id as string, { stato: 'errore', errore: String((e as Error).message).slice(0, 300) });
      return html(pagina('Collegamento non riuscito', [String((e as Error).message)]), 502);
    }
  }

  async function elencoCollegamenti(req: Request) {
    const utenteId = await utente(req);
    const spazi = (await db(`space_members?user_id=eq.${utenteId}&select=space_id`)) as Json[];
    if (spazi.length === 0) return json({ collegamenti: [] });
    const elenco = (await db(
      `bank_connections?space_id=in.(${spazi.map((s) => s.space_id).join(',')})` +
        '&stato=neq.revocato&order=created_at.desc' +
        '&select=id,space_id,account_id,banca,paese,stato,conti,conto_banca,valido_fino,ultimo_aggiornamento,' +
        'errore,created_at,chiave_propria',
    )) as Json[];
    const ora = adesso().getTime();
    for (const c of elenco) {
      if (c.stato === 'attivo' && c.valido_fino && Date.parse(c.valido_fino as string) < ora) {
        c.stato = 'scaduto';
        await aggiorna(c.id as string, { stato: 'scaduto' });
      }
    }
    return json({ collegamenti: elenco });
  }

  async function movimenti(req: Request) {
    const utenteId = await utente(req);
    const corpo = (await req.json().catch(() => ({}))) as Json;
    const c = await collegamento(String(corpo.collegamento_id ?? ''));
    await puoScrivere(utenteId, c.space_id as string);
    if (c.stato !== 'attivo') throw new Errore(409, 'Il collegamento non è attivo: ricollega la banca');
    if (c.valido_fino && Date.parse(c.valido_fino as string) < adesso().getTime()) {
      await aggiorna(c.id as string, { stato: 'scaduto' });
      throw new Errore(409, 'Il consenso della banca è scaduto: ricollega la banca');
    }
    const conti = (c.conti as Json[] | null) ?? [];
    let uid = c.conto_banca as string | null;
    if (typeof corpo.conto_banca === 'string' && conti.some((x) => x.uid === corpo.conto_banca)) {
      uid = corpo.conto_banca;
      await aggiorna(c.id as string, { conto_banca: uid });
    }
    if (!uid) throw new Errore(409, 'Nessun conto autorizzato dalla banca');
    const dal = /^\d{4}-\d{2}-\d{2}$/.test(String(corpo.dal ?? '')) ? String(corpo.dal) : null;
    const psu = intestazioniPsu(req);

    const transazioni: Json[] = [];
    let continua: string | null = null;
    try {
      const cred = await credenzialiDi(c);
      for (let giro = 0; giro < 50; giro++) {
        const q = new URLSearchParams();
        if (dal) q.set('date_from', dal);
        if (continua) q.set('continuation_key', continua);
        const r = await banca('GET', `/accounts/${encodeURIComponent(uid)}/transactions?${q}`, undefined, psu, cred);
        transazioni.push(...((r.transactions as Json[] | undefined) ?? []));
        continua = (r.continuation_key as string | null | undefined) ?? null;
        if (!continua) break;
      }
      const saldi = await banca('GET', `/accounts/${encodeURIComponent(uid)}/balances`, undefined, psu, cred);
      await aggiorna(c.id as string, { ultimo_aggiornamento: adesso().toISOString(), errore: null });
      return json({ conto_banca: uid, transazioni, saldi: saldi.balances ?? [] });
    } catch (e) {
      if (e instanceof Errore && e.stato === 409) {
        await aggiorna(c.id as string, { stato: 'scaduto', errore: e.message });
      } else {
        await aggiorna(c.id as string, { errore: String((e as Error).message).slice(0, 300) });
      }
      throw e;
    }
  }

  async function scollega(req: Request) {
    const utenteId = await utente(req);
    const corpo = (await req.json().catch(() => ({}))) as Json;
    const c = await collegamento(String(corpo.collegamento_id ?? ''));
    await puoScrivere(utenteId, c.space_id as string);
    await chiudiSessione(c);
    await aggiorna(c.id as string, { stato: 'revocato' });
    return json({ ok: true });
  }

  return async function gestisci(req: Request): Promise<Response> {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
    const url = new URL(req.url);
    const via = percorso(url);
    try {
      if (req.method === 'GET') {
        if (via === 'privacy') return html(paginaPrivacy);
        if (via === 'termini') return html(paginaTermini);
        if (via === 'ritorno') return await ritornoDallaBanca(url);
        if (via === 'banche') return await banche(req, url);
        if (via === 'collegamenti') return await elencoCollegamenti(req);
        if (via === 'stato') return await stato(req);
      } else if (req.method === 'POST') {
        if (via === 'collega') return await collega(req);
        if (via === 'movimenti') return await movimenti(req);
        if (via === 'scollega') return await scollega(req);
        if (via === 'credenziali') return await salvaCredenziali(req);
        if (via === 'rimuovi_credenziali') return await rimuoviCredenziali(req);
      }
      return json({ errore: 'Percorso sconosciuto' }, 404);
    } catch (e) {
      const stato = e instanceof Errore ? e.stato : 500;
      return json({ errore: (e as Error).message }, stato);
    }
  };
}
