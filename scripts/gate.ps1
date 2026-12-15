# NightSea 本地门禁：编译 + 静态失效/schema 检查。
# 用法：powershell -ExecutionPolicy Bypass -File scripts/gate.ps1
$ErrorActionPreference = 'Stop'

Write-Host '== devecocli check arkts =='
devecocli check arkts
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host '== devecocli check lint (incremental) =='
devecocli check lint --incremental
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host '== devecocli build =='
devecocli build
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host '== encoding gate =='
node scripts/check-encoding.mjs
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host '== invalidation gate =='
node scripts/check-invalidation.mjs
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host '== schema sync gate =='
node scripts/check-schema-sync.mjs
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host '== silent catch gate =='
node scripts/check-silent-catch.mjs --check
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host '== V1/V2 gate =='
node scripts/check-v1-v2.mjs --check
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host ''
Write-Host 'Static gates passed.'
Write-Host 'Unit tests: run entry/src/test/List.test.ets via DevEco Test Runner (devecocli has no test subcommand).'
