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
$gameExe = Join-Path $build "StationZero.exe"
New-Item -ItemType Directory -Force $build, $releases | Out-Null

$secretFile = Join-Path $build "eos_secret.json"
$configFile = Join-Path $root "Godot\data\eos_config.json"
$configBackup = Join-Path $build "eos_config.template.json"

# Запускаем Godot через Start-Process -Wait: GUI-сборка (win64.exe) при
# обычном & возвращает управление сразу, и секрет успевает откатиться до
# того, как экспорт прочитает eos_config.json.
function Invoke-Godot {
    param([string[]]$GodotArgs, [string]$Name)

    $quoted = foreach ($a in $GodotArgs) {
        if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
    }
    $out = Join-Path $build "godot_$Name.out.txt"
    $err = Join-Path $build "godot_$Name.err.txt"
    Remove-Item -LiteralPath $out, $err -Force -ErrorAction SilentlyContinue
    $proc = Start-Process -FilePath $Godot -ArgumentList ($quoted -join " ") `
        -RedirectStandardOutput $out -RedirectStandardError $err `
        -PassThru -Wait -WindowStyle Hidden
    $text = @()
    if (Test-Path -LiteralPath $out) { $text += (Get-Content -LiteralPath $out -Raw) }
    if (Test-Path -LiteralPath $err) { $text += (Get-Content -LiteralPath $err -Raw) }
    return [pscustomobject]@{
        Code = $proc.ExitCode
        Text = ($text -join "`n")
    }
}

if (-not $SkipExport) {
    if (-not (Test-Path $secretFile)) {
        throw "Не найден Build\eos_secret.json. Положите туда реальные ключи EOS; в репозиторий их коммитить нельзя."
    }
    # Секрет подставляется только на время экспорта и сразу возвращается
    # шаблон, чтобы ключи не попали в исходники и git.
    Copy-Item -LiteralPath $configFile -Destination $configBackup -Force
    Copy-Item -LiteralPath $secretFile -Destination $configFile -Force
    try {
        Write-Host "== Импорт ресурсов ==" -ForegroundColor Cyan
        $importGame = Invoke-Godot @("--headless", "--path", "Godot", "--import") "import_game"
        $importLauncher = Invoke-Godot @("--headless", "--path", "Launcher", "--import") "import_launcher"
        if ($importGame.Code -ne 0 -or $importLauncher.Code -ne 0) {
            throw "Импорт ресурсов Godot не удался."
        }

        Write-Host "== Экспорт игры ==" -ForegroundColor Cyan
        $gameExport = Invoke-Godot @("--headless", "--path", "Godot",
            "--export-release", "Windows Desktop", "..\Build\StationZero.exe") "export_game"
        $gameExport.Text | Write-Host
        if ($gameExport.Code -ne 0 -or $gameExport.Text -match "Project export for preset .* failed|Встраивание PCK") {
            throw "Экспорт игры не удался. Закройте запущенную StationZero.exe и повторите сборку."
        }

        Write-Host "== Экспорт лаунчера ==" -ForegroundColor Cyan
        $launcherExport = Invoke-Godot @("--headless", "--path", "Launcher",
            "--export-release", "Windows Launcher", "..\Build\StationZeroLauncher.exe") "export_launcher"
        $launcherExport.Text | Write-Host
        if ($launcherExport.Code -ne 0 -or $launcherExport.Text -match "Project export for preset .* failed") {
            throw "Экспорт лаунчера не удался."
        }

        # Godot иногда возвращает управление до того, как экспорт допишет exe.
        # Ждём стабильный размер, иначе в архив попадает предыдущая сборка.
        Write-Host "== Ожидание записи exe ==" -ForegroundColor Cyan
        $lastSize = -1
        $stable = 0
        for ($i = 0; $i -lt 120; $i++) {
            Start-Sleep -Milliseconds 250
            if (-not (Test-Path -LiteralPath $gameExe)) { continue }
            $len = (Get-Item -LiteralPath $gameExe).Length
            if ($len -eq $lastSize) {
                $stable++
            } else {
                $stable = 0
                $lastSize = $len
            }
            if ($stable -ge 4) { break }
        }
    } finally {
        Copy-Item -LiteralPath $configBackup -Destination $configFile -Force
        Remove-Item -LiteralPath $configBackup -Force -ErrorAction SilentlyContinue
    }
}

if (-not (Test-Path $gameExe)) {
    throw "Не найден $gameExe. Соберите игру или уберите -SkipExport."
}
foreach ($required in @("EOSSDK-Win64-Shipping.dll", "libeosg.windows.template_release.x86_64.dll")) {
    if (-not (Test-Path (Join-Path $build $required))) {
        throw "Не найден $required. Без EOS-библиотек кооператив не запустится; повторите экспорт."
    }
}

Set-Content -Path (Join-Path $build "version.txt") -Value $Version -NoNewline

$zipName = "StationZero-v$Version.zip"
$zip = Join-Path $releases $zipName
if (Test-Path $zip) { Remove-Item $zip }

# Собираем архив из отдельной папки-снимка. Compress-Archive иногда читает
# старую версию только что перезаписанного exe из кэша Windows — тогда хеш
# в манифесте не совпадает с содержимым архива и лаунчер отклоняет
# обновление. Копия + проверка архива после упаковки исключают это.
$stage = Join-Path $releases "_stage"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null

# EOS SDK и GDExtension лежат рядом с exe. Без них игра с кооперативом
# не запускается, поэтому они обязаны попасть и в zip, и в манифест.
$runtimeDlls = @(Get-ChildItem -Path $build -Filter "*.dll" -File -ErrorAction SilentlyContinue)
$payload = @(
    @{ name = "StationZero.exe"; src = $gameExe },
    @{ name = "launcher_config.json"; src = (Join-Path $build "launcher_config.json") },
    @{ name = "version.txt"; src = (Join-Path $build "version.txt") }
)
$launcherExe = Join-Path $build "StationZeroLauncher.exe"
if (Test-Path -LiteralPath $launcherExe) {
    $payload += @{ name = "StationZeroLauncher.exe"; src = $launcherExe }
}
foreach ($dll in $runtimeDlls) {
    $payload += @{ name = $dll.Name; src = $dll.FullName }
}
foreach ($item in $payload) {
    if (-not (Test-Path -LiteralPath $item.src)) {
        throw "Не найден $($item.src). Соберите релиз заново."
    }
    Copy-Item -LiteralPath $item.src -Destination (Join-Path $stage $item.name) -Force
}

# Страховка от гонки экспорта: копия обязана побайтно совпасть с исходником.
$srcHash = (Get-FileHash -Algorithm SHA256 -Path $gameExe).Hash.ToLower()
$stageHash = (Get-FileHash -Algorithm SHA256 -Path (Join-Path $stage "StationZero.exe")).Hash.ToLower()
if ($srcHash -ne $stageHash) {
    throw "Копия StationZero.exe не совпала с собранным файлом. Повторите экспорт."
}

# Манифест описывает только те файлы, которые лаунчер имеет право заменить.
# version.txt пишет сам лаунчер, launcher_config.json не перезаписывается.
Write-Host "== Манифест обновления ==" -ForegroundColor Cyan
$fileEntries = @()
$replaceable = @("StationZero.exe") + @($runtimeDlls | ForEach-Object { $_.Name })
foreach ($name in $replaceable) {
    $path = Join-Path $stage $name
    $fileEntries += [ordered]@{
        path   = $name
        size   = (Get-Item $path).Length
        sha256 = (Get-FileHash -Algorithm SHA256 -Path $path).Hash.ToLower()
    }
}

Write-Host "== Упаковка $zip ==" -ForegroundColor Cyan
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $stage, $zip,
    [System.IO.Compression.CompressionLevel]::Optimal, $false)

# Проверяем, что в архиве лежат именно те байты, которые описаны в манифесте.
# Без этой проверки битый релиз уходит на GitHub и ломает автообновление.
Write-Host "== Проверка архива ==" -ForegroundColor Cyan
$archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
try {
    foreach ($f in $fileEntries) {
        $entry = $archive.GetEntry($f.path)
        if ($null -eq $entry) { throw "В архиве нет $($f.path)." }
        if ($entry.Length -ne $f.size) {
            throw "Размер $($f.path) в архиве ($($entry.Length)) не совпал с манифестом ($($f.size))."
        }
        $stream = $entry.Open()
        try {
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $hashBytes = $sha.ComputeHash($stream)
            } finally { $sha.Dispose() }
        } finally { $stream.Dispose() }
        $hex = -join ($hashBytes | ForEach-Object { $_.ToString("x2") })
        if ($hex -ne $f.sha256) {
            throw "Хеш $($f.path) в архиве не совпал с манифестом."
        }
    }
} finally {
    $archive.Dispose()
}
Remove-Item $stage -Recurse -Force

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
Write-Host "  1. Убедитесь, что Build\launcher_config.json указывает на нужный репозиторий."
Write-Host "  2. Опубликуйте релиз:"
Write-Host "     gh release create v$Version `"$zip`" `"$manifestPath`" --title `"STATION ZERO v$Version`" --notes `"...`""
Write-Host "  3. Раздайте игрокам StationZeroLauncher.exe + launcher_config.json + version.txt."
