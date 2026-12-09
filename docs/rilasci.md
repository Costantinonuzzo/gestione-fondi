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

## Versioni bloccate

Le build usano sempre la stessa versione di Flutter (`flutter-version` in
`.github/workflows/test.yml`, e la Dart corrispondente in `setup-dart`) e le
stesse librerie (`app/pubspec.lock`, salvato nel repository). Per aggiornarle:
cambia la versione nel workflow, esegui `flutter pub upgrade` in `app/`,
fai girare i test e salva il nuovo `pubspec.lock` insieme al workflow.
