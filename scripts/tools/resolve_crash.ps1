param(
    [string]$Elf = "",
    [string]$Crash = ""
)

$ErrorActionPreference = "Stop"

$Root   = "S:\KSOFCC\FridayNative"
$LLVM   = "S:\LLVM\bin"
$Out    = "$Root\build\crash_resolved.txt"

if (-not $Elf) {
    $latest = Get-ChildItem -Path "$Root\build\*_test\*.elf" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $latest) { throw "No test ELF found in build\*_test. Pass -Elf <path>." }
    $Elf = $latest.FullName
}
if (-not $Crash) {
    $Crash = @("$Root\build\crash.log", "$env:USERPROFILE\Downloads\crash.log") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $Crash) { throw "crash.log not found. Copy it to build\crash.log or pass -Crash <path>." }
}

$lines = New-Object System.Collections.Generic.List[string]
function Add($text) { $lines.Add([string]$text); Write-Host $text }

$text = Get-Content -LiteralPath $Crash -Raw
$handlerRuntime = if ($text -match 'handler address \(reference\)\s+([0-9a-fA-F]+)') { [Convert]::ToUInt64($Matches[1], 16) } else { throw "No handler address in $Crash" }

$nm = & "$LLVM\llvm-nm.exe" $Elf 2>$null | Where-Object { $_ -match '\sFunkinCrashHandler$' } | Select-Object -First 1
if (-not $nm) { throw "FunkinCrashHandler not found in $Elf" }
$handlerElf = [Convert]::ToUInt64(($nm -split '\s+')[0], 16)
$base = $handlerRuntime - $handlerElf

Add ("elf:   " + $Elf)
Add ("crash: " + $Crash)
Add ("load base 0x{0:x} (handler runtime 0x{1:x}, in ELF 0x{2:x})" -f $base, $handlerRuntime, $handlerElf)
Add ""

$values = New-Object System.Collections.Generic.List[object]
foreach ($match in [regex]::Matches($text, '(?m)^\s*(stack\[\d+\]|assumed rip|rax|rbx|rcx|rdx|rsi|rdi|r8|r9|r10|r11|r12|r13|r14|r15)\s+([0-9a-fA-F]{6,16})')) {
    $value = [Convert]::ToUInt64($match.Groups[2].Value, 16)
    if ($value -lt $base) { continue }
    $values.Add(@{ Label = $match.Groups[1].Value; Value = $value; Offset = $value - $base })
}

$addresses = $values | ForEach-Object { "0x{0:x}" -f $_.Offset }
$resolved = @()
if ($addresses.Count -gt 0) {
    $resolved = @(& "$LLVM\llvm-addr2line.exe" -f -C -e $Elf @addresses 2>$null)
}

$index = 0
foreach ($entry in $values) {
    $function = if ($index * 2 -lt $resolved.Count) { $resolved[$index * 2] } else { "??" }
    $location = if ($index * 2 + 1 -lt $resolved.Count) { $resolved[$index * 2 + 1] } else { "??" }
    $index++
    if ($function -eq "??" -and $location -match '^\?\?') { continue }
    Add ("{0,-10} 0x{1:x}  ->  {2}  ({3})" -f $entry.Label, $entry.Offset, $function, $location)
}

$lines | Out-File -FilePath $Out -Encoding utf8
Write-Host ""
Write-Host "Saved to $Out" -ForegroundColor Green
