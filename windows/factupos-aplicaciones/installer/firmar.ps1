# Firma con el certificado de SSL.com en la nube (eSigner) — #4461 / #4962.
#   firmar.ps1 preparar            instala eSigner CKA y carga el certificado (pide ES_USERNAME, ES_PASSWORD, ES_TOTP_SECRET)
#   firmar.ps1 firmar <ruta>...    firma los .exe/.dll/.msi que todavía no llevan firma válida, con sello de tiempo, y los comprueba
#   firmar.ps1 comprobar <ruta>... falla si alguno no lleva firma válida
#   firmar.ps1 quitar              saca el certificado del equipo
# Una carpeta se recorre entera. Cada archivo firmado gasta una firma del plan (nivel 1: 20 por mes, o 240 por AÑO con pago anual).
param([Parameter(Mandatory)][ValidateSet('preparar','firmar','comprobar','quitar')][string]$Que,
      [Parameter(ValueFromRemainingArguments)][string[]]$Rutas)
$ErrorActionPreference = 'Stop'
$Empresa = 'Soporte Real'
$Dir   = Join-Path $env:RUNNER_TEMP 'eSignerCKA'
$Tool  = Join-Path $Dir 'eSignerCKATool.exe'
$Url   = 'https://github.com/SSLcom/eSignerCKA/releases/download/v1.1.2/SSL.COM.eSigner.CKA_1.1.2_build_202600624.exe'
$Sha   = '3f088403139505ddfb0ed3b56b72893f92c865f98b382753a1e1c695a5cece35'

function Correr([string]$que, [scriptblock]$b) { & $b; if ($LASTEXITCODE -ne 0) { throw "$que terminó con código $LASTEXITCODE" } }
function Certificado {
    $c = @(Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.Subject -like "*$Empresa*" -and $_.NotAfter -gt (Get-Date) })
    if ($c.Count -ne 1) { throw "se esperaba 1 certificado vigente de «$Empresa» y hay $($c.Count)" }
    $c[0]
}
function Archivos {
    $f = foreach ($r in $Rutas) {
        $i = Get-Item -LiteralPath $r
        if ($i.PSIsContainer) { Get-ChildItem -LiteralPath $r -Recurse -File | Where-Object { $_.Extension -in '.exe', '.dll', '.pyd', '.msi' } } else { $i }
    }
    if (-not $f) { throw "no hay nada que firmar en: $Rutas" }
    @($f)
}
# Los que ya traen firma válida de otro (Microsoft, por ejemplo) se dejan como están
function Firmado($f) { (Get-AuthenticodeSignature -LiteralPath $f.FullName).Status -eq 'Valid' }

switch ($Que) {
    'preparar' {
        foreach ($v in 'ES_USERNAME', 'ES_PASSWORD', 'ES_TOTP_SECRET') { if (-not [Environment]::GetEnvironmentVariable($v)) { throw "falta el secreto $v" } }
        $inst = Join-Path $env:RUNNER_TEMP 'cka.exe'
        Invoke-WebRequest $Url -OutFile $inst
        if ((Get-FileHash $inst -Algorithm SHA256).Hash -ne $Sha) { throw 'el instalador de eSigner CKA no es el esperado' }
        $p = Start-Process $inst -ArgumentList '/CURRENTUSER', '/VERYSILENT', '/SUPPRESSMSGBOXES', "/DIR=`"$Dir`"" -Wait -PassThru
        if ($p.ExitCode -ne 0 -or -not (Test-Path $Tool)) { throw "eSigner CKA no se instaló (código $($p.ExitCode))" }
        Correr 'config' { & $Tool config -mode product -user $env:ES_USERNAME -pass $env:ES_PASSWORD -totp $env:ES_TOTP_SECRET -key (Join-Path $Dir 'master.key') -r | Out-Null }
        & $Tool unload | Out-Null   # la primera vez no hay nada cargado
        Correr 'load' { & $Tool load | Out-Null }
        $c = Certificado
        Write-Host "Certificado: $($c.Subject) — vence $($c.NotAfter.ToString('yyyy-MM-dd'))"
    }
    'firmar' {
        $c = Certificado
        $st = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\10.*\x86\signtool.exe' | Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
        if (-not $st) { throw 'no se encontró signtool.exe' }
        $todos = Archivos; $n = 0
        foreach ($f in $todos) {
            if (Firmado $f) { Write-Host "ya firmado: $($f.Name)"; continue }
            for ($i = 1; ; $i++) {
                & $st.FullName sign /q /fd sha256 /tr http://ts.ssl.com /td sha256 /sha1 $c.Thumbprint $f.FullName
                if ($LASTEXITCODE -eq 0) { break }
                if ($i -ge 3) { throw "no se pudo firmar $($f.Name)" }
                Start-Sleep -Seconds 35   # el código de un solo uso cambia cada 30 s
            }
            $n++
            $s = Get-AuthenticodeSignature -LiteralPath $f.FullName
            if ($s.Status -ne 'Valid' -or -not $s.TimeStamperCertificate) { throw "$($f.Name): firma $($s.Status) o sin sello de tiempo" }
            Write-Host "firmado: $($f.Name)"
        }
        Write-Host "$n firmas gastadas, $($todos.Count) archivos"
    }
    'comprobar' {
        $mal = @(Archivos | Where-Object { -not (Firmado $_) })
        if ($mal) { throw "sin firma válida: $($mal.Name -join ', ')" }
        Write-Host 'todo firmado'
    }
    'quitar' { if (Test-Path $Tool) { & $Tool unload | Out-Null }; Remove-Item $Dir -Recurse -Force -ErrorAction SilentlyContinue; exit 0 }
}
