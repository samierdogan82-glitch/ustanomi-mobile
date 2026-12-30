# Network-free, DB-free, container-free in-memory mock tests for podman-isolated-gate-guards.ps1
$ErrorActionPreference = 'Stop'

$draftPath  = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\podman-isolated-gate-draft.ps1')).Path
$guardsPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\podman-isolated-gate-guards.ps1')).Path

# Static check: draft entrypoint has unconditional exit 2 before any dot-source/code (zero bypass params)
$rawDraft = Get-Content $draftPath -Raw -Encoding UTF8
if ($rawDraft -match '\bparam\s*\(' -or $rawDraft -notmatch '(?m)^exit 2\s*$') {
  throw "Draft must have unconditional exit 2 with no bypass parameters"
}

. $guardsPath

$runTag = 'a1b2c3d4'
$digest = 'docker.io/library/mysql:8.0@sha256:' + ('a' * 64)
$fullId = 'b' * 64

# 1. Spec enforces network=none, no host ports/mounts, synthetic allowlist
$spec = New-PodmanGateSpec -RunTag $runTag -ImageRef $digest -ContainerName "ustanomi-db-$runTag" -EnvMap @{
  USTANOMI_ENV = 'test'
  USTANOMI_PAYMENT_PROVIDER = 'fake'
  ALLOW_FAKE_GATEWAY = '1'
  USTANOMI_SMS_PROVIDER = 'fake'
  USTANOMI_GATE_TOKEN = 'tok123'
}
if ($spec.Network -ne 'none' -or $spec.HostPorts.Count -ne 0 -or $spec.HostMounts.Count -ne 0 -or $spec.Privileged) {
  throw "Spec isolation invariant failed"
}
$secretBlocked = $false
try {
  New-PodmanGateSpec -RunTag $runTag -ImageRef $digest -ContainerName "x" -EnvMap @{ PAYTR_MERCHANT_KEY = 'forbidden' } | Out-Null
} catch { $secretBlocked = $_.Exception.Message -match 'allowlist' }
if (-not $secretBlocked) { throw "Allowlist failed to block forbidden key" }

# 2. Container isolation negative & positive checks
$validInspect = [PSCustomObject]@{
  Id = $fullId; RepoDigest = $digest; NetworkMode = 'none'; Mounts = @(); Ports = @()
  Labels = @{ 'ustanomi.run_tag' = $runTag }
}
if (-not (Assert-PodmanContainerIsolation -InspectObj $validInspect -ExpectedRunTag $runTag -ExpectedImageDigest $digest)) {
  throw "Valid inspect failed"
}
$negCases = @(
  @{ Name = 'short_id'; Mod = { param($o) $o.Id = 'abc123' } },
  @{ Name = 'wrong_tag'; Mod = { param($o) $o.Labels['ustanomi.run_tag'] = 'other' } },
  @{ Name = 'wrong_digest'; Mod = { param($o) $o.RepoDigest = 'mysql:latest' } },
  @{ Name = 'bridge_net'; Mod = { param($o) $o.NetworkMode = 'bridge' } },
  @{ Name = 'host_mount'; Mod = { param($o) $o.Mounts = @('/host:/var/lib/mysql') } },
  @{ Name = 'host_port'; Mod = { param($o) $o.Ports = @('3307:3306') } }
)
foreach ($nc in $negCases) {
  $clone = [PSCustomObject]@{
    Id = $fullId; RepoDigest = $digest; NetworkMode = 'none'; Mounts = @(); Ports = @()
    Labels = @{ 'ustanomi.run_tag' = $runTag }
  }
  & $nc.Mod $clone
  $threw = $false
  try { Assert-PodmanContainerIsolation -InspectObj $clone -ExpectedRunTag $runTag -ExpectedImageDigest $digest | Out-Null } catch { $threw = $true }
  if (-not $threw) { throw "Negative case '$($nc.Name)' did not fail-closed" }
}

# 3. Pre-write guard negative & positive checks (0 DB writes, 0 app requests on failure)
$dbWrites = 0; $probeHttp = 0; $appHttp = 0
$pwFail1 = $false
try {
  $probeHttp++
  Assert-PodmanGatePreWrite -ExpectedToken 'tok123' -ActualDbToken 'wrong' -ActualDataDir '/var/lib/mysql' -TargetDbName "ustanomi_e2e_${runTag}_1" -ExpectedRunTag $runTag | Out-Null
  $dbWrites++; $appHttp++
} catch { $pwFail1 = $true }
if (-not $pwFail1 -or $dbWrites -ne 0 -or $appHttp -ne 0 -or $probeHttp -ne 1) {
  throw "Pre-write wrong token invariant failed (writes=$dbWrites, app=$appHttp, probe=$probeHttp)"
}

$pwOk = Assert-PodmanGatePreWrite -ExpectedToken 'tok123' -ActualDbToken 'tok123' -ActualDataDir '/var/lib/mysql' -TargetDbName "ustanomi_e2e_${runTag}_1" -ExpectedRunTag $runTag
if (-not $pwOk) { throw "Valid pre-write failed" }

# 4. Pure cleanup target validation (no external deletion; verifies full ID + type + runTag + receipt token)
$receiptTok = 'rcpt-' + $runTag
$receipts = @(
  [PSCustomObject]@{ Id = $fullId; ResourceType = 'container'; RunTag = $runTag; ReceiptToken = $receiptTok },
  [PSCustomObject]@{ Id = ('c' * 64); ResourceType = 'volume'; RunTag = $runTag; ReceiptToken = $receiptTok },
  [PSCustomObject]@{ Id = ('d' * 64); ResourceType = 'container'; RunTag = 'other'; ReceiptToken = $receiptTok },
  [PSCustomObject]@{ Id = ('e' * 64); ResourceType = 'container'; RunTag = $runTag; ReceiptToken = 'wrong-rcpt' },
  [PSCustomObject]@{ Id = '4e45c20e55f3'; ResourceType = 'container'; RunTag = $runTag; ReceiptToken = $receiptTok }
)
$selected = Select-PodmanOwnedCleanupTargets -OwnershipReceipts $receipts -ExpectedRunTag $runTag -ExpectedReceiptToken $receiptTok
if ($selected.Count -ne 1 -or $selected[0] -ne $fullId) {
  throw "Cleanup receipt validation failed"
}

Write-Output "PASS_ALL_PODMAN_GUARD_MOCK_TESTS (neg_cases=$($negCases.Count), cleanup_receipts_checked=$($receipts.Count), selected=1, probe_http=$probeHttp, failed_app_http=$appHttp, failed_db_writes=$dbWrites)"
