param(
    [string]$Misses = ""
)

$ErrorActionPreference = "Stop"

$Root    = "S:\KSOFCC\FridayNative"
$Repo    = "$Root\third_party\graphics\PS4GL_GNM"
$Library = "$Root\shaders"
$Tool    = "$Root\scripts\tools\funkin_shaderc.py"
$Out     = "$Root\build\shaders\cache.bin"
$OrbisGL = "$Root\third_party\graphics\OrbisGL\OrbisGL\Shaders\Shaders.bin"
$LogOut  = "$Root\build\build_shader_cache.log"

New-Item -ItemType Directory -Force -Path "$Root\build", "$Library\misses", "$Library\sources", "$Library\overrides" | Out-Null

function Capture($exe, [string[]]$arguments) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & $exe @arguments 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    return @{ Code = $code; Output = @($output) }
}

Write-Host "[1/3] Checking tools" -ForegroundColor Cyan
$python = $null
foreach ($candidate in @("python", "py")) {
    $cmd = Get-Command $candidate -ErrorAction SilentlyContinue
    if (-not $cmd) { continue }
    $prefix = if ($candidate -eq "py") { @("-3") } else { @() }
    $version = Capture $cmd.Source ($prefix + @("--version"))
    if ($version.Code -eq 0 -and ($version.Output -join " ") -match "Python 3") { $python = $cmd.Source; $pythonArgs = $prefix; break }
}
if (-not $python) { throw "Python 3 not found" }

$llvm = $null
foreach ($dir in @("S:\LLVM19\bin", "S:\LLVM\bin", "C:\Program Files\LLVM\bin", "C:\msys64\ucrt64\bin", "C:\msys64\clang64\bin")) {
    if (-not (Test-Path -LiteralPath "$dir\llc.exe")) {
        if (Test-Path -LiteralPath $dir) { Write-Host "      ${dir}: no llc.exe" -ForegroundColor DarkGray }
        continue
    }
    $targets = Capture "$dir\llc.exe" @("--version")
    $hasAmd = @($targets.Output | Where-Object { $_ -match "amdgcn" }).Count -gt 0
    $version = (($targets.Output | Where-Object { $_ -match "LLVM version" }) -join " ").Trim()
    Write-Host ("      {0}: {1}, AMDGPU {2}" -f $dir, $version, $(if ($hasAmd) { "yes" } else { "no" })) -ForegroundColor DarkGray
    if ($hasAmd -and -not $llvm) { $llvm = $dir }
}
if (-not $llvm) {
    Write-Host ""
    Write-Host "SKIPPED: no LLVM with llc.exe and the AMDGPU target on this PC." -ForegroundColor Yellow
    Write-Host "         Send shader_misses.txt to the chat; the compiled shader_cache.bin goes to /data/FridayNative on the console."
    Write-Host "         build_test.ps1 keeps packaging the OrbisGL cache meanwhile."
    return
}
foreach ($file in @("$Repo\tools\shadersbC.py", $Tool)) {
    if (-not (Test-Path -LiteralPath $file)) { throw "Missing $file" }
}

if ($Misses) {
    if (-not (Test-Path -LiteralPath $Misses)) { throw "Not found: $Misses" }
    $name = "misses_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt"
    Copy-Item -LiteralPath $Misses -Destination "$Library\misses\$name"
    Write-Host "      copied $Misses to shaders\misses\$name" -ForegroundColor DarkGray
}

Write-Host "[2/3] Compiling shaders with $llvm" -ForegroundColor Cyan
$arguments = $pythonArgs + @($Tool, "--repo", $Repo, "--llvm", $llvm, "--library", $Library, "--out", $Out)
if (Test-Path -LiteralPath $OrbisGL) { $arguments += @("--merge", $OrbisGL) }
$result = Capture $python $arguments
$result.Output | Out-File -FilePath $LogOut -Encoding utf8
$result.Output | ForEach-Object { Write-Host "      $_" }

Write-Host "[3/3] Result" -ForegroundColor Cyan
if (-not (Test-Path -LiteralPath $Out)) { throw "cache.bin was not written. Log: $LogOut" }
Write-Host ""
if ($result.Code -eq 0) {
    Write-Host ("OK: {0} ({1:N1} KB)" -f $Out, ((Get-Item -LiteralPath $Out).Length / 1KB)) -ForegroundColor Green
} else {
    Write-Host ("Written with failures: {0}. Failed shaders need an override in shaders\overrides; see {1}" -f $Out, "$Library\build\report.txt") -ForegroundColor Yellow
}
Write-Host "Log: $LogOut"
