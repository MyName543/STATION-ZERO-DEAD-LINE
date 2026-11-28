param(
    [int]$PauseSeconds = 50,
    [int]$TimeoutSeconds = 180
)
$ErrorActionPreference = 'Stop'
$PauseSeconds = [Math]::Max(45, $PauseSeconds)
$outDir = Join-Path $PSScriptRoot 'Референсы_сгенерированные'
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$style = 'realistic lightly stylized post apocalyptic railway survival game, functional repaired equipment, olive fabric worn steel amber markings, clean neutral gray studio background, even lighting, sharp readable silhouettes, no text, no hands, no cropped objects'
$jobs = @(
    @{ Name='ART-009_карабин_v2_DRAFT'; Seed=230911; Prompt='Exactly ONE AK pattern carbine, isolated complete left side view, single receiver single barrel single curved magazine single stock single grip, coherent mechanically plausible silhouette, horizontal centered composition with wide empty margins, product photograph, no other objects' },
    @{ Name='ART-009_пп_v2_DRAFT'; Seed=230912; Prompt='Exactly ONE classic compact Uzi submachine gun, isolated complete left side profile, short barrel box shaped receiver straight magazine inside the pistol grip simple folding stock, mechanically coherent silhouette, horizontal centered product photograph with wide empty margins, no other objects' },
    @{ Name='ART-009_пистолет_v2_DRAFT'; Seed=230913; Prompt='Exactly ONE simple utilitarian semiautomatic pistol, isolated complete left side profile, single slide single trigger single grip, coherent believable proportions, horizontal centered product photograph with wide empty margins, no other objects' },
    @{ Name='ART-009_бронежилет_v2_DRAFT'; Seed=230914; Prompt='Exactly ONE improvised olive canvas protective vest with simple worn steel chest plate and two utility pouches, isolated straight front view, symmetrical coherent construction, entire vest visible centered with wide margins, product photograph, no person no mannequin no other objects' },
    @{ Name='ART-009_рюкзак_v2_DRAFT'; Seed=230915; Prompt='Exactly ONE rugged olive canvas railway worker backpack, isolated three quarter product view showing front pockets and side, simple coherent seams and straps, complete object centered with wide margins, no other objects' },
    @{ Name='ART-009_маска_v2_DRAFT'; Seed=230916; Prompt='Exactly ONE practical rubber gas mask with two round eye lenses and one filter canister, isolated front product view, coherent symmetrical construction, complete object centered with wide margins, no head no person no other objects' },
    @{ Name='ART-009_оружие_DRAFT'; Seed=230901; Prompt='Blender modeling reference sheet, three weapons separated in three horizontal rows: AK style carbine, Uzi style compact submachine gun, rugged pistol. Full side profiles, entire stocks and barrels visible, generous spacing, no overlapping parts' },
    @{ Name='ART-009_броня_и_снаряжение_DRAFT'; Seed=230902; Prompt='Blender modeling reference sheet, six isolated items in a tidy two by three grid: improvised armored vest, railway worker helmet, canvas backpack, gas mask, flashlight, crowbar. All items fully visible with generous space, no overlap, no people' },
    @{ Name='ART-004_начальник_T_pose_DRAFT'; Seed=230903; Prompt='Character modeling turnaround sheet of the SAME adult railway bunker commander wearing practical olive work jacket canvas trousers boots and modest utility belt. Two full body orthographic views side by side: front view and back view. Strict T pose both arms straight horizontal palms down legs straight. Identical proportions and clothing across views, head fingers and boots entirely visible, no weapons, ample margins' },
    @{ Name='ART-005_рейдер_T_pose_DRAFT'; Seed=230904; Prompt='Character modeling turnaround sheet of the SAME adult railway scavenger raider wearing patched brown work clothes improvised metal chest armor mask boots. Two full body orthographic views side by side front and back. Strict T pose arms straight horizontal legs straight, identical proportions and clothing, fingers head boots fully inside frame, no weapons, generous margins' }
)
$log = Join-Path $outDir 'pollinations-log.txt'
foreach ($job in $jobs) {
    $dest = Join-Path $outDir ($job.Name + '.jpg')
    if (Test-Path -LiteralPath $dest) { Write-Host "Skip existing: $dest"; continue }
    $url = 'https://image.pollinations.ai/prompt/' + [uri]::EscapeDataString($job.Prompt + ', ' + $style) + '?width=1024&height=576&seed=' + $job.Seed
    $tmp = $dest + '.part'
    $success = $false
    for ($attempt=1; $attempt -le 3; $attempt++) {
        $delay = $PauseSeconds
        try {
            Write-Host "Generating $($job.Name), attempt $attempt/3"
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
        if ($attempt -lt 3) { Write-Host "Waiting $delay seconds"; Start-Sleep -Seconds $delay }
    }
    if (-not $success) { throw "Generation failed after 3 attempts. Queue stopped. See $log" }
    Write-Host "Saved DRAFT: $dest. Waiting $PauseSeconds seconds."
    Start-Sleep -Seconds $PauseSeconds
}
Write-Host 'Queue finished. Images are DRAFT until visually checked. Existing files were not overwritten.'
