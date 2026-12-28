# #5019 — prueba el actualizador en una máquina de GitHub, con certificados de mentira y el sitio simulado acá mismo.
# Nada sale a la calle: soportereal.com y remote.factupos.com apuntan a esta máquina, así que el equipo no aparece en el panel.
param([Parameter(Mandatory)][ValidateSet('actualiza','rechaza')][string]$Parte, [string]$Exe)
$ErrorActionPreference = 'Stop'
$W = "$env:RUNNER_TEMP\p"; $Sitio = "$W\web\software\factupos-app\windows"; New-Item -ItemType Directory -Force $Sitio | Out-Null
$Dir = 'C:\Program Files\FactuPOS Actualizacion'; $Act = "$Dir\FactuPOS-Actualizacion.exe"; $App = 'Soporte Remoto Factupos'
$malas = 0
function Vale([string]$que, [bool]$ok, $dato = '') { if ($ok) { "  OK   $que" } else { $script:malas++; "  MAL  $que  [$dato]" } }

Invoke-WebRequest 'https://soportereal.com/software/factupos-app/windows/Factupos-SoporteRemoto.msi' -OutFile "$W\base.msi"
Add-Content "$env:windir\System32\drivers\etc\hosts" "`n127.0.0.1 soportereal.com`n127.0.0.1 remote.factupos.com`n127.0.0.1 api.rustdesk.com`n127.0.0.1 rs-ny.rustdesk.com"
ipconfig /flushdns | Out-Null

function Confiar($c) { foreach ($a in 'Root', 'TrustedPublisher') { $s = [Security.Cryptography.X509Certificates.X509Store]::new($a, 'LocalMachine'); $s.Open('ReadWrite'); $s.Add($c); $s.Close() } }
$bueno = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=Soporte Real S.R.L.' -CertStoreLocation Cert:\CurrentUser\My
$otro  = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=Otra Empresa' -CertStoreLocation Cert:\CurrentUser\My
$tls   = New-SelfSignedCertificate -DnsName 'soportereal.com' -CertStoreLocation Cert:\CurrentUser\My
$bueno, $otro, $tls | ForEach-Object { Confiar $_ }
$clave = ConvertTo-SecureString 'prueba' -AsPlainText -Force
Export-PfxCertificate $tls -FilePath "$W\t.pfx" -Password $clave | Out-Null
& 'C:\Program Files\Git\usr\bin\openssl.exe' pkcs12 -in "$W\t.pfx" -passin pass:prueba -nodes -out "$W\t.pem" 2>$null
@"
import http.server, ssl, os
os.chdir(r'$W\web')
s = http.server.ThreadingHTTPServer(('127.0.0.1', 443), http.server.SimpleHTTPRequestHandler)
c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(r'$W\t.pem')
s.socket = c.wrap_socket(s.socket, server_side=True); s.serve_forever()
"@ | Set-Content "$W\web.py"
$web = Start-Process python -ArgumentList "$W\web.py" -PassThru -WindowStyle Hidden -RedirectStandardError "$W\web.log"

$st = (Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\10.*\x64\signtool.exe' | Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1).FullName
function Variante([string]$nombre, [string]$ver, $cert, [string[]]$sql = @()) {
    $f = "$W\$nombre.msi"; Copy-Item "$W\base.msi" $f
    $i = New-Object -ComObject WindowsInstaller.Installer
    $b = $i.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $i, @($f, 1))
    $todo = @("UPDATE ``Property`` SET ``Value``='$ver' WHERE ``Property``='ProductVersion'", "UPDATE ``Property`` SET ``Value``='$([guid]::NewGuid().ToString('B').ToUpper())' WHERE ``Property``='ProductCode'",
        # qué versiones reemplaza: sin esto Windows cree que la instalada es más nueva y no instala (1603)
        'DELETE FROM `Upgrade`',
        "INSERT INTO ``Upgrade`` (``UpgradeCode``,``VersionMax``,``Language``,``Attributes``,``ActionProperty``) VALUES ('{EBFE931D-BD04-5DEA-8FC3-8C5744109052}','$ver','1033',513,'WIX_UPGRADE_DETECTED')",
        "INSERT INTO ``Upgrade`` (``UpgradeCode``,``VersionMin``,``Language``,``Attributes``,``ActionProperty``) VALUES ('{EBFE931D-BD04-5DEA-8FC3-8C5744109052}','$ver','1033',2,'WIX_DOWNGRADE_DETECTED')") + $sql
    foreach ($q in $todo) {
        $v = $b.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $b, @($q))
        $v.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $v, $null) | Out-Null
        $v.GetType().InvokeMember('Close', 'InvokeMethod', $null, $v, $null) | Out-Null
    }
    $r = $b.GetType().InvokeMember('SummaryInformation', 'GetProperty', $null, $b, @(1))
    $r.GetType().InvokeMember('Property', 'SetProperty', $null, $r, @(9, [guid]::NewGuid().ToString('B').ToUpper())) | Out-Null
    $r.GetType().InvokeMember('Persist', 'InvokeMethod', $null, $r, $null) | Out-Null
    $b.GetType().InvokeMember('Commit', 'InvokeMethod', $null, $b, $null) | Out-Null
    foreach ($o in $v, $r, $b, $i) { [Runtime.InteropServices.Marshal]::ReleaseComObject($o) | Out-Null }
    [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    if ($cert) { & $st sign /q /fd sha256 /sha1 $cert.Thumbprint $f | Out-Null; if ($LASTEXITCODE) { throw "signtool $nombre" } }
    $f
}
function Publicar([string]$msi, [string]$ver, $cambia = @{}) {
    if ($msi) { Copy-Item $msi "$Sitio\Factupos-SoporteRemoto.msi" -Force }
    $m = [ordered]@{ activo = $true; version = $ver; sha256 = (Get-FileHash "$Sitio\Factupos-SoporteRemoto.msi").Hash.ToLower(); porcentaje = 100; equipos = @() }
    foreach ($k in $cambia.Keys) { $m[$k] = $cambia[$k] }
    [IO.File]::WriteAllText("$Sitio\Factupos-Actualizacion.json", ($m | ConvertTo-Json))
}
function Correr([string]$con) { $p = if ($con) { Start-Process $Act $con -Wait -PassThru } else { Start-Process $Act -Wait -PassThru }; $p.ExitCode }
function Registro { if (Test-Path "$Dir\registro.txt") { (Get-Content "$Dir\registro.txt" -Encoding UTF8 | Select-Object -Last 1) } else { '' } }
function Version { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.DisplayName -in $App, 'FactuPOS Soporte' }).DisplayVersion }
function Id { $r = & "C:\Program Files\$App\$App.exe" --get-id | Out-String; $r.Trim() }

"== Soporte de ahora"
$p = Start-Process msiexec "/i `"$W\base.msi`" /qn /norestart" -Wait -PassThru; Vale 'se instala el publicado' ($p.ExitCode -in 0, 3010) $p.ExitCode
Start-Sleep 12; $id = Id; $v0 = Version
"  versión $v0, servicio $((Get-Service $App).Status)"; Vale 'contesta su ID' ($id -match '^\d{6,12}$') $id.Length

"== Alta del actualizador"
$p = Start-Process $Exe '--instalar' -Wait -PassThru; Vale 'se instala' ($p.ExitCode -eq 0 -and (Test-Path $Act)) $p.ExitCode
$t = Get-ScheduledTask 'FactuPOS Actualizacion'; Vale 'la tarea corre como sistema' ($t.Principal.UserId -in 'SYSTEM', 'S-1-5-18') $t.Principal.UserId

if ($Parte -eq 'rechaza') {
    "== Un usuario normal"
    $u = 'cajero'; $cl = ConvertTo-SecureString 'Pr0eba!2026x' -AsPlainText -Force; New-LocalUser $u -Password $cl | Out-Null; Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $u
    $cr = [pscredential]::new($u, $cl)
    function Como([string]$orden) { $p = Start-Process cmd.exe "/c $orden" -Credential $cr -WorkingDirectory 'C:\Windows\Temp' -Wait -PassThru -WindowStyle Hidden; $p.ExitCode }
    Copy-Item "$W\base.msi" "$Sitio\Factupos-SoporteRemoto.msi"
    Publicar '' '9.0.0' @{ activo = $false }
    Vale 'la puede arrancar' ((Como 'schtasks /Run /TN "FactuPOS Actualizacion"') -eq 0)
    Start-Sleep 12; Vale 'y corre como sistema (interruptor apagado)' ((Registro) -like '*apagado*') (Registro)
    Vale 'no la puede cambiar' ((Como 'schtasks /Change /TN "FactuPOS Actualizacion" /TR calc.exe') -ne 0)
    Vale 'no la puede borrar'  ((Como 'schtasks /Delete /F /TN "FactuPOS Actualizacion"') -ne 0)
    Vale 'no escribe en su carpeta' ((Como 'copy /y C:\Windows\System32\calc.exe "C:\Program Files\FactuPOS Actualizacion\FactuPOS-Actualizacion.exe"') -ne 0)
    Vale 'la tarea sigue apuntando al actualizador' ((Get-ScheduledTask 'FactuPOS Actualizacion').Actions[0].Execute.Trim('"') -eq $Act)

    "== Lo que va a hacer Print: leer el ID con un usuario normal"
    New-Item -ItemType Directory C:\leer | Out-Null; icacls C:\leer /grant "${u}:(OI)(CI)M" | Out-Null
    $c = Como "`"`"C:\Program Files\$App\$App.exe`" --get-id > C:\leer\id.txt 2>&1`""
    $leido = (Get-Content C:\leer\id.txt -Raw -ErrorAction SilentlyContinue); Vale 'un usuario normal lee el mismo ID' ("$leido".Trim() -eq $id) "salida $c, largo $("$leido".Trim().Length)"

    "== Lo que no se instala"
    $ok4 = Variante 'v4' '1.5.4' $bueno
    function No([string]$que, [string]$dice) { $c = Correr '--ahora'; $r = Registro; Vale $que (($r -like "*$dice*") -and (Version) -eq $v0) "$c · $r · $(Version)" }
    Publicar $ok4 '1.5.4' @{ sha256 = '0' * 64 };          No 'huella distinta' 'huella'
    Publicar (Variante 'sin' '1.5.4' $null) '1.5.4';       No 'sin firma' 'firma válida'
    Publicar (Variante 'otro' '1.5.4' $otro) '1.5.4';      No 'firmado por otro' 'lo firmó otro'
    $f = "$W\tocado.msi"; Copy-Item $ok4 $f; $b = [IO.File]::ReadAllBytes($f); $b[$b.Length / 2] = $b[$b.Length / 2] -bxor 255; [IO.File]::WriteAllBytes($f, $b)
    Publicar $f '1.5.4';                                   No 'nuestro pero alterado' 'firma válida'
    Publicar (Variante 'nom' '1.5.4' $bueno @("UPDATE ``Property`` SET ``Value``='Otra cosa' WHERE ``Property``='ProductName'")) '1.5.4'; No 'nuestro pero de otra app' 'no es de Soporte'
    Publicar $ok4 '1.5.9';                                 No 'versión distinta de la anunciada' 'no es la anunciada'
    Publicar $ok4 '1.5.4'; & $Act --ahora http://otro 2>$null | Out-Null; Vale 'no acepta parámetros de más' ((Version) -eq $v0)
    function Calla([string]$que) { $a = Registro; $c = Correr '--ahora'; Vale $que ($c -eq 0 -and (Registro) -eq $a -and (Version) -eq $v0) "$c · $(Registro)" }
    Publicar $ok4 '1.5.4' @{ porcentaje = 0 };             Calla 'fuera de la etapa'
    Publicar $ok4 '1.5.2';                                 Calla 'versión menor'
    Publicar $ok4 '1.5.3';                                 Calla 'la misma versión'
    Publicar $ok4 '1.5.4'
    $cm = Start-Process "C:\Program Files\$App\$App.exe" '--cm' -PassThru; Start-Sleep 4
    if ($cm.HasExited) { '  (--cm no se quedó abierto: no se pudo probar la sesión)' } else { No 'con una sesión abierta' 'sesión'; Stop-Process -Id $cm.Id -Force }
    Remove-Item "$Sitio\Factupos-Actualizacion.json"; $c = Correr '--ahora'; Vale 'sin manifiesto no hace nada' ($c -eq 4 -and (Version) -eq $v0) $c
    Stop-Process -Id $web.Id; $c = Correr '--ahora'; Vale 'sin internet no hace nada' ($c -eq 4 -and (Version) -eq $v0) $c
    Vale 'no dejó instaladores tirados' (-not (Test-Path "$Dir\*.msi"))
}
else {
    "== Actualiza, corrido por el sistema"
    Publicar (Variante 'v4' '1.5.4' $bueno) '1.5.4'
    $a = New-ScheduledTaskAction -Execute $Act -Argument '--ahora'; Register-ScheduledTask 'prueba' -Action $a -User 'SYSTEM' -RunLevel Highest | Out-Null
    Start-ScheduledTask 'prueba'; $n = 0; do { Start-Sleep 5; $n++ } while ((Get-ScheduledTask 'prueba').State -eq 'Running' -and $n -lt 60)
    Vale 'quedó la 1.5.4' ((Version) -like '1.5.4*') "$(Version) · $(Registro)"
    Vale 'mismo ID' ((Id) -eq $id); Vale 'servicio andando' ((Get-Service $App).Status -eq 'Running'); "  $(Registro)"

    "== La nueva sale mala: vuelve a la anterior"
    Publicar (Variante 'v5' '1.5.5' $bueno @("UPDATE ``InstallExecuteSequence`` SET ``Condition``='0' WHERE ``Action``='CreateStartService'")) '1.5.5'
    $c = Correr '--ahora'; "  $(Registro)"
    Vale 'volvió a la 1.5.4' ((Version) -like '1.5.4*' -and (Registro) -like '*se volvió*') "$c · $(Version)"
    Vale 'mismo ID' ((Id) -eq $id); Vale 'servicio andando' ((Get-Service $App).Status -eq 'Running')
    $c = Correr '--ahora'; Vale 'no repite la que falló' ((Registro) -like '*ya falló*') (Registro)

    "== Se instala bien pero el servicio queda muerto: la quita y repone la anterior"
    Publicar (Variante 'v6' '1.5.6' $bueno) '1.5.6'
    $rompe = Start-Job { param($app)
        for ($i = 0; $i -lt 600; $i++) {
            $v = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.DisplayName -in $app, 'FactuPOS Soporte' }).DisplayVersion
            if ($v -like '1.5.6*' -and (Get-Service $app -ErrorAction SilentlyContinue)) { sc.exe config $app start= disabled | Out-Null; sc.exe stop $app | Out-Null; return "roto en $v" }
            Start-Sleep -Milliseconds 500
        } } -ArgumentList $App
    $c = Correr '--ahora'; "  $(Receive-Job $rompe -Wait)"; "  $(Registro)"
    Vale 'volvió a la 1.5.4' ((Version) -like '1.5.4*' -and (Registro) -like '*servicio*se volvió*') "$c · $(Version)"
    Vale 'mismo ID' ((Id) -eq $id); Vale 'servicio andando' ((Get-Service $App).Status -eq 'Running')

    "== Baja"
    $c = Correr '--desinstalar'; Vale 'quita la tarea' (-not (Get-ScheduledTask 'FactuPOS Actualizacion' -ErrorAction SilentlyContinue)) $c
    Vale 'Soporte sigue instalado' ((Get-Service $App).Status -eq 'Running')
}
if ($malas) { throw "$malas pruebas mal" }; 'todo bien'; exit 0
