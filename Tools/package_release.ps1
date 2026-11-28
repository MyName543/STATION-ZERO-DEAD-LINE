# Сборка релиза STATION ZERO: DEAD LINE
# Использование:
#   powershell -ExecutionPolicy Bypass -File Tools\package_release.ps1 -Version 0.2.0
#   powershell -ExecutionPolicy Bypass -File Tools\package_release.ps1 -Version 0.2.0 -SkipExport
#
# Что делает:
#   1. Экспортирует игру и лаунчер в Build\.
#   2. Пишет Build\version.txt.
#   3. Пакует zip для GitHub Releases (бесплатный хостинг обновлений).
#   4. Считает SHA-256 архива и каждого файла, пишет Build\releases\manifest.json.
#
# Публикация (один раз настроить репозиторий):
#   gh release create v0.2.0 `
#      "Build\releases\StationZero-v0.2.0.zip" `
#      "Build\releases\manifest.json" `
#      --title "STATION ZERO v0.2.0" --notes "Что нового..."
# Лаунчер читает https://api.github.com/repos/<owner>/<repo>/releases/latest,
# скачивает manifest.json, проверяет хеши и только потом ставит обновление.

param(
    [Parameter(Mandatory = $true)][string]$Version,
    [string]$Godot = "godot.exe",
    [switch]$SkipExport
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$build = Join-Path $root "Build"
$releases = Join-Path $build "releases"
New-Item -ItemType Directory -Force $build, $releases | Out-Null

if (-not $SkipExport) {
    Write-Host "== Импорт ресурсов ==" -ForegroundColor Cyan
    & $Godot --headless --path "Godot" --import | Out-Null
    & $Godot --headless --path "Launcher" --import | Out-Null

    Write-Host "== Экспорт игры ==" -ForegroundColor Cyan
    & $Godot --headless --path "Godot" --export-release "Windows Desktop" "..\Build\StationZero.exe"

    Write-Host "== Экспорт лаунчера ==" -ForegroundColor Cyan
    & $Godot --headless --path "Launcher" --export-release "Windows Launcher" "..\Build\StationZeroLauncher.exe"
}

$gameExe = Join-Path $build "StationZero.exe"
if (-not (Test-Path $gameExe)) {
    throw "Не найден $gameExe. Соберите игру или уберите -SkipExport."
}

Set-Content -Path (Join-Path $build "version.txt") -Value $Version -NoNewline

$zipName = "StationZero-v$Version.zip"
$zip = Join-Path $releases $zipName
if (Test-Path $zip) { Remove-Item $zip }

Write-Host "== Упаковка $zip ==" -ForegroundColor Cyan
Compress-Archive -Path @(
    $gameExe,
    (Join-Path $build "launcher_config.json"),
    (Join-Path $build "version.txt")
) -DestinationPath $zip -CompressionLevel Optimal

# Манифест описывает только те файлы, которые лаунчер имеет право заменить.
# version.txt пишет сам лаунчер, launcher_config.json не перезаписывается.
Write-Host "== Манифест обновления ==" -ForegroundColor Cyan
$fileEntries = @()
foreach ($name in @("StationZero.exe")) {
    $path = Join-Path $build $name
    $fileEntries += [ordered]@{
        path   = $name
        size   = (Get-Item $path).Length
        sha256 = (Get-FileHash -Algorithm SHA256 -Path $path).Hash.ToLower()
    }
}

$zipHash = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLower()
$zipSize = (Get-Item $zip).Length
$repo = ""
$configPath = Join-Path $build "launcher_config.json"
if (Test-Path $configPath) {
    $config = Get-Content -Raw -Path $configPath | ConvertFrom-Json
    if ($config.repo) { $repo = [string]$config.repo }
}
$zipUrl = ""
if ($repo) {
    $zipUrl = "https://github.com/$repo/releases/download/v$Version/$zipName"
}

$manifest = [ordered]@{
    version    = $Version
    created    = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    zip_asset  = $zipName
    zip_size   = $zipSize
    zip_sha256 = $zipHash
    zip_url    = $zipUrl
    files      = $fileEntries
}
$manifestPath = Join-Path $releases "manifest.json"
$json = $manifest | ConvertTo-Json -Depth 6
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($manifestPath, $json, $utf8)

$size = [math]::Round($zipSize / 1MB, 1)
Write-Host "Готово: $zip ($size МБ)" -ForegroundColor Green
Write-Host "Манифест: $manifestPath" -ForegroundColor Green
Write-Host ""
Write-Host "Дальше:" -ForegroundColor Yellow
Write-Host "  1. Создайте публичный репозиторий на GitHub (бесплатно)."
Write-Host "  2. В Build\launcher_config.json укажите `"repo`": `"owner/repo`" и пересоберите лаунчер."
Write-Host "  3. gh release create v$Version `"$zip`" `"$manifestPath`" --title `"STATION ZERO v$Version`" --notes `"...`""
Write-Host "  4. Раздайте игрокам StationZeroLauncher.exe + launcher_config.json + version.txt."
