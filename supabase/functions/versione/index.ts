// Funzione Edge "versione": dice alle app qual e' l'ultima versione pubblicata,
// cosi' propongono l'aggiornamento. Solo il numero e la pagina della release:
// nessun dato degli utenti, quindi si pubblica con verify_jwt = false.
import { versione } from './versione.ts';

const intestazioni = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
};

Deno.serve((req) =>
  req.method === 'OPTIONS'
    ? new Response('ok', { headers: intestazioni })
    : new Response(JSON.stringify(versione), { headers: intestazioni })
);
