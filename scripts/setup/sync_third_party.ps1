param(
    [switch]$NoLink
)

$ErrorActionPreference = "Stop"

$Root        = "S:\KSOFCC\FridayNative"
$Third       = "$Root\third_party"
$Funkin      = "$Third\funkin"
$Old         = "$Third\_old"
$GlobalHxcpp = "S:\Programas\HaxeToolkit\haxe\lib\hxcpp\4,3,2"
$OO          = "S:\OpenOrbis\PS4Toolchain"
$Out         = "$Root\build"
$LogOut      = "$Out\sync_third_party.log"
$DiffOut     = "$Out\hxcpp_orbis_diff.txt"
$Libraries   = @("hxcpp", "lime", "openfl")
$Branch      = "orbis"

$env:GIT_TERMINAL_PROMPT = "0"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
"" | Out-File -FilePath $LogOut -Encoding utf8

function Step($text) {
    Write-Host $text -ForegroundColor Cyan
    $text | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function Note($text) {
    Write-Host "      $text" -ForegroundColor DarkGray
    "      $text" | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function Run($exe, [string[]]$arguments, [switch]$AllowFail) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & $exe @arguments 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    ("> $exe " + ($arguments -join " ")) | Out-File -FilePath $LogOut -Append -Encoding utf8
    $output | Out-File -FilePath $LogOut -Append -Encoding utf8
    if ($code -ne 0 -and -not $AllowFail) {
        Write-Host ""
        $output | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
        throw "Failed: $exe $($arguments -join ' ') (exit code $code). Full log: $LogOut"
    }
    return $output
}

function NormalUrl([string]$url) {
    if (-not $url) { return "" }
    return ($url.Trim().ToLower() -replace '\.git$', '').TrimEnd('/')
}

$hmm = (Get-Content -LiteralPath "$Funkin\hmm.json" -Raw | ConvertFrom-Json).dependencies
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"

foreach ($name in $Libraries) {
    $dep = $hmm | Where-Object { $_.name -eq $name } | Select-Object -First 1
    if (-not $dep -or $dep.type -ne "git") { throw "$name is not a git dependency in hmm.json" }
    $dir = "$Third\$name"
    Step "[$name] $($dep.url) @ $($dep.ref)"

    $reuse = $false
    if (Test-Path -LiteralPath "$dir\.git") {
        $origin = Run "git" @("-C", $dir, "config", "--get", "remote.origin.url") -AllowFail | Select-Object -First 1
        $dirty = @(Run "git" @("-C", $dir, "status", "--porcelain", "--ignore-submodules=all") -AllowFail | Where-Object { $_ })
        $reuse = (NormalUrl $origin) -eq (NormalUrl $dep.url) -and $dirty.Count -eq 0
        Note "existing checkout: origin $origin, $($dirty.Count) changed files, reuse $reuse"
    }

    if ((Test-Path -LiteralPath $dir) -and -not $reuse) {
        New-Item -ItemType Directory -Force -Path $Old | Out-Null
        $target = "$Old\$name-$stamp"
        Move-Item -LiteralPath $dir -Destination $target
        Note "old copy moved to $target"
    }

    if (-not (Test-Path -LiteralPath $dir)) {
        Run "git" @("clone", $dep.url, $dir) | Out-Null
        Note "cloned"
    } else {
        Run "git" @("-C", $dir, "fetch", "origin", "--tags") | Out-Null
    }

    $has = Run "git" @("-C", $dir, "cat-file", "-e", "$($dep.ref)^{commit}") -AllowFail
    if ($LASTEXITCODE -ne 0) {
        Run "git" @("-C", $dir, "fetch", "origin", $dep.ref) | Out-Null
    }

    $branches = @(Run "git" @("-C", $dir, "branch", "--list", $Branch) | Where-Object { $_ })
    if ($branches.Count -eq 0) {
        Run "git" @("-C", $dir, "checkout", "-B", $Branch, $dep.ref) | Out-Null
        Note "branch $Branch created at $($dep.ref)"
    } else {
        Run "git" @("-C", $dir, "checkout", $Branch) | Out-Null
        $base = Run "git" @("-C", $dir, "merge-base", $Branch, $dep.ref) -AllowFail | Select-Object -First 1
        Note "branch $Branch already exists, merge-base with pinned ref: $base"
    }

    Note "updating submodules, two levels deep (git progress below)"
    & git -C $dir submodule update --init --jobs 4 --progress
    if ($LASTEXITCODE -ne 0) { throw "Failed: git submodule update in $dir (exit code $LASTEXITCODE)" }
    & git -C $dir submodule foreach --quiet "git submodule update --init --jobs 4 --progress"
    if ($LASTEXITCODE -ne 0) { throw "Failed: nested submodule update in $dir (exit code $LASTEXITCODE)" }
    $head = Run "git" @("-C", $dir, "log", "-1", "--format=%h %cs %s") | Select-Object -First 1
    $subs = @(Run "git" @("-C", $dir, "submodule", "status") -AllowFail | Where-Object { $_ })
    Note "HEAD $head"
    Note "$($subs.Count) submodules"
}

Step "[lime] bundled C libraries"
foreach ($d in Get-ChildItem -LiteralPath "$Third\lime\project\lib" -Directory) {
    $n = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -ErrorAction SilentlyContinue).Count
    Note ("{0,-28} {1} files" -f $d.Name, $n)
}

Step "[hxcpp] build tool"
if (-not (Test-Path -LiteralPath "$Third\hxcpp\hxcpp.n")) {
    Push-Location "$Third\hxcpp\tools\hxcpp"
    try {
        Run "haxe" @("compile.hxml") | Out-Null
    } finally {
        Pop-Location
    }
}
Note $(if (Test-Path -LiteralPath "$Third\hxcpp\hxcpp.n") { "hxcpp.n present" } else { "hxcpp.n missing" })

Step "[hxcpp] Orbis files from the global hxcpp"
Copy-Item -LiteralPath "$GlobalHxcpp\toolchain\orbis-toolchain.xml" -Destination "$Third\hxcpp\toolchain\orbis-toolchain.xml" -Force
Note "toolchain\orbis-toolchain.xml copied"

$diff = New-Object System.Collections.Generic.List[string]
$diff.Add("Global hxcpp files that mention orbis, compared with the FunkinCrew fork.")
$diff.Add("Left: fork ($Third\hxcpp)  Right: global ($GlobalHxcpp)")
$roots = @("src", "include", "toolchain", "build-tool", "project")
$orbisFiles = @()
foreach ($r in $roots) {
    $path = Join-Path $GlobalHxcpp $r
    if (-not (Test-Path -LiteralPath $path)) { continue }
    $orbisFiles += @(Get-ChildItem -LiteralPath $path -Recurse -File -ErrorAction SilentlyContinue |
                     Select-String -Pattern 'orbis|ORBIS' -List -ErrorAction SilentlyContinue |
                     ForEach-Object { $_.Path })
}
foreach ($file in ($orbisFiles | Sort-Object -Unique)) {
    $rel = $file.Substring($GlobalHxcpp.Length + 1)
    $fork = Join-Path "$Third\hxcpp" $rel
    $diff.Add("")
    $diff.Add("===== $rel")
    if (-not (Test-Path -LiteralPath $fork)) {
        $diff.Add("(not in the fork)")
        continue
    }
    $result = Run "git" @("diff", "--no-index", "--no-color", "-U3", $fork, $file) -AllowFail
    if ($result) { $result | ForEach-Object { $diff.Add($_) } } else { $diff.Add("(identical)") }
}
$diff.Add("")
$diff.Add("===== xlocale.h locations")
foreach ($place in @($GlobalHxcpp, $OO)) {
    Get-ChildItem -LiteralPath $place -Recurse -File -Filter "xlocale.h" -ErrorAction SilentlyContinue |
        ForEach-Object { $diff.Add($_.FullName + "  (" + $_.Length + " bytes)") }
}
$diff | Out-File -FilePath $DiffOut -Encoding utf8
Note "orbis diff written to $DiffOut ($($orbisFiles.Count) files)"

if ($NoLink) {
    Step "[haxelib] skipped (-NoLink)"
} else {
    Step "[haxelib] point FNF (funkin\.haxelib) and the global repo to third_party"
    Push-Location $Funkin
    try {
        foreach ($name in $Libraries) {
            Run "haxelib" @("dev", $name, "$Third\$name") | Out-Null
        }
        foreach ($name in $Libraries) {
            $path = Run "haxelib" @("libpath", $name) -AllowFail | Select-Object -Last 1
            Note "funkin   $name -> $path"
        }
    } finally {
        Pop-Location
    }
    Push-Location $Root
    try {
        Run "haxelib" @("dev", "hxcpp", "$Third\hxcpp") | Out-Null
        $path = Run "haxelib" @("libpath", "hxcpp") -AllowFail | Select-Object -Last 1
        Note "global   hxcpp -> $path"
    } finally {
        Pop-Location
    }
}

if (Test-Path -LiteralPath "$Out\haxe") {
    Remove-Item -Recurse -Force -LiteralPath "$Out\haxe"
    Step "[build] build\haxe removed, next Haxe build starts clean"
}

Write-Host ""
Write-Host "OK. Log: $LogOut" -ForegroundColor Green
Write-Host "Orbis diff: $DiffOut" -ForegroundColor Green