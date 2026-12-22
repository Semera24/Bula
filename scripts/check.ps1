# Bula repository check (BULA-101). Offline: uses only cached packages.
#   powershell -ExecutionPolicy Bypass -File scripts\check.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$failed = @()
function Step($name, $dir, [scriptblock]$cmd) {
  Write-Host "== $name ($dir)"
  Push-Location (Join-Path $root $dir)
  try { & $cmd; if ($LASTEXITCODE -ne 0) { $script:failed += $name } }
  finally { Pop-Location }
}
Step 'hub_core pub get'  'packages/hub_core' { dart pub get --offline }
Step 'hub_core format'   'packages/hub_core' { dart format --output=none --set-exit-if-changed lib test bin tool }
Step 'hub_core analyze'  'packages/hub_core' { dart analyze --fatal-infos }
Step 'hub_core test'     'packages/hub_core' { dart test }
Step 'hub_core test (SQLite)' 'packages/hub_core' { $env:HUB_STORE = 'sqlite'; try { dart test } finally { Remove-Item Env:HUB_STORE } }
Step 'cloud pub get'     'apps/cloud'        { dart pub get --offline }
Step 'cloud format'      'apps/cloud'        { dart format --output=none --set-exit-if-changed lib test bin }
Step 'cloud analyze'     'apps/cloud'        { dart analyze --fatal-infos }
Step 'cloud test'        'apps/cloud'        { dart test }
# Git for Windows' bash (has gpg); `bash` is not on PowerShell's PATH.
$gitBash = $null
$git = Get-Command git -ErrorAction SilentlyContinue
if ($git) { $gitBash = Join-Path (Split-Path (Split-Path $git.Source)) 'bin\bash.exe' }
if ($gitBash -and (Test-Path $gitBash)) {
  Step 'cloud backup restore' '.' { & $gitBash deploy/backup/test-local.sh }
  Step 'deploy install script' '.' { & $gitBash deploy/server/test-install.sh }
  Step 'deploy monitor script' '.' { & $gitBash deploy/server/test-monitor.sh }
} else { Write-Host '== cloud backup restore: skipped (no Git bash)' }
Step 'prototype analyze' 'apps/prototype'   { flutter analyze --fatal-infos }
Step 'prototype test'    'apps/prototype'   { flutter test }
Step 'staff pub get'     'apps/staff'        { flutter pub get --offline }
Step 'staff analyze'     'apps/staff'        { flutter analyze --fatal-infos }
Step 'staff test'        'apps/staff'        { flutter test }
Step 'spike analyze'     'tools/spikes/hub_lan/app' { flutter analyze --fatal-infos }
# hub_core must stay pure Dart (desktop fallback hub).
$flutterImports = Select-String -Path (Join-Path $root 'packages/hub_core/lib/**/*.dart'),(Join-Path $root 'packages/hub_core/lib/*.dart') -Pattern "package:flutter" -ErrorAction SilentlyContinue
if ($flutterImports) { Write-Host 'hub_core imports Flutter:'; $flutterImports; $failed += 'hub_core purity' }
if ($failed.Count) { Write-Host "FAILED: $($failed -join ', ')"; exit 1 } else { Write-Host 'ALL CHECKS PASSED' }
