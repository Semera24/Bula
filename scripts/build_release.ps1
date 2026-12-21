# Builds a customer release of a Bula app: signed with the upload key,
# obfuscated, debug symbols kept privately outside the repository (D-39).
#
#   $env:BULA_KEYSTORE_PASSWORD = Read-Host -AsSecureString ... (see docs/RELEASE_SIGNING.md)
#   powershell -File scripts/build_release.ps1 -App staff
#
# Output: APKs split per CPU type (smaller downloads) and an AAB for Play.
param(
    [ValidateSet('staff', 'prototype')][string]$App = 'staff',
    [string]$SymbolsDir = (Join-Path $env:USERPROFILE 'bula-symbols')
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$dir = Join-Path $repo "apps\$App"
if (-not (Test-Path (Join-Path $dir 'android\key.properties'))) {
    throw "No apps\$App\android\key.properties: run scripts/new_upload_key.ps1 first. A customer release is never signed with the debug key."
}
if (-not $env:BULA_KEYSTORE_PASSWORD) {
    throw 'Set BULA_KEYSTORE_PASSWORD in this window first (see docs/RELEASE_SIGNING.md).'
}
$version = (Select-String -Path (Join-Path $dir 'pubspec.yaml') -Pattern '^version:\s*(\S+)').Matches[0].Groups[1].Value
$symbols = Join-Path $SymbolsDir "$App-$version"
New-Item -ItemType Directory -Force $symbols | Out-Null

Push-Location $dir
try {
    flutter build apk --release --split-per-abi --obfuscate --split-debug-info=$symbols
    if ($LASTEXITCODE -ne 0) { throw 'APK build failed.' }
    flutter build appbundle --release --obfuscate --split-debug-info=$symbols
    if ($LASTEXITCODE -ne 0) { throw 'AAB build failed.' }
} finally { Pop-Location }

# Prove the APKs carry the upload key, not the debug key.
$apksigner = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools\*\apksigner.bat" -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
foreach ($apk in Get-ChildItem (Join-Path $dir 'build\app\outputs\flutter-apk\app-*-release.apk')) {
    if ($apksigner) {
        $cert = & $apksigner.FullName verify --print-certs $apk.FullName | Select-String 'certificate DN'
        if ("$cert" -match 'CN=Android Debug') { throw "$($apk.Name) is signed with the DEBUG key." }
        Write-Host "$($apk.Name) $([math]::Round($apk.Length / 1MB, 1)) MB  $cert"
    } else {
        Write-Host "$($apk.Name) $([math]::Round($apk.Length / 1MB, 1)) MB (apksigner not found: signature not checked)"
    }
}
Write-Host "Debug symbols (keep private, needed to read crash traces): $symbols"
