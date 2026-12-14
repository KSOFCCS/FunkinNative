# Funkin' Native - KSOFCC from Roberix Studios
# Adds PS4GL_GNM's ps4gl_heap.c to the orbis_gnm build.
# In a gd package the normal malloc heap is small: the game ran out of memory while loading an image
# (hxcpp GlobalAllocator::AllocLarge -> SIGILL). ps4gl_heap.c serves malloc from direct memory instead.
# Only affects builds with -Gnm. Safe to run more than once. Log: build\enable_gnm_heap.log

$ErrorActionPreference = "Stop"

$Root      = "S:\KSOFCC\FridayNative"
$LimeBuild = "$Root\third_party\lime\project\Build.xml"
$Ps4gl     = "$Root\third_party\graphics\PS4GL_GNM"
$LogFile   = "$Root\build\enable_gnm_heap.log"

New-Item -ItemType Directory -Force -Path "$Root\build" | Out-Null
Set-Content -LiteralPath $LogFile -Value "enable_gnm_heap $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

function Log([string]$message, [string]$color = "Gray") {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $message
    Write-Host $line -ForegroundColor $color
    Add-Content -LiteralPath $LogFile -Value $line
}

function Slash([string]$path) { return ($path -replace '\\', '/') }

try {
    if (-not (Test-Path -LiteralPath "$Ps4gl\src\ps4gl_heap.c")) { throw "not found: $Ps4gl\src\ps4gl_heap.c" }

    $text = [IO.File]::ReadAllText($LimeBuild)
    if ($text.Contains("orbis:gnm-heap")) {
        Log "Build.xml already compiles ps4gl_heap.c"
    } elseif (-not $text.Contains("orbis:gnm")) {
        throw "Build.xml has no orbis_gnm option yet: run gnm\enable_gnm_build.ps1 first"
    } else {
        $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }

        # own group: C file, so no -std=c++17 from the ps4gl.cpp group
        $targetAnchor = '<target id="lime" output='
        if (([regex]::Matches($text, [regex]::Escape($targetAnchor))).Count -ne 1) { throw "Build.xml: lime target not found exactly once" }
        $group = "<files id=`"orbis-ps4gl-heap`" dir=`"$(Slash $Ps4gl)`"><!-- orbis:gnm-heap: malloc from direct memory (PS4GL_GNM, MIT) -->" + $nl +
            "`t`t<compilerflag value=`"-I$(Slash "$Ps4gl\include")`" />" + $nl +
            "`t`t<compilerflag value=`"-I$(Slash "$Ps4gl\src")`" />" + $nl +
            "`t`t<file name=`"src/ps4gl_heap.c`" />" + $nl +
            "`t</files>" + $nl + $nl + "`t"
        $text = $text.Replace($targetAnchor, $group + $targetAnchor)

        $use = '<files id="orbis-ps4gl" if="orbis_gnm" /><!-- orbis:gnm -->'
        if (([regex]::Matches($text, [regex]::Escape($use))).Count -ne 1) { throw "Build.xml: orbis-ps4gl target line not found exactly once" }
        $text = $text.Replace($use, $use + $nl + "`t`t<files id=`"orbis-ps4gl-heap`" if=`"orbis_gnm`" /><!-- orbis:gnm-heap -->")

        if (-not (Test-Path -LiteralPath "$LimeBuild.bak-heap")) { Copy-Item -LiteralPath $LimeBuild -Destination "$LimeBuild.bak-heap" }
        [IO.File]::WriteAllText($LimeBuild, $text, (New-Object Text.UTF8Encoding $false))
        Log "Build.xml: orbis_gnm now also compiles ps4gl_heap.c (backup Build.xml.bak-heap)" "Green"
    }

    Log "done. Build with: build_lime_native.ps1 -Gnm, then build_funkin.ps1 -Release -Gnm" "Green"
} catch {
    Log "ERROR: $($_.Exception.Message)" "Red"
    exit 1
}
