# #5019 — prueba print_soporte.py en Windows con el instalador PUBLICADO (firma real). El equipo no aparece en el panel: los dominios se bloquean.
$ErrorActionPreference = 'Stop'
$W = "$env:RUNNER_TEMP\s"; New-Item -ItemType Directory -Force "$W\web" | Out-Null
Invoke-WebRequest 'https://soportereal.com/software/factupos-app/windows/Factupos-SoporteRemoto.msi' -OutFile "$W\bueno.msi"
Add-Content "$env:windir\System32\drivers\etc\hosts" "`n127.0.0.1 soportereal.com`n127.0.0.1 remote.factupos.com`n127.0.0.1 api.rustdesk.com`n127.0.0.1 rs-ny.rustdesk.com"
ipconfig /flushdns | Out-Null
$c = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=Otra Empresa' -CertStoreLocation Cert:\CurrentUser\My
foreach ($a in 'Root', 'TrustedPublisher') { $s = [Security.Cryptography.X509Certificates.X509Store]::new($a, 'LocalMachine'); $s.Open('ReadWrite'); $s.Add($c); $s.Close() }
$st = (Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\10.*\x64\signtool.exe' | Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1).FullName
Copy-Item "$W\bueno.msi" "$W\ajeno.msi"; & $st sign /q /fd sha256 /sha1 $c.Thumbprint "$W\ajeno.msi"; if ($LASTEXITCODE) { throw 'signtool' }
$b = [IO.File]::ReadAllBytes("$W\bueno.msi"); for ($i = 0; $i -lt 64; $i++) { $b[[int]($b.Length / 2) + $i] = $b[[int]($b.Length / 2) + $i] -bxor 0x5a }; [IO.File]::WriteAllBytes("$W\alterado.msi", $b)
$env:SUMA = $W
python "$PSScriptRoot\prueba_soporte.py"; exit $LASTEXITCODE
