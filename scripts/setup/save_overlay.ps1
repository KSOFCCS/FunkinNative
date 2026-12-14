# Funkin' Native: saves your changes to third_party into overlay\ and registers the submodules. KSOFCC from Roberix Studios
param(
    [int]$MaxFileMB = 5
)

$ErrorActionPreference = "Stop"
$Root    = (Resolve-Path "$PSScriptRoot\..\..").Path
$Overlay = "$Root\overlay"
$Log     = "$Root\build\save_overlay.log"
$Skip    = @(".bak-heap", ".a", ".o", ".obj", ".lib", ".ndll", ".so", ".dll", ".exe", ".elf", ".oelf", ".prx", ".sprx", ".pkg", ".zip", ".pdb", ".log", ".bak")

New-Item -ItemType Directory -Force -Path "$Root\build" | Out-Null
Set-Content -LiteralPath $Log -Value "" -Encoding utf8

function Write-Log([string]$Message, [string]$Level = "INFO") {
    $line = "[{0}] [{1,-5}] {2}" -f (Get-Date -Format "HH:mm:ss.fff"), $Level, $Message
    $color = switch ($Level) { "ERROR" { "Red" } "WARN" { "Yellow" } "OK" { "Green" } default { "Gray" } }
    Write-Host $line -ForegroundColor $color
    Add-Content -LiteralPath $Log -Value $line -Encoding utf8
}

function Invoke-Git([string]$Dir, [string[]]$Arguments) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $out = & git.exe -C $Dir @Arguments 2>$null
    $ErrorActionPreference = $old
    return @($out | Where-Object { $_ -ne $null -and $_ -ne "" })
}

Set-Location $Root
Write-Log "=== Funkin' Native overlay ==="

$links = @(Invoke-Git $Root @("ls-files", "-s") | Where-Object { $_ -match "^160000 " } | ForEach-Object { ($_ -split "\t", 2)[1] })
if ($links.Count -eq 0) { Write-Log "no nested repositories found" "WARN"; exit 0 }

if (Test-Path -LiteralPath $Overlay) { Remove-Item -Recurse -Force -LiteralPath $Overlay }
New-Item -ItemType Directory -Force -Path $Overlay | Out-Null

$manifest = @()
$totalFiles = 0
$totalBytes = 0

foreach ($path in $links) {
    $dir = Join-Path $Root ($path -replace "/", "\")
    if (-not (Test-Path -LiteralPath "$dir\.git")) { Write-Log "${path}: not a git repository, skipped" "WARN"; continue }

    $url = (Invoke-Git $dir @("remote", "get-url", "origin") | Select-Object -First 1)
    if (-not $url) { Write-Log "${path}: no 'origin' remote, skipped" "ERROR"; continue }

    $localOnly = @(Invoke-Git $dir @("rev-list", "--reverse", "HEAD", "--not", "--remotes", "--tags"))
    if ($localOnly.Count -eq 0) {
        $base = Invoke-Git $dir @("rev-parse", "HEAD") | Select-Object -First 1
    } else {
        $base = Invoke-Git $dir @("rev-parse", "$($localOnly[0])^") | Select-Object -First 1
        Write-Log "${path}: $($localOnly.Count) local commit(s), saved as files"
    }

    if (-not $base -or $base.Length -ne 40) { Write-Log "${path}: could not find the base commit, skipped" "ERROR"; continue }

    $changed = @(Invoke-Git $dir @("diff", "--name-only", "--diff-filter=ACMRT", "--ignore-submodules", $base))
    $added   = @(Invoke-Git $dir @("ls-files", "--others", "--exclude-standard"))
    $deleted = @(Invoke-Git $dir @("diff", "--name-only", "--diff-filter=D", "--ignore-submodules", $base))
    $files   = @($changed + $added | Sort-Object -Unique)

    $target = Join-Path $Overlay ($path -replace "/", "\")
    $kept = 0
    foreach ($file in $files) {
        $source = Join-Path $dir ($file -replace "/", "\")
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { continue }
        $item = Get-Item -LiteralPath $source
        if ($Skip -contains $item.Extension.ToLower()) { Write-Log "  ${path}/${file}: build output, skipped" "WARN"; continue }
        if ($item.Length -gt $MaxFileMB * 1MB) { Write-Log ("  ${path}/${file}: {0:N1} MB, skipped" -f ($item.Length / 1MB)) "WARN"; continue }
        $dest = Join-Path $target ($file -replace "/", "\")
        New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
        Copy-Item -LiteralPath $source -Destination $dest
        $kept++
        $totalBytes += $item.Length
    }
    if ($deleted.Count -gt 0) {
        New-Item -ItemType Directory -Force -Path $target | Out-Null
        Set-Content -LiteralPath "$target\.overlay_deleted.txt" -Value $deleted -Encoding utf8
    }
    $totalFiles += $kept

    git.exe config -f .gitmodules "submodule.$path.path" $path
    git.exe config -f .gitmodules "submodule.$path.url" $url
    git.exe config -f .gitmodules "submodule.$path.ignore" all
    git.exe update-index --cacheinfo "160000,$base,$path"

    $manifest += "$path|$url|$base"
    Write-Log ("{0}: {1} file(s), {2} deleted, base {3}, {4}" -f $path, $kept, $deleted.Count, $base.Substring(0, 10), $url) "OK"
}

Set-Content -LiteralPath "$Overlay\submodules.txt" -Value $manifest -Encoding utf8
git.exe add .gitmodules overlay

Write-Log ("overlay: {0} file(s), {1:N1} MB in {2}" -f $totalFiles, ($totalBytes / 1MB), $Overlay) "OK"
Write-Log "next: git status, then commit. Log: $Log"
