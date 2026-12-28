# Makes every app icon from the logo: powershell -File tool/icons.ps1 [-White] [-Out folder for a look first]
# Android's background is in drawable/icon_back.xml, so change that along with -White.
param([switch]$White, [string]$Out = "$PSScriptRoot/..")
Add-Type -AssemblyName System.Drawing
$root = (Resolve-Path "$PSScriptRoot/..").Path
# The mark alone, from edge to edge.
$mark = New-Object System.Drawing.Bitmap "$root/tool/mark.png"

# [size] of the picture, [tile] and [fill]: how much of it the background and the mark take, [round]: the tile's corners.
function New-Icon([string]$To, [int]$Size, [double]$Fill = .58, [double]$Tile = 1, [double]$Round = 0) {
  $b = New-Object System.Drawing.Bitmap $Size, $Size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  # Apple wants no see-through parts at all, not even unused ones.
  if ($Tile -eq 1 -and $Round -eq 0) { $b.Dispose(); $b = New-Object System.Drawing.Bitmap $Size, $Size, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb) }
  $g = [System.Drawing.Graphics]::FromImage($b)
  $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
  if ($Tile -gt 0) {
    $w = $Size * $Tile; $x = ($Size - $w) / 2
    $top, $end = if ($White) { '#ffffff', '#f1f1f4' } else { '#1d1e25', '#06070b' }
    $r = New-Object System.Drawing.RectangleF $x, $x, $w, $w
    $area = New-Object System.Drawing.RectangleF ($x - 1), ($x - 1), ($w + 2), ($w + 2)
    $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush $area, ([System.Drawing.ColorTranslator]::FromHtml($top)), ([System.Drawing.ColorTranslator]::FromHtml($end)), 90
    if ($Round) {
      $d = $w * $Round * 2; $p = New-Object System.Drawing.Drawing2D.GraphicsPath
      $p.AddArc($x, $x, $d, $d, 180, 90); $p.AddArc(($x + $w - $d), $x, $d, $d, 270, 90)
      $p.AddArc(($x + $w - $d), ($x + $w - $d), $d, $d, 0, 90); $p.AddArc($x, ($x + $w - $d), $d, $d, 90, 90)
      $p.CloseFigure(); $g.FillPath($brush, $p)
    } else { $g.FillRectangle($brush, $r) }
    $m = $w * $Fill
  } else { $m = $Size * $Fill }
  # Halved step by step, or small icons turn jagged.
  $from = $mark
  while ($from.Width / 2 -ge $m) { $from = New-Object System.Drawing.Bitmap $from, ([int]($from.Width / 2)), ([int]($from.Height / 2)) }
  # The mark is heavier on its left, so its middle sits a little right.
  $g.DrawImage($from, [single](($Size - $m) / 2 + $m * .03 * [int]($Fill -lt .9)), [single](($Size - $m) / 2), [single]$m, [single]$m)
  $g.Dispose()
  $file = Join-Path $Out $To
  New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
  $b.Save($file, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
}

New-Icon 'web/icons/apple-touch-icon.png' 180
foreach ($s in 192, 512) { New-Icon "web/icons/Icon-$s.png" $s -Round .225; New-Icon "web/icons/Icon-maskable-$s.png" $s -Fill .52 }
# Tabs are too small for a background.
foreach ($f in 'web/favicon.png', 'site/favicon.png') { New-Icon $f 64 -Fill 1 -Tile 0 }

$ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
foreach ($i in (Get-Content "$root/$ios/Contents.json" -Raw | ConvertFrom-Json).images) {
  New-Icon "$ios/$($i.filename)" ([int]([double]$i.size.Split('x')[0] * [int]$i.scale.TrimEnd('x')))
}
# Macs draw the corners and the space around an icon from the picture itself.
foreach ($s in 16, 32, 64, 128, 256, 512, 1024) { New-Icon "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png" $s -Tile .805 -Round .225 }

$res = 'android/app/src/main/res'
foreach ($d in @(('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4))) {
  New-Icon "$res/mipmap-$($d[0])/ic_launcher.png" ([int](48 * $d[1])) -Tile .92 -Round .225
  # Phones cut their own shape out of the middle two thirds of this one.
  New-Icon "$res/mipmap-$($d[0])/ic_launcher_front.png" ([int](108 * $d[1])) -Fill .35 -Tile 0
}

# Windows keeps every size in one file, so none is shrunk on the way. In the small ones the mark is bigger.
$sizes = 16, 20, 24, 32, 40, 48, 64, 256
$bits = foreach ($s in $sizes) {
  $t = "build/icon-$s.png"
  New-Icon $t $s -Round .2 -Fill $(if ($s -le 32) { .72 } else { .6 })
  , [IO.File]::ReadAllBytes((Join-Path $Out $t))
  Remove-Item -LiteralPath (Join-Path $Out $t)
}
$ico = Join-Path $Out 'windows/runner/resources/app_icon.ico'
New-Item -ItemType Directory -Force (Split-Path $ico) | Out-Null
$w = New-Object IO.BinaryWriter ([IO.File]::Create($ico))
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$at = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
  $side = [byte]($sizes[$i] % 256) # 256 is written as 0
  $w.Write($side); $w.Write($side); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32)
  $w.Write([uint32]$bits[$i].Length); $w.Write([uint32]$at)
  $at += $bits[$i].Length
}
foreach ($x in $bits) { $w.Write([byte[]]$x) }
$w.Close()
