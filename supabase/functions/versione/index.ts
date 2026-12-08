// Funzione Edge "versione": dice alle app qual e' l'ultima versione pubblicata,
// cosi' propongono l'aggiornamento. Solo il numero e la pagina della release:
// nessun dato degli utenti, quindi si pubblica con verify_jwt = false.
//
// Con ?attivo=1 (lo usa il workflow "Tieni attivo Supabase") fa anche una
// lettura minima dal database, cosi' il progetto gratuito non va in pausa;
// risponde solo con il codice HTTP di quella lettura.
import { versione } from './versione.ts';

const intestazioni = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
};

/** Legge una riga dal database con la chiave segreta; restituisce il codice HTTP (0 se non provata). */
async function toccaDatabase(): Promise<number> {
  const url = Deno.env.get('SUPABASE_URL') ?? '';
  let chiave = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  let nuova = false;
  try {
    const k = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}')['default'];
    if (typeof k === 'string' && k) {
      chiave = k;
      nuova = true;
    }
  } catch (_) {
    // resta la service_role
  }
  if (!url || !chiave) return 0;
  try {
    const r = await fetch(`${url}/rest/v1/accounts?select=id&limit=1`, {
      headers: nuova ? { apikey: chiave } : { apikey: chiave, Authorization: `Bearer ${chiave}` },
      signal: AbortSignal.timeout(10000),
    });
    await r.body?.cancel();
    return r.status;
  } catch (_) {
    return 0;
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: intestazioni });
  const attivo = new URL(req.url).searchParams.get('attivo') === '1';
  const corpo = attivo ? { ...versione, database: await toccaDatabase() } : versione;
  return new Response(JSON.stringify(corpo), { headers: intestazioni });
});
