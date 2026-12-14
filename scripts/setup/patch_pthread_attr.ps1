$ErrorActionPreference = "Stop"
$Root   = "S:\KSOFCC\FridayNative"
$Header = "S:\OpenOrbis\PS4Toolchain\include\bits\alltypes.h"
$Backup = "$Header.funkin.bak"
$Log    = "$Root\build\patch_pthread_attr.log"

New-Item -ItemType Directory -Force -Path "$Root\build" | Out-Null

if (-not (Test-Path $Backup)) { Copy-Item $Header $Backup }

$text = [System.IO.File]::ReadAllText($Header)
$pattern = 'typedef struct \{ unsigned __attr; \} (pthread_(?:mutexattr|condattr|rwlockattr|barrierattr)_t);'
$count = [regex]::Matches($text, $pattern).Count
$new = [regex]::Replace($text, $pattern, 'typedef struct { unsigned long __attr[2]; } $1;')
[System.IO.File]::WriteAllText($Header, $new, (New-Object System.Text.UTF8Encoding($false)))

$check = Select-String -Path $Header -Pattern "pthread_(mutexattr|condattr|rwlockattr|barrierattr)_t;" |
         ForEach-Object { "$($_.LineNumber): $($_.Line.Trim())" }

$haxeOut = "$Root\build\haxe"
if (Test-Path $haxeOut) { Remove-Item -Recurse -Force $haxeOut }

@(
  "typedefs substituidos: $count",
  "backup: $Backup",
  "estado atual:"
) + $check | Out-File -FilePath $Log -Encoding utf8

Get-Content $Log