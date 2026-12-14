$ErrorActionPreference = "Stop"

$Root    = "S:\KSOFCC\FridayNative"
$Funkin  = "$Root\third_party\funkin"
$Repo    = "$Funkin\.haxelib"
$Out     = "$Root\build"
$LogOut  = "$Out\install_funkin_libs.log"

$Skip = @(
    "lime", "openfl", "hxcpp", "hxcpp-debug-server", "hxp", "dox", "hamcrest", "astc-compressor",
    "extension-admob", "extension-agesignals", "extension-androidtools", "extension-haptics",
    "extension-iapcore", "extension-iarcore", "extension-webviewcore",
    "haxeui-core", "haxeui-flixel", "svg", "hxdiscord_rpc", "hxgamemode", "hxvlc", "newgrounds"
)

New-Item -ItemType Directory -Force -Path $Out | Out-Null
"" | Out-File -FilePath $LogOut -Encoding utf8

function Note($text, $color = "Gray") {
    Write-Host $text -ForegroundColor $color
    $text | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function Run([string]$exe, [string[]]$arguments, [string]$where) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    Push-Location $where
    try {
        $output = & $exe @arguments 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
    } finally {
        Pop-Location
        $ErrorActionPreference = $previous
    }
    $output | Out-File -FilePath $LogOut -Append -Encoding utf8
    return @{ Code = $code; Output = $output }
}

if (-not (Test-Path -LiteralPath "$Funkin\hmm.json")) { throw "Missing $Funkin\hmm.json" }
if (-not (Test-Path -LiteralPath $Repo)) { throw "Missing local haxelib repository $Repo" }
$deps = (Get-Content -LiteralPath "$Funkin\hmm.json" -Raw | ConvertFrom-Json).dependencies

Note "Funkin' libraries for the PS4 build (from hmm.json)" Cyan
$installed = 0; $kept = 0; $skipped = 0
foreach ($dep in $deps) {
    if ($Skip -contains $dep.name) { $skipped++; continue }
    $folder = "$Repo\" + ($dep.name -replace '\.', ',')
    New-Item -ItemType Directory -Force -Path $folder | Out-Null

    if ($dep.type -eq "git") {
        $git = "$folder\git"
        $head = ""
        if (Test-Path -LiteralPath "$git\.git") {
            $head = ((Run "git" @("rev-parse", "HEAD") $git).Output | Select-Object -First 1)
        }
        if ($head -eq $dep.ref) {
            Note ("  {0,-16} git {1}  already present" -f $dep.name, $dep.ref.Substring(0, 8))
            $kept++
        } else {
            if (-not (Test-Path -LiteralPath "$git\.git")) {
                if (Test-Path -LiteralPath $git) { Remove-Item -LiteralPath $git -Recurse -Force }
                $r = Run "git" @("clone", "--quiet", $dep.url, $git) $folder
                if ($r.Code -ne 0) { throw "git clone failed for $($dep.name) ($($dep.url)). Log: $LogOut" }
            } else {
                $r = Run "git" @("fetch", "--quiet", "origin") $git
                if ($r.Code -ne 0) { throw "git fetch failed for $($dep.name). Log: $LogOut" }
            }
            $r = Run "git" @("checkout", "--quiet", $dep.ref) $git
            if ($r.Code -ne 0) { throw "git checkout $($dep.ref) failed for $($dep.name). Log: $LogOut" }
            $r = Run "git" @("submodule", "update", "--init", "--recursive", "--quiet") $git
            Note ("  {0,-16} git {1}  installed" -f $dep.name, $dep.ref.Substring(0, 8)) Green
            $installed++
        }
        Set-Content -LiteralPath "$folder\.current" -Value "git" -NoNewline -Encoding ascii
        if ($dep.dir) {
            Note ("  {0,-16} class path inside git\{1}" -f "", $dep.dir) DarkGray
        }
    } elseif ($dep.type -eq "haxelib") {
        $versionFolder = "$folder\" + ($dep.version -replace '\.', ',')
        if (Test-Path -LiteralPath "$versionFolder\haxelib.json") {
            Note ("  {0,-16} {1}  already present" -f $dep.name, $dep.version)
            $kept++
        } else {
            $r = Run "haxelib" @("install", $dep.name, $dep.version, "--always", "--quiet") $Funkin
            if (-not (Test-Path -LiteralPath "$versionFolder\haxelib.json")) {
                throw "haxelib install $($dep.name) $($dep.version) failed. Log: $LogOut"
            }
            if ($r.Code -ne 0) {
                Note ("  {0,-16} {1}  installed (haxelib exited with {2}: {3})" -f $dep.name, $dep.version, $r.Code, (($r.Output | Where-Object { $_ -match 'Error' }) -join ' ')) Yellow
            } else {
                Note ("  {0,-16} {1}  installed" -f $dep.name, $dep.version) Green
            }
            $installed++
        }
        Set-Content -LiteralPath "$folder\.current" -Value ($dep.version -replace '\.', ',') -NoNewline -Encoding ascii
    }
}

Note ""
Note ("Done: {0} installed, {1} already present, {2} not needed on PS4" -f $installed, $kept, $skipped) Green
Note "Log: $LogOut" DarkGray
