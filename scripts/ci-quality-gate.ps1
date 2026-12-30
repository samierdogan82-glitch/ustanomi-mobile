# UC-G-02 Unified CI Quality Gate Runner (QUICK & FULL modes)
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ci-quality-gate.ps1 -Mode QUICK
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ci-quality-gate.ps1 -Mode FULL
# In FULL mode, ANY mandatory gate that is FAIL, NOT RUN, SKIPPED, or BLOCKED returns non-zero exit code!
param(
  [ValidateSet('QUICK', 'FULL')]
  [string]$Mode = 'QUICK'
)

$ErrorActionPreference = 'Continue'
$root   = Split-Path $PSScriptRoot -Parent
$phpExe = if (Test-Path 'C:\Projeler\php-8.2\php.exe') { 'C:\Projeler\php-8.2\php.exe' } else { (Get-Command php -ErrorAction SilentlyContinue).Source }
$extDir = if ($phpExe) { Join-Path (Split-Path $phpExe -Parent) 'ext' } else { '' }
$results = [ordered]@{}

function Set-Gate($name, $status, $detail, $mandatoryInFull = $true) {
  $results[$name] = [PSCustomObject]@{ Gate = $name; Status = $status; Detail = $detail; MandatoryInFull = $mandatoryInFull }
  Write-Output ("[{0}] {1} :: {2}" -f $status, $name, $detail)
}

Write-Output "=== USTANOMI CI QUALITY GATE (MODE=$Mode) ==="

# 1. PHP Syntax Check
$phpFiles = Get-ChildItem -Path "$root\api","$root\includes","$root\scripts","$root\tests\php" -Recurse -File -Filter '*.php' -ErrorAction SilentlyContinue
$lintFails = 0
foreach ($f in $phpFiles) {
  & $phpExe -l $f.FullName > $null 2>&1
  if ($LASTEXITCODE -ne 0) { $lintFails++ }
}
Set-Gate 'PHP_SYNTAX' ($(if ($lintFails -eq 0) {'PASS'} else {'FAIL'})) "$($phpFiles.Count) files, $lintFails errors"

# 2. PHP Unit Tests (QUICK: core 7; FULL: all 94)
$unitFiles = if ($Mode -eq 'QUICK') {
  @('feature_flags_test.php','escrow_jobs_test.php','social_guards_test.php','social_test.php','marketplace_test.php','checkout_guards_test.php','profile_test.php') |
    ForEach-Object { Get-Item (Join-Path "$root\tests\php" $_) -ErrorAction SilentlyContinue }
} else {
  Get-ChildItem "$root\tests\php" -File -Filter '*_test.php' | Sort-Object Name
}
$unitPass = 0; $unitFail = @()
foreach ($u in $unitFiles) {
  & $phpExe -d "extension_dir=$extDir" -d "extension=mbstring" -d "extension=openssl" -d "extension=curl" -d "extension=fileinfo" -d "extension=pdo_sqlite" $u.FullName > $null 2>&1
  if ($LASTEXITCODE -eq 0) { $unitPass++ } else { $unitFail += $u.Name }
}
Set-Gate 'PHP_UNIT_TESTS' ($(if ($unitFail.Count -eq 0) {'PASS'} else {'FAIL'})) "$unitPass/$($unitFiles.Count) passed$(if($unitFail.Count -gt 0){' (failed: ' + ($unitFail -join ', ') + ')'})"

# 3. Feature Flags & REF Escrow Lock
& $phpExe -d "extension_dir=$extDir" -d "extension=mbstring" "$root\tests\php\feature_flags_test.php" > $null 2>&1
Set-Gate 'FEATURE_FLAGS_AND_ESCROW_LOCK' ($(if ($LASTEXITCODE -eq 0) {'PASS'} else {'FAIL'})) "feature_flags_test.php RC=$LASTEXITCODE"

# 4. Secret & BOM Scan
$scanTargets = Get-ChildItem -Path "$root\api","$root\includes","$root\scripts","$root\flutter_app\lib" -Recurse -File -Include '*.php','*.dart' -ErrorAction SilentlyContinue
$secretHits = $scanTargets | Select-String -Pattern 'BEGIN (RSA|EC|OPENSSH|PRIVATE) KEY|sk_live_|pk_live_|AIza[0-9A-Za-z_-]{35}|ghp_[0-9A-Za-z]{36}' -ErrorAction SilentlyContinue
$bomCount = 0
foreach ($f in $phpFiles) {
  $b = [System.IO.File]::ReadAllBytes($f.FullName)
  if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { $bomCount++ }
}
Set-Gate 'SECRET_AND_BOM_SCAN' ($(if (($secretHits | Measure-Object).Count -eq 0 -and $bomCount -eq 0) {'PASS'} else {'FAIL'})) "secrets=$(($secretHits | Measure-Object).Count), php_bom=$bomCount"

# 5. Migration Consistency (static)
$migs = Get-ChildItem "$root\database\migrations" -File -Filter '*.sql' | Sort-Object Name
$badMig = @()
foreach ($m in $migs) {
  if ($m.Name -notmatch '^\d{4}_\d{2}_\d{2}_[a-z0-9_]+\.sql$' -or $m.Length -eq 0) { $badMig += $m.Name }
}
$hasSchema = Test-Path "$root\database\schema.sql"
Set-Gate 'MIGRATION_CONSISTENCY_STATIC' ($(if ($hasSchema -and $badMig.Count -eq 0 -and $migs.Count -gt 0) {'PASS'} else {'FAIL'})) "$($migs.Count) migrations ordered & non-empty, schema.sql=$hasSchema"

# 6. Konya 3-District Pilot & 81-Il Social Discovery Check
$areasTxt = Get-Content "$root\flutter_app\lib\core\areas.dart" -Raw -Encoding UTF8
$hasKonya3 = $areasTxt.Contains("'Selçuklu'") -and $areasTxt.Contains("'Meram'") -and $areasTxt.Contains("'Karatay'")
$regBlock = [regex]::Match($areasTxt, 'const List<TurkeyRegion> kTurkeyRegions = <TurkeyRegion>\[(?s).*?\];').Value
$provCount = ([regex]::Matches($regBlock, "(?m)^\s+'[A-ZÇĞİÖŞÜ][^']+',\s*$")).Count
Set-Gate 'KONYA_PILOT_AND_81_IL_SOCIAL' ($(if ($hasKonya3 -and $provCount -eq 81) {'PASS'} else {'FAIL'})) "konya_3_districts=$hasKonya3, social_provinces=$provCount"

# 7. Flutter Analyze + Targeted 142/142 + Golden 10/10
$env:PUB_CACHE = 'C:\Users\VCTUS~1\AppData\Local\Pub\Cache'
Push-Location "$root\flutter_app"
try {
  flutter analyze --no-pub > $null 2>&1
  Set-Gate 'FLUTTER_ANALYZE' ($(if ($LASTEXITCODE -eq 0) {'PASS'} else {'FAIL'})) "RC=$LASTEXITCODE"

  if ($Mode -eq 'QUICK') {
    $ftOut = flutter test --no-pub --reporter=compact test/api_contract_separation_test.dart test/direct_hire_test.dart 2>&1
    $ftRc = $LASTEXITCODE
    Set-Gate 'FLUTTER_QUICK_CONTRACT' ($(if ($ftRc -eq 0) {'PASS'} else {'FAIL'})) "$(($ftOut | Select-Object -Last 1)) (RC=$ftRc)"
  } else {
    $ftOut = flutter test --no-pub --reporter=compact `
      test/api_contract_separation_test.dart `
      test/design_lock_regression_test.dart `
      test/ui_catalog_test.dart `
      test/social_test.dart `
      test/dispute_test.dart `
      test/explore_test.dart `
      test/direct_hire_test.dart `
      test/feed_overlay_test.dart `
      test/account_scope_test.dart 2>&1
    $ftRc = $LASTEXITCODE
    Set-Gate 'FLUTTER_142_GOLDEN_API_GUARDS' ($(if ($ftRc -eq 0) {'PASS'} else {'FAIL'})) "$(($ftOut | Select-Object -Last 1)) (RC=$ftRc)"
  }
} finally {
  Pop-Location
}

# 8. Isolated MySQL DB + Migration + Money E2E (Mandatory in FULL mode: NOT RUN / SKIPPED / BLOCKED = FAIL exit!)
if ($Mode -eq 'QUICK') {
  Set-Gate 'ISOLATED_MYSQL_DB_AND_E2E' 'NOT RUN' 'Skipped in QUICK mode (run -Mode FULL)' $false
} else {
  $isoScript = Join-Path $PSScriptRoot 'run-isolated-mysql-gate.ps1'
  if (-not (Test-Path $isoScript)) {
    Set-Gate 'ISOLATED_MYSQL_DB_AND_E2E' 'BLOCKED' 'scripts/run-isolated-mysql-gate.ps1 missing' $true
  } else {
    $isoOut = powershell -NoProfile -ExecutionPolicy Bypass -File $isoScript 2>&1
    $isoRc = $LASTEXITCODE
    $isoSummary = ($isoOut | Where-Object { $_ -match '^\[(PASS|FAIL|BLOCKED)\]' }) -join ' ; '
    Set-Gate 'ISOLATED_MYSQL_DB_AND_E2E' ($(if ($isoRc -eq 0) {'PASS'} else {'FAIL'})) "$isoSummary (RC=$isoRc)" $true
  }
}

$failCount = ($results.Values | Where-Object { $_.Status -eq 'FAIL' }).Count
$nonPassFull = ($results.Values | Where-Object { $_.MandatoryInFull -and $_.Status -ne 'PASS' }).Count
Write-Output ("=== GATE SUMMARY (MODE={0}): FAIL={1} | MANDATORY_NON_PASS={2} ===" -f $Mode, $failCount, $nonPassFull)

if ($Mode -eq 'FULL') {
  exit $(if ($nonPassFull -eq 0) { 0 } else { 1 })
} else {
  exit $(if ($failCount -eq 0) { 0 } else { 1 })
}
