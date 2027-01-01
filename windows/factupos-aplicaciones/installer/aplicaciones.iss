; ============================================================================
;  Aplicaciones FactuPOS — Instalador (Inno Setup 6)   (idea del dueño, 25-nov-2026, sale del #3907)
;  Una app de Windows para descargar e instalar las demás apps de FactuPOS sin
;  pasar por el navegador.
;
;  - Se instala SIN permiso de administrador, en la carpeta del usuario
;    ({localappdata}\Programs\Aplicaciones FactuPOS): así la app se puede
;    actualizar sola sin pedir permiso. Lo que pide administrador son los
;    instaladores de las otras apps, y esos lo piden ellos mismos.
;  - Deja accesos en el Escritorio y en el menú Inicio.
;  - 1.0.8 (#4309, dueño): SIN «Siguiente, Siguiente». Al abrir el Setup se instala solo
;    (solo se ve la barra de avance, en español) y al terminar abre la app. Igual que
;    cuando se actualiza sola (/SILENT): también se vuelve a abrir (ver [Run]).
;
;  Se COMPILA solo en GitHub Actions — .github/workflows/aplicaciones.yml.
; ============================================================================

#define MyAppName "FactuPOS Apps"
; 1.0.5: se llama «FactuPOS Apps», igual que la de Linux (dueño). La CARPETA, el .exe, el AppId
; y el candado siguen con el nombre viejo: así la actualización cae encima de la instalación de siempre.
#define MyAppDir "Aplicaciones FactuPOS"
#define MyAppVersion "1.0.9"
#define MyAppPublisher "Soporte Real SRL"
#define MyAppURL "https://soportereal.com"
#define MyAppExeName "Aplicaciones-FactuPOS.exe"

[Setup]
AppId={{7E2B9C41-3D58-4F0A-9B6E-21A4C8D5F903}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
DefaultDirName={localappdata}\Programs\{#MyAppDir}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
DisableDirPage=yes
; 1.0.8 (#4309): ninguna pantalla para hacer clic — ni «Listo para instalar» ni «Finalizar».
; Con todas las páginas apagadas el asistente arranca directo en la barra de avance.
DisableWelcomePage=yes
DisableReadyPage=yes
DisableFinishedPage=yes
; Siempre en español, sin preguntar el idioma ni seguir el de Windows.
ShowLanguageDialog=no
LanguageDetectionMethod=none
PrivilegesRequired=lowest
OutputDir=Output
OutputBaseFilename=Aplicaciones-FactuPOS-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName={#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
SetupIconFile=aplicaciones.ico
CloseApplications=yes
; 1.0.9 (#4461): firmado. «fp» lo define el armado (ISCC /DFIRMAR /Sfp=…): firma el instalador y el desinstalador.
#ifdef FIRMAR
SignTool=fp
SignedUninstaller=yes
#endif

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Files]
; 1.0.9 (#4461): el programa va en carpeta, con sus piezas al lado. En un solo .exe las soltaba en %TEMP%
; en cada arranque, y Windows 11 las bloquea si no llevan firma.
Source: "Aplicaciones-FactuPOS\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[UninstallDelete]
Type: dirifempty; Name: "{app}"

[InstallDelete]
; Los accesos con el nombre viejo (hasta la 1.0.4): si no, quedarían dos en el Escritorio.
Type: files; Name: "{autodesktop}\Aplicaciones FactuPOS.lnk"
Type: files; Name: "{autoprograms}\Aplicaciones FactuPOS\Aplicaciones FactuPOS.lnk"
Type: files; Name: "{autoprograms}\Aplicaciones FactuPOS\Desinstalar Aplicaciones FactuPOS.lnk"
Type: dirifempty; Name: "{autoprograms}\Aplicaciones FactuPOS"

[Icons]
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\Desinstalar {#MyAppName}"; Filename: "{uninstallexe}"

[Run]
; 1.0.8 (#4309): al terminar se abre SIEMPRE, sin casilla — tanto al instalar a mano como cuando
; la propia app se actualiza sola en /SILENT (antes eran dos renglones: casilla y reapertura).
Filename: "{app}\{#MyAppExeName}"; Flags: nowait

[Code]
// 1.0.3: la app se actualiza sola lanzando este instalador y cerrándose. Antes el instalador
// arrancaba mientras la app todavía no había terminado de cerrarse y no podía reemplazar el .exe.
// La app tiene abierto el candado "FactuPOS-Aplicaciones-Abierta" (MUTEX) mientras corre:
// acá se espera hasta 20 s a que lo suelte antes de copiar nada.
// Las versiones 1.0.0-1.0.2 no tienen ese candado: para ellas se espera a que el .exe se pueda
// RENOMBRAR (si está en uso, Windows no deja). Se renombra y se devuelve a su nombre enseguida.
function ExeLibre(): Boolean;
var
  exe, tmp: String;
begin
  exe := ExpandConstant('{localappdata}\Programs\{#MyAppDir}\{#MyAppExeName}');
  tmp := exe + '.prueba';
  if not FileExists(exe) then
  begin
    Result := True;
    exit;
  end;
  Result := RenameFile(exe, tmp);
  if Result then
    RenameFile(tmp, exe);
end;

function InitializeSetup(): Boolean;
var
  i: Integer;
begin
  i := 0;
  while (CheckForMutexes('FactuPOS-Aplicaciones-Abierta') or not ExeLibre()) and (i < 40) do
  begin
    Sleep(500);
    i := i + 1;
  end;
  Result := True;
end;
