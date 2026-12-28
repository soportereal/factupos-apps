# #5019 — sobre lo YA FIRMADO: firmas de las tres piezas, y que se instale encima de la versión publicada sin perder la configuración.
param([Parameter(Mandatory)][ValidateSet('x64','x86')][string]$Arch, [Parameter(Mandatory)][string]$Dir)
$ErrorActionPreference = 'Stop'; $malas = 0
function Vale([string]$que, [bool]$ok, $dato = '') { if ($ok) { "OK   $que" } else { $script:malas++; "MAL  $que  [$dato]" } }
function Firma([string]$f) { $s = Get-AuthenticodeSignature -LiteralPath $f; Vale "firma de $(Split-Path $f -Leaf)" ($s.Status -eq 'Valid' -and $s.SignerCertificate.GetNameInfo('SimpleName', $false) -eq 'Soporte Real S.R.L.' -and $s.TimeStamperCertificate) $s.Status }
function Instalar([string]$f) { $p = Start-Process $f '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru; if (-not $p.WaitForExit(180000)) { return 'no terminó' }; $p.ExitCode }
$sub = if ($Arch -eq 'x86') { '-x86' } else { '' }
$nuevo = "$Dir\Output\Factupos-Print-$Arch.exe"; $solo = "$Dir\FactuPOS_Print$sub.exe"
Firma $nuevo; Firma $solo
Invoke-WebRequest "https://soportereal.com/software/factupos-app/windows/Factupos-Print-$Arch.exe" -OutFile "$env:RUNNER_TEMP\viejo.exe"
Add-Content "$env:windir\System32\drivers\etc\hosts" "`n127.0.0.1 soportereal.com`n127.0.0.1 print.invefacon.com`n127.0.0.1 print.invefacon.net`n127.0.0.1 print.factupos.com"; ipconfig /flushdns | Out-Null
$c = Instalar "$env:RUNNER_TEMP\viejo.exe"; Vale 'se instala la publicada' ($c -eq 0) $c
$app = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object DisplayName -eq 'FactuPOS Print').InstallLocation.TrimEnd('\')
"     carpeta: $app"
Get-Process factupos-print -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 8; Get-Process factupos-print -ErrorAction SilentlyContinue | Stop-Process -Force
'{"servers":["ws://127.0.0.1:9399"],"clientId":"PRUEBA-CI","token":"","reconnectInterval":2,"autoHide":false,"printers":[]}' | Set-Content "$app\config.json"
$c = Instalar $nuevo; Vale 'la firmada se instala encima' ($c -eq 0) $c
Firma "$app\factupos-print.exe"; Firma "$app\unins000.exe"
Vale 'es el mismo programa firmado' ((Get-FileHash "$app\factupos-print.exe").Hash -eq (Get-FileHash $solo).Hash)
Vale 'conserva la configuración' ((Get-Content "$app\config.json" -Raw) -like '*PRUEBA-CI*')
Start-Process "$app\factupos-print.exe" '--hidden'; Start-Sleep 25
$n = @(Get-Process factupos-print -ErrorAction SilentlyContinue).Count; Vale 'abre, con su vigilante' ($n -ge 4) $n
$r = Get-Content "$app\bitacora.jsonl" -Tail 1 -Encoding UTF8 -ErrorAction SilentlyContinue; Vale 'es la 4.71' ($r -like '*"version": "4.71"*') $r
if ($malas) { throw "$malas mal" }; 'TODO BIEN'
