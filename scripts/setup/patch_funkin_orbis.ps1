$ErrorActionPreference = "Stop"

$Root   = "S:\KSOFCC\FridayNative"
$Source = "$Root\third_party\funkin\source"
$Out    = "$Root\build"
$LogOut = "$Out\patch_funkin_orbis.log"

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
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $regex = New-Object System.Text.RegularExpressions.Regex($pattern)
    if (-not $regex.IsMatch($text)) { throw "$label : pattern not found in $path" }
    $text = $regex.Replace($text, $replacement.Replace("{NL}", $nl), 1)
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  $label : applied" Green
}

Note "[funkin] absolute paths under /data/FridayNative (the PS4 has no working directory)" Cyan

PatchRegex "funkin\modding\PolymodHandler.hx" "mods folder" `
    "#else(\s*)'mods'(\s*)#end;" `
    "#elseif orbis // orbis:mods{NL}    '/data/FridayNative/mods'{NL}    #else`$1'mods'`$2#end;" `
    "orbis:mods"

PatchRegex "funkin\util\logging\CrashHandler.hx" "crash log folder" `
    "public static final LOG_FOLDER = 'logs';" `
    "public static final LOG_FOLDER = #if orbis '/data/FridayNative/logs' #else 'logs' #end; // orbis:logs" `
    "orbis:logs"

PatchRegex "funkin\util\logging\AnsiTrace.hx" "trace log file" `
    "(private static final logFilePath:String = )('logs/[^']*');" `
    "`$1#if orbis '/data/FridayNative/' + `$2 #else `$2 #end; // orbis:trace-log" `
    "orbis:trace-log"

PatchRegex "funkin\util\FileUtil.hx" "game directory" `
    "(public static function get_gameDirectory\(\):String\s*\{)" `
    "`$1{NL}    #if orbis return _gameDirectory = '/data/FridayNative/'; #end // orbis:game-dir" `
    "orbis:game-dir"

PatchRegex "funkin\modding\PolymodHandler.hx" "keep running when Polymod fails" `
    "(trace\('An error occurred! Failed when loading mods!'\);)" `
    "`$1{NL}      loadedModList = []; // orbis:mods-null" `
    "orbis:mods-null"

Note ""
Note "[openfl] GPU memory (Piglet has a fixed 512 MB video pool)" Cyan

function PatchFile([string]$path, [string]$label, [string]$pattern, [string]$replacement, [string]$marker) {
    if (-not (Test-Path -LiteralPath $path)) { throw "$label : missing $path" }
    $text = [System.IO.File]::ReadAllText($path)
    if ($text.Contains($marker)) {
        Note "  $label : already applied"
        return
    }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $regex = New-Object System.Text.RegularExpressions.Regex($pattern)
    if (-not $regex.IsMatch($text)) { throw "$label : pattern not found in $path" }
    $text = $regex.Replace($text, $replacement.Replace("{NL}", $nl), 1)
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  $label : applied" Green
}

# BitmapData.dispose() only drops its texture reference; the GL texture stays allocated until the
# garbage collector finalizes it. FunkinMemory disposes whole menus at once, so on the PS4 the video
# pool fills and later uploads fail (sprites that never appear). Free the texture right away instead.
PatchFile "$Root\third_party\openfl\src\openfl\display\BitmapData.hx" "texture freed by BitmapData.dispose" `
    "(public function dispose\(\):Void\s*\{)" `
    "`$1{NL}		#if orbis // orbis:texture-dispose{NL}		if (__texture != null) __texture.dispose();{NL}		#end" `
    "orbis:texture-dispose"

Note ""
Note "[credits] PlayStation 4 port entry" Cyan

# FNF reads credits.json as { entries: [ { header, body: [ { line } ], appendBackers } ] }. With HARDCODED_CREDITS the
# file is baked in at compile time, so this runs before build_funkin.ps1 (and before stage_assets.ps1 for the loose copy).
$creditFiles = @(Get-ChildItem -Path "$Root\third_party\funkin\assets" -Recurse -Filter "credits.json" -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\data\\credits\.json$' })
if ($creditFiles.Count -eq 0) { throw "credits : credits.json not found under $Root\third_party\funkin\assets" }

foreach ($file in $creditFiles) {
    $text = [System.IO.File]::ReadAllText($file.FullName)
    if ($text.Contains("Roberix Studios")) {
        Note "  credits : already applied ($($file.FullName))"
        continue
    }
    $data = $text | ConvertFrom-Json
    if ($null -eq $data.entries) { throw "credits : unexpected format in $($file.FullName)" }

    $port = [pscustomobject]@{
        header = "PlayStation 4 Port"
        body   = @(
            [pscustomobject]@{ line = "KSOFCC (Roberix Studios)" },
            [pscustomobject]@{ line = "Funkin' Native - native port with Haxe, Lime Orbis backend and OpenOrbis" }
        )
    }

    $entries = [System.Collections.ArrayList]@($data.entries)
    $at = [Math]::Min(1, $entries.Count)
    $entries.Insert($at, $port)
    $data.entries = @($entries)

    $json = $data | ConvertTo-Json -Depth 32
    [System.IO.File]::WriteAllText($file.FullName, $json, (New-Object System.Text.UTF8Encoding($false)))
    Note "  credits : applied ($($file.FullName), entry $at)" Green
}

Note ""
Note "Done. Log: $LogOut" Green
