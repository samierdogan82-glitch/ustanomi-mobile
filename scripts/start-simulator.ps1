<#
.SYNOPSIS
  Ustanomi Yerel Anlık Mobil Simülatör Başlatıcısı (Demo veya Hot-Reload).
.EXAMPLE
  .\scripts\start-simulator.ps1
  .\scripts\start-simulator.ps1 -Rebuild
  .\scripts\start-simulator.ps1 -Watch
#>
param(
	[int]$Port = 8766,
	[int]$HotPort = 8767,
	[switch]$Rebuild,
	[switch]$Watch,
	[switch]$NoOpen
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$flutterDir = Join-Path $root 'flutter_app'
$webIndex = Join-Path $flutterDir 'build\web\index.html'

function Resolve-PhpBin {
	if (Test-Path 'C:\Projeler\php-8.2\php.exe') { return 'C:\Projeler\php-8.2\php.exe' }
	$cmd = Get-Command php -ErrorAction SilentlyContinue
	if ($cmd) { return $cmd.Source }
	throw 'PHP bulunamadı (C:\Projeler\php-8.2\php.exe veya PATH).'
}

function Resolve-FlutterBin {
	$cmd = Get-Command flutter -ErrorAction SilentlyContinue
	if ($cmd) { return $cmd.Source }
	if (Test-Path 'C:\src\flutter\bin\flutter.bat') { return 'C:\src\flutter\bin\flutter.bat' }
	throw 'Flutter CLI bulunamadı.'
}

function Get-LanIp {
	try {
		$ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
			Where-Object {
				$_.IPAddress -notlike '127.*' -and
				$_.IPAddress -notlike '169.254.*' -and
				$_.InterfaceAlias -notmatch 'vEthernet|WSL|Loopback|VirtualBox|VMware'
			} |
			Sort-Object InterfaceMetric |
			Select-Object -First 1 -ExpandProperty IPAddress
		if ($ip) { return $ip }
	} catch {}
	return '127.0.0.1'
}

$phpBin = Resolve-PhpBin
$flutterBin = Resolve-FlutterBin
$lanIp = Get-LanIp

if ($Rebuild -or -not (Test-Path $webIndex)) {
	Write-Host '== Flutter Web (Demo/Profile) derleniyor...' -ForegroundColor Cyan
	Push-Location $flutterDir
	try {
		& $flutterBin build web --profile --no-pub --base-href=/app/
		if ($LASTEXITCODE -ne 0) { throw "flutter build web exit $LASTEXITCODE" }
	} finally {
		Pop-Location
	}
}

$env:USTANOMI_SIM_LAN_IP = $lanIp
$env:USTANOMI_SIM_HOT_PORT = "$HotPort"

$bindHost = '0.0.0.0'
$phpProc = Start-Process -FilePath $phpBin -ArgumentList @('-S', "${bindHost}:$Port", '-t', $root, (Join-Path $root 'scripts\dev-router.php')) -WorkingDirectory $root -PassThru -WindowStyle Hidden
Start-Sleep -Milliseconds 600
if ($phpProc.HasExited) {
	$bindHost = '127.0.0.1'
	$phpProc = Start-Process -FilePath $phpBin -ArgumentList @('-S', "${bindHost}:$Port", '-t', $root, (Join-Path $root 'scripts\dev-router.php')) -WorkingDirectory $root -PassThru -WindowStyle Hidden
	Start-Sleep -Milliseconds 600
	if ($phpProc.HasExited) { throw "PHP sunucusu $Port portunda başlatılamadı." }
}

$simUrl = "http://127.0.0.1:${Port}/_sim/"
$lanUrl = "http://${lanIp}:${Port}/app/"
Write-Host ""
Write-Host "  Ustanomi Canlı Simülatör Hazır!" -ForegroundColor Green
Write-Host "  Simülatör : $simUrl" -ForegroundColor Yellow
Write-Host "  Telefon   : $lanUrl (Aynı Wi-Fi üzerinden)" -ForegroundColor Cyan
Write-Host "  Durdurmak : Ctrl+C" -ForegroundColor DarkGray
Write-Host ""

if (-not $NoOpen) {
	Start-Process $simUrl | Out-Null
}

try {
	if ($Watch) {
		Write-Host "== Hot-Reload sunucusu açılıyor (127.0.0.1:$HotPort). Kod değişince 'r' tuşuna basın." -ForegroundColor Cyan
		Push-Location $flutterDir
		try {
			& $flutterBin run -d web-server --no-pub --web-port=$HotPort --web-hostname=127.0.0.1
		} finally {
			Pop-Location
		}
	} else {
		Wait-Process -Id $phpProc.Id
	}
} finally {
	if ($phpProc -and -not $phpProc.HasExited) {
		Stop-Process -Id $phpProc.Id -Force -ErrorAction SilentlyContinue
	}
}
