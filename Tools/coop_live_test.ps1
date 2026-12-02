<#
  Живая проверка кооператива двумя процессами на одной машине.

  Поднимает EOS-хост и гостя, проходит бункер -> перегон -> вылазку
  (или бункер -> город -> склад), обыскивает контейнеры с обеих сторон,
  проверяет репликацию рейдеров и отсутствие ошибок сценариев.

  Примеры:
    powershell -ExecutionPolicy Bypass -File Tools\coop_live_test.ps1
    powershell -ExecutionPolicy Bypass -File Tools\coop_live_test.ps1 -Mode city
    powershell -ExecutionPolicy Bypass -File Tools\coop_live_test.ps1 -Raid -Death

  Требует настроенный EOS (Build/eos_secret.json или user://eos_config.json).
  Не публикует ничего и не меняет файлы игры.
#>
param(
	[ValidateSet("expedition", "city")]
	[string]$Mode = "expedition",
	[switch]$Raid,
	[switch]$Death,
	[switch]$Shoot,
	[switch]$HostDeath,
	[switch]$LootDrop,
	[int]$TimeoutSec = 120
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$godot = Join-Path $env:LOCALAPPDATA "Programs\Godot\4.7.2\Godot_v4.7.2-stable_win64.exe"
if (-not (Test-Path $godot)) {
	throw "Godot not found: $godot"
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$work = Join-Path $env:TEMP "sz_coop_live_$stamp"
New-Item -ItemType Directory -Force -Path $work | Out-Null

$env:SZ_COOP_CODE_PATH = Join-Path $work "code.txt"
$env:SZ_SHOT_DIR = Join-Path $work "shots"
$env:SZ_COOP_DEBUG = "1"
Remove-Item $env:SZ_COOP_CODE_PATH -ErrorAction SilentlyContinue

$hostOut = Join-Path $work "host.out.txt"
$hostErr = Join-Path $work "host.err.txt"
$guestOut = Join-Path $work "guest.out.txt"
$guestErr = Join-Path $work "guest.err.txt"

$project = Join-Path $root "Godot"
$hostArgs = @("--path", "`"$project`"", "--headless", "--", "--coop-auto-host", "--$Mode")
if ($Raid) { $hostArgs += "--raid" }
if ($HostDeath) { $hostArgs += "--host-death" }
if ($LootDrop) { $hostArgs += "--loot-drop" }
$guestArgs = @("--path", "`"$project`"", "--headless", "--", "--coop-auto-guest", "--$Mode")
if ($Death) { $guestArgs += "--death" }
if ($Shoot) { $guestArgs += "--shoot" }

Write-Host "=== STATION ZERO COOP LIVE TEST ==="
Write-Host "mode=$Mode raid=$Raid death=$Death"
Write-Host "logs: $work"

$hostProc = Start-Process -FilePath $godot -ArgumentList $hostArgs `
	-RedirectStandardOutput $hostOut -RedirectStandardError $hostErr -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 3
$guestProc = Start-Process -FilePath $godot -ArgumentList $guestArgs `
	-RedirectStandardOutput $guestOut -RedirectStandardError $guestErr -PassThru -WindowStyle Hidden

$timedOut = $false
$deadline = (Get-Date).AddSeconds($TimeoutSec)
while ((Get-Date) -lt $deadline) {
	$hostProc.Refresh()
	$guestProc.Refresh()
	if ($hostProc.HasExited -and $guestProc.HasExited) { break }
	Start-Sleep -Milliseconds 500
}
if (-not $hostProc.HasExited -or -not $guestProc.HasExited) {
	$timedOut = $true
	foreach ($p in @($hostProc, $guestProc)) {
		if (-not $p.HasExited) {
			Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
		}
	}
}
Start-Sleep -Milliseconds 500

function Read-Log([string]$path) {
	if (Test-Path $path) { return Get-Content $path -Raw }
	return ""
}

$fails = @()
$hostLog = Read-Log $hostOut
$guestLog = Read-Log $guestOut
$allErr = (Read-Log $hostErr) + "`n" + (Read-Log $guestErr)

if ($timedOut) {
	Write-Host "note: processes were still alive after $TimeoutSec s and were stopped"
}

foreach ($bad in @("SCRIPT ERROR", "Parse Error", "Invalid call", "Nonexistent function")) {
	if ($allErr -match [regex]::Escape($bad) -or $hostLog -match [regex]::Escape($bad) -or $guestLog -match [regex]::Escape($bad)) {
		$fails += "runtime error in logs: $bad"
	}
}

if ($Mode -eq "expedition") {
	if ($hostLog -notmatch "auto scene ready: Expedition") { $fails += "host did not reach Expedition" }
	if ($guestLog -notmatch "auto scene ready: Expedition") { $fails += "guest did not reach Expedition" }
	if ($hostLog -notmatch "host_search cid=\d+ by=host") { $fails += "host container search missing" }
	if ($hostLog -notmatch "host_search cid=\d+ by=guest") { $fails += "guest container search missing" }
	if ($hostLog -notmatch "grant guest") { $fails += "guest loot grant missing" }
	if ($guestLog -notmatch "scene=Expedition") { $fails += "guest Expedition scene log missing" }
	if ($guestLog -notmatch "active_game=true") { $fails += "guest world snapshot missing" }
	if ($hostLog -notmatch "host -> scene=bunker") { $fails += "host did not return to bunker" }
	if (-not $Death) {
		if ($hostLog -notmatch "guest_loot_separate") { $fails += "host did not report guest's separate loot" }
		if ($guestLog -notmatch "keeps loot") { $fails += "guest did not keep its own loot" }
	}
	if ($Raid) {
		if ($hostLog -notmatch "spawn enemy") { $fails += "host did not spawn raiders" }
		if ($guestLog -notmatch "proxy spawn") { $fails += "guest did not receive raider proxies" }
	}
	if ($Death) {
		if ($guestLog -notmatch "player died") { $fails += "guest death was not handled" }
		if ($guestLog -notmatch "bunker player health=100") { $fails += "guest bunker did not revive at full HP" }
		if ($hostLog -notmatch "drop created") { $fails += "guest death did not drop a backpack" }
	}
	if ($Shoot -and -not $Death) {
		if ($guestLog -notmatch "debug_attack_enemy" -and $guestLog -notmatch "\[EXP\] net hit|t.exp_hit") {
			$fails += "guest did not attack the enemy"
		}
		if ($hostLog -notmatch "net hit id=") { $fails += "host did not receive guest damage" }
	}
	if ($HostDeath) {
		if ($hostLog -notmatch "player died client=false host=true") { $fails += "host death was not handled" }
		if ($hostLog -notmatch "drop created") { $fails += "host death did not drop a backpack" }
		if ($hostLog -notmatch "raid finish") { $fails += "raid did not continue after host death" }
	}
	if ($LootDrop -and -not $HostDeath) {
		if ($hostLog -notmatch "drop taken") { $fails += "host did not loot a dropped backpack" }
	}
} else {
	if ($hostLog -notmatch "auto scene ready: CityInterior") { $fails += "host did not reach CityInterior" }
	if ($guestLog -notmatch "auto scene ready: CityInterior") { $fails += "guest did not reach CityInterior" }
	if ($hostLog -notmatch "\[CITY\] sync: containers=\d+ enemies=\d+") { $fails += "city sync missing" }
	if ($guestLog -notmatch "scene=CityInterior") { $fails += "guest CityInterior scene log missing" }
	if ($guestLog -notmatch "active_game=true") { $fails += "guest world snapshot missing" }
	if ($hostLog -notmatch "host -> scene=city") { $fails += "host did not return to city" }
}

$result = if ($fails.Count -eq 0) { "PASS" } else { "FAIL" }
Write-Host ""
Write-Host "COOP LIVE TEST: $result"
foreach ($f in $fails) { Write-Host "  - $f" }
Write-Host "host log:  $hostOut"
Write-Host "guest log: $guestOut"
if ($fails.Count -gt 0) { exit 1 }
exit 0
