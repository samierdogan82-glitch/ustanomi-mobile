# Podman Isolated Ephemeral Gate Draft (Non-Conflicting, Unconditionally Disabled)
# Entrypoint is unconditionally blocked with exit 2 (no parameter can bypass it).
$ErrorActionPreference = 'Stop'
Write-Output "[BLOCKED] PODMAN_GATE_DRAFT_DISABLED :: Unconditionally disabled; static/mock verification only."
exit 2

. (Join-Path $PSScriptRoot 'podman-isolated-gate-guards.ps1')
