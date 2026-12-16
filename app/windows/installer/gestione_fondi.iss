; Installer di Contadue per Windows (Inno Setup 6 o 7).
; Installa per l'utente corrente, senza permessi di amministratore, in
; %LOCALAPPDATA%\Programs\Contadue. Aprire il setup di una versione
; nuova aggiorna quella installata: chiude l'app, sostituisce i file e la
; riapre. I dati non stanno qui ma nel profilo dell'utente: restano.
;
; Compilazione (dalla cartella app, dopo flutter build windows --release):
;   ISCC.exe /DVersione=36 windows\installer\gestione_fondi.iss
; Il file esce in app\build\installer\GestioneFondi-Setup.exe

#ifndef Versione
  #define Versione "0"
#endif
#define Nome "Contadue"
#define Eseguibile "gestione_fondi.exe"
#define IdApp "0565E19C-D22B-4D8C-81BB-C90DB985C893"

[Setup]
AppId={{{#IdApp}}
AppName={#Nome}
AppVersion={#Versione}
AppVerName={#Nome} {#Versione}
AppPublisher={#Nome}
DefaultDirName={localappdata}\Programs\{#Nome}
PrivilegesRequired=lowest
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
DisableWelcomePage=yes
OutputDir=..\..\build\installer
OutputBaseFilename=GestioneFondi-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#Eseguibile}
UninstallDisplayName={#Nome}
VersionInfoVersion=1.0.0.{#Versione}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=force
RestartApplications=no

[Languages]
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"

[InstallDelete]
; i file di Flutter della versione precedente
Type: filesandordirs; Name: "{app}\data"
; i collegamenti col vecchio nome dell'app (Gestione Fondi, prima del cambio di nome del 16/12/2026)
Type: files; Name: "{autoprograms}\Gestione Fondi.lnk"
Type: files; Name: "{autodesktop}\Gestione Fondi.lnk"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#Nome}"; Filename: "{app}\{#Eseguibile}"
; sul desktop solo alla prima installazione: se l'utente la toglie, gli aggiornamenti non la rimettono
Name: "{autodesktop}\{#Nome}"; Filename: "{app}\{#Eseguibile}"; Check: PrimaInstallazione

[Run]
Filename: "{app}\{#Eseguibile}"; Description: "Apri {#Nome}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\{#Eseguibile}"; Flags: nowait; Check: WizardSilent

[Code]
var
  GiaInstallata: Boolean;

function InitializeSetup: Boolean;
begin
  GiaInstallata := RegKeyExists(HKCU,
    'Software\Microsoft\Windows\CurrentVersion\Uninstall\{' + '{#IdApp}' + '}_is1');
  Result := True;
end;

function PrimaInstallazione: Boolean;
begin
  Result := not GiaInstallata;
end;
