# Pure, side-effect-free Podman isolation guard functions (zero IO, zero external processes, zero deletion).

$script:AllowedSyntheticEnvKeys = @(
  'USTANOMI_ENV',
  'USTANOMI_PAYMENT_PROVIDER',
  'ALLOW_FAKE_GATEWAY',
  'USTANOMI_SMS_PROVIDER',
  'USTANOMI_GATE_TOKEN',
  'DB_HOST',
  'DB_PORT',
  'DB_NAME',
  'DB_USER',
  'DB_PASS'
)

function New-PodmanGateSpec {
  param(
    [Parameter(Mandatory)][string]$RunTag,
    [Parameter(Mandatory)][string]$ImageRef,
    [Parameter(Mandatory)][string]$ContainerName,
    [Parameter(Mandatory)][hashtable]$EnvMap
  )
  if ($ImageRef -notmatch '^docker\.io/library/mysql:8\.0@sha256:[a-f0-9]{64}$') {
    throw "FAIL-CLOSED: unpinned or non-official image '$ImageRef'"
  }
  foreach ($k in $EnvMap.Keys) {
    if ($script:AllowedSyntheticEnvKeys -notcontains $k) {
      throw "FAIL-CLOSED: env key '$k' not in synthetic allowlist"
    }
  }
  return [PSCustomObject]@{
    ContainerName = $ContainerName
    ImageRef      = $ImageRef
    Network       = 'none'
    HostPorts     = @()
    HostMounts    = @()
    ReadOnly      = $true
    Privileged    = $false
    CapDrop       = @('ALL')
    SecurityOpt   = @('no-new-privileges')
    Tmpfs         = @('/var/lib/mysql:rw,noexec,nosuid', '/tmp:rw,noexec,nosuid')
    Labels        = @{ 'ustanomi.run_tag' = $RunTag; 'ustanomi.role' = 'ephemeral-db' }
    Env           = $EnvMap
  }
}

function Assert-PodmanContainerIsolation {
  param(
    [Parameter(Mandatory)][PSCustomObject]$InspectObj,
    [Parameter(Mandatory)][string]$ExpectedRunTag,
    [Parameter(Mandatory)][string]$ExpectedImageDigest
  )
  $id = [string]$InspectObj.Id
  if ($id -notmatch '^[a-f0-9]{64}$') {
    throw "FAIL-CLOSED: invalid container full ID '$id'"
  }
  $tag = [string]$InspectObj.Labels['ustanomi.run_tag']
  if ($tag -ne $ExpectedRunTag) {
    throw "FAIL-CLOSED: runTag mismatch (got '$tag', expected '$ExpectedRunTag')"
  }
  if ([string]$InspectObj.RepoDigest -ne $ExpectedImageDigest) {
    throw "FAIL-CLOSED: image digest mismatch (got '$($InspectObj.RepoDigest)', expected '$ExpectedImageDigest')"
  }
  if ([string]$InspectObj.NetworkMode -ne 'none') {
    throw "FAIL-CLOSED: network mode must be 'none', got '$($InspectObj.NetworkMode)'"
  }
  if (@($InspectObj.Mounts).Count -gt 0) {
    throw "FAIL-CLOSED: host bind mounts forbidden (count=$(@($InspectObj.Mounts).Count))"
  }
  if (@($InspectObj.Ports).Count -gt 0) {
    throw "FAIL-CLOSED: host port mappings forbidden (count=$(@($InspectObj.Ports).Count))"
  }
  return $true
}

function Assert-PodmanGatePreWrite {
  param(
    [Parameter(Mandatory)][string]$ExpectedToken,
    [Parameter(Mandatory)][string]$ActualDbToken,
    [Parameter(Mandatory)][string]$ActualDataDir,
    [Parameter(Mandatory)][string]$TargetDbName,
    [Parameter(Mandatory)][string]$ExpectedRunTag
  )
  if ([string]::IsNullOrWhiteSpace($ExpectedToken) -or $ActualDbToken -ne $ExpectedToken) {
    throw "FAIL-CLOSED: DB gate token mismatch (0 DB writes, 0 app HTTP requests)"
  }
  if ($ActualDataDir.TrimEnd('/') -ne '/var/lib/mysql') {
    throw "FAIL-CLOSED: unexpected @@datadir '$ActualDataDir' (0 DB writes, 0 app HTTP requests)"
  }
  if ($TargetDbName -notmatch "^ustanomi_e2e_${ExpectedRunTag}_[0-9]+$") {
    throw "FAIL-CLOSED: target DB '$TargetDbName' not scoped to run '$ExpectedRunTag'"
  }
  return $true
}

function Select-PodmanOwnedCleanupTargets {
  param(
    [Parameter(Mandatory)][PSCustomObject[]]$OwnershipReceipts,
    [Parameter(Mandatory)][string]$ExpectedRunTag,
    [Parameter(Mandatory)][string]$ExpectedReceiptToken
  )
  $verifiedIds = @()
  foreach ($r in $OwnershipReceipts) {
    $idOk   = ([string]$r.Id) -match '^[a-f0-9]{64}$'
    $typeOk = @('container', 'pod') -contains ([string]$r.ResourceType)
    $tagOk  = ([string]$r.RunTag) -eq $ExpectedRunTag
    $tokOk  = (-not [string]::IsNullOrWhiteSpace($ExpectedReceiptToken)) -and (([string]$r.ReceiptToken) -eq $ExpectedReceiptToken)
    if ($idOk -and $typeOk -and $tagOk -and $tokOk) {
      $verifiedIds += [string]$r.Id
    }
  }
  return , [string[]]$verifiedIds
}
