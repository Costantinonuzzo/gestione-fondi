// Funzione Edge "banca": collegamento PSD2 con Enable Banking.
// Va pubblicata con verify_jwt = false (vedi supabase/config.toml): la pagina di
// ritorno dalla banca arriva senza login, e gli altri percorsi controllano
// da sé il token dell'utente.
import { creaGestore } from './gestore.ts';

Deno.serve(creaGestore(Deno.env));
