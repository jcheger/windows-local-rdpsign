#Requires -RunAsAdministrator
[CmdletBinding()]
param()
$ProgressPreference = 'SilentlyContinue'
$TargetDir = (Get-Location).Path
$RdpFiles  = Get-ChildItem -Path $TargetDir -Filter "*.rdp" -File | Select-Object -ExpandProperty FullName
if (-not $RdpFiles) { Write-Warning "No .rdp files found in $TargetDir"; exit 1 }

$caSubj     = "CN=RDP_Local_CA"
$signerSubj = "CN=RDP_Signer"
$MinYears   = 10
$Now        = Get-Date

function Log($m, $c="Gray") { Write-Host "[$(Get-Date -Format HH:mm:ss)] $m" -ForegroundColor $c }

# --- 1. CA: Reuse or Create ONCE ---
Log "Checking for existing CA..."
$ca = Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.Subject -eq $caSubj -and $_.HasPrivateKey -and $_.NotAfter -gt $Now.AddYears(1) } | Select-Object -First 1
if (-not $ca) {
    Log "Creating Root CA ($MinYears years)..." "Cyan"
    $ca = New-SelfSignedCertificate -Subject $caSubj -Type Custom -KeyUsage CertSign,CrlSign `
        -TextExtension @("2.5.29.19={text}CA=true") -CertStoreLocation Cert:\LocalMachine\My `
        -NotAfter $Now.AddYears($MinYears) -Provider "Microsoft Software Key Storage Provider"
} else {
    Log "Using existing CA. Skipping creation." "Green"
}

# Install CA to Trusted Root if missing
if (-not (Get-ChildItem Cert:\LocalMachine\Root | Where-Object { $_.Thumbprint -eq $ca.Thumbprint })) {
    $tmp = "$TargetDir\_CA.cer"
    Export-Certificate -Cert $ca -FilePath $tmp -Force -Type CERT | Out-Null
    Import-Certificate -FilePath $tmp -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
    Remove-Item $tmp -Force
    Log "CA added to Trusted Root." "Green"
}

# --- 2. Signing Cert: Reuse or Create (CurrentUser for rdpsign key access) ---
Log "Checking Signing Certificate..."
$cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $signerSubj -and $_.HasPrivateKey -and $_.NotAfter -gt $Now.AddYears(1) } | Select-Object -First 1
if (-not $cert) {
    Log "Creating Signing Certificate ($MinYears years)..." "Cyan"
    $cert = New-SelfSignedCertificate -Subject $signerSubj `
        -Type Custom -KeyUsage DigitalSignature -KeyUsageProperty Sign `
        -CertStoreLocation Cert:\CurrentUser\My -NotAfter $Now.AddYears($MinYears) `
        -Provider "Microsoft Software Key Storage Provider" -KeyExportPolicy Exportable `
        -HashAlgorithm SHA256 -ErrorAction Stop
    Log "Certificate created." "Green"
} else {
    Log "Using existing Signing Certificate. Skipping creation." "Green"
}

$tp = ($cert.Thumbprint -replace '\s+', '').ToUpper()

# --- 3. Machine-Wide Trust (Overrides chain validation for RDP) ---
if (-not (Get-ChildItem Cert:\LocalMachine\TrustedPublisher | Where-Object { $_.Thumbprint -eq $cert.Thumbprint })) {
    $tmp = "$TargetDir\_Signer.cer"
    Export-Certificate -Cert $cert -FilePath $tmp -Force -Type CERT | Out-Null
    Import-Certificate -FilePath $tmp -CertStoreLocation Cert:\LocalMachine\TrustedPublisher | Out-Null
    Remove-Item $tmp -Force
    Log "Added to LocalMachine Trusted Publishers." "Green"
}

$regPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services"
$regClient = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services\Client"
$regLegacy = "HKLM:\SOFTWARE\Microsoft\Terminal Server Client\TrustedPublisher"
@( $regPolicy, $regClient, $regLegacy ) | ForEach-Object { if (-not (Test-Path $_)) { New-Item $_ -Force | Out-Null } }

Set-ItemProperty -Path $regPolicy -Name "TrustedCertThumbprints" -Value $tp -Type String -Force
Set-ItemProperty -Path $regClient -Name "RedirectionWarningDialogVersion" -Value 1 -Type DWord -Force
Set-ItemProperty -Path $regClient -Name "DisableWarningDialog" -Value 1 -Type DWord -Force
Set-ItemProperty -Path $regLegacy -Name $tp -Value 1 -Type DWord -Force
Log "Registry keys applied." "Green"

# --- 4. Sign RDP Files ---
foreach ($f in $RdpFiles) {
    $name = Split-Path $f -Leaf
    Log "Signing $name..."
    $out = & rdpsign.exe /sha256 $tp "$f" 2>&1
    if ($LASTEXITCODE -eq 0) { Log "SUCCESS: $name" "Green" }
    else { Log "FAILED: $name | $out" "Red" }
}

Log "=== COMPLETED ===" "Yellow"
Log "1. Close ALL RDP windows." "White"
Log "2. Log off & log back in (MANDATORY)." "White"
Log "3. Launch .rdp. Warning suppressed." "White"
