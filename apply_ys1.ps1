<#
.SYNOPSIS
  Japanese localization patch for Steam Ys I Chronicles+.

.DESCRIPTION
  Replaces the etc/scena.dat slot inside data_ys1.na with a Japanese-merged
  version built from <target>/ys1data.dat. Patches data_ys1.ni in place
  (only the affected entry's size is re-encrypted).

  Backs up data_ys1.na and data_ys1.ni under <steam>/Ys I/backup/ with a
  manifest; use -Revert to restore.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File apply_ys1.ps1 `
    -GameDir "E:\SteamLibrary\steamapps\common\Ys I" `
    -TargetRoot ".\イースI&IIクロニクルズ\YsC"

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File apply_ys1.ps1 `
    -GameDir "E:\SteamLibrary\steamapps\common\Ys I" -Revert
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $GameDir,
    [string] $TargetRoot,
    [switch] $DryRun,
    [switch] $Revert
)

$ErrorActionPreference = "Stop"

# ---- Backup helpers ----

function Backup-File {
    param([string]$Path, [string]$BackupRoot, [hashtable]$Manifest)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $abs = (Resolve-Path -LiteralPath $Path).Path
    $drive = [IO.Path]::GetPathRoot($abs)
    $rel = $abs.Substring($drive.Length)
    $sub = (($rel -split '[\\/]') | Select-Object -Skip 1) -join '\'
    $dst = Join-Path $BackupRoot $sub
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    if (-not (Test-Path -LiteralPath $dst)) {
        Copy-Item -LiteralPath $abs -Destination $dst -Force
        $hash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToLower()
        $Manifest[$abs] = @{ backup = $dst; sha256 = $hash }
    }
}

function Save-Manifest {
    param([string]$BackupRoot, [hashtable]$Manifest)
    if ($Manifest.Count -eq 0) { return }
    New-Item -ItemType Directory -Force -Path $BackupRoot | Out-Null
    $obj = [ordered]@{}
    foreach ($k in $Manifest.Keys) { $obj[$k] = $Manifest[$k] }
    $obj | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $BackupRoot "_manifest.json") -Encoding UTF8
}

function Invoke-Revert {
    param([string]$GameDir)
    $bk = Join-Path $GameDir "backup"
    $manifest = Join-Path $bk "_manifest.json"
    if (-not (Test-Path -LiteralPath $manifest)) {
        Write-Host "  no manifest at $manifest"
        return
    }
    $entries = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
    $entries.PSObject.Properties | ForEach-Object {
        $orig = $_.Name
        $info = $_.Value
        if (Test-Path -LiteralPath $info.backup) {
            Copy-Item -LiteralPath $info.backup -Destination $orig -Force
            Write-Host "  restored $(Split-Path -Leaf $orig)"
        }
    }
    Write-Host "  revert complete"
}

function Get-Cp932Encoding {
    try {
        $t = [Type]::GetType("System.Text.CodePagesEncodingProvider, System.Text.Encoding.CodePages")
        if ($t) { [void][Text.Encoding]::RegisterProvider($t::Instance) }
    } catch { }
    return [Text.Encoding]::GetEncoding(932)
}

# ---- NNI archive codec (data_ys1.ni / .na) ----

function Decode-NniBlock {
    param([byte[]]$Data)
    [long]$obf = 0x7C53F961; [long]$mul = 0x3D09; [long]$mod = 4294967296
    $out = [byte[]]::new($Data.Length)
    for ($i = 0; $i -lt $Data.Length; $i++) {
        $obf = ($obf * $mul) % $mod
        $key = [byte](($obf -shr 16) -band 0xFF)
        $out[$i] = [byte](($Data[$i] - $key) -band 0xFF)
    }
    return ,$out
}

function Get-NniIndex {
    param([string]$NiPath)
    $ni = [IO.File]::ReadAllBytes($NiPath)
    if ($ni.Length -lt 16 -or $ni[0] -ne 0x4E -or $ni[1] -ne 0x4E -or $ni[2] -ne 0x49 -or $ni[3] -ne 0x00) {
        throw "Not an NNI file: $NiPath"
    }
    $count     = [BitConverter]::ToUInt32($ni, 4)
    $namesSize = [BitConverter]::ToUInt32($ni, 8)
    $flags     = [BitConverter]::ToUInt32($ni, 12)
    $tocSize   = [int]$count * 16
    $toc = New-Object byte[] $tocSize
    [Array]::Copy($ni, 16, $toc, 0, $tocSize)
    $names = New-Object byte[] $namesSize
    [Array]::Copy($ni, 16 + $tocSize, $names, 0, $namesSize)
    $tocPlain   = Decode-NniBlock $toc
    $namesPlain = Decode-NniBlock $names
    $cp932 = Get-Cp932Encoding
    $entries = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $count; $i++) {
        $o = $i * 16
        $hash    = [BitConverter]::ToUInt32($tocPlain, $o)
        $size    = [BitConverter]::ToUInt32($tocPlain, $o + 4)
        $pos     = [BitConverter]::ToUInt32($tocPlain, $o + 8)
        $namepos = [BitConverter]::ToUInt32($tocPlain, $o + 12)
        $end = [Array]::IndexOf($namesPlain, [byte]0, [int]$namepos)
        if ($end -lt 0) { $end = $namesPlain.Length }
        $nameBytes = New-Object byte[] ($end - $namepos)
        [Array]::Copy($namesPlain, [int]$namepos, $nameBytes, 0, $nameBytes.Length)
        $name = $cp932.GetString($nameBytes).ToLowerInvariant().Replace('\','/')
        [void]$entries.Add([pscustomobject]@{
            Hash = $hash; Size = $size; Pos = $pos; NamePos = $namepos; Name = $name
        })
    }
    return [pscustomobject]@{
        Count = $count; NamesSize = $namesSize; Flags = $flags; Entries = $entries
    }
}

# ---- CRC32, Adler32, zlib (no deps) ----

$script:Crc32Table = $null
function Get-Crc32Table {
    if ($script:Crc32Table) { return $script:Crc32Table }
    $tbl = New-Object uint32[] 256
    for ($i = 0; $i -lt 256; $i++) {
        [uint32]$c = $i
        for ($k = 0; $k -lt 8; $k++) {
            if (($c -band 1) -ne 0) { $c = [uint32]((0xEDB88320 -bxor ($c -shr 1)) -band 0xFFFFFFFFL) }
            else                    { $c = [uint32](($c -shr 1) -band 0xFFFFFFFFL) }
        }
        $tbl[$i] = $c
    }
    $script:Crc32Table = $tbl
    return $tbl
}

function Get-Crc32 {
    param([byte[]]$Data)
    $tbl = Get-Crc32Table
    [uint32]$c = 0xFFFFFFFFL
    foreach ($b in $Data) {
        $idx = ($c -bxor $b) -band 0xFF
        $c = [uint32]((($c -shr 8) -bxor $tbl[$idx]) -band 0xFFFFFFFFL)
    }
    return [uint32]($c -bxor 0xFFFFFFFFL)
}

function Get-Adler32 {
    param([byte[]]$Data)
    [long]$a = 1; [long]$b = 0; $m = 65521
    foreach ($x in $Data) {
        $a = ($a + $x) % $m
        $b = ($b + $a) % $m
    }
    return [uint32](($b -shl 16) -bor $a)
}

function ZlibCompress {
    param([byte[]]$Data)
    $ms = New-Object System.IO.MemoryStream
    $ds = New-Object System.IO.Compression.DeflateStream($ms, [IO.Compression.CompressionLevel]::Optimal, $true)
    $ds.Write($Data, 0, $Data.Length); $ds.Dispose()
    $deflate = $ms.ToArray(); $ms.Dispose()
    $adler = Get-Adler32 $Data
    $out = [byte[]]::new(2 + $deflate.Length + 4)
    $out[0] = 0x78; $out[1] = 0xDA
    [Array]::Copy($deflate, 0, $out, 2, $deflate.Length)
    $out[2 + $deflate.Length    ] = [byte](($adler -shr 24) -band 0xFF)
    $out[2 + $deflate.Length + 1] = [byte](($adler -shr 16) -band 0xFF)
    $out[2 + $deflate.Length + 2] = [byte](($adler -shr  8) -band 0xFF)
    $out[2 + $deflate.Length + 3] = [byte]( $adler         -band 0xFF)
    return ,$out
}

# ---- Target ys1data.dat reader ----

function Find-TargetScena {
    param([string]$Ys1DataPath)
    $buf = [IO.File]::ReadAllBytes($Ys1DataPath)
    $count = [BitConverter]::ToUInt32($buf, 0)
    $sizes = New-Object int[] $count
    for ($i = 0; $i -lt $count; $i++) {
        $sizes[$i] = [BitConverter]::ToInt32($buf, 4 + $i*4)
    }
    $cursor = 4 + [int]$count * 4
    for ($i = 0; $i -lt $count; $i++) {
        $sz = $sizes[$i]
        if ($sz -ge 8 -and $sz -le 5000000) {
            $cnt = [BitConverter]::ToUInt32($buf, $cursor)
            $ds  = [BitConverter]::ToUInt32($buf, $cursor + 4)
            if ($cnt -ge 1 -and $cnt -le 100000 -and $ds -le 10000000 -and (8 + $cnt*4 + $ds) -eq $sz) {
                $blob = New-Object byte[] $sz
                [Array]::Copy($buf, $cursor, $blob, 0, $sz)
                return $blob
            }
        }
        $cursor += $sz
    }
    throw "Could not locate SCENA.DAT in target archive"
}

# ---- scena.dat merge ----

function Parse-ScenaRaw {
    param([byte[]]$Buf)
    $count = [BitConverter]::ToUInt32($Buf, 0)
    $sizes = New-Object int[] $count
    for ($i = 0; $i -lt $count; $i++) {
        $sizes[$i] = [BitConverter]::ToInt32($Buf, 8 + $i*4)
    }
    $cursor = 8 + [int]$count * 4
    $raws = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $count; $i++) {
        $sz = $sizes[$i]
        if ($sz -eq -1) { $raws.Add($null); continue }
        $r = New-Object byte[] $sz
        [Array]::Copy($Buf, $cursor, $r, 0, $sz)
        $raws.Add($r)
        $cursor += $sz
    }
    return ,$raws
}

function Merge-Scena {
    param([byte[]]$SteamScena, [byte[]]$TargetScena)
    $sR = Parse-ScenaRaw $SteamScena
    $tR = Parse-ScenaRaw $TargetScena
    $sP = @($sR | ForEach-Object { $null -eq $_ })
    $tP = @($tR | ForEach-Object { $null -eq $_ })
    Write-Host ("  Steam entries={0}  target entries={1}" -f $sR.Count, $tR.Count)

    $newRaws = New-Object System.Collections.Generic.List[object]
    $i = 0; $j = 0
    $usedTarget = 0; $usedSteam = 0; $empty = 0
    while ($i -lt $sR.Count) {
        $sIdx = $i; $tIdx = $null
        if ($j -lt $tR.Count -and $sP[$i] -eq $tP[$j]) {
            $tIdx = $j; $j++
        } elseif (($j + 1) -lt $tR.Count -and $sP[$i] -eq $tP[$j+1]) {
            $j++; continue
        } elseif (($j + 2) -lt $tR.Count -and $sP[$i] -eq $tP[$j+2]) {
            $j += 2; continue
        }
        $i++
        if ($null -eq $sR[$sIdx]) {
            $newRaws.Add($null); $empty++
        } elseif ($null -ne $tIdx -and $null -ne $tR[$tIdx]) {
            $newRaws.Add($tR[$tIdx]); $usedTarget++
        } else {
            $newRaws.Add($sR[$sIdx]); $usedSteam++
        }
    }
    Write-Host ("  slots={0} target-filled={1} steam-fallback={2} empty={3}" -f $newRaws.Count, $usedTarget, $usedSteam, $empty)

    $sizesArr = @()
    $payload = New-Object System.IO.MemoryStream
    foreach ($r in $newRaws) {
        if ($null -eq $r) { $sizesArr += -1 }
        else { $sizesArr += $r.Length; $payload.Write($r, 0, $r.Length) }
    }
    $count = $sizesArr.Count
    $dataSize = [int]$payload.Length
    $out = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter $out
    $bw.Write([uint32]$count)
    $bw.Write([uint32]$dataSize)
    foreach ($s in $sizesArr) { $bw.Write([int32]$s) }
    $payload.WriteTo($out)
    $bw.Flush()
    return ,$out.ToArray()
}

# ---- Patch routine ----

function Patch-Ys1 {
    param([string]$GameDir, [string]$TargetRoot, [hashtable]$Manifest, [bool]$Dry)
    $release = Join-Path $GameDir "release"
    $srcNi = Join-Path $release "data_ys1.ni"
    $srcNa = Join-Path $release "data_ys1.na"
    if (-not (Test-Path -LiteralPath $srcNi) -or -not (Test-Path -LiteralPath $srcNa)) {
        Write-Host "  skipped: data_ys1.ni/.na missing in $release"; return $false
    }
    $tgtData = Join-Path $TargetRoot "ys1data.dat"
    if (-not (Test-Path -LiteralPath $tgtData)) {
        Write-Host "  skipped: $tgtData missing"; return $false
    }

    Write-Host "  reading Steam .ni"
    $idx = Get-NniIndex $srcNi
    $scenaEntry = $idx.Entries | Where-Object { $_.Name -eq "etc/scena.dat.z" } | Select-Object -First 1
    if (-not $scenaEntry) {
        Write-Host "  etc/scena.dat.z not found in archive index"; return $false
    }
    Write-Host ("  Steam scena.dat.z slot: pos={0:N0} size={1:N0}" -f $scenaEntry.Pos, $scenaEntry.Size)

    Write-Host "  locating SCENA.DAT in target ys1data.dat"
    $targetScenaBytes = Find-TargetScena $tgtData
    Write-Host ("  target scena.dat: {0:N0} bytes" -f $targetScenaBytes.Length)

    Write-Host "  decompressing Steam scena.dat for alignment"
    $fs = [IO.File]::OpenRead($srcNa)
    try {
        [void]$fs.Seek([long]$scenaEntry.Pos, 'Begin')
        $slot = New-Object byte[] $scenaEntry.Size
        [void]$fs.Read($slot, 0, $scenaEntry.Size)
    } finally { $fs.Dispose() }
    $deflateLen = $slot.Length - 8 - 2 - 4
    $deflateBytes = New-Object byte[] $deflateLen
    [Array]::Copy($slot, 10, $deflateBytes, 0, $deflateLen)
    $msIn = New-Object System.IO.MemoryStream(,$deflateBytes)
    $ds = New-Object System.IO.Compression.DeflateStream($msIn, [IO.Compression.CompressionMode]::Decompress)
    $msOut = New-Object System.IO.MemoryStream
    $ds.CopyTo($msOut); $ds.Dispose(); $msIn.Dispose()
    $steamScenaBytes = $msOut.ToArray(); $msOut.Dispose()
    Write-Host ("  Steam scena.dat plaintext: {0:N0} bytes" -f $steamScenaBytes.Length)

    Write-Host "  merging"
    $mergedBytes = Merge-Scena $steamScenaBytes $targetScenaBytes

    Write-Host "  zlib-compressing merged scena.dat"
    $compressed = ZlibCompress $mergedBytes
    $crc = Get-Crc32 $mergedBytes
    $newBlob = [byte[]]::new(8 + $compressed.Length)
    $newBlob[0] = [byte]( $crc         -band 0xFF)
    $newBlob[1] = [byte](($crc -shr  8) -band 0xFF)
    $newBlob[2] = [byte](($crc -shr 16) -band 0xFF)
    $newBlob[3] = [byte](($crc -shr 24) -band 0xFF)
    $newBlob[4] = [byte]( $mergedBytes.Length         -band 0xFF)
    $newBlob[5] = [byte](($mergedBytes.Length -shr  8) -band 0xFF)
    $newBlob[6] = [byte](($mergedBytes.Length -shr 16) -band 0xFF)
    $newBlob[7] = [byte](($mergedBytes.Length -shr 24) -band 0xFF)
    [Array]::Copy($compressed, 0, $newBlob, 8, $compressed.Length)
    Write-Host ("  new blob: {0:N0} bytes (slot: {1:N0})" -f $newBlob.Length, $scenaEntry.Size)

    if ($newBlob.Length -gt $scenaEntry.Size) {
        throw "compressed merged scena.dat ($($newBlob.Length)) exceeds Steam slot ($($scenaEntry.Size))"
    }

    if ($Dry) { Write-Host "  DRY would write new blob into .na"; return $true }

    $backupRoot = Join-Path $GameDir "backup"
    Backup-File $srcNa $backupRoot $Manifest
    Backup-File $srcNi $backupRoot $Manifest

    # Update .ni: re-encrypt only the affected size field
    $entryIndex = [int]($idx.Entries.IndexOf($scenaEntry))
    $sizeFieldNiOffset = 16 + $entryIndex * 16 + 4
    $tocByteOffset = $entryIndex * 16 + 4
    [long]$obf = 0x7C53F961; [long]$mul = 0x3D09; [long]$mod = 4294967296
    for ($i = 0; $i -le ($tocByteOffset + 3); $i++) {
        $obf = ($obf * $mul) % $mod
        if ($i -ge $tocByteOffset) {
            $key = [byte](($obf -shr 16) -band 0xFF)
            $plain = [byte]((($newBlob.Length) -shr (8 * ($i - $tocByteOffset))) -band 0xFF)
            $encByte = [byte](($plain + $key) -band 0xFF)
            $niFs = [IO.File]::Open($srcNi, 'Open', 'Write', 'Read')
            try {
                [void]$niFs.Seek([long]($sizeFieldNiOffset + ($i - $tocByteOffset)), 'Begin')
                $niFs.WriteByte($encByte)
            } finally { $niFs.Dispose() }
        }
    }

    # Write padded slot in .na
    $padded = New-Object byte[] $scenaEntry.Size
    [Array]::Copy($newBlob, 0, $padded, 0, $newBlob.Length)
    $fs = [IO.File]::Open($srcNa, 'Open', 'Write', 'Read')
    try {
        [void]$fs.Seek([long]$scenaEntry.Pos, 'Begin')
        $fs.Write($padded, 0, $padded.Length)
    } finally { $fs.Dispose() }
    Write-Host "  applied"
    return $true
}

# ---- Main ----

if ($Revert) {
    Invoke-Revert -GameDir $GameDir
    return
}
if (-not $TargetRoot) { throw "-TargetRoot is required (unless -Revert)" }

$manifest = @{}
$ok = Patch-Ys1 -GameDir $GameDir -TargetRoot $TargetRoot -Manifest $manifest -Dry $DryRun
if (-not $DryRun -and $ok) {
    Save-Manifest -BackupRoot (Join-Path $GameDir "backup") -Manifest $manifest
}
