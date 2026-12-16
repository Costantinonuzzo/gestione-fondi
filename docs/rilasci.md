# Rilasci su GitHub e aggiornamenti dell'app

Ogni build verde del ramo `main` pubblica una release `build-<numero>` in
GitHub > Releases con tre file:

- `GestioneFondi-Setup.exe`: installer per Windows. Installa l'app per il tuo
  utente (senza permessi di amministratore) in
  `%LOCALAPPDATA%\Programs\Gestione Fondi`, con l'icona nel menu Start e sul
  desktop. Aprire l'installer di una versione nuova aggiorna quella installata:
  chiude l'app, sostituisce i file e la riapre. I dati restano, perché stanno nel
  profilo di Windows e sul server.
- `GestioneFondi-Windows.zip`: la stessa app senza installazione, da estrarre.
- `GestioneFondi-Android.apk`: da installare sul telefono sopra la versione vecchia.

Poi la funzione Supabase `versione` viene ripubblicata con il numero nuovo e i
link diretti ai file. L'app lo chiede all'apertura e propone "Aggiorna": il
browser scarica il file giusto per il dispositivo (serve aver fatto l'accesso a
GitHub nel browser, perché il repository è privato).

La prima volta Windows può avvisare che l'app non è riconosciuta (l'installer
non è firmato): "Ulteriori informazioni" > "Esegui comunque".

## Il secret RILASCIO_TOKEN

Il token automatico delle GitHub Actions non può creare il tag di una release
se, dall'ultima release, è cambiato un file in `.github/workflows`: GitHub
risponde `403 Resource not accessible by integration`. In quel caso serve un
token personale, da mettere una volta sola nei secret del repository.

1. GitHub > foto del profilo > **Settings** > **Developer settings** >
   **Personal access tokens** > **Fine-grained tokens** > **Generate new token**.
2. Nome, ad esempio `Rilasci gestione-fondi`; scadenza a scelta (ad esempio un anno).
3. **Repository access**: *Only select repositories* > `gestione-fondi`.
4. **Permissions** > *Repository permissions*: **Contents** = *Read and write*,
   **Workflows** = *Read and write*.
5. **Generate token** e copialo (non mandarlo a nessuno).
6. Repository `gestione-fondi` > **Settings** > **Secrets and variables** >
   **Actions** > **New repository secret**: nome `RILASCIO_TOKEN`, valore il token.

Poi, nella build fallita: **Actions** > la build > **Re-run failed jobs**.
Quando il token scade, la prossima release dopo un cambio dei workflow fallisce
di nuovo con lo stesso errore: basta rifarlo e aggiornare il secret.

## Se la release c'è ma le app non chiedono di aggiornare

Dopo la release, il job `rilascio` aggiorna la funzione `versione` di Supabase,
che è quella che fa comparire "Aggiorna" nelle app aperte. Se quel passo
fallisce (per esempio per un problema di rete), la release resta pubblicata ma
le app non lo sanno: basta **Re-run failed jobs** sulla build. Il passo che
crea la release non fa nulla se la release esiste già, quindi il rilancio
riparte dall'annuncio. La Supabase CLI è installata da npm con una versione
fissa (`supabase/setup-cli@v3`, `version` nei workflow): con `latest` l'azione
chiedeva all'API di GitHub l'ultima release e nel run 74 ha superato il limite
di richieste. Per aggiornarla, cambia il numero di versione nei due workflow.

## Se la build Android fallisce con "429 Too Many Requests"

Maven Central (il deposito delle librerie Java e Kotlin) limita le richieste
che arrivano dai server di GitHub e a volte risponde 429; Gradle non riprova e
la build Android fallisce senza che l'app abbia nulla di sbagliato. Per questo
il job `android` copia in `~/.gradle/init.d` lo script
`.github/gradle-init/specchio-maven-central.gradle`, che fa scaricare le
stesse librerie dalla copia di Maven Central tenuta da Google
(`maven-central.storage-download.googleapis.com`). Lo script vale solo sul
runner: sul PC l'app si compila come prima. Se una build fallisce comunque per
un errore di rete, basta **Re-run failed jobs**.

## La chiave di firma per il Play Store

Google Play accetta solo pacchetti `.aab` firmati con una chiave tua (la "upload
key"). La chiave si crea una volta sola e **va conservata**: se si perde, le
versioni successive dell'app non si possono più pubblicare sullo stesso nome.

1. Crea la chiave sul PC (il comando `keytool` sta nel JDK di Android Studio, di
   solito `C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe`). Scegli
   una password lunga e rispondi alle domande (nome, città, paese):

   ```
   keytool -genkey -v -keystore %USERPROFILE%\gestione-fondi-upload.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. Trasforma il file in testo per metterlo nei secret (PowerShell, lo copia negli appunti):

   ```
   [Convert]::ToBase64String([IO.File]::ReadAllBytes("$env:USERPROFILE\gestione-fondi-upload.jks")) | Set-Clipboard
   ```

3. Repository > **Settings** > **Secrets and variables** > **Actions** > **New repository secret**:
   - `KEYSTORE_BASE64`: il testo copiato al passo 2;
   - `KEYSTORE_PASSWORD`: la password scelta al passo 1;
   - `KEY_ALIAS`: `upload` (facoltativo, è il valore predefinito);
   - `KEY_PASSWORD`: solo se diversa da quella del keystore.

4. Conserva `gestione-fondi-upload.jks` e la password in un posto sicuro (gestore
   di password, chiavetta): non vanno mai nel repository (`.gitignore` li esclude).

Dalla build successiva la CI firma l'APK con questa chiave e pubblica nella release
anche `GestioneFondi-PlayStore.aab`, da caricare nella Play Console. Attenzione:
un APK firmato con la chiave nuova **non si installa sopra** quello firmato con la
chiave di debug: sui telefoni che hanno già l'app va disinstallata e reinstallata
una volta (i dati stanno sul server e tornano con la sincronizzazione).

## Pubblicità (Google AdMob, solo Android)

L'app Android mostra un banner in fondo al Cruscotto e ai Movimenti (`app/lib/guscio.dart`, `_conPubblicita`). Il codice sta in `app/lib/dati/pubblicita.dart` (consenso GDPR con il modulo di Google, UMP) e `app/lib/comune/pubblicita.dart` (il banner). Windows non ha pubblicità.

Finché non ci sono i secret qui sotto, l'app usa gli **ID di prova di Google**: compaiono banner finti con la scritta "Test Ad", che non pagano nulla ma mostrano dove sta la pubblicità. Per passare agli annunci veri:

1. Crea l'account su [admob.google.com](https://admob.google.com) (stesso account Google della Play Console) e compila i dati di pagamento.
2. **App › Aggiungi app** › Android. Se l'app non è ancora sul Play Store scegli "No" alla domanda "È pubblicata?"; potrai collegarla dopo.
3. Copia l'**ID app** (formato `ca-app-pub-1234567890123456~1234567890`).
4. **Unità pubblicitarie › Aggiungi › Banner**, nome per esempio "Banner Cruscotto". Copia l'**ID unità** (formato `ca-app-pub-1234567890123456/1234567890`).
5. **Privacy e messaggi › GDPR › Crea messaggio**: scegli l'app, lingua italiano (e inglese), l'URL della privacy `https://costantinonuzzo.github.io/gestione-fondi/privacy.html`, lascia "Gestisci opzioni" e "Rifiuta" attivi e **pubblica** il messaggio. Senza questo passo il modulo di consenso non compare e in Europa gli annunci veri non partono.
6. Nel repo su GitHub: **Settings › Secrets and variables › Actions › New repository secret**:
   - `ADMOB_APP_ID` = l'ID app del punto 3;
   - `ADMOB_BANNER_ID` = l'ID unità del punto 4.
7. Avvia una build nuova. Da quella build in poi gli annunci sono veri.

Attenzione: **non toccare mai i tuoi banner veri** sul tuo telefono (né farli toccare da altri per aiutarti): AdMob lo considera traffico non valido e può sospendere l'account. Per provare tu, in AdMob vai in **Impostazioni › Dispositivi di test** e aggiungi il tuo telefono.

Per togliere i banner senza cambiare il codice: secret `ADMOB_BANNER_ID` = `spenta`.

Facoltativo, consigliato da AdMob: il file `app-ads.txt` va messo nella radice del dominio del "sito web dello sviluppatore" indicato nella Play Console. Con GitHub Pages servirebbe un repository `costantinonuzzo.github.io`; si può fare in seguito, gli annunci funzionano anche senza.

## Versioni bloccate

Le build usano sempre la stessa versione di Flutter (`flutter-version` in
`.github/workflows/test.yml`, e la Dart corrispondente in `setup-dart`) e le
stesse librerie (`app/pubspec.lock`, salvato nel repository). Per aggiornarle:
cambia la versione nel workflow, esegui `flutter pub upgrade` in `app/`,
fai girare i test e salva il nuovo `pubspec.lock` insieme al workflow.
