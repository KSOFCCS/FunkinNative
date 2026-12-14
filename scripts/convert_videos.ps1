param(
    [string]$Ffmpeg = "",
    # folder with the original videos and folder for the .ps4.mp4 copies. Default: the project's layout.
    [string]$Source = "",
    [string]$Target = "",
    [string]$LogDir = "",
    [int]$MaxHeight = 1080,
    [switch]$Force
)

$ErrorActionPreference = "Stop"

$Root    = "S:\KSOFCC\FridayNative"
if (-not $Source) { $Source = "$Root\third_party\funkin\assets\videos" }
if (-not $Target) { $Target = "$Root\build\data\FridayNative\assets\videos" }
if (-not $LogDir) { $LogDir = if ($PSBoundParameters.ContainsKey("Target")) { Split-Path -Parent ([System.IO.Path]::GetFullPath($Target)) } else { "$Root\build\logs" } }
$Log     = "$LogDir\convert_videos.log"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

function Write-Log([string]$Message, [string]$Level = "INFO") {
    $line = "[{0}] [{1,-5}] {2}" -f (Get-Date -Format "HH:mm:ss.fff"), $Level, $Message
    Add-Content -Path $Log -Value $line -Encoding UTF8
    switch ($Level) {
        "WARN"  { Write-Host $line -ForegroundColor Yellow }
        "ERROR" { Write-Host $line -ForegroundColor Red }
        default { Write-Host $line }
    }
}

Write-Log "=== Funkin' Native - video conversion ==="
Write-Log "Native port by KSOFCC from Roberix Studios"

if (-not $Ffmpeg) {
    $command = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($command) { $Ffmpeg = $command.Source }
}
if (-not $Ffmpeg -or -not (Test-Path -LiteralPath $Ffmpeg)) {
    Write-Log "ffmpeg not found. Install it with: winget install Gyan.FFmpeg (then open a new PowerShell), or pass -Ffmpeg <path>" "ERROR"
    throw "ffmpeg not found"
}
$Ffprobe = Join-Path (Split-Path -Parent $Ffmpeg) "ffprobe.exe"
if (-not (Test-Path -LiteralPath $Ffprobe)) {
    Write-Log "ffprobe.exe not found next to $Ffmpeg" "ERROR"
    throw "ffprobe not found"
}
Write-Log "ffmpeg: $Ffmpeg"

if (-not (Test-Path -LiteralPath $Source)) { Write-Log "source folder not found: $Source" "ERROR"; throw "no videos" }
$Source = (Resolve-Path -LiteralPath $Source).Path.TrimEnd('\')
$Target = [System.IO.Path]::GetFullPath($Target).TrimEnd('\')
if (-not (Test-Path -LiteralPath $Target)) { Write-Log "staged videos not found: $Target (run stage_assets.ps1 first)" "ERROR"; throw "no staged videos" }

function ProbeVideo([string]$path) {
    $output = & $Ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,profile,has_b_frames,height,r_frame_rate -of default=nw=1 $path 2>$null
    $info = @{}
    foreach ($line in $output) { $pair = "$line".Split("=", 2); if ($pair.Count -eq 2) { $info[$pair[0]] = $pair[1].Trim() } }
    return $info
}

function Probe([string]$path, [string]$stream) {
    $output = & $Ffprobe -v error -select_streams $stream -show_entries stream=codec_name -of csv=p=0 $path 2>$null
    if ($output) { return ($output | Select-Object -First 1).Trim() }
    return ""
}

$videos = @(Get-ChildItem -LiteralPath $Source -Recurse -File |
    Where-Object { $_.Extension -in @(".mp4", ".mkv", ".webm", ".mov", ".m4v") -and $_.Name -notlike "*.ps4.mp4" })
Write-Log ("{0} video(s) in {1}" -f $videos.Count, $Source)

$converted = 0; $kept = 0; $skipped = 0; $failed = 0
foreach ($video in $videos) {
    $relative = $video.FullName.Substring($Source.Length + 1)
    $video_codec = Probe $video.FullName "v:0"
    $audio_codec = Probe $video.FullName "a:0"
    $vinfo = ProbeVideo $video.FullName
    $fps = 0.0
    if ($vinfo["r_frame_rate"] -match "^(\d+)/(\d+)$" -and [double]$Matches[2] -gt 0) { $fps = [double]$Matches[1] / [double]$Matches[2] }
    $simple = ($vinfo["profile"] -in @("Main", "Constrained Baseline", "Baseline")) -and ($vinfo["has_b_frames"] -eq "0") -and
        ([int]$vinfo["height"] -le $MaxHeight) -and ($fps -le 30.5)
    $playable = $video.Extension -eq ".mp4" -and $video_codec -eq "h264" -and $simple -and ($audio_codec -eq "" -or $audio_codec -eq "aac")

    $relativeDir = Split-Path -Parent $relative
    $outDir = if ($relativeDir) { Join-Path $Target $relativeDir } else { $Target }
    $outFile = Join-Path $outDir ([IO.Path]::GetFileNameWithoutExtension($video.Name) + ".ps4.mp4")

    if ($playable) {
        Write-Log ("ok        {0} ({1}/{2})" -f $relative, $video_codec, $(if ($audio_codec) { $audio_codec } else { "no audio" }))
        if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force }
        $kept++
        continue
    }

    if (-not $Force -and (Test-Path -LiteralPath $outFile) -and (Get-Item -LiteralPath $outFile).LastWriteTime -gt $video.LastWriteTime) {
        Write-Log ("up to date {0} -> {1}" -f $relative, (Split-Path -Leaf $outFile))
        $skipped++
        continue
    }

    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    Write-Log ("convert   {0} ({1}/{2}) -> {3}" -f $relative, $video_codec, $(if ($audio_codec) { $audio_codec } else { "no audio" }), (Split-Path -Leaf $outFile))
    $temp = $outFile + ".tmp.mp4"
    $arguments = @("-y", "-v", "error", "-i", $video.FullName,
        "-c:v", "libx264", "-profile:v", "main", "-level", "4.1", "-bf", "0", "-pix_fmt", "yuv420p", "-preset", "slow", "-crf", "17",
        "-fpsmax", "30", "-vf", "scale=-2:'min($MaxHeight,ih)'",
        "-c:a", "aac", "-b:a", "160k", "-ar", "48000", "-ac", "2",
        "-movflags", "+faststart", $temp)
    & $Ffmpeg @arguments 2>&1 | ForEach-Object { Write-Log "  ffmpeg: $_" "WARN" }
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $temp)) {
        Write-Log ("FAILED    {0} (ffmpeg exit code {1})" -f $relative, $LASTEXITCODE) "ERROR"
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
        $failed++
        continue
    }
    Move-Item -LiteralPath $temp -Destination $outFile -Force
    $converted++
}

Write-Log ("done: {0} already playable, {1} converted, {2} up to date, {3} failed" -f $kept, $converted, $skipped, $failed)
Write-Log "next: copy $Target to /data/FridayNative/assets/videos on the console"
Write-Log "log: $Log"
