# Funkin' Native: puts the overlay\ changes into third_party after a clone. KSOFCC from Roberix Studios
$ErrorActionPreference = "Stop"
$Root    = (Resolve-Path "$PSScriptRoot\..\..").Path
$Overlay = "$Root\overlay"
$Log     = "$Root\build\apply_overlay.log"

New-Item -ItemType Directory -Force -Path "$Root\build" | Out-Null
Set-Content -LiteralPath $Log -Value "" -Encoding utf8

function Write-Log([string]$Message, [string]$Level = "INFO") {
    $line = "[{0}] [{1,-5}] {2}" -f (Get-Date -Format "HH:mm:ss.fff"), $Level, $Message
    $color = switch ($Level) { "ERROR" { "Red" } "WARN" { "Yellow" } "OK" { "Green" } default { "Gray" } }
    Write-Host $line -ForegroundColor $color
    Add-Content -LiteralPath $Log -Value $line -Encoding utf8
}

Set-Location $Root
Write-Log "=== Funkin' Native overlay: apply ==="

$manifest = "$Overlay\submodules.txt"
if (-not (Test-Path -LiteralPath $manifest)) { Write-Log "missing $manifest" "ERROR"; exit 1 }

$old = $ErrorActionPreference
$ErrorActionPreference = "Continue"
& git.exe submodule update --init 2>&1 | ForEach-Object { Write-Log "  $_" }
& git.exe -C third_party/lime submodule update --init --recursive 2>&1 | ForEach-Object { Write-Log "  $_" }

$failed = 0
foreach ($entry in Get-Content -LiteralPath $manifest) {
    if (-not $entry.Trim()) { continue }
    $parts = $entry -split "\|"
    $head = & git.exe -C $parts[0] rev-parse HEAD 2>$null
    if ($head -ne $parts[2]) { Write-Log "$($parts[0]): expected $($parts[2]), got '$head'" "ERROR"; $failed++ }
}
$ErrorActionPreference = $old
if ($failed -gt 0) { Write-Log "$failed librar(ies) not at the right version: nothing was copied" "ERROR"; exit 1 }

foreach ($entry in Get-Content -LiteralPath $manifest) {
    if (-not $entry.Trim()) { continue }
    $path = ($entry -split "\|")[0]
    $source = Join-Path $Overlay ($path -replace "/", "\")
    $target = Join-Path $Root ($path -replace "/", "\")
    if (-not (Test-Path -LiteralPath $target)) { Write-Log "${path}: not checked out" "ERROR"; continue }
    if (-not (Test-Path -LiteralPath $source)) { Write-Log "${path}: no changes"; continue }

    $count = 0
    foreach ($file in Get-ChildItem -LiteralPath $source -Recurse -File -Force) {
        if ($file.Name -eq ".overlay_deleted.txt") { continue }
        $dest = Join-Path $target $file.FullName.Substring($source.Length + 1)
        New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
        Copy-Item -LiteralPath $file.FullName -Destination $dest -Force
        $count++
    }

    $removed = 0
    $deletedList = "$source\.overlay_deleted.txt"
    if (Test-Path -LiteralPath $deletedList) {
        foreach ($file in Get-Content -LiteralPath $deletedList) {
            $dest = Join-Path $target ($file -replace "/", "\")
            if (Test-Path -LiteralPath $dest) { Remove-Item -Force -LiteralPath $dest; $removed++ }
        }
    }
    Write-Log "${path}: $count file(s) copied, $removed removed" "OK"
}

Write-Log "done. Next: scripts\build_ffmpeg.ps1, scripts\build_lime_native.ps1 -Gnm, scripts\build_funkin.ps1 -Release -Gnm" "OK"
