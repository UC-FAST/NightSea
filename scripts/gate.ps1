# NightSea local gate: static checks by default; pass -Full to include incremental build.
# Usage:
#   powershell -ExecutionPolicy Bypass -File scripts/gate.ps1          # fast: lint + check arkts + static gates, no build
#   powershell -ExecutionPolicy Bypass -File scripts/gate.ps1 -Full    # full: lint + incremental build + static gates
param(
  [switch]$Full
)
$ErrorActionPreference = 'Stop'

# Run every external command through cmd file redirection: hvigor/devecocli daemons can
# inherit only the temp log handle, never gate.ps1's stdout/stderr pipe, so callers do
# not wait for EOF after the script itself has finished.
function Invoke-GateStep {
  param(
    [Parameter(Mandatory = $true)][string]$Title,
    [Parameter(Mandatory = $true)][string]$CommandLine
  )
  Write-Host "== $Title =="
  $logFile = Join-Path ([System.IO.Path]::GetTempPath()) (
    'nightsea-gate-' + [guid]::NewGuid().ToString('N') + '.log')
  $exitCode = 1
  try {
    & cmd.exe /d /s /c "$CommandLine > `"$logFile`" 2>&1"
    $exitCode = $LASTEXITCODE
    if (Test-Path -LiteralPath $logFile) {
      try {
        Get-Content -LiteralPath $logFile | ForEach-Object { Write-Output $_ }
      } catch {
        Write-Warning "gate step log unreadable: $($_.Exception.Message)"
      }
    }
  } finally {
    if (Test-Path -LiteralPath $logFile) {
      Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
    }
  }
  if ($exitCode -ne 0) { exit 1 }
}

function Invoke-StaticGates {
  Invoke-GateStep 'encoding gate' 'node scripts/check-encoding.mjs'
  Invoke-GateStep 'invalidation gate' 'node scripts/check-invalidation.mjs'
  Invoke-GateStep 'schema sync gate' 'node scripts/check-schema-sync.mjs'
  Invoke-GateStep 'silent catch gate' 'node scripts/check-silent-catch.mjs --check'
  Invoke-GateStep 'V1/V2 gate' 'node scripts/check-v1-v2.mjs --check'
}

if ($Full) {
  Write-Host 'Gate mode: full (lint + build + static gates)'
  Invoke-GateStep 'devecocli check lint (incremental)' 'devecocli check lint --incremental'
  Invoke-GateStep 'devecocli build' 'devecocli build'
} else {
  Write-Host 'Gate mode: fast (lint + check arkts + static gates, no build)'
  Invoke-GateStep 'devecocli check lint (incremental)' 'devecocli check lint --incremental'
  Invoke-GateStep 'devecocli check arkts' 'devecocli check arkts'
}
Invoke-StaticGates

Write-Host ''
Write-Host 'Static gates passed.'
Write-Host 'Unit tests: run entry/src/test/List.test.ets via DevEco Test Runner (devecocli has no test subcommand).'
exit 0
