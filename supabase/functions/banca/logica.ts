// Funzioni pure della funzione "banca": firma JWT per Enable Banking, chiavi PEM,
// pagine HTML. Niente Deno qui, così si provano anche con Node.

const testoInByte = (t: string) => new TextEncoder().encode(t);

export function base64url(dati: Uint8Array | string): string {
  const byte = typeof dati === 'string' ? testoInByte(dati) : dati;
  let binario = '';
  for (const b of byte) binario += String.fromCharCode(b);
  return btoa(binario).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function daBase64(b64: string) {
  const binario = atob(b64);
  const out = new Uint8Array(binario.length);
  for (let i = 0; i < binario.length; i++) out[i] = binario.charCodeAt(i);
  return out;
}

function lunghezzaDer(n: number): number[] {
  if (n < 0x80) return [n];
  const byte: number[] = [];
  while (n > 0) {
    byte.unshift(n & 0xff);
    n >>= 8;
  }
  return [0x80 | byte.length, ...byte];
}

/// Avvolge una chiave RSA PKCS#1 ("BEGIN RSA PRIVATE KEY") in PKCS#8, l'unico formato
/// che WebCrypto sa importare.
function pkcs1InPkcs8(pkcs1: Uint8Array) {
  const versione = [0x02, 0x01, 0x00];
  // SEQUENCE { OID 1.2.840.113549.1.1.1 (rsaEncryption), NULL }
  const algoritmo = [0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00];
  const ottetti = [0x04, ...lunghezzaDer(pkcs1.length), ...pkcs1];
  const corpo = [...versione, ...algoritmo, ...ottetti];
  return new Uint8Array([0x30, ...lunghezzaDer(corpo.length), ...corpo]);
}

/// Chiave privata dal testo PEM. Accetta PKCS#8 e PKCS#1, e anche i "\n" scritti
/// come testo quando la chiave è incollata su una riga sola nei secret.
export function derDaPem(pem: string) {
  const testo = pem.replace(/\\n/g, '\n');
  const pkcs1 = testo.includes('BEGIN RSA PRIVATE KEY');
  const corpo = testo.replace(/-----(BEGIN|END)[^-]+-----/g, '').replace(/\s+/g, '');
  if (!corpo) throw new Error('Chiave privata vuota');
  const der = daBase64(corpo);
  return pkcs1 ? pkcs1InPkcs8(der) : der;
}

export async function importaChiave(pem: string): Promise<CryptoKey> {
  return await crypto.subtle.importKey(
    'pkcs8',
    derDaPem(pem),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
}

/// JWT per l'API di Enable Banking: RS256, kid = id dell'applicazione, valido un'ora.
export async function firmaJwt(appId: string, chiave: CryptoKey, adessoSecondi: number): Promise<string> {
  const intestazione = base64url(JSON.stringify({ typ: 'JWT', alg: 'RS256', kid: appId }));
  const dati = base64url(
    JSON.stringify({
      iss: 'enablebanking.com',
      aud: 'api.enablebanking.com',
      iat: adessoSecondi,
      exp: adessoSecondi + 3600,
    }),
  );
  const firma = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', chiave, testoInByte(`${intestazione}.${dati}`));
  return `${intestazione}.${dati}.${base64url(new Uint8Array(firma))}`;
}

/// Percorso dopo il nome della funzione: "/functions/v1/banca/ritorno" o "/banca/ritorno" -> "ritorno".
export function percorso(url: URL): string {
  const parti = url.pathname.split('/').filter((p) => p.length > 0);
  const i = parti.indexOf('banca');
  return (i >= 0 ? parti.slice(i + 1) : parti).join('/');
}

const escapa = (t: string) =>
  t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

export function pagina(titolo: string, paragrafi: string[]): string {
  return `<!DOCTYPE html>
<html lang="it"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapa(titolo)}</title>
<style>body{font-family:system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;max-width:40rem;margin:3rem auto;padding:0 1.25rem;line-height:1.5;color:#1b1b1f;background:#f8f9ff}h1{font-size:1.5rem}</style>
</head><body><h1>${escapa(titolo)}</h1>${paragrafi.map((p) => `<p>${escapa(p)}</p>`).join('')}</body></html>`;
}

export const paginaPrivacy = pagina('Gestione Fondi: privacy', [
  'Gestione Fondi è un\'app personale, non commerciale, usata dai titolari dei conti per gestire le proprie finanze.',
  'Con il tuo consenso legge, tramite Enable Banking, i saldi e i movimenti dei conti che scegli di collegare. I dati vanno solo nel database dell\'app dei titolari (Supabase, Unione Europea) e non sono ceduti a nessuno.',
  'Puoi revocare il consenso in qualsiasi momento dall\'app o dalla tua banca; il consenso scade comunque da solo, al massimo dopo 180 giorni.',
]);

export const paginaTermini = pagina('Gestione Fondi: condizioni d\'uso', [
  'Gestione Fondi è uno strumento personale per tenere in ordine i propri conti. Le informazioni mostrate, compresi i consigli, sono di carattere generale e non costituiscono consulenza finanziaria.',
  'Il collegamento con la banca è facoltativo, in sola lettura e si può revocare in qualsiasi momento.',
]);

// ------------------------------------------------- cifratura delle chiavi degli utenti

function daBase64url(testo: string) {
  const b64 = testo.replace(/-/g, '+').replace(/_/g, '/');
  return daBase64(b64 + '='.repeat((4 - (b64.length % 4)) % 4));
}

/// Chiave AES-256-GCM con cui la funzione cifra le chiavi private degli utenti, ricavata
/// da un segreto qualsiasi (la sua impronta SHA-256): il secret BANCA_CIFRATURA se c'è,
/// altrimenti la chiave segreta del progetto. Il segreto non sta mai nel database.
export async function chiaveCifratura(segreto: string): Promise<CryptoKey> {
  if (!segreto) throw new Error('Manca il segreto con cui cifrare le credenziali');
  const impronta = await crypto.subtle.digest('SHA-256', testoInByte(segreto));
  return await crypto.subtle.importKey('raw', impronta, { name: 'AES-GCM' }, false, ['encrypt', 'decrypt']);
}

/// "v1:" + base64url(iv di 12 byte + testo cifrato con il tag di autenticità).
export async function cifra(testo: string, chiave: CryptoKey): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const cifrato = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, chiave, testoInByte(testo)));
  const tutto = new Uint8Array(iv.length + cifrato.length);
  tutto.set(iv);
  tutto.set(cifrato, iv.length);
  return `v1:${base64url(tutto)}`;
}

export async function decifra(cifrato: string, chiave: CryptoKey): Promise<string> {
  if (!cifrato.startsWith('v1:')) throw new Error('Formato della chiave cifrata sconosciuto');
  const byte = daBase64url(cifrato.slice(3));
  const testo = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: byte.slice(0, 12) }, chiave, byte.slice(12));
  return new TextDecoder().decode(testo);
}
