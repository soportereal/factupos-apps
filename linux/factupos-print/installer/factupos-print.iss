; ============================================================================
;  FactuPOS Print — Instalador (Inno Setup 6)
;  Cliente de impresion: conecta por WebSocket a print.invefacon.com:9300,
;  recibe los trabajos de impresion y los manda a la impresora.
;
;  Que hace este instalador:
;    - Instala factupos-print.exe en "Archivos de programa\factupos-print".
;    - Lo configura para ARRANCAR AUTOMATICAMENTE al iniciar Windows, OCULTO
;      en la bandeja del sistema (flag --hidden) — sin checkbox en la interfaz.
;    - Le da permiso "Modify" a la carpeta de instalacion (icacls) para que el
;      AUTO-UPDATE silencioso (swap del .exe por WebSocket) y el guardado de
;      config.json/log funcionen SIN pedir UAC en cada actualizacion.
;
;  Se COMPILA solo en GitHub Actions (windows-latest) — ver
;  .github/workflows/build.yml. No requiere Windows local.
;
;  UN instalador POR ARQUITECTURA (no un bundle). Se compila dos veces:
;     ISCC.exe /DARCH=x64 installer\factupos-print.iss  -> Factupos-Print-x64.exe
;     ISCC.exe /DARCH=x86 installer\factupos-print.iss  -> Factupos-Print-x86.exe
; ============================================================================

; Arquitectura del build (la define el workflow con /DARCH=...). Default x64.
#ifndef ARCH
  #define ARCH "x64"
#endif

#define MyAppName "FactuPOS Print"
#define MyAppId "factupos-print"
#define MyAppVersion "4.71"
#define MyAppPublisher "Soporte Real SRL"
#define MyAppURL "https://soportereal.com"
#define MyAppExeName "factupos-print.exe"

[Setup]
AppId={{C3F1A7D2-6B49-4E8A-AF15-9D7C2E640B83}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppId}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
; #4309 (dueño, 9-dic-2026): sin «Siguiente, Siguiente». Al abrir el Setup se instala solo
; (solo se ve la barra de avance, en español), deja el ícono en el Escritorio y abre la app.
DisableWelcomePage=yes
DisableDirPage=yes
DisableReadyPage=yes
DisableFinishedPage=yes
ShowLanguageDialog=no
LanguageDetectionMethod=none
OutputDir=Output
; Nombre del instalador SIN version, por arquitectura: Factupos-Print-x64.exe / -x86.exe
OutputBaseFilename=Factupos-Print-{#ARCH}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
UninstallDisplayName={#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
; Icono del instalador = la impresora de FactuPOS Print (#2886). El del programa lo pone PyInstaller (--icon).
SetupIconFile=factupos-print.ico
; #5019: firmados el instalador y el desinstalador. Solo con ISCC /DFIRMAR (rama firma-print, ver print.yml).
#ifdef FIRMAR
SignTool=fp
SignedUninstaller=yes
#endif
#if ARCH == "x64"
  ; El instalador x64 solo corre/instala en Windows de 64-bit.
  ArchitecturesAllowed=x64compatible
  ArchitecturesInstallIn64BitMode=x64compatible
#endif

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Files]
; El .exe de la arquitectura correspondiente (lo genera PyInstaller; el workflow
; los copia junto a este .iss). Se instala con el nombre fijo factupos-print.exe
; asi el autostart y el auto-update referencian un solo nombre.
#if ARCH == "x64"
Source: "FactuPOS_Print.exe"; DestDir: "{app}"; DestName: "{#MyAppExeName}"; Flags: ignoreversion
; SumatraPDF (visor portable para imprimir el PDF del modo DataReport en silencio:
; SumatraPDF.exe -print-to "imp" -silent). La app lo busca primero en {app}. El
; binario distribuido es x64 -> solo se incluye en el instalador de 64-bit.
Source: "SumatraPDF.exe"; DestDir: "{app}"; Flags: ignoreversion
#else
Source: "FactuPOS_Print-x86.exe"; DestDir: "{app}"; DestName: "{#MyAppExeName}"; Flags: ignoreversion
#endif

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"
; #4309: ícono en el Escritorio, siempre.
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"
Name: "{group}\Desinstalar {#MyAppName}"; Filename: "{uninstallexe}"

[Registry]
; Autostart para TODOS los usuarios al iniciar sesion Windows, OCULTO (--hidden).
Root: HKLM; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; \
    ValueType: string; ValueName: "{#MyAppName}"; \
    ValueData: """{app}\{#MyAppExeName}"" --hidden"; \
    Flags: uninsdeletevalue

[Run]
; Dar permiso de Modify al grupo Usuarios (SID *S-1-5-32-545, independiente del
; idioma) sobre la carpeta de instalacion. Necesario para que el auto-update
; pueda reemplazar el .exe y para guardar config.json/print_client.log alli.
Filename: "{sys}\icacls.exe"; Parameters: """{app}"" /grant *S-1-5-32-545:(OI)(CI)M /T"; \
    Flags: runhidden waituntilterminated; StatusMsg: "Configurando permisos de actualizacion..."

; Arrancar ahora (oculto en la bandeja), al terminar la instalacion.
Filename: "{app}\{#MyAppExeName}"; Parameters: "--hidden"; \
    Description: "Iniciar {#MyAppName} ahora"; \
    Flags: nowait skipifsilent

[UninstallRun]
; Cerrar el proceso antes de desinstalar (si esta corriendo).
Filename: "{sys}\taskkill.exe"; Parameters: "/f /im {#MyAppExeName}"; \
    Flags: runhidden; RunOnceId: "KillFactuposPrint"

[Code]
// #4771: antes de reemplazar el .exe se cierra el programa Y su vigilante (es el mismo .exe). La marca le dice al
// vigilante que no lo reabra y a la bitacora que el cierre fue por instalacion.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  R: Integer;
begin
  if DirExists(ExpandConstant('{app}')) then
    SaveStringToFile(ExpandConstant('{app}\instalando.marca'), '1', False);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/f /im {#MyAppExeName}', '', SW_HIDE, ewWaitUntilTerminated, R);
  Sleep(1500);
  Result := '';
end;
