$ErrorActionPreference = "Stop"

$Root    = "S:\KSOFCC\FridayNative"
$Lime    = "$Root\third_party\lime"
$Hxcpp   = "$Root\third_party\hxcpp"
$Backend = "$Lime\project\src\backend\orbis"
$Ffmpeg  = "$Root\third_party\ffmpeg\ps4"
$Log     = "$Root\build\patch_ffmpeg_video.log"

New-Item -ItemType Directory -Force -Path "$Root\build" | Out-Null
"" | Out-File -FilePath $Log -Encoding utf8
function Note([string]$text, [string]$color = "Gray") {
    Write-Host $text -ForegroundColor $color
    $text | Out-File -FilePath $Log -Append -Encoding utf8
}

function Patch([string]$path, [string]$label, [string]$pattern, [string]$replacement, [string]$marker) {
    $text = [System.IO.File]::ReadAllText($path)
    if ($text.Contains($marker)) { Note "  $label : already applied"; return }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $regex = New-Object System.Text.RegularExpressions.Regex($pattern)
    if (-not $regex.IsMatch($text)) { throw "$label : pattern not found in $path" }
    $value = $replacement.Replace("{NL}", $nl)
    $text = $regex.Replace($text, [System.Text.RegularExpressions.MatchEvaluator] { param($m) $m.Groups[1].Value + $value }, 1)
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  $label : applied" Green
}

Note "[check] files"
foreach ($file in @("$Ffmpeg\include\libavformat\avformat.h", "$Ffmpeg\lib\libavcodec.a", "$Ffmpeg\lib\libavformat.a",
                    "$Ffmpeg\lib\libswresample.a", "$Ffmpeg\lib\libavutil.a",
                    "$Backend\OrbisVideoSoft.cpp", "$Backend\OrbisVideoSoft.h")) {
    if (-not (Test-Path -LiteralPath $file)) { Note "missing $file (run build_ffmpeg.ps1 / copy the new backend files first)" "Red"; exit 1 }
}

$inc = ($Ffmpeg -replace '\\', '/') + "/include"
$lib = ($Ffmpeg -replace '\\', '/') + "/lib"

Note "[lime] project\Build.xml"
Patch "$Lime\project\Build.xml" "software video player" '()<file name="src/backend/orbis/OrbisVideo\.cpp" />' ('<file name="src/backend/orbis/OrbisVideo.cpp" />{NL}			<file name="src/backend/orbis/OrbisVideoSoft.cpp" />{NL}			<compilerflag value="-I' + $inc + '" /><!-- orbis:ffmpeg -->') "orbis:ffmpeg"

Note "[hxcpp] toolchain\orbis-toolchain.xml"
$libs = '<lib name="' + $lib + '/libavformat.a"/>{NL}  <lib name="' + $lib + '/libavcodec.a"/>{NL}  <lib name="' + $lib + '/libswresample.a"/>{NL}  <lib name="' + $lib + '/libavutil.a"/><!-- orbis:ffmpeg-libs -->{NL}  '
Patch "$Hxcpp\toolchain\orbis-toolchain.xml" "FFmpeg libraries" '()<lib name="-lSceAudioOut"/>' ($libs + '<lib name="-lSceAudioOut"/>') "orbis:ffmpeg-libs"

Note ""
Note "Done. Next: delete the OrbisVideo objects, then build_lime_native.ps1 -Gnm and build_funkin.ps1 -Release -Gnm" Cyan
