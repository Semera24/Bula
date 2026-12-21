# Makes Bula's permanent Android upload key (D-39). Run it ONCE, yourself.
#
#   powershell -File scripts/new_upload_key.ps1
#
# keytool asks you for the password; nobody else sees it. The key is written
# OUTSIDE the repository (default: %USERPROFILE%\bula-keys), and the apps'
# android/key.properties (git-ignored) only says where it is.
#
# After this, back the key up (see docs/RELEASE_SIGNING.md): if it is lost,
# installed apps can never be updated; if it leaks, someone can publish
# "updates" that phones accept.
param(
    [string]$KeyDir = (Join-Path $env:USERPROFILE 'bula-keys'),
    [string]$Alias = 'bula-upload'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$store = Join-Path $KeyDir 'bula-upload.jks'

if ($KeyDir.StartsWith($repo, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Keep the key outside the repository ($repo)."
}
if (Test-Path $store) {
    throw "$store already exists. Never replace an upload key that apps were signed with."
}
$keytool = Get-Command keytool -ErrorAction SilentlyContinue
if (-not $keytool) {
    $jbr = Get-ChildItem 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe' -ErrorAction SilentlyContinue
    if ($jbr) { $keytool = $jbr.FullName } else { throw 'keytool not found (it comes with Android Studio or a JDK).' }
} else { $keytool = $keytool.Source }

New-Item -ItemType Directory -Force $KeyDir | Out-Null
Write-Host "Creating $store (RSA 4096, valid 30 years). keytool now asks for a password and your name; the name may be 'Guangut Software'."
& $keytool -genkeypair -v -keystore $store -storetype PKCS12 -alias $Alias `
    -keyalg RSA -keysize 4096 -validity 10950
if ($LASTEXITCODE -ne 0) { throw 'keytool failed; nothing was written to the apps.' }

foreach ($app in 'apps\staff', 'apps\prototype') {
    $props = Join-Path $repo "$app\android\key.properties"
    "storeFile=$($store -replace '\\', '/')`nkeyAlias=$Alias`n" | Set-Content -Encoding utf8 $props
    Write-Host "Wrote $props (path and alias only, no password)."
}
& $keytool -list -v -keystore $store -alias $Alias | Select-String 'SHA256:'
Write-Host 'Done. Now make the two backups described in docs/RELEASE_SIGNING.md.'
