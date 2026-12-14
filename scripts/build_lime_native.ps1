param(
    [switch]$Gnm
)

$ErrorActionPreference = "Stop"
$gnmArgs = @()
if ($Gnm) { $gnmArgs = @("-Dorbis_gnm"); Write-Host "GPU: PS4GL_GNM (gd)" -ForegroundColor Cyan } else { Write-Host "GPU: Piglet (gde)" -ForegroundColor Cyan }


$Root   = "S:\KSOFCC\FridayNative"
$Lime   = "$Root\third_party\lime"
$Out    = "$Root\build"
$LogOut = "$Out\build_lime_native.log"
$Errors = "$Out\build_lime_native_errors.txt"
$Lib    = "$Lime\ndll\Orbis\liblime.a"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
"" | Out-File -FilePath $LogOut -Encoding utf8

Write-Host "[1/2] Compiling Lime native code for Orbis (static library)" -ForegroundColor Cyan
$before = if (Test-Path -LiteralPath $Lib) { (Get-Item -LiteralPath $Lib).LastWriteTime } else { [DateTime]::MinValue }
$start = Get-Date
Push-Location "$Lime\project"
try {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & haxelib run hxcpp Build.xml -Dorbis -Dtoolchain=orbis -Dstatic_link -DHXCPP_M64 -DBINDIR=Orbis @gnmArgs 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
} finally {
    Pop-Location
}
$output | Out-File -FilePath $LogOut -Append -Encoding utf8
$minutes = [Math]::Round(((Get-Date) - $start).TotalMinutes, 1)

$clean = @($output | ForEach-Object { $_ -replace '\x1b\[[0-9;]*m', '' } | Where-Object { $_ -notmatch '^\s*- \[' })
$errorLines = @($clean | Where-Object { $_ -match 'error:|fatal error|undefined symbol|undefined reference|muito longa|too long|is not recognized|reconhecido' } | Select-Object -Unique)
$errorLines | Out-File -FilePath $Errors -Encoding utf8

Write-Host "[2/2] Checking liblime.a" -ForegroundColor Cyan
$after = if (Test-Path -LiteralPath $Lib) { (Get-Item -LiteralPath $Lib).LastWriteTime } else { [DateTime]::MinValue }

Write-Host ""
if ($code -ne 0) {
    Write-Host ("Build failed (exit code {0}) after {1} min" -f $code, $minutes) -ForegroundColor Yellow
    if ($errorLines.Count -gt 0) {
        $errorLines | Select-Object -First 25 | ForEach-Object { Write-Host $_ }
    } else {
        $clean | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
    }
    Write-Host "Log:    $LogOut"
    Write-Host "Errors: $Errors"
    throw "build_lime_native failed"
}
if ($after -le $before) {
    $newest = Get-ChildItem -LiteralPath "$Lime\project\src", "$Lime\project\include" -Recurse -File |
        Where-Object { $_.Extension -in ".cpp", ".c", ".h", ".hpp", ".mm" } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $buildXml = Get-Item -LiteralPath "$Lime\project\Build.xml"
    if ($newest -and $after -gt $newest.LastWriteTime -and $after -gt $buildXml.LastWriteTime) {
        Write-Host ("Up to date: {0} ({1}) is newer than every source file (newest: {2}, {3})" -f $Lib, $after, $newest.Name, $newest.LastWriteTime) -ForegroundColor Green
        Write-Host "Log: $LogOut"
        return
    }
    Write-Host "hxcpp finished but liblime.a was not rewritten ($after)." -ForegroundColor Yellow
    $clean | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
    throw "build_lime_native produced no new liblime.a"
}

Write-Host ("OK: {0} ({1:N1} MB, {2}) in {3} min" -f $Lib, ((Get-Item -LiteralPath $Lib).Length / 1MB), $after, $minutes) -ForegroundColor Green
Write-Host "Log: $LogOut"
