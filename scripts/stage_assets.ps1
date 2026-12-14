param(
    [string]$Out = "",
    # funkin.assets checkout (the folder that holds preload, shared, week1 ...). Default: the project's submodule.
    [string]$AssetsSource = "",
    # folder for stage_assets.log. Default: the project's build folder, or the parent of -Out when -Out is given.
    [string]$LogDir = "",
    # images with at least this many pixels get a .lzi copy (LZ4, decoded several times faster than PNG on the PS4)
    [int]$PackMinPixels = 262144,
    # packed images larger than this are stored halved. 8192 is the PS4GL_GNM texture limit; 4096 was the Piglet
    # (gde) limit and made 8192-wide atlases (gfTankmen, BOYFRIEND, ...) blurry
    [int]$PackMaxSize = 8192,
    [switch]$NoPack
)

$ErrorActionPreference = "Stop"

$Root    = "S:\KSOFCC\FridayNative"
$Funkin  = "$Root\third_party\funkin"
$Source  = if ($AssetsSource) { (Resolve-Path -LiteralPath $AssetsSource).Path } else { "$Funkin\assets" }
if ($AssetsSource) { $Funkin = Split-Path -Parent $Source }
$Build   = if ($LogDir) { $LogDir } elseif ($Out) { Split-Path -Parent ([System.IO.Path]::GetFullPath($Out)) } else { "$Root\build" }
if (-not $Out) { $Out = "$Build\data\FridayNative" }
$Out     = [System.IO.Path]::GetFullPath($Out)
$Assets  = "$Out\assets"
$LogOut  = "$Build\stage_assets.log"
$ExcludeFiles = @("*.mp3", "*.md", "*.hash", "*.webm", "thumbs.db", "desktop.ini", ".*", "*.lzi", "*.ps4.mp4")
$ExcludeDirs  = @(".*", "cvs")

$Libraries = @(
    @{ Source = "preload";  Target = "";         Skip = @("data\ui\animation-editor", "data\ui\chart-editor", "data\ui\stage-editor") },
    @{ Source = "fonts";    Target = "fonts";    Skip = @() },
    @{ Source = "songs";    Target = "songs";    Skip = @() },
    @{ Source = "shared";   Target = "shared";   Skip = @() },
    @{ Source = "tutorial"; Target = "tutorial"; Skip = @() },
    @{ Source = "week1";    Target = "week1";    Skip = @() },
    @{ Source = "week2";    Target = "week2";    Skip = @() },
    @{ Source = "week3";    Target = "week3";    Skip = @() },
    @{ Source = "week4";    Target = "week4";    Skip = @() },
    @{ Source = "week5";    Target = "week5";    Skip = @() },
    @{ Source = "week6";    Target = "week6";    Skip = @() },
    @{ Source = "week7";    Target = "week7";    Skip = @() },
    @{ Source = "weekend1"; Target = "weekend1"; Skip = @() },
    @{ Source = "sserafim"; Target = "sserafim"; Skip = @() },
    @{ Source = "videos";   Target = "videos";   Skip = @(); Optional = $true }
)

function Step($text) {
    Write-Host $text -ForegroundColor Cyan
    $text | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function Note($text) {
    Write-Host "      $text" -ForegroundColor DarkGray
    "      $text" | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function Mirror([string]$from, [string]$to, [string[]]$skipDirs) {
    $arguments = @($from, $to, "/MIR", "/R:1", "/W:1", "/NFL", "/NDL", "/NP", "/NJH", "/XF") + $ExcludeFiles +
                 @("/XD") + $ExcludeDirs + $skipDirs + @("/LOG+:$LogOut")
    & robocopy @arguments | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $from (exit code $LASTEXITCODE). Full log: $LogOut" }
}

function Size([string]$path) {
    $sum = (Get-ChildItem -LiteralPath $path -Recurse -File -Force | Measure-Object -Property Length -Sum)
    return @{ Files = $sum.Count; Bytes = [int64]$sum.Sum }
}

New-Item -ItemType Directory -Force -Path $Build | Out-Null
"" | Out-File -FilePath $LogOut -Encoding utf8

Step "[1/4] Checking the Funkin' asset tree"
if (-not (Test-Path -LiteralPath "$Source\preload\data")) {
    throw "Asset tree not found at $Source\preload. Run 'git submodule update --init --recursive' inside $Funkin first."
}
foreach ($library in $Libraries) {
    if (-not (Test-Path -LiteralPath "$Source\$($library.Source)")) {
        if ($library.Optional) { Note "optional folder missing: $Source\$($library.Source)"; continue }
        throw "Missing asset folder: $Source\$($library.Source)"
    }
}
$Libraries = @($Libraries | Where-Object { Test-Path -LiteralPath "$Source\$($_.Source)" })
Note "source $Source"
Note "output $Out"

Step "[2/4] Copying asset libraries"
New-Item -ItemType Directory -Force -Path $Assets | Out-Null
foreach ($library in $Libraries) {
    $from = "$Source\$($library.Source)"
    $skip = @($library.Skip | ForEach-Object { "$from\$_" })
    if ($library.Target -eq "") {
        $arguments = @($from, $Assets, "/E", "/R:1", "/W:1", "/NFL", "/NDL", "/NP", "/NJH", "/XF") + $ExcludeFiles +
                     @("/XD") + $ExcludeDirs + $skip + @("/LOG+:$LogOut")
        & robocopy @arguments | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $from (exit code $LASTEXITCODE). Full log: $LogOut" }
        $to = $Assets
    } else {
        $to = "$Assets\$($library.Target)"
        Mirror $from $to $skip
    }
    $size = Size $from
    Note ("{0,-10} -> assets\{1,-10} {2,6} files  {3,8:N1} MB" -f $library.Source, $library.Target, $size.Files, ($size.Bytes / 1MB))
}

foreach ($extra in @(@{ From = "$Funkin\art\readme.txt"; To = "$Out\do NOT readme.txt" },
                     @{ From = "$Funkin\LICENSE.md";     To = "$Out\LICENSE.md" },
                     @{ From = "$Funkin\CHANGELOG.md";   To = "$Out\CHANGELOG.md" })) {
    if (Test-Path -LiteralPath $extra.From) { Copy-Item -LiteralPath $extra.From -Destination $extra.To -Force }
}
New-Item -ItemType Directory -Force -Path "$Out\mods" | Out-Null

Step "[3/4] Packing large images (.lzi)"
if ($NoPack) {
    Note "skipped (-NoPack)"
} else {
    Add-Type -AssemblyName PresentationCore, WindowsBase, System.Xaml
    if (-not ("FridayPack" -as [type])) {
        $references = @(
            [System.Windows.Media.Imaging.BitmapDecoder].Assembly.Location,
            [System.Windows.Threading.Dispatcher].Assembly.Location,
            [System.Xaml.XamlReader].Assembly.Location
        )
        Add-Type -ReferencedAssemblies $references -TypeDefinition @'
using System;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Media;
using System.Windows.Media.Imaging;

// Funkin' Native image packer: PNG -> RGBA (straight alpha) -> LZ4 block, read by OrbisImage.cpp (LoadPacked).
public static class FridayPack
{
    public static string[] PackAll(string[] pngs, int maxSize)
    {
        var results = new string[pngs.Length];
        var options = new ParallelOptions();
        options.MaxDegreeOfParallelism = Environment.ProcessorCount;
        Parallel.For(0, pngs.Length, options, delegate(int index)
        {
            try { results[index] = "OK " + Pack(pngs[index], pngs[index] + ".lzi", maxSize); }
            catch (Exception e) { results[index] = "FAIL " + e.Message; }
        });
        return results;
    }

    public static string Pack(string png, string output, int maxSize)
    {
        BitmapSource frame;
        using (var stream = new FileStream(png, FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            var decoder = BitmapDecoder.Create(stream, BitmapCreateOptions.IgnoreColorProfile | BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
            frame = decoder.Frames[0];
        }
        BitmapSource bgra = frame.Format == PixelFormats.Bgra32 ? frame : new FormatConvertedBitmap(frame, PixelFormats.Bgra32, null, 0);
        int width = bgra.PixelWidth;
        int height = bgra.PixelHeight;
        byte[] pixels = new byte[(long)width * height * 4];
        bgra.CopyPixels(pixels, width * 4, 0);
        for (int i = 0; i < pixels.Length; i += 4)
        {
            byte b = pixels[i];
            pixels[i] = pixels[i + 2];
            pixels[i + 2] = b;
        }

        int storedWidth = width;
        int storedHeight = height;
        while (storedWidth > maxSize || storedHeight > maxSize)
            pixels = Halve(pixels, ref storedWidth, ref storedHeight);

        byte[] packed = Compress(pixels);
        string temp = output + ".tmp";
        using (var writer = new BinaryWriter(File.Create(temp)))
        {
            writer.Write(new byte[] { 76, 90, 73, 49 });
            writer.Write(width);
            writer.Write(height);
            writer.Write(storedWidth);
            writer.Write(storedHeight);
            writer.Write(pixels.Length);
            writer.Write(packed.Length);
            writer.Write(packed);
        }
        if (File.Exists(output)) File.Delete(output);
        File.Move(temp, output);
        return width + "x" + height + (storedWidth != width ? " stored " + storedWidth + "x" + storedHeight : "") + " " + packed.Length;
    }

    // 2x2 box filter weighted by alpha, so transparent pixels do not darken the edges
    static byte[] Halve(byte[] src, ref int width, ref int height)
    {
        int w = width, h = height;
        int nw = (w + 1) / 2, nh = (h + 1) / 2;
        var dst = new byte[(long)nw * nh * 4];
        for (int y = 0; y < nh; y++)
        {
            int y0 = Math.Min(2 * y, h - 1), y1 = Math.Min(2 * y + 1, h - 1);
            for (int x = 0; x < nw; x++)
            {
                int x0 = Math.Min(2 * x, w - 1), x1 = Math.Min(2 * x + 1, w - 1);
                int a = (y0 * w + x0) * 4, b = (y0 * w + x1) * 4, c = (y1 * w + x0) * 4, d = (y1 * w + x1) * 4;
                int o = (y * nw + x) * 4;
                int sa = src[a + 3] + src[b + 3] + src[c + 3] + src[d + 3];
                if (sa == 0) { dst[o] = 0; dst[o + 1] = 0; dst[o + 2] = 0; dst[o + 3] = 0; continue; }
                for (int k = 0; k < 3; k++)
                {
                    int sum = src[a + k] * src[a + 3] + src[b + k] * src[b + 3] + src[c + k] * src[c + 3] + src[d + k] * src[d + 3];
                    dst[o + k] = (byte)((sum + sa / 2) / sa);
                }
                dst[o + 3] = (byte)((sa + 2) / 4);
            }
        }
        width = nw;
        height = nh;
        return dst;
    }

    // LZ4 block format (lz4.org): greedy matcher with a 64K-entry hash table
    static byte[] Compress(byte[] src)
    {
        int n = src.Length;
        var output = new MemoryStream(n / 4 + 64);
        const int HashLog = 16;
        var table = new int[1 << HashLog];
        for (int t = 0; t < table.Length; t++) table[t] = -1;
        int anchor = 0, i = 0, mflimit = n - 12, matchlimit = n - 5;
        while (i < mflimit)
        {
            uint sequence = BitConverter.ToUInt32(src, i);
            int hash = (int)(unchecked(sequence * 2654435761u) >> (32 - HashLog));
            int reference = table[hash];
            table[hash] = i;
            if (reference >= 0 && i - reference < 65536 && BitConverter.ToUInt32(src, reference) == sequence)
            {
                int length = 4;
                while (i + length < matchlimit && src[reference + length] == src[i + length]) length++;
                WriteSequence(output, src, anchor, i - anchor, i - reference, length);
                i += length;
                anchor = i;
            }
            else
            {
                i++;
            }
        }
        int literals = n - anchor;
        output.WriteByte((byte)(Math.Min(literals, 15) << 4));
        if (literals >= 15) WriteLength(output, literals - 15);
        output.Write(src, anchor, literals);
        return output.ToArray();
    }

    static void WriteSequence(MemoryStream output, byte[] src, int start, int literals, int offset, int length)
    {
        output.WriteByte((byte)((Math.Min(literals, 15) << 4) | Math.Min(length - 4, 15)));
        if (literals >= 15) WriteLength(output, literals - 15);
        output.Write(src, start, literals);
        output.WriteByte((byte)(offset & 255));
        output.WriteByte((byte)(offset >> 8));
        if (length - 4 >= 15) WriteLength(output, length - 19);
    }

    static void WriteLength(MemoryStream output, int value)
    {
        while (value >= 255) { output.WriteByte(255); value -= 255; }
        output.WriteByte((byte)value);
    }
}
'@
    }

    # remove packs whose PNG is gone
    $orphans = @(Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.lzi | Where-Object { -not (Test-Path -LiteralPath ($_.FullName.Substring(0, $_.FullName.Length - 4))) })
    $orphans | Remove-Item -Force
    Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.lzi.tmp | Remove-Item -Force

    # PNG size from the IHDR chunk (bytes 16..23, big endian), without decoding
    $todo = New-Object System.Collections.Generic.List[string]
    $large = 0
    foreach ($png in Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.png) {
        $stream = [System.IO.File]::OpenRead($png.FullName)
        try {
            $head = New-Object byte[] 24
            $read = $stream.Read($head, 0, 24)
        } finally { $stream.Dispose() }
        if ($read -lt 24) { continue }
        $w = ([int64]$head[16] -shl 24) -bor ([int64]$head[17] -shl 16) -bor ([int64]$head[18] -shl 8) -bor [int64]$head[19]
        $h = ([int64]$head[20] -shl 24) -bor ([int64]$head[21] -shl 16) -bor ([int64]$head[22] -shl 8) -bor [int64]$head[23]
        if ($w * $h -lt $PackMinPixels) { continue }
        $large++
        $lzi = Get-Item -LiteralPath ($png.FullName + ".lzi") -ErrorAction SilentlyContinue
        if ($lzi -and $lzi.LastWriteTimeUtc -ge $png.LastWriteTimeUtc) {
            # an .lzi written with a smaller PackMaxSize is repacked when it could now be stored larger
            $lziStream = [System.IO.File]::OpenRead($lzi.FullName)
            try {
                $lziHead = New-Object byte[] 20
                $lziRead = $lziStream.Read($lziHead, 0, 20)
            } finally { $lziStream.Dispose() }
            $stale = $false
            if ($lziRead -eq 20) {
                $fullW = [BitConverter]::ToInt32($lziHead, 4); $fullH = [BitConverter]::ToInt32($lziHead, 8)
                $keptW = [BitConverter]::ToInt32($lziHead, 12); $keptH = [BitConverter]::ToInt32($lziHead, 16)
                $wantW = $fullW; $wantH = $fullH
                while ($wantW -gt $PackMaxSize -or $wantH -gt $PackMaxSize) { $wantW = [int](($wantW + 1) / 2); $wantH = [int](($wantH + 1) / 2) }
                $stale = ($keptW -ne $wantW -or $keptH -ne $wantH)
            }
            if (-not $stale) { continue }
        }
        $todo.Add($png.FullName)
    }
    Note ("{0} images with at least {1} pixels, {2} to pack ({3} up to date)" -f $large, $PackMinPixels, $todo.Count, ($large - $todo.Count))

    if ($todo.Count -gt 0) {
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        $results = [FridayPack]::PackAll($todo.ToArray(), $PackMaxSize)
        $failed = 0
        for ($i = 0; $i -lt $todo.Count; $i++) {
            $relative = $todo[$i].Substring($Assets.Length + 1)
            "      $($results[$i])  $relative" | Out-File -FilePath $LogOut -Append -Encoding utf8
            if ($results[$i].StartsWith("FAIL")) { $failed++; Write-Host "      $($results[$i])  $relative" -ForegroundColor Yellow }
        }
        Note ("packed {0} images in {1:N1} s, {2} failed (those keep loading from PNG)" -f ($todo.Count - $failed), $clock.Elapsed.TotalSeconds, $failed)
    }
    $lziBytes = (Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.lzi | Measure-Object -Property Length -Sum).Sum
    Note ("{0:N1} MB of .lzi files" -f ([int64]$lziBytes / 1MB))
}

$index = @(Get-ChildItem -LiteralPath $Assets -Recurse -File | Where-Object { $_.Extension -ne ".lzi" } | ForEach-Object { "assets/" + ($_.FullName.Substring($Assets.Length + 1) -replace '\\', '/') } | Sort-Object)
[System.IO.File]::WriteAllText("$Out\assets_index.txt", ($index -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
Note ("assets_index.txt: {0} entries" -f $index.Count)

Step "[4/4] Summary"
$total = Size $Out
$mp3 = @(Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.mp3).Count
$ogg = @(Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.ogg).Count
$png = @(Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.png).Count
$mp4 = @(Get-ChildItem -LiteralPath $Assets -Recurse -File -Filter *.mp4).Count
Note ("{0} files, {1:N2} GB" -f $total.Files, ($total.Bytes / 1GB))
Note ("{0} png, {1} ogg, {2} mp3, {3} mp4 (cutscene videos)" -f $png, $ogg, $mp3, $mp4)
if ($ogg -eq 0) { throw "No .ogg files were staged; the asset tree looks incomplete." }

Write-Host ""
Write-Host "Staged: $Out" -ForegroundColor Green
Write-Host "Upload the CONTENTS of this folder to /data/FridayNative/ on the PS4 (FTP, binary mode)." -ForegroundColor Green
Write-Host "Log: $LogOut" -ForegroundColor DarkGray
