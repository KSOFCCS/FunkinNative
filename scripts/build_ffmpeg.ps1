param(
    [string]$Msys = "",
    [string]$OpenOrbis = $(if ($env:OO_PS4_TOOLCHAIN) { $env:OO_PS4_TOOLCHAIN } else { "S:\OpenOrbis\PS4Toolchain" }),
    [string]$Llvm = "S:\LLVM\bin",
    [string]$Version = "7.1.1",
    [switch]$NoAsm
)

$ErrorActionPreference = "Stop"
$Root = "S:\KSOFCC\FridayNative"
$LogDir = "$Root\build\logs"
$Log = "$LogDir\build_ffmpeg.log"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

function ToMsys([string]$path) {
    return ([System.IO.Path]::GetFullPath($path) -replace '\\', '/')
}

if (-not $Msys) {
    $Msys = @("S:\Programas\msys64", "C:\msys64", "D:\msys64") | Where-Object { Test-Path -LiteralPath "$_\usr\bin\bash.exe" } | Select-Object -First 1
    if (-not $Msys) { $Msys = "C:\msys64" }
}
$bash = Join-Path $Msys "usr\bin\bash.exe"
foreach ($item in @(@{ Path = $bash; What = "MSYS2 bash (pass -Msys <folder of msys64>)" },
                    @{ Path = "$OpenOrbis\include"; What = "OpenOrbis toolchain (pass -OpenOrbis)" },
                    @{ Path = "$Llvm\clang.exe"; What = "clang (pass -Llvm <LLVM bin folder>)" },
                    @{ Path = "$Llvm\ld.lld.exe"; What = "ld.lld in the same LLVM folder" })) {
    if (-not (Test-Path -LiteralPath $item.Path)) { Write-Host "not found: $($item.Path) - $($item.What)" -ForegroundColor Red; exit 1 }
}

# bash refuses Windows line endings: make sure the script has LF only
$shPath = "$PSScriptRoot\build_ffmpeg_ps4.sh"
$shText = [System.IO.File]::ReadAllText($shPath)
if ($shText.Contains("`r")) { [System.IO.File]::WriteAllText($shPath, $shText.Replace("`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false))) }
$script = ToMsys $shPath
$env:MSYSTEM = "MSYS"
$env:CHERE_INVOKING = "1"
$env:ROOT = ToMsys $Root
$env:OO = ToMsys $OpenOrbis
$env:LLVM = ToMsys $Llvm
$env:FFMPEG_VERSION = $Version
$env:ASM = $(if ($NoAsm) { "0" } else { "1" })

Write-Host "Building FFmpeg $Version for the PS4 (this takes a few minutes). Log: $Log" -ForegroundColor Cyan
# bash and its tools write progress to stderr; Windows PowerShell would stop on that with "Stop", so relax it here
$ErrorActionPreference = "Continue"
& $bash -lc "bash '$script'" 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $Log
$code = $LASTEXITCODE
$ErrorActionPreference = "Stop"
if ($code -ne 0) {
    Write-Host "FFmpeg build failed (exit $code). Send build\logs\build_ffmpeg.log and build\ffmpeg\ffmpeg-$Version\ffbuild\config.log" -ForegroundColor Red
    exit 1
}
Write-Host "FFmpeg ready in $Root\third_party\ffmpeg\ps4" -ForegroundColor Green
