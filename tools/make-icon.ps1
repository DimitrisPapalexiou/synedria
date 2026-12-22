# make-icon.ps1 - draws the Synedria logo and writes app\web\synedria.ico (used by the Desktop shortcut).
# Run it again only when the logo or its colours change:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\make-icon.ps1
# The logo: two linked rings, blue (#3D74FF) and green (#1FBF6A), transparent background. Same geometry as app\web\favicon.svg.
# ASCII only. Windows PowerShell 5.1 (System.Drawing).

param(
  [string]$Out = (Join-Path (Split-Path -Parent $PSScriptRoot) 'app\web\synedria.ico'),
  [string]$PreviewPng = ''
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function New-LogoBitmap([int]$size) {
  $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.Clear([System.Drawing.Color]::Transparent)
  $k = $size / 64.0

  # Two linked rings, blue and green, on a transparent background.
  # No tile since 10 Nov 2026: the same mark as the wizard, the video and the deck.
  # Small sizes get a thicker line and no "link" detail.
  $w = 6.0; $rad = 15.5
  if ($size -le 24) { $w = 7.5; $rad = 15.0 }
  $blue = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 0x3D, 0x74, 0xFF), [single]($w * $k))
  $green = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 0x1F, 0xBF, 0x6A), [single]($w * $k))
  $rr = [single]($rad * $k); $dd = [single](2 * $rad * $k)
  $x1 = [single](23.4 * $k - $rr); $x2 = [single](40.6 * $k - $rr); $y = [single](32 * $k - $rr)
  $g.DrawEllipse($blue, $x1, $y, $dd, $dd)
  $g.DrawEllipse($green, $x2, $y, $dd, $dd)
  # The blue ring passes over the green one at the top crossing (arc from -78 to -38 degrees: the crossing is 40.8 to 75.2 degrees wide).
  if ($size -gt 24) { $g.DrawArc($blue, $x1, $y, $dd, $dd, [single]282, [single]40) }

  $blue.Dispose(); $green.Dispose(); $g.Dispose()
  return $bmp
}

$sizes = @(16, 24, 32, 48, 64, 256)
$images = New-Object System.Collections.Generic.List[object]
foreach ($sz in $sizes) {
  $bmp = New-LogoBitmap $sz
  $ms = New-Object System.IO.MemoryStream
  $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
  if ($sz -eq 256 -and $PreviewPng) { $bmp.Save($PreviewPng, [System.Drawing.Imaging.ImageFormat]::Png) }
  $bmp.Dispose()
  $images.Add(@{ size = $sz; bytes = $ms.ToArray() })
  $ms.Dispose()
}

# ICO container with PNG images (supported since Windows Vista).
$fs = New-Object System.IO.FileStream($Out, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
$bw = New-Object System.IO.BinaryWriter($fs)
try {
  $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$images.Count)
  $offset = 6 + 16 * $images.Count
  foreach ($im in $images) {
    $b = [byte]$(if ($im.size -ge 256) { 0 } else { $im.size })
    $bw.Write($b); $bw.Write($b); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$im.bytes.Length); $bw.Write([uint32]$offset)
    $offset += $im.bytes.Length
  }
  foreach ($im in $images) { $bw.Write([byte[]]$im.bytes) }
} finally { $bw.Close(); $fs.Close() }

# Check: Windows can read it back.
$ico = New-Object System.Drawing.Icon($Out, 48, 48)
Write-Host ("[OK] {0} ({1} KB, sizes {2}); reads back as {3}x{4}" -f $Out, [math]::Round((Get-Item -LiteralPath $Out).Length / 1KB, 1), ($sizes -join ','), $ico.Width, $ico.Height)
$ico.Dispose()
