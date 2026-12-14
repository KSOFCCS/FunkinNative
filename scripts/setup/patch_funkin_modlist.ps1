$ErrorActionPreference = "Stop"

$Root   = "S:\KSOFCC\FridayNative"
$Source = "$Root\third_party\funkin\source"
$Out    = "$Root\build"
$LogOut = "$Out\patch_funkin_modlist.log"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
"" | Out-File -FilePath $LogOut -Encoding utf8

function Note($text, $color = "Gray") {
    Write-Host $text -ForegroundColor $color
    $text | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function PatchRegex([string]$file, [string]$label, [string]$pattern, [string]$replacement, [string]$marker) {
    $path = Join-Path $Source $file
    if (-not (Test-Path -LiteralPath $path)) { throw "$label : missing $path" }
    $text = [System.IO.File]::ReadAllText($path)
    if ($text.Contains($marker)) {
        Note "  $label : already applied"
        return
    }
    $regex = New-Object System.Text.RegularExpressions.Regex($pattern)
    if (-not $regex.IsMatch($text)) { throw "$label : pattern not found in $path" }
    $text = $regex.Replace($text, $replacement, 1)
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  $label : applied" Green
}

$load    = "funkin\.modding\.PolymodHandler\.loadAllMods\(\);"
$replace = "#if orbis funkin.modding.PolymodHandler.loadModsByDir(NativeMods.enabledDirs()); #else funkin.modding.PolymodHandler.loadAllMods(); #end // orbis:mod-list"

Note "[funkin] mod list from the Funkin' Native menu" Cyan
PatchRegex "Main.hx" "startup mod loading" $load $replace "orbis:mod-list"
PatchRegex "funkin\modding\PolymodHandler.hx" "asset reload mod loading" $load $replace "orbis:mod-list"

Note ""
Note "Done. Log: $LogOut" Green
