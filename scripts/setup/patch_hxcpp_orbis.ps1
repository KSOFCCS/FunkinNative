$ErrorActionPreference = "Stop"

$Root   = "S:\KSOFCC\FridayNative"
$Hxcpp  = "$Root\third_party\hxcpp"
$SysCpp = "$Hxcpp\src\hx\libs\std\Sys.cpp"
$Out    = "$Root\build"
$LogOut = "$Out\patch_hxcpp_orbis.log"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
"" | Out-File -FilePath $LogOut -Encoding utf8

function Note($text) {
    Write-Host $text
    $text | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function RunGit([string[]]$arguments, [switch]$AllowFail) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & git.exe -C $Hxcpp @arguments 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    ("> git " + ($arguments -join " ")) | Out-File -FilePath $LogOut -Append -Encoding utf8
    $output | Out-File -FilePath $LogOut -Append -Encoding utf8
    if ($code -ne 0 -and -not $AllowFail) { throw "Failed: git $($arguments -join ' ') (exit code $code). Log: $LogOut" }
    return $output
}

$branch = RunGit @("rev-parse", "--abbrev-ref", "HEAD") | Select-Object -First 1
if ($branch -ne "orbis") { throw "third_party\hxcpp is on branch '$branch', expected 'orbis'" }

$text = [System.IO.File]::ReadAllText($SysCpp)
if ($text -match 'HX_ORBIS') {
    Note "Sys.cpp: Orbis platform name already present"
} else {
    $newline = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $pattern = '(#elif defined\(EPPC\)\s*\r?\n\s*return HX_CSTRING\("EPPC"\);\s*\r?\n)(#else)'
    if (-not ([regex]::IsMatch($text, $pattern))) { throw "Sys.cpp: EPPC branch of _hx_std_sys_string not found" }
    $insert = "#elif defined(HX_ORBIS) || defined(HXCPP_ORBIS)$newline   return HX_CSTRING(`"Orbis`");$newline"
    $text = [regex]::Replace($text, $pattern, '${1}' + $insert + '${2}')
    [System.IO.File]::WriteAllText($SysCpp, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "Sys.cpp: Orbis platform name added to _hx_std_sys_string"
}

$toolchain = "$Hxcpp\toolchain\orbis-toolchain.xml"
if (-not (Test-Path -LiteralPath $toolchain)) { throw "toolchain\orbis-toolchain.xml is missing; run sync_third_party.ps1 first" }

RunGit @("add", "src/hx/libs/std/Sys.cpp", "toolchain/orbis-toolchain.xml") | Out-Null
$staged = @(RunGit @("diff", "--cached", "--name-only") | Where-Object { $_ })
if ($staged.Count -eq 0) {
    Note "nothing new to commit"
} else {
    $identity = @()
    $name = RunGit @("config", "user.name") -AllowFail | Select-Object -First 1
    if (-not $name) { $identity = @("-c", "user.name=Funkin Native", "-c", "user.email=funkin-native@localhost") }
    RunGit ($identity + @("commit", "-m", "Orbis: toolchain and platform name")) | Out-Null
    Note ("committed: " + ($staged -join ", "))
}

$head = RunGit @("log", "-1", "--format=%h %s") | Select-Object -First 1
Note "hxcpp orbis branch HEAD: $head"
RunGit @("diff", "--stat", "0376e9b19af9a4d91f9d9afc131a358467856a10", "HEAD") | ForEach-Object { Note "  $_" }
