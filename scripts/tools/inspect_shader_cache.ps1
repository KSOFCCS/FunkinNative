param(
    [string]$Cache = "S:\KSOFCC\FridayNative\third_party\graphics\OrbisGL\OrbisGL\Shaders\Shaders.bin"
)

$ErrorActionPreference = "Stop"

$Root    = "S:\KSOFCC\FridayNative"
$OrbisGL = "$Root\third_party\graphics\OrbisGL"
$Out     = "$Root\build"
$Report  = "$Out\shader_cache_manifest.txt"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$lines = New-Object System.Collections.Generic.List[string]
$sha = [System.Security.Cryptography.SHA256]::Create()

function Hex([byte[]]$bytes) { ($bytes | ForEach-Object { $_.ToString("x2") }) -join "" }

function TypeName([int]$type) {
    switch ($type) {
        0x8B31 { return "vertex" }
        0x8B30 { return "fragment" }
        default { return ("0x{0:X4}" -f $type) }
    }
}

$index = @{}
$sources = @(Get-ChildItem -LiteralPath $OrbisGL -Recurse -File -Filter *.glsl -ErrorAction SilentlyContinue)
foreach ($f in $sources) {
    $raw = [System.IO.File]::ReadAllBytes($f.FullName)
    if ($raw.Length -ge 3 -and $raw[0] -eq 0xEF -and $raw[1] -eq 0xBB -and $raw[2] -eq 0xBF) {
        $raw = [byte[]]$raw[3..($raw.Length - 1)]
    }
    $text = [System.Text.Encoding]::UTF8.GetString($raw)
    $lf = $text -replace "`r`n", "`n"
    $variants = [ordered]@{ "as-is" = $text; "lf" = $lf; "crlf" = ($lf -replace "`n", "`r`n") }
    foreach ($k in $variants.Keys) {
        $hash = Hex ($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($variants[$k])))
        if (-not $index.ContainsKey($hash)) {
            $index[$hash] = "{0} ({1})" -f $f.FullName.Substring($OrbisGL.Length + 1), $k
        }
    }
}

$lines.Add("==================================================================")
$lines.Add(" FUNKIN' NATIVE  -  shader cache manifest")
$lines.Add(" cache:   $Cache")
$lines.Add((" sources: {0} .glsl files indexed" -f $sources.Count))
$lines.Add("==================================================================")

$bytes = [System.IO.File]::ReadAllBytes($Cache)
$reader = New-Object System.IO.BinaryReader([System.IO.MemoryStream]::new($bytes))
$count = $reader.ReadInt32()
$lines.Add((" entries: {0}   file size: {1} bytes" -f $count, $bytes.Length))
$lines.Add("")

$matched = 0
for ($i = 0; $i -lt $count; $i++) {
    $type = $reader.ReadInt32()
    $hash = Hex ($reader.ReadBytes(32))
    $length = $reader.ReadInt32()
    $data = $reader.ReadBytes($length)
    $head = Hex ($data[0..([Math]::Min(15, $data.Length - 1))])
    $name = if ($index.ContainsKey($hash)) { $matched++; $index[$hash] } else { "(no source match)" }
    $lines.Add(("[{0,2}] {1,-8} {2,6} bytes  sha {3}  head {4}" -f $i, (TypeName $type), $length, $hash.Substring(0, 16), $head))
    $lines.Add(("       {0}" -f $name))
}

$lines.Add("")
$lines.Add((" matched {0} of {1} entries to a source file" -f $matched, $count))
$lines.Add((" bytes left after the last entry: {0}" -f ($bytes.Length - $reader.BaseStream.Position)))

$lines | Out-File -FilePath $Report -Encoding utf8
Write-Host ("Saved {0}" -f $Report) -ForegroundColor Green
