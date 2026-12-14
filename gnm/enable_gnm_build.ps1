# Funkin' Native - KSOFCC from Roberix Studios
# Adds the PS4GL_GNM build option (gd package, no Piglet). The Piglet build (gde) keeps working as before.
#
# Put this script next to OrbisGpu.cpp and OrbisGlStubs.cpp (as downloaded) and run it once:
#   1. copies OrbisGpu.cpp and OrbisGlStubs.cpp into the Lime Orbis backend
#   2. Lime Build.xml: with -Dorbis_gnm, compiles PS4GL_GNM's ps4gl.cpp and the stubs, defines LIME_ORBIS_GNM
#   3. hxcpp orbis-toolchain.xml: with orbis_gnm, links libSceGnmDriver instead of Piglet
#   4. build_lime_native.ps1 and build_funkin.ps1: new -Gnm switch (build_funkin -Gnm also sets CATEGORY gd)
# Every changed file gets a .bak copy first. Safe to run more than once. Log: build\enable_gnm_build.log
#
# Afterwards:
#   GNM (gd):   build_lime_native.ps1 -Gnm   then   build_funkin.ps1 -Release -Gnm
#   Piglet:     build_lime_native.ps1        then   build_funkin.ps1 -Release
# Both write the same liblime.a, so always build the two with the same choice.

$ErrorActionPreference = "Stop"

$Root      = "S:\KSOFCC\FridayNative"
$Here      = $PSScriptRoot
$Backend   = "$Root\third_party\lime\project\src\backend\orbis"
$LimeBuild = "$Root\third_party\lime\project\Build.xml"
$Toolchain = "$Root\third_party\hxcpp\toolchain\orbis-toolchain.xml"
$Ps4gl     = "$Root\third_party\graphics\PS4GL_GNM"
$LogFile   = "$Root\build\enable_gnm_build.log"

New-Item -ItemType Directory -Force -Path "$Root\build" | Out-Null
Set-Content -LiteralPath $LogFile -Value "enable_gnm_build $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

function Log([string]$message, [string]$color = "Gray") {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $message
    Write-Host $line -ForegroundColor $color
    Add-Content -LiteralPath $LogFile -Value $line
}

function Slash([string]$path) { return ($path -replace '\\', '/') }

function Read-Text([string]$path) { return [IO.File]::ReadAllText($path) }

function Write-Text([string]$path, [string]$text) {
    if (-not (Test-Path -LiteralPath "$path.bak")) { Copy-Item -LiteralPath $path -Destination "$path.bak" }
    [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding $false))
}

function Newline([string]$text) { if ($text.Contains("`r`n")) { return "`r`n" } else { return "`n" } }

function Find-Script([string]$name) {
    $found = Get-ChildItem -LiteralPath $Root -Recurse -Filter $name -File |
        Where-Object { $_.FullName -notmatch '\\(build|third_party)\\' } | Select-Object -First 1
    if (-not $found) { throw "$name not found under $Root" }
    return $found.FullName
}

try {
    foreach ($path in @($Backend, $LimeBuild, $Toolchain, "$Ps4gl\src\ps4gl.cpp", "$Ps4gl\include\ps4gl.h")) {
        if (-not (Test-Path -LiteralPath $path)) { throw "not found: $path" }
    }

    # 1. backend sources
    foreach ($name in @("OrbisGpu.cpp", "OrbisGlStubs.cpp")) {
        $source = Join-Path $Here $name
        if (-not (Test-Path -LiteralPath $source)) { throw "$name must be next to this script ($Here)" }
        $target = Join-Path $Backend $name
        if ((Test-Path -LiteralPath $target) -and -not (Test-Path -LiteralPath "$target.bak")) { Copy-Item -LiteralPath $target -Destination "$target.bak" }
        Copy-Item -LiteralPath $source -Destination $target -Force
        Log "copied $name to the Orbis backend" "Green"
    }

    # 2. Lime Build.xml
    $text = Read-Text $LimeBuild
    if ($text.Contains("orbis:gnm")) {
        Log "Build.xml already has the orbis_gnm option"
    } else {
        $nl = Newline $text
        $include = Slash "$Ps4gl\include"
        $src = Slash "$Ps4gl\src"

        $anchor = '<file name="src/backend/orbis/OrbisWindow.cpp" />'
        if (([regex]::Matches($text, [regex]::Escape($anchor))).Count -ne 1) { throw "Build.xml: OrbisWindow.cpp line not found exactly once" }
        $backendSection = $anchor + $nl +
            "`t`t`t<section if=`"orbis_gnm`"><!-- orbis:gnm -->" + $nl +
            "`t`t`t`t<compilerflag value=`"-DLIME_ORBIS_GNM`" />" + $nl +
            "`t`t`t`t<compilerflag value=`"-I$include`" />" + $nl +
            "`t`t`t`t<file name=`"src/backend/orbis/OrbisGlStubs.cpp`" />" + $nl +
            "`t`t`t</section>"
        $text = $text.Replace($anchor, $backendSection)

        # the lime target line itself (the default target also has a short <target id="lime" /> reference)
        $targetAnchor = '<target id="lime" output='
        if (([regex]::Matches($text, [regex]::Escape($targetAnchor))).Count -ne 1) { throw "Build.xml: lime target not found exactly once" }
        $group = "<files id=`"orbis-ps4gl`" dir=`"$(Slash $Ps4gl)`"><!-- orbis:gnm: PS4GL_GNM driver (MIT) -->" + $nl +
            "`t`t<compilerflag value=`"-std=c++17`" />" + $nl +
            "`t`t<compilerflag value=`"-I$include`" />" + $nl +
            "`t`t<compilerflag value=`"-I$src`" />" + $nl +
            "`t`t<file name=`"src/ps4gl.cpp`" />" + $nl +
            "`t</files>" + $nl + $nl + "`t"
        $text = $text.Replace($targetAnchor, $group + $targetAnchor)

        $filesAnchor = '<files id="lime" />'
        if (([regex]::Matches($text, [regex]::Escape($filesAnchor))).Count -ne 1) { throw "Build.xml: '<files id=`"lime`" />' not found exactly once" }
        $text = $text.Replace($filesAnchor, $filesAnchor + $nl + "`t`t<files id=`"orbis-ps4gl`" if=`"orbis_gnm`" /><!-- orbis:gnm -->")

        Write-Text $LimeBuild $text
        Log "Build.xml: orbis_gnm compiles ps4gl.cpp and OrbisGlStubs.cpp" "Green"
    }

    # 3. hxcpp toolchain: Piglet library only without orbis_gnm, GNM driver with it
    $text = Read-Text $Toolchain
    if ($text.Contains("orbis:gnm")) {
        Log "orbis-toolchain.xml already has the orbis_gnm libraries"
    } else {
        $nl = Newline $text
        $piglet = '<lib name="-lScePigletv2VSH"/>'
        if (([regex]::Matches($text, [regex]::Escape($piglet))).Count -ne 1) { throw "orbis-toolchain.xml: Piglet lib line not found exactly once" }
        $text = $text.Replace($piglet, '<lib name="-lScePigletv2VSH" unless="orbis_gnm"/>' + $nl +
            '  <lib name="-lSceGnmDriver" if="orbis_gnm"/>' + $nl +
            '  <lib name="-lSceSysmodule" if="orbis_gnm"/>' + $nl +
            '  <!-- orbis:gnm -->')
        Write-Text $Toolchain $text
        Log "orbis-toolchain.xml: orbis_gnm links libSceGnmDriver instead of Piglet (the next game build recompiles everything once)" "Green"
    }

    # 4a. build_lime_native.ps1
    $path = Find-Script "build_lime_native.ps1"
    $text = Read-Text $path
    if ($text.Contains('$Gnm')) {
        Log "build_lime_native.ps1 already has -Gnm"
    } else {
        $nl = Newline $text
        $call = '-DBINDIR=Orbis 2>&1'
        if (([regex]::Matches($text, [regex]::Escape($call))).Count -ne 1) { throw "build_lime_native.ps1: hxcpp call not found exactly once" }
        $text = $text.Replace($call, '-DBINDIR=Orbis @gnmArgs 2>&1')
        $header = "param(" + $nl +
            "    # -Gnm: GPU through PS4GL_GNM for a gd package (build_funkin.ps1 must use -Gnm too)" + $nl +
            "    [switch]`$Gnm" + $nl + ")" + $nl + $nl
        $setup = $nl + "`$gnmArgs = @()" + $nl +
            "if (`$Gnm) { `$gnmArgs = @(`"-Dorbis_gnm`"); Write-Host `"GPU: PS4GL_GNM (gd)`" -ForegroundColor Cyan } else { Write-Host `"GPU: Piglet (gde)`" -ForegroundColor Cyan }" + $nl
        $first = '$ErrorActionPreference = "Stop"'
        $index = $text.IndexOf($first)
        if ($index -lt 0) { throw "build_lime_native.ps1: ErrorActionPreference line not found" }
        $text = $header + $text.Insert($index + $first.Length, $setup)
        Write-Text $path $text
        Log "build_lime_native.ps1: -Gnm switch added" "Green"
    }

    # 4b. build_funkin.ps1
    $path = Find-Script "build_funkin.ps1"
    $text = Read-Text $path
    if ($text.Contains('$Gnm')) {
        Log "build_funkin.ps1 already has -Gnm"
    } else {
        $nl = Newline $text
        $param = '[string]$Category = "gde"'
        if (([regex]::Matches($text, [regex]::Escape($param))).Count -ne 1) { throw "build_funkin.ps1: Category parameter not found exactly once" }
        $text = $text.Replace($param, $param + "," + $nl +
            "    # -Gnm: GPU through PS4GL_GNM, package CATEGORY gd (build_lime_native.ps1 must use -Gnm too)" + $nl +
            "    [switch]`$Gnm")

        $first = '$ErrorActionPreference = "Stop"'
        $index = $text.IndexOf($first)
        if ($index -lt 0) { throw "build_funkin.ps1: ErrorActionPreference line not found" }
        $text = $text.Insert($index + $first.Length, $nl + "if (`$Gnm) { `$Category = `"gd`" }")

        $cpp = '$lines += ("-cpp " + (Slash $Cpp))'
        if (([regex]::Matches($text, [regex]::Escape($cpp))).Count -ne 1) { throw "build_funkin.ps1: -cpp line not found exactly once" }
        $text = $text.Replace($cpp, "if (`$Gnm) { `$lines += `"-D orbis_gnm`" }" + $nl + $cpp)

        Write-Text $path $text
        Log "build_funkin.ps1: -Gnm switch added (CATEGORY gd, links the GNM driver)" "Green"
    }

    Log "done. Build with: build_lime_native.ps1 -Gnm, then build_funkin.ps1 -Release -Gnm" "Green"
} catch {
    Log "ERROR: $($_.Exception.Message)" "Red"
    exit 1
}
