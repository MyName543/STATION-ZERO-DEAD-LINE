param(
    [int]$PauseSeconds = 50,
    [int]$TimeoutSeconds = 180,
    [int]$MaxAttempts = 4
)
# Серия 2: добираем недостающие ключевые концепт-листы.
# Совместимо с Classic API Pollinations: без ключей, один запрос за раз,
# пауза не меньше 45 секунд. Существующие файлы не перезаписываются.
$ErrorActionPreference = 'Stop'
$PauseSeconds = [Math]::Max(45, $PauseSeconds)
$outDir = Join-Path $PSScriptRoot 'Референсы_сгенерированные'
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$style = 'grounded post apocalyptic railway survival game concept art, repaired industrial equipment, functional believable engineering, worn steel olive canvas rust amber markings, cinematic soft light, sharp readable silhouette, high detail, no text, no watermark, no logo, no people unless specified'

$jobs = @(
    @{ Name='ART-003_бронепоезд_состав_DRAFT'; Seed=240301; W=1024; H=576; Prompt='Full armored survivor train composition in three quarter side view on overgrown railway tracks: heavy armored locomotive with ram plate, living car with warm lit windows, workshop car with open side door, cargo car, all coupled together, rusted steel and welded improvised armor, dusk light, wide landscape composition' },
    @{ Name='ART-003_локомотив_вид_спереди_DRAFT'; Seed=240302; W=768; H=768; Prompt='Armored post apocalyptic locomotive front and side orthographic view, heavy ram frame, protected cab windows, exhaust stack, headlamp, riveted armor plates, large steel wheels, modeling reference sheet, neutral gray studio background, even light' },
    @{ Name='ART-002_депо_двор_сумерки_DRAFT'; Seed=240303; W=1024; H=576; Prompt='Fortified railway depot bunker courtyard at dusk, two rail entrances with heavy gates, repair crane, inspection pit, concrete walls with steel patches, warm lit windows of the living sector, signal tower with beacon, modular industrial architecture, believable scale, atmospheric dust, three quarter exterior view' },
    @{ Name='ART-002_главный_зал_бункера_DRAFT'; Seed=240304; W=1024; H=576; Prompt='Interior of a lived in post apocalyptic railway bunker main hall, concrete vaulted ceiling with cables and pipes, workbenches, map table with railway scheme, crates, warm practical lamps, a few survivors for scale, functional modular industrial interior, grounded realistic stylized game environment' },
    @{ Name='ART-005_мутант_DRAFT'; Seed=240305; W=768; H=768; Prompt='Single mutated humanoid creature based on a real human anatomy, distorted proportions, low center of gravity, exposed sinew and infected patches, ragged remains of clothing, no fantasy demon horns, grounded post apocalyptic creature design sheet, neutral gray background, front and profile view' },
    @{ Name='ART-006_разлом_граница_DRAFT'; Seed=240306; W=1024; H=576; Prompt='Reality distortion boundary inside an abandoned railway station, rails bending into impossible geometry, dust suspended in air, delayed light, dark material industrial environment with localized ultraviolet blue and magenta anomaly glow, readable gameplay space, no fantasy portal' },
    @{ Name='ART-006_разлом_внутри_DRAFT'; Seed=240307; W=1024; H=576; Prompt='Interior of an anomalous rift zone inside a railway tunnel, floating debris, repeated fragments of walls, rails twisting upward, cold blue volumetric light shafts, dark wet concrete, one small safe amber lamp, tense atmospheric game environment' },
    @{ Name='ART-007_UI_HUD_DRAFT'; Seed=240308; W=1024; H=576; Prompt='Industrial railway control interface concept sheet, dark translucent panels with thin amber and teal lines, resource icons for food water energy materials medicine, health and stamina bars, inventory grid, mission board, functional restrained UI design, high readability, flat vector icons, no text' },
    @{ Name='ART-008_логотип_DRAFT'; Seed=240309; W=768; H=768; Prompt='Minimal railway signal logo mark, broken rail line forming a zero node, amber and cold teal on charcoal, strict geometric typographic emblem, dark background, high contrast, clean vector style, no letters' },
    @{ Name='ART-010_генераторный_модуль_DRAFT'; Seed=240310; W=768; H=768; Prompt='Industrial bunker generator module, diesel generator with exhaust stack, fuel drums, cable conduits, control panel with analog gauges, welded steel frame, warning stripes, isolated three quarter product view, neutral background, game asset concept' },
    @{ Name='ART-010_фермерский_модуль_DRAFT'; Seed=240311; W=768; H=768; Prompt='Underground hydroponic farm module in a bunker, stacked growing racks with green plants under warm lamps, irrigation pipes, simple steel construction, worn concrete walls, isolated three quarter view, game environment asset concept' },
    @{ Name='ART-011_патруль_DRAFT'; Seed=240312; W=768; H=768; Prompt='Patrol faction soldier in unified sleek post apocalyptic armor, helmet with visor, white and cold gray plates with teal marking, rifle, disciplined silhouette, T pose turnaround front and back, neutral gray background, production concept sheet' },
    @{ Name='ART-011_торговец_DRAFT'; Seed=240313; W=768; H=768; Prompt='Wandering trader character with loaded canvas backpack, many pouches, protective coat, teal fabric accents, no visible weapon, friendly neutral stance, T pose turnaround front and back, neutral gray background, production concept sheet' }
)

$log = Join-Path $outDir 'pollinations-log.txt'
foreach ($job in $jobs) {
    $dest = Join-Path $outDir ($job.Name + '.jpg')
    if (Test-Path -LiteralPath $dest) { Write-Host "Skip existing: $dest"; continue }
    $url = 'https://image.pollinations.ai/prompt/' + [uri]::EscapeDataString($job.Prompt + ', ' + $style) + '?width=' + $job.W + '&height=' + $job.H + '&seed=' + $job.Seed
    $tmp = $dest + '.part'
    $success = $false
    for ($attempt=1; $attempt -le $MaxAttempts; $attempt++) {
        $delay = $PauseSeconds
        try {
            Write-Host "Generating $($job.Name), attempt $attempt/$MaxAttempts"
            Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec $TimeoutSeconds
            $bytes = [IO.File]::ReadAllBytes($tmp)
            if ($bytes.Length -lt 4 -or $bytes[0] -ne 255 -or $bytes[1] -ne 216 -or $bytes[2] -ne 255) {
                throw 'Response is not a JPEG; it will not be saved as a reference.'
            }
            Move-Item -LiteralPath $tmp -Destination $dest
            Add-Content -LiteralPath $log -Encoding UTF8 -Value "$(Get-Date -Format o) SAVED DRAFT $($job.Name) $url"
            $success = $true
        } catch {
            $err = $_
            $response = $err.Exception.Response
            if ($response) {
                $status = [int]$response.StatusCode
                $retry = $response.Headers['Retry-After']
                $seconds = 0
                if ([int]::TryParse([string]$retry, [ref]$seconds)) {
                    $delay = [Math]::Max($delay, $seconds + 1)
                } elseif ($retry) {
                    $date = [DateTimeOffset]::MinValue
                    if ([DateTimeOffset]::TryParse([string]$retry, [ref]$date)) {
                        $delay = [Math]::Max($delay, [int][Math]::Ceiling(($date - [DateTimeOffset]::UtcNow).TotalSeconds) + 1)
                    }
                }
                if ($status -eq 401 -or $status -eq 403 -or ($status -eq 402 -and -not $retry)) {
                    throw "Service requires access/payment or refuses access (HTTP $status). Stopping; no payment or bypass attempted."
                }
            }
            Add-Content -LiteralPath $log -Encoding UTF8 -Value "$(Get-Date -Format o) ERROR $($job.Name) $($err.Exception.Message)"
            Write-Warning $err.Exception.Message
        } finally {
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp }
        }
        if ($success) { break }
        if ($attempt -lt $MaxAttempts) { Write-Host "Waiting $delay seconds"; Start-Sleep -Seconds $delay }
    }
    if (-not $success) {
        Add-Content -LiteralPath $log -Encoding UTF8 -Value "$(Get-Date -Format o) GIVE UP $($job.Name)"
        Write-Warning "Skipped after $MaxAttempts attempts: $($job.Name)"
        continue
    }
    Write-Host "Saved DRAFT: $dest. Waiting $PauseSeconds seconds."
    Start-Sleep -Seconds $PauseSeconds
}
Write-Host 'Queue finished. Images are DRAFT until visually checked.'
