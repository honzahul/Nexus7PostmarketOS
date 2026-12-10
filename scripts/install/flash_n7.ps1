# Writes a Nura/postmarketOS image to the Nexus 7 eMMC exposed via U-Boot UMS.
# Run in PowerShell as Administrator:
#   powershell -ExecutionPolicy Bypass -File flash_n7.ps1 -Image C:\path\nvidia-tegra-armv7.img
# The script refuses to continue unless it finds exactly one USB disk "Linux UMS disk 0"
# of the expected size, or if Windows has volumes mounted from that disk.
param(
  [Parameter(Mandatory = $true)][string]$Image,
  # 32 GB model = 31272730624 B; the 16 GB model differs - check with Get-Disk
  [long]$ExpectedSize = 31272730624
)
$ErrorActionPreference = 'Stop'

$expectedHash = (Get-FileHash $Image -Algorithm SHA256).Hash
Write-Host "Image: $Image  SHA256 $expectedHash"

# --- Find the tablet, strictly ---
$disks = @(Get-Disk | Where-Object { $_.FriendlyName -eq 'Linux UMS disk 0' -and $_.BusType -eq 'USB' -and $_.Size -eq $ExpectedSize -and -not $_.IsBoot -and -not $_.IsSystem })
if ($disks.Count -ne 1) {
  Write-Host "REFUSING: found $($disks.Count) matching disks"
  Get-Disk | Format-Table Number, FriendlyName, BusType, Size -AutoSize
  exit 1
}
$n = $disks[0].Number
Write-Host "Target: disk $n  $($disks[0].FriendlyName)  $($disks[0].BusType)  $($disks[0].Size) B"

# --- Windows must not have volumes mounted from the disk ---
if (-not $disks[0].IsOffline) {
  try { Set-Disk -Number $n -IsOffline $true -ErrorAction Stop } catch { Write-Host "Disk cannot be set offline (removable) - checking for mounted volumes instead" }
}
$mounted = @(Get-Partition -DiskNumber $n -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })
if ($mounted.Count -gt 0) { Write-Host "REFUSING: Windows has volumes mounted from disk $n ($($mounted.DriveLetter -join ', ')). Remove the drive letters first."; exit 1 }
if ($disks[0].IsReadOnly) { Set-Disk -Number $n -IsReadOnly $false }

# --- Write ---
$bufSize = 4MB
$buf = New-Object byte[] $bufSize
$in  = [System.IO.File]::OpenRead($Image)
$out = New-Object System.IO.FileStream("\\.\PHYSICALDRIVE$n", [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
$total = $in.Length; $done = 0
try {
  while (($r = $in.Read($buf, 0, $bufSize)) -gt 0) {
    if ($r % 512 -ne 0) { $r = [int]([math]::Ceiling($r / 512) * 512) }   # sector-align the last chunk
    $out.Write($buf, 0, $r); $done += $r
    Write-Progress -Activity "Writing to disk $n" -Status ("{0:N0} / {1:N0} MB" -f ($done / 1MB), ($total / 1MB)) -PercentComplete ([math]::Min(100, $done * 100 / $total))
  }
  $out.Flush()
} finally { $in.Close(); $out.Close() }
Write-Host "Write done: $done bytes"

# --- Verify by reading back ---
$sha = [System.Security.Cryptography.SHA256]::Create()
$rd = New-Object System.IO.FileStream("\\.\PHYSICALDRIVE$n", [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
$left = $total
try {
  while ($left -gt 0) {
    $want = [int][math]::Min($bufSize, $left); $want = [int]([math]::Ceiling($want / 512) * 512)
    $r = $rd.Read($buf, 0, $want)
    $use = [int][math]::Min($r, $left)
    [void]$sha.TransformBlock($buf, 0, $use, $null, 0); $left -= $use
    Write-Progress -Activity "Verifying disk $n" -PercentComplete ((($total - $left) * 100) / $total)
  }
  [void]$sha.TransformFinalBlock($buf, 0, 0)
} finally { $rd.Close() }
$readHash = ($sha.Hash | ForEach-Object { $_.ToString('X2') }) -join ''
if ($readHash -eq $expectedHash) { Write-Host "VERIFY OK - image written correctly" } else { Write-Host "VERIFY FAILED: $readHash"; exit 1 }
