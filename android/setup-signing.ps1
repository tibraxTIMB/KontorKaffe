# KontorKaffe only. Run locally in PowerShell; never paste signing credentials into chat.
[CmdletBinding()]
param(
  [Parameter(Mandatory=$true)][string]$Keystore,
  [Parameter(Mandatory=$true)][string]$Alias,
  [string]$ExistingApk,
  [string]$ApkSigner = 'apksigner',
  [switch]$NewSigningIdentity
)
$ErrorActionPreference = 'Stop'
$repo = 'tibraxTIMB/KontorKaffe'
if (-not (Test-Path -LiteralPath $Keystore -PathType Leaf)) { throw 'Keystore not found.' }
Get-Command gh, keytool -ErrorAction Stop | Out-Null
& gh auth status
if ($LASTEXITCODE -ne 0) { throw 'Run gh auth login first.' }
if (-not $ExistingApk -and -not $NewSigningIdentity) {
  throw 'Supply -ExistingApk for certificate comparison, or explicitly select -NewSigningIdentity after protecting local data.'
}
if ($ExistingApk) {
  if (-not (Test-Path -LiteralPath $ExistingApk -PathType Leaf)) { throw 'Existing APK not found.' }
  Get-Command $ApkSigner -ErrorAction Stop | Out-Null
  $cert = [System.IO.Path]::GetTempFileName()
  try {
    & keytool -exportcert -keystore $Keystore -alias $Alias -file $cert
    if ($LASTEXITCODE -ne 0) { throw 'Could not read signing certificate.' }
    $expected = (Get-FileHash -Algorithm SHA256 -LiteralPath $cert).Hash.ToLowerInvariant()
    $check = & $ApkSigner verify --print-certs $ExistingApk
    if ($LASTEXITCODE -ne 0) { throw 'Existing APK signature verification failed.' }
    $match = [regex]::Match(($check -join "`n"), 'Signer #1 certificate SHA-256 digest:\s*([a-fA-F0-9]{64})')
    if (-not $match.Success -or $match.Groups[1].Value.ToLowerInvariant() -ne $expected) { throw 'Signing certificate mismatch. Stop: do not uninstall the existing app.' }
    Write-Host 'Existing APK signing certificate matches.'
  } finally { Remove-Item -LiteralPath $cert -Force -ErrorAction SilentlyContinue }
} else {
  $confirm = Read-Host 'New signing identity cannot update a differently signed APK. Type NEW to continue'
  if ($confirm -cne 'NEW') { throw 'Cancelled.' }
}
function Set-KKSecret([string]$Name, [string]$Value) {
  $Value | & gh secret set $Name --repo $repo
  if ($LASTEXITCODE -ne 0) { throw "Could not set $Name. Stop and check repository permissions." }
}
function Set-KKPassword([string]$Name) {
  $secure = Read-Host "Enter $Name" -AsSecureString
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  try { Set-KKSecret $Name ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)) }
  finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr); $secure.Dispose() }
}
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
Set-KKSecret 'KK_KEYSTORE_B64' ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Keystore).Path)))
Set-KKSecret 'KK_KEY_ALIAS' $Alias
Set-KKPassword 'KK_STORE_PASSWORD'
Set-KKPassword 'KK_KEY_PASSWORD'
& gh workflow run signed-apk.yml --repo $repo --ref main
if ($LASTEXITCODE -ne 0) { throw 'Secrets submitted, but workflow launch failed. Run the signed APK workflow from GitHub Actions.' }
Write-Host 'Workflow requested. Check GitHub Actions. Keep the keystore and passwords securely backed up.'
