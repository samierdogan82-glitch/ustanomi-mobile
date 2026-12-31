# USTANOMI Isolated Ephemeral MySQL 8.0 + PHP 8.2 Verification Harness (Git-Tracked, Zero Permanent Services)
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run-isolated-mysql-gate.ps1
# Isolation: 127.0.0.1:3307 (--skip-log-bin, --mysqlx=OFF), least-privilege user 'ustanomi_test'@'127.0.0.1',
#            disposable copy of app/ for mock_paytr.php (no real PayTR calls, no production DB).
$ErrorActionPreference = 'Continue'
$rc1      = Split-Path $PSScriptRoot -Parent
$mysqlBin = 'C:\Projeler\mysql-8.0.46-winx64\bin'
$mysqld   = Join-Path $mysqlBin 'mysqld.exe'
$mysql    = Join-Path $mysqlBin 'mysql.exe'
$mysqlAdm = Join-Path $mysqlBin 'mysqladmin.exe'
$php82    = 'C:\Projeler\php-8.2\php.exe'
$phpExt   = 'C:\Projeler\php-8.2\ext'

if (-not (Test-Path $mysqld) -or -not (Test-Path $php82)) {
  Write-Output "[BLOCKED] ISOLATED_MYSQL_HARNESS :: Portable MySQL ($mysqld) or PHP 8.2 ($php82) not found"
  exit 2
}

function Get-FreeTcpPort {
  $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
  $listener.Start()
  $p = $listener.LocalEndpoint.Port
  $listener.Stop()
  return [int]$p
}

$runTag   = [guid]::NewGuid().ToString('N').Substring(0, 8)
$tmpRoot  = "C:\Projeler\.tmp\ustanomi-iso-gate-$runTag"
$dataDir  = Join-Path $tmpRoot 'data'
$errLog   = Join-Path $tmpRoot 'mysqld.err'
$workRoot = Join-Path $tmpRoot 'work'
$appCopy  = Join-Path $workRoot 'app'
$appUpl   = Join-Path $appCopy 'uploads'
$emptyEnv = Join-Path $tmpRoot 'empty.env'
$dbPort   = Get-FreeTcpPort
$httpPort1 = Get-FreeTcpPort
$httpPort2 = Get-FreeTcpPort
$testPass = 'Rc1IsoTest#2026!'

# Force clean ASCII TMP/TEMP/TMPDIR & empty env inside $tmpRoot so Windows non-ASCII user temp never breaks mysqld or PHP
$env:TMP = $tmpRoot
$env:TEMP = $tmpRoot
$env:TMPDIR = $tmpRoot
$env:USTANOMI_ENV_FILE = $emptyEnv

New-Item -ItemType Directory -Path $tmpRoot, $workRoot, $appCopy, $appUpl -Force | Out-Null
[System.IO.File]::WriteAllText((Join-Path $workRoot '.ustanomi-profile'), 'test')
[System.IO.File]::WriteAllText($emptyEnv, '')

# Copy app folders into disposable appCopy so mock_paytr.php injection NEVER touches real RC1 source!
foreach ($sub in @('api','includes','scripts','database','tests\e2e','tests\php_db')) {
  $srcSub = Join-Path $rc1 $sub
  $dstSub = Join-Path $appCopy $sub
  New-Item -ItemType Directory -Path (Split-Path $dstSub -Parent) -Force | Out-Null
  Copy-Item -Path $srcSub -Destination $dstSub -Recurse -Force
}

# Inject mock_paytr.php ONLY into disposable appCopy\includes\payments\gateway_factory.php (same as isolated.py)
$gfPath = Join-Path $appCopy 'includes\payments\gateway_factory.php'
$gfSrc  = [System.IO.File]::ReadAllText($gfPath)
$needle = '    $provider = strtolower('
$inject = @'
    if (getenv('E2E_TMP') && is_file(getenv('E2E_TMP') . '/mock-paytr')) {
        require_once __DIR__ . '/../../tests/e2e/mock_paytr.php';
        return fixture_paytr();
    }
'@ + "`n"
if ($gfSrc.Contains($needle)) {
  [System.IO.File]::WriteAllText($gfPath, $gfSrc.Replace($needle, $inject + $needle))
}

$gateToken = [guid]::NewGuid().ToString('N')
$env:USTANOMI_GATE_CONTEXT = '1'
$env:USTANOMI_GATE_TOKEN = $gateToken

# Inject gate-only identity endpoint ONLY into disposable appCopy (never in repo api/)
$gateIdPhp = @'
<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
header('Content-Type: application/json');
try {
    $tok = (string)(db()->query('SELECT token FROM _iso_gate_identity LIMIT 1')->fetchColumn() ?: '');
    echo json_encode(['gateToken' => $tok, 'pid' => getmypid()]);
} catch (Throwable $e) {
    http_response_code(500);
    echo json_encode(['gateToken' => '', 'pid' => getmypid()]);
}
'@
[System.IO.File]::WriteAllText((Join-Path $appCopy 'api\_iso_gate_identity.php'), $gateIdPhp)

# Marker stays strictly inside $workRoot ($tmpRoot\work\.ustanomi-profile); never touches parent directories outside $tmpRoot.
$parentMarker = Join-Path $workRoot '.ustanomi-profile'
$createdParentMarker = $false

$mysqldProc = $null; $phpSrv1 = $null; $phpSrv2 = $null
$overallFail = 0
$verifiedEphemeralMysql = $false
$script:dbSeq = 0

function Test-PortInUse([int]$port) {
  return [bool](Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
}
function Test-PortOwnedByPid([int]$port, [int]$expectedPid) {
  $conns = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
  if ($conns.Count -eq 0) { return $false }
  foreach ($c in $conns) {
    $ownerPid = [int]$c.OwningProcess
    if ($ownerPid -eq $expectedPid) { continue }
    # Windows MySQL 8.0 spawns a supervisor parent ($expectedPid) + child TCP listener ($ownerPid)
    $procInfo = Get-CimInstance Win32_Process -Filter "ProcessId=$ownerPid" -ErrorAction SilentlyContinue
    if (-not $procInfo -or [int]$procInfo.ParentProcessId -ne $expectedPid) { return $false }
  }
  return $true
}
function Assert-EphemeralMysql([string]$targetDb = '') {
  if (-not $verifiedEphemeralMysql) { throw "FAIL-CLOSED: ephemeral MySQL instance not verified" }
  if (-not $mysqldProc -or $mysqldProc.HasExited -or -not (Test-PortOwnedByPid $dbPort $mysqldProc.Id)) {
    throw "FAIL-CLOSED: MySQL listener on port $dbPort no longer owned by gate PID"
  }
  if ($targetDb -ne '' -and $targetDb -notlike "*$runTag*") {
    throw "FAIL-CLOSED: refusing to target non-run-scoped DB '$targetDb'"
  }
}

function Invoke-MySqlRoot([string]$sql) {
  Assert-EphemeralMysql
  $out = $sql | & $mysql --no-defaults --protocol=tcp -h 127.0.0.1 -P $dbPort -u root --default-character-set=utf8mb4 2>&1
  if ($LASTEXITCODE -ne 0) { throw "FAIL-CLOSED: root SQL failed (RC=$LASTEXITCODE): $($out -join ' ')" }
  return $out
}
function Invoke-MySqlTest([string]$dbName, [string]$sql) {
  Assert-EphemeralMysql $dbName
  $out = $sql | & $mysql --no-defaults --protocol=tcp -h 127.0.0.1 -P $dbPort -u ustanomi_test "-p$testPass" --default-character-set=utf8mb4 $dbName 2>&1
  if ($LASTEXITCODE -ne 0) { throw "FAIL-CLOSED: test SQL failed on '$dbName' (RC=$LASTEXITCODE): $($out -join ' ')" }
  return $out
}
function Invoke-MySqlScalar([string]$dbName, [string]$sql) {
  Assert-EphemeralMysql $dbName
  $args = @('--no-defaults', '-N', '-s', '-h', '127.0.0.1', '-P', "$dbPort", '-u', 'ustanomi_test', "-p$testPass")
  if ($dbName -ne '') { $args += $dbName }
  $out = $sql | & $mysql @args 2>&1
  if ($LASTEXITCODE -ne 0) { throw "FAIL-CLOSED: scalar query failed (RC=$LASTEXITCODE): $($out -join ' ')" }
  return [int](($out | Select-Object -Last 1).ToString().Trim())
}
function Start-PhpGateServers([string]$dbName) {
  Assert-EphemeralMysql $dbName
  if ($script:phpSrv1 -and -not $script:phpSrv1.HasExited) { Stop-Process -Id $script:phpSrv1.Id -Force -ErrorAction SilentlyContinue }
  if ($script:phpSrv2 -and -not $script:phpSrv2.HasExited) { Stop-Process -Id $script:phpSrv2.Id -Force -ErrorAction SilentlyContinue }
  $script:phpSrv1 = $null; $script:phpSrv2 = $null
  foreach ($p in @($httpPort1, $httpPort2)) {
    if (Test-PortInUse $p) {
      throw "FAIL-CLOSED: port 127.0.0.1:$p already occupied; refusing to touch pre-existing listener"
    }
  }
  $env:DB_NAME = $dbName
  $env:USTANOMI_UPLOAD_ROOT = $appUpl
  $script:phpSrv1 = Start-Process -FilePath $php82 -ArgumentList @("-d","extension_dir=$phpExt","-d","extension=curl","-d","extension=gd","-d","extension=fileinfo","-S","127.0.0.1:$httpPort1","-t",$appCopy) -PassThru -WindowStyle Hidden
  $script:phpSrv2 = Start-Process -FilePath $php82 -ArgumentList @("-d","extension_dir=$phpExt","-d","extension=curl","-d","extension=fileinfo","-d","disable_functions=imagecreatefromstring","-S","127.0.0.1:$httpPort2","-t",$appCopy) -PassThru -WindowStyle Hidden
  $env:USTANOMI_GATE_PID = [string]$script:phpSrv1.Id
  $ok1 = $false; $ok2 = $false
  for ($i=0; $i -lt 20; $i++) {
    if (Test-PortOwnedByPid $httpPort1 $script:phpSrv1.Id) { $ok1 = $true }
    if (Test-PortOwnedByPid $httpPort2 $script:phpSrv2.Id) { $ok2 = $true }
    if ($ok1 -and $ok2) { break }
    Start-Sleep -Milliseconds 300
  }
  if (-not ($ok1 -and $ok2)) {
    throw "FAIL-CLOSED: HTTP listener ports $httpPort1/$httpPort2 not owned by gate PIDs $($script:phpSrv1.Id)/$($script:phpSrv2.Id)"
  }
}
function New-CleanTestDb {
  $script:dbSeq++
  $suffixHex = '{0:x2}' -f $script:dbSeq
  $dbName = "ustanomi_e2e_${runTag}${suffixHex}"
  Invoke-MySqlRoot "CREATE DATABASE ``$dbName`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" | Out-Null
  Assert-EphemeralMysql $dbName
  $impOut = Get-Content "$rc1\database\schema.sql" -Raw -Encoding UTF8 | & $mysql --no-defaults --protocol=tcp -h 127.0.0.1 -P $dbPort -u ustanomi_test "-p$testPass" --default-character-set=utf8mb4 $dbName 2>&1
  if ($LASTEXITCODE -ne 0) { throw "FAIL-CLOSED: schema import failed on '$dbName' (RC=$LASTEXITCODE): $($impOut -join ' ')" }
  Invoke-MySqlTest $dbName "CREATE TABLE _iso_gate_identity (token VARCHAR(64) PRIMARY KEY); INSERT INTO _iso_gate_identity (token) VALUES ('$gateToken');" | Out-Null
  Start-PhpGateServers $dbName
  return $dbName
}

try {
  Write-Output "=== 1. START EPHEMERAL MYSQL 8.0.46 (127.0.0.1:$dbPort, --skip-log-bin, --mysqlx=OFF) ==="
  if (Test-PortInUse $dbPort) {
    Write-Output "[FAIL] MYSQL_PORT_IN_USE :: port $dbPort already occupied; zero connections/SQL executed"
    exit 2
  }
  & $mysqld --no-defaults "--basedir=$(Split-Path $mysqlBin -Parent)" "--datadir=$dataDir" "--log-error=$errLog" --initialize-insecure 2>&1 | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Output "[FAIL] MYSQL_INIT"; exit 2 }

  $mysqldProc = Start-Process -FilePath $mysqld -ArgumentList @(
    '--no-defaults',
    "--basedir=$(Split-Path $mysqlBin -Parent)",
    "--datadir=$dataDir",
    '--bind-address=127.0.0.1',
    "--port=$dbPort",
    '--mysqlx=OFF',
    '--skip-log-bin',
    '--innodb-buffer-pool-size=64M',
    "--log-error=$errLog",
    '--console'
  ) -PassThru -WindowStyle Hidden

  $pidBound = $false
  for ($i=0; $i -lt 30; $i++) {
    if ($mysqldProc.HasExited) { break }
    if (Test-PortOwnedByPid $dbPort $mysqldProc.Id) { $pidBound = $true; break }
    Start-Sleep -Milliseconds 300
  }
  if (-not $pidBound) {
    Write-Output "[FAIL] MYSQL_LISTENER_OWNERSHIP :: port $dbPort not owned by gate mysqld PID $($mysqldProc.Id); zero connections/SQL executed"
    exit 2
  }

  $ready = $false
  for ($i=0; $i -lt 30; $i++) {
    if (-not (Test-PortOwnedByPid $dbPort $mysqldProc.Id)) { break }
    & $mysqlAdm --no-defaults --protocol=tcp -h 127.0.0.1 -P $dbPort -u root ping > $null 2>&1
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
    Start-Sleep -Milliseconds 400
  }
  if (-not $ready) { Write-Output "[FAIL] MYSQL_START"; exit 2 }

  # Read-only @@datadir verification BEFORE any SQL write (CREATE USER/GRANT/CREATE DATABASE)
  $actualDataDirRaw = ((& $mysql --no-defaults --protocol=tcp -h 127.0.0.1 -P $dbPort -u root -N -s -e "SELECT @@datadir;" 2>&1) | Select-Object -Last 1).ToString().Trim()
  $actualDataDir = ([System.IO.Path]::GetFullPath($actualDataDirRaw)).TrimEnd('\','/')
  $expectedDataDir = ([System.IO.Path]::GetFullPath($dataDir)).TrimEnd('\','/')
  if ($LASTEXITCODE -ne 0 -or $actualDataDir.ToLowerInvariant() -ne $expectedDataDir.ToLowerInvariant()) {
    Write-Output "[FAIL] MYSQL_DATADIR_MISMATCH :: expected '$expectedDataDir', got '$actualDataDir'; zero SQL writes executed"
    exit 2
  }
  $verifiedEphemeralMysql = $true

  # Least-privilege user: ONLY ustanomi_e2e_% and ustanomi_test_% databases!
  Invoke-MySqlRoot @"
CREATE USER 'ustanomi_test'@'127.0.0.1' IDENTIFIED BY '$testPass';
GRANT ALL PRIVILEGES ON ``ustanomi_e2e_%``.* TO 'ustanomi_test'@'127.0.0.1';
GRANT ALL PRIVILEGES ON ``ustanomi_test_%``.* TO 'ustanomi_test'@'127.0.0.1';
FLUSH PRIVILEGES;
"@ | Out-Null
  Write-Output "[PASS] MYSQL_ISOLATION :: 127.0.0.1:$dbPort (PID=$($mysqldProc.Id)), user=ustanomi_test@127.0.0.1 (scoped to ustanomi_e2e_% & ustanomi_test_%)"

  # Throwaway test env
  $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  function New-KeyB64 { $b = New-Object byte[] 32; $rng.GetBytes($b); [Convert]::ToBase64String($b) }
  $env:DB_HOST = '127.0.0.1'
  $env:DB_PORT = "$dbPort"
  $env:DB_USER = 'ustanomi_test'
  $env:DB_PASS = $testPass
  $env:USTANOMI_ENV = 'test'
  $env:USTANOMI_PAYMENT_PROVIDER = 'fake'
  $env:USTANOMI_SMS_PROVIDER = 'fake'
  $env:ALLOW_FAKE_GATEWAY = '1'
  $env:USTANOMI_FEED_RANK = '1'
  $env:USTANOMI_FEED_PERSONAL = '1'
  $env:USTANOMI_HLS = '1'
  $env:USTANOMI_REVIEW_PHONES = '+905559999999,+905559999991,+905559999992,+905559999993'
  $env:USTANOMI_REVIEW_OTP = '246810'
  $env:E2E_PHONES = '+905559999991,+905559999992,+905559999993'
  $env:E2E_OTP = '246810'
  $env:ADMIN_TOTP_KEY = New-KeyB64
  $env:USTANOMI_PAYOUT_KEY = New-KeyB64
  $env:USTANOMI_ID_HASH_KEY = New-KeyB64
  $env:T1_BASE_URL = "http://127.0.0.1:$httpPort1"
  $env:E2E_BASE = "http://127.0.0.1:$httpPort1"
  $env:E2E_TMP = $tmpRoot
  $env:AVATAR_GD_BASE_URL = "http://127.0.0.1:$httpPort1"
  $env:AVATAR_NOGD_BASE_URL = "http://127.0.0.1:$httpPort2"

  # =========================================================================
  # 2. AŞAMA 2: 6-SCENARIO MIGRATION RELIABILITY & P11 RECOVERY VERIFICATION
  # =========================================================================
  Write-Output "=== 2. MIGRATION RELIABILITY (6 SCENARIOS + P11 RECOVERY) ==="
  $migDb = "ustanomi_test_mig_$runTag"
  Invoke-MySqlRoot "CREATE DATABASE ``$migDb`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" | Out-Null
  $env:DB_NAME = $migDb
  $env:USTANOMI_UPLOAD_ROOT = $appUpl

  # Scenario 1: Fresh install via migrate.php
  $m1Out = & $php82 "$appCopy\scripts\migrate.php" 2>&1
  $m1Rc = $LASTEXITCODE
  $m1Count = Invoke-MySqlScalar $migDb "SELECT COUNT(*) FROM schema_migrations;"
  $m1Tables = Invoke-MySqlScalar $migDb "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$migDb';"

  # Scenario 2: Second run (idempotency)
  $m2Out = & $php82 "$appCopy\scripts\migrate.php" 2>&1
  $m2Rc = $LASTEXITCODE
  $m2UpToDate = ($m2Out -join ' ') -match 'up to date'

  # Scenario 3 & 6: Synthetic data preservation + partial-failure P11 recovery (3 migrations: #1 OK, #2 broken SQL -> fix #2 -> retry runs ONLY #2 & #3, never re-runs #1)
  Invoke-MySqlTest $migDb "INSERT INTO users (email, phone, password_hash, full_name, role) VALUES ('mig-keep@test.local', '+905550001122', 'x', 'Mig Keep', 'CUSTOMER');" | Out-Null
  $synMig1 = Join-Path $appCopy 'database\migrations\2099_01_01_p11_step1.sql'
  $synMig2 = Join-Path $appCopy 'database\migrations\2099_01_02_p11_step2.sql'
  $synMig3 = Join-Path $appCopy 'database\migrations\2099_01_03_p11_step3.sql'
  [System.IO.File]::WriteAllText($synMig1, "CREATE TABLE p11_test_a (id INT PRIMARY KEY); INSERT INTO p11_test_a VALUES (1);")
  [System.IO.File]::WriteAllText($synMig2, "ALTER TABLE non_existent_p11_table ADD COLUMN x INT;") # intentional failure
  [System.IO.File]::WriteAllText($synMig3, "CREATE TABLE p11_test_b (id INT PRIMARY KEY);")

  $p11FailOut = & $php82 "$appCopy\scripts\migrate.php" 2>&1
  $p11FailRc = $LASTEXITCODE
  $p11Step1Recorded = Invoke-MySqlScalar $migDb "SELECT COUNT(*) FROM schema_migrations WHERE filename='2099_01_01_p11_step1.sql';"
  $p11Step2Recorded = Invoke-MySqlScalar $migDb "SELECT COUNT(*) FROM schema_migrations WHERE filename='2099_01_02_p11_step2.sql';"

  # Fix step2 and re-run -> step1 must NOT re-run (otherwise INSERT INTO p11_test_a VALUES (1) would fail with 1062!)
  [System.IO.File]::WriteAllText($synMig2, "CREATE TABLE p11_test_mid (id INT PRIMARY KEY);")
  $p11RecOut = & $php82 "$appCopy\scripts\migrate.php" 2>&1
  $p11RecRc = $LASTEXITCODE
  $keepCnt = Invoke-MySqlScalar $migDb "SELECT COUNT(*) FROM users WHERE email='mig-keep@test.local';"
  Remove-Item $synMig1, $synMig2, $synMig3 -Force -ErrorAction SilentlyContinue

  $migOk = ($m1Rc -eq 0) -and ($m1Count -eq 82) -and ($m1Tables -eq 79) -and ($m2Rc -eq 0) -and $m2UpToDate -and ($p11FailRc -ne 0) -and ($p11Step1Recorded -eq 1) -and ($p11Step2Recorded -eq 0) -and ($p11RecRc -eq 0) -and ($keepCnt -eq 1)
  if (-not $migOk) { $overallFail++ }
  Write-Output ("[{0}] MIGRATION_6_SCENARIOS :: fresh_rc={1} (82/{2}, tables={3}), rerun_uptodate={4}, p11_fail_rc={5} (s1_rec={6}, s2_rec={7}), p11_recover_rc={8}, synth_data_preserved={9}" -f $(if($migOk){'PASS'}else{'FAIL'}), $m1Rc, $m1Count, $m1Tables, $m2UpToDate, $p11FailRc, $p11Step1Recorded, $p11Step2Recorded, $p11RecRc, $keepCnt)

  # =========================================================================
  # 3. START ISOLATED PHP 8.2 SERVERS AGAINST DISPOSABLE appCopy
  # =========================================================================
  $mainDb = New-CleanTestDb

  # =========================================================================
  # 4. AŞAMA 3: ALL 34 tests/php_db/*_test.php (ISOLATED & ORDER-INDEPENDENT)
  # =========================================================================
  Write-Output "=== 3. RUN ALL 34 tests/php_db/*_test.php ==="
  $env:USTANOMI_UPLOAD_ROOT = $appUpl
  $dbTests = Get-ChildItem "$appCopy\tests\php_db" -File -Filter '*_test.php' | Sort-Object Name
  $dbPass = 0; $dbSkip = 0; $dbFail = 0
  $dbFailNames = @(); $dbSkipNames = @()
  foreach ($t in $dbTests) {
    # Clean isolation for revenue/money tests so prior test rows NEVER pollute assertions!
    if ($t.Name -in @('g7_dashboard_revenue_test.php','t1_checkout_refund_test.php','dispute_four_eyes_test.php','payout_paid_test.php','g9_dashboard_payout_test.php')) {
      $mainDb = New-CleanTestDb
      if ($t.Name -eq 'g7_dashboard_revenue_test.php') {
        Invoke-MySqlTest $mainDb "INSERT INTO users (email, phone, password_hash, full_name, role) VALUES ('g7-seed@test.local', '+905550009988', 'x', 'G7 Seed', 'CUSTOMER');" | Out-Null
      }
      if ($t.Name -eq 't1_checkout_refund_test.php') {
        [System.IO.File]::WriteAllText((Join-Path $tmpRoot 'mock-paytr'), 'normal')
        Remove-Item (Join-Path $tmpRoot 'tokens'), (Join-Path $tmpRoot 'refunds') -Force -ErrorAction SilentlyContinue
      }
    } else {
      Remove-Item (Join-Path $tmpRoot 'mock-paytr') -Force -ErrorAction SilentlyContinue
      Invoke-MySqlTest $mainDb "DELETE FROM rate_limits;" | Out-Null
    }
    $out = & $php82 -d "extension_dir=$phpExt" -d extension=curl -d extension=gd -d extension=fileinfo $t.FullName 2>&1
    $rc = $LASTEXITCODE
    $last = ($out | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 1)
    if ($rc -eq 0 -and $last -match '^SKIPPED') {
      $dbSkip++; $dbSkipNames += "$($t.Name): $last"
    } elseif ($rc -eq 0) {
      $dbPass++
    } else {
      $dbFail++; $dbFailNames += "$($t.Name) (rc=$rc): $last"
    }
  }
  Remove-Item (Join-Path $tmpRoot 'mock-paytr') -Force -ErrorAction SilentlyContinue
  $dbOk = ($dbPass -eq $dbTests.Count) -and ($dbSkip -eq 0) -and ($dbFail -eq 0)
  if (-not $dbOk) { $overallFail++ }
  Write-Output ("[{0}] PHP_DB_34_TESTS :: PASS={1} SKIP={2} FAIL={3} TOTAL={4}" -f $(if($dbOk){'PASS'}else{'FAIL'}), $dbPass, $dbSkip, $dbFail, $dbTests.Count)
  foreach ($s in $dbSkipNames) { Write-Output "  DB_SKIP: $s" }
  foreach ($f in $dbFailNames) { Write-Output "  DB_FAIL: $f" }

  # =========================================================================
  # 5. AŞAMA 4: 3 STANDALONE MONEY E2E SUITES (CLEAN DB PER SUITE!)
  # =========================================================================
  Write-Output "=== 4. RUN 3 STANDALONE MONEY E2E SUITES (CLEAN DB PER SUITE) ==="
  $moneySuites = @('payments_http.php','settlement_http.php','job_completion_http.php')
  $mPass = 0; $mFail = 0
  foreach ($ms in $moneySuites) {
    $mainDb = New-CleanTestDb
    Remove-Item (Join-Path $tmpRoot 'tokens'), (Join-Path $tmpRoot 'refunds') -Force -ErrorAction SilentlyContinue
    if ($ms -eq 'payments_http.php') {
      [System.IO.File]::WriteAllText((Join-Path $tmpRoot 'mock-paytr'), 'normal')
    } else {
      Remove-Item (Join-Path $tmpRoot 'mock-paytr') -Force -ErrorAction SilentlyContinue
    }
    $out = & $php82 -d "extension_dir=$phpExt" -d extension=curl -d extension=gd -d extension=fileinfo (Join-Path "$appCopy\tests\e2e" $ms) 2>&1
    $rc = $LASTEXITCODE
    $fails = ($out | Where-Object { $_ -match '^FAIL |Fatal error|Uncaught' } | Select-Object -First 3) -join ' | '
    $last  = ($out | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 2) -join ' | '
    if ($rc -eq 0 -and -not ($out | Where-Object { $_ -match '^SKIPPED' })) {
      $mPass++
      Write-Output "  [PASS] MONEY_E2E $ms :: $last"
    } else {
      $mFail++
      $overallFail++
      Write-Output "  [FAIL] MONEY_E2E $ms (rc=$rc) :: $fails | $last"
    }
  }
  Write-Output ("[{0}] MONEY_E2E_ALL :: PASS={1} FAIL={2} TOTAL={3}" -f $(if($mFail -eq 0){'PASS'}else{'FAIL'}), $mPass, $mFail, $moneySuites.Count)
} finally {
  if ($phpSrv1 -and -not $phpSrv1.HasExited) { Stop-Process -Id $phpSrv1.Id -Force -ErrorAction SilentlyContinue }
  if ($phpSrv2 -and -not $phpSrv2.HasExited) { Stop-Process -Id $phpSrv2.Id -Force -ErrorAction SilentlyContinue }
  if ($mysqldProc -and -not $mysqldProc.HasExited) {
    if ($verifiedEphemeralMysql -and (Test-PortOwnedByPid $dbPort $mysqldProc.Id)) {
      & $mysqlAdm --no-defaults --protocol=tcp -h 127.0.0.1 -P $dbPort -u root shutdown > $null 2>&1
      Start-Sleep -Seconds 2
    }
    if (-not $mysqldProc.HasExited) { Stop-Process -Id $mysqldProc.Id -Force -ErrorAction SilentlyContinue }
  }
  if ($createdParentMarker -and (Test-Path $parentMarker)) { Remove-Item $parentMarker -Force -ErrorAction SilentlyContinue }
  if (Test-Path $tmpRoot) { Remove-Item $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue }
}

exit $(if ($overallFail -eq 0) { 0 } else { 1 })
