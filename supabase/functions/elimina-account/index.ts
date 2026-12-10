// Funzione Edge "elimina-account": cancella l'account di chi la chiama e i suoi
// dati (richiesta da Google Play). Va pubblicata con verify_jwt = false: il
// token dell'utente lo controlla da se' (vedi gestore.ts).
import { creaGestore } from './gestore.ts';

Deno.serve(creaGestore(Deno.env));
