# #4461 — FactuPOS Apps en carpeta: se instala encima de la publicada, abre, solo carga piezas suyas o del sistema y se desinstala limpio.
#   prueba.ps1 <carpeta con Aplicaciones-FactuPOS-Setup.exe> [-Firmado]
param([Parameter(Mandatory)][string]$Dir, [switch]$Firmado)
$ErrorActionPreference = 'Stop'; $malas = 0
$N = 'Aplicaciones-FactuPOS'; $app = "$env:LOCALAPPDATA\Programs\Aplicaciones FactuPOS"; $nuevo = "$Dir\$N-Setup.exe"
function Vale([string]$que, [bool]$ok, $dato = '') { if ($ok) { "OK   $que" } else { $script:malas++; "MAL  $que  [$dato]" } }
function Nuestra([string]$f) { $s = Get-AuthenticodeSignature -LiteralPath $f; $s.Status -eq 'Valid' -and $s.SignerCertificate.GetNameInfo('SimpleName', $false) -eq 'Soporte Real S.R.L.' -and $s.TimeStamperCertificate }
function Cerrar { Get-Process $N -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2 }
function Instalar([string]$f) { $p = Start-Process $f '/SILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru; if (-not $p.WaitForExit(120000)) { return 'no terminó' }; $p.ExitCode }
function Renglon { @(Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object DisplayName -eq 'FactuPOS Apps') }
function Ventana { for ($i = 0; $i -lt 30; $i++) { $p = Get-Process $N -ErrorAction SilentlyContinue | Where-Object MainWindowTitle -like 'FactuPOS Apps*'; if ($p) { return $p }; Start-Sleep 1 } }

Invoke-WebRequest "https://soportereal.com/software/factupos-app/windows/$N-Setup.exe" -OutFile "$env:RUNNER_TEMP\viejo.exe"
$c = Instalar "$env:RUNNER_TEMP\viejo.exe"; Vale 'se instala la publicada' ($c -eq 0) $c
"     publicada: $((Renglon).DisplayVersion)"
Vale 'la publicada abre' ([bool](Ventana))

# Igual que cuando se actualiza sola: el instalador arranca con la app abierta y espera a que cierre
$p = Start-Process $nuevo '/SILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru; Start-Sleep 5
if ($Firmado) {   # el instalador se copia a %TEMP% y corre desde ahí: esa copia también tiene que ir firmada
    $t = @(Get-Process | Where-Object { $_.Path -like '*\is-*.tmp\*' } | ForEach-Object Path | Select-Object -Unique)
    Vale 'la copia temporal del instalador va firmada' ($t.Count -gt 0 -and -not ($t | Where-Object { -not (Nuestra $_) })) ($t -join ', ')
}
Cerrar; $ok = $p.WaitForExit(120000); Vale 'la nueva se instala encima' ($ok -and $p.ExitCode -eq 0) $p.ExitCode
$r = Renglon; Vale 'queda una sola, en la misma carpeta' ($r.Count -eq 1 -and $r[0].InstallLocation.TrimEnd('\') -eq $app) ($r | ForEach-Object InstallLocation)
"     nueva: $($r[0].DisplayVersion)"
$v = Ventana; Vale 'se vuelve a abrir sola' ([bool]$v)
Start-Sleep 8; Vale 'no suelta piezas en %TEMP%' (-not (Get-ChildItem $env:TEMP -Directory -Filter '_MEI*' | Where-Object LastWriteTime -gt (Get-Process $N).StartTime))
$m = @((Get-Process $N).Modules | ForEach-Object FileName | Sort-Object -Unique)
$suyas = @($m | Where-Object { $_ -like "$app\*" }); $fuera = @($m | Where-Object { $_ -notlike "$app\*" -and $_ -notlike "$env:windir\*" })
Vale "carga sus piezas ($($suyas.Count)) y ninguna de otro lado" ($suyas.Count -gt 3 -and -not $fuera) ($fuera -join ', ')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $g = New-Object System.Drawing.Bitmap $b.Width, $b.Height
[System.Drawing.Graphics]::FromImage($g).CopyFromScreen(0, 0, 0, 0, $g.Size); $g.Save("$Dir\pantalla.png")
if ($Firmado) {
    Vale 'instalador firmado' (Nuestra $nuevo); Vale 'programa firmado' (Nuestra "$app\$N.exe"); Vale 'desinstalador firmado' (Nuestra "$app\unins000.exe")
    $sin = @(Get-ChildItem $app -Recurse -File | Where-Object { $_.Extension -in '.exe', '.dll', '.pyd' -and (Get-AuthenticodeSignature -LiteralPath $_.FullName).Status -ne 'Valid' })
    Vale 'todas las piezas instaladas llevan firma válida' (-not $sin) ($sin.Name -join ', ')
}
Cerrar
$c = Instalar $nuevo; Vale 'se instala encima de sí misma' ($c -eq 0 -and [bool](Ventana)) $c
Cerrar
$p = Start-Process "$app\unins000.exe" '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait; Start-Sleep 5
Vale 'se desinstala limpia' (-not (Test-Path $app) -and -not (Renglon)) (Get-ChildItem $app -ErrorAction SilentlyContinue | ForEach-Object Name)
if ($malas) { throw "$malas mal" }; 'TODO BIEN'
