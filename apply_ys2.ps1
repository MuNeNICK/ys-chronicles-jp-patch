<#
.SYNOPSIS
  Japanese localization patch for Steam Ys II Chronicles+.

.DESCRIPTION
  Copies/renames Japanese asset files from <target>/DATA2/ to Steam Ys II/release/.
  Backs up overwritten files under <steam>/Ys II/backup/ with a manifest;
  use -Revert to restore originals.

  Limitations: maps and item names remain in English (they live inside the
  data_ys2.na archive's encrypted index and ys2plus.exe respectively).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File apply_ys2.ps1 `
    -GameDir "E:\SteamLibrary\steamapps\common\Ys II" `
    -TargetRoot ".\イースI&IIクロニクルズ\YsC"

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File apply_ys2.ps1 `
    -GameDir "E:\SteamLibrary\steamapps\common\Ys II" -Revert
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $GameDir,
    [string] $TargetRoot,
    [switch] $DryRun,
    [switch] $Revert
)

$ErrorActionPreference = "Stop"

$Ys2Rename = [ordered]@{
    "libre.ys2"    = "ys2_libre.ys2"
    "lilia.dat"    = "ys2_lilia.dat"
    "lilian.dat"   = "ys2_lilian.dat"
    "se.dat"       = "ys2_se.dat"
    "vo_pack.dat"  = "ys2_vo_pack.dat"
}
$Ys2SameName = @(
    "ys2ed1nn.dat","ys2ed1no.dat","ys2ed1np.dat",
    "ys2ed1on.dat","ys2ed1oo.dat","ys2ed1op.dat",
    "ys2ed2nx.dat","ys2ed2ox.dat",
    "ys2op1wp.dat","ys2op1ww.dat",
    "ys2op2on.dat","ys2op2oo.dat","ys2op2op.dat"
)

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

function Patch-Ys2 {
    param([string]$GameDir, [string]$TargetData2, [hashtable]$Manifest, [bool]$Dry)
    $release = Join-Path $GameDir "release"
    if (-not (Test-Path -LiteralPath $release)) { Write-Host "  skipped: $release not found"; return 0 }
    if (-not (Test-Path -LiteralPath $TargetData2)) { Write-Host "  skipped: $TargetData2 not found"; return 0 }
    $backupRoot = Join-Path $GameDir "backup"
    $n = 0
    foreach ($pair in $Ys2Rename.GetEnumerator()) {
        $src = Join-Path $TargetData2 $pair.Key
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $dst = Join-Path $release $pair.Value
        if ($Dry) { Write-Host ("  DRY copy: {0} -> release/{1}" -f $pair.Key, $pair.Value); continue }
        Backup-File $dst $backupRoot $Manifest
        Copy-Item -LiteralPath $src -Destination $dst -Force
        Write-Host ("  copied: {0} -> release/{1}" -f $pair.Key, $pair.Value)
        $n++
    }
    foreach ($name in $Ys2SameName) {
        $src = Join-Path $TargetData2 $name
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $dst = Join-Path $release $name
        if ($Dry) { Write-Host "  DRY copy: $name"; continue }
        Backup-File $dst $backupRoot $Manifest
        Copy-Item -LiteralPath $src -Destination $dst -Force
        Write-Host "  copied: $name"
        $n++
    }
    return $n
}

# ---- Main ----

if ($Revert) {
    Invoke-Revert -GameDir $GameDir
    return
}
if (-not $TargetRoot) { throw "-TargetRoot is required (unless -Revert)" }

$targetData2 = Join-Path $TargetRoot "DATA2"
$manifest = @{}
$n = Patch-Ys2 -GameDir $GameDir -TargetData2 $targetData2 -Manifest $manifest -Dry $DryRun
if (-not $DryRun -and $n -gt 0) {
    Save-Manifest -BackupRoot (Join-Path $GameDir "backup") -Manifest $manifest
}
Write-Host "  $n files patched"
