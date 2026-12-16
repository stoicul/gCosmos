param(
    [string]$OutDir = "$PSScriptRoot\..\apps\desktop\src-tauri\icons"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

if (-not (Test-Path $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

function New-RoundedRectPath {
    param([float]$x, [float]$y, [float]$w, [float]$h, [float]$r)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function Render-GCosmosIcon {
    param([int]$Size)

    $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.Clear([System.Drawing.Color]::Transparent)

    $s = [float]$Size
    $scale = 1.10
    $p = { param([float]$v) return ((($v - 50.0) * $scale) + 50.0) * 0.01 * $s }
    $d = { param([float]$v) return ($v * $scale) * 0.01 * $s }

    # 1. Rounded dark-navy card (#121726) with Solar Coral-Orange border (#EA580C @ 82%)
    $margin = & $p 6.0
    $cardSize = & $d 88.0
    $radius = & $d 22.0
    $cardPath = New-RoundedRectPath -x $margin -y $margin -w $cardSize -h $cardSize -r $radius

    $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 18, 23, 38))
    $g.FillPath($bgBrush, $cardPath)

    $borderPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(209, 234, 88, 12), [Math]::Max(1.5, (& $d 2.0)))
    $g.DrawPath($borderPen, $cardPath)

    # 2. Horizontal Solar Amber orbital ring (0 deg, strictly BEHIND planet core)
    $ringX = & $p 12.0
    $ringY = & $p 36.0
    $ringW = & $d 76.0
    $ringH = & $d 28.0
    $ringPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 251, 191, 36), [Math]::Max(2.0, (& $d 4.5)))
    $g.DrawEllipse($ringPen, $ringX, $ringY, $ringW, $ringH)

    # 3. Planet core with radial halo (#5C2410 -> #141A29) + Solar Coral-Orange ring (#EA580C)
    $coreR = & $d 22.0
    $coreX = ($s * 0.5) - $coreR
    $coreY = ($s * 0.5) - $coreR
    $coreD = $coreR * 2.0

    $corePath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $corePath.AddEllipse($coreX, $coreY, $coreD, $coreD)
    $pgb = New-Object System.Drawing.Drawing2D.PathGradientBrush($corePath)
    $pgb.CenterPoint = New-Object System.Drawing.PointF((& $p 50.0), (& $p 45.0))
    $pgb.CenterColor = [System.Drawing.Color]::FromArgb(255, 92, 36, 16)
    $pgb.SurroundColors = @([System.Drawing.Color]::FromArgb(255, 20, 26, 41))
    $g.FillPath($pgb, $corePath)

    $corePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 234, 88, 12), [Math]::Max(2.0, (& $d 5.0)))
    $g.DrawEllipse($corePen, $coreX, $coreY, $coreD, $coreD)

    # 4. Custom vector Observatory 'g' glyph (#F0F9FF) with even-odd counter
    $gPath = New-Object System.Drawing.Drawing2D.GraphicsPath([System.Drawing.Drawing2D.FillMode]::Alternate)
    $gPath.StartFigure()
    $gPath.AddLine((& $p 55.5), (& $p 38.2), (& $p 55.5), (& $p 54.4))
    $gPath.AddBezier((& $p 55.5), (& $p 54.4), (& $p 55.5), (& $p 59.8), (& $p 51.8), (& $p 63.4), (& $p 46.2), (& $p 63.4))
    $gPath.AddBezier((& $p 46.2), (& $p 63.4), (& $p 43.3), (& $p 63.4), (& $p 41.0), (& $p 62.6), (& $p 39.3), (& $p 61.3))
    $gPath.AddLine((& $p 39.3), (& $p 61.3), (& $p 40.9), (& $p 58.2))
    $gPath.AddBezier((& $p 40.9), (& $p 58.2), (& $p 42.3), (& $p 59.2), (& $p 44.1), (& $p 59.8), (& $p 46.2), (& $p 59.8))
    $gPath.AddBezier((& $p 46.2), (& $p 59.8), (& $p 49.7), (& $p 59.8), (& $p 51.7), (& $p 57.7), (& $p 51.7), (& $p 54.2))
    $gPath.AddLine((& $p 51.7), (& $p 54.2), (& $p 51.7), (& $p 53.6))
    $gPath.AddBezier((& $p 51.7), (& $p 53.6), (& $p 50.3), (& $p 54.7), (& $p 48.4), (& $p 55.3), (& $p 46.2), (& $p 55.3))
    $gPath.AddBezier((& $p 46.2), (& $p 55.3), (& $p 41.2), (& $p 55.3), (& $p 37.5), (& $p 51.5), (& $p 37.5), (& $p 46.5))
    $gPath.AddBezier((& $p 37.5), (& $p 46.5), (& $p 37.5), (& $p 41.5), (& $p 41.2), (& $p 37.7), (& $p 46.2), (& $p 37.7))
    $gPath.AddBezier((& $p 46.2), (& $p 37.7), (& $p 48.4), (& $p 37.7), (& $p 50.3), (& $p 38.3), (& $p 51.7), (& $p 39.4))
    $gPath.AddLine((& $p 51.7), (& $p 39.4), (& $p 51.7), (& $p 38.2))
    $gPath.CloseFigure()

    $gPath.AddEllipse((& $p 41.3), (& $p 41.5), (& $d 10.2), (& $d 10.0))

    $glyphBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 240, 249, 255))
    $g.FillPath($glyphBrush, $gPath)

    # 5. Glowing Solar Amber orbital node + soft halo
    $nodeCx = & $p 59.6
    $nodeCy = & $p 40.8

    $haloR = [Math]::Max(2.2, (& $d 4.4))
    $haloBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(56, 251, 191, 36))
    $g.FillEllipse($haloBrush, ($nodeCx - $haloR), ($nodeCy - $haloR), ($haloR * 2.0), ($haloR * 2.0))

    $nodeR = [Math]::Max(1.4, (& $d 2.5))
    $nodeBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 251, 191, 36))
    $g.FillEllipse($nodeBrush, ($nodeCx - $nodeR), ($nodeCy - $nodeR), ($nodeR * 2.0), ($nodeR * 2.0))

    $nodeBrush.Dispose(); $haloBrush.Dispose()
    $glyphBrush.Dispose(); $gPath.Dispose()
    $corePen.Dispose(); $pgb.Dispose(); $corePath.Dispose()
    $ringPen.Dispose()
    $borderPen.Dispose(); $bgBrush.Dispose(); $cardPath.Dispose()
    $g.Dispose()

    return $bmp
}

function Save-PngIcon {
    param([int]$Size, [string]$Path)
    $bmp = Render-GCosmosIcon -Size $Size
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

function Save-MultiSizeIco {
    param([int[]]$Sizes, [string]$Path)
    $frames = @()
    foreach ($sz in $Sizes) {
        $bmp = Render-GCosmosIcon -Size $sz
        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $frames += @{
            Size = $sz
            Bytes = $ms.ToArray()
        }
        $ms.Dispose()
    }

    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $bw = New-Object System.IO.BinaryWriter($fs)

    $bw.Write([uint16]0)
    $bw.Write([uint16]1)
    $bw.Write([uint16]$frames.Count)

    $offset = 6 + (16 * $frames.Count)
    foreach ($f in $frames) {
        $dim = if ($f.Size -ge 256) { [byte]0 } else { [byte]$f.Size }
        $bw.Write($dim)
        $bw.Write($dim)
        $bw.Write([byte]0)
        $bw.Write([byte]0)
        $bw.Write([uint16]1)
        $bw.Write([uint16]32)
        $bw.Write([uint32]$f.Bytes.Length)
        $bw.Write([uint32]$offset)
        $offset += $f.Bytes.Length
    }

    foreach ($f in $frames) {
        $bw.Write($f.Bytes)
    }

    $bw.Flush()
    $bw.Dispose()
    $fs.Dispose()
}

Save-PngIcon -Size 32 -Path (Join-Path $OutDir "32x32.png")
Save-PngIcon -Size 128 -Path (Join-Path $OutDir "128x128.png")
Save-PngIcon -Size 512 -Path (Join-Path $OutDir "icon.png")
Save-MultiSizeIco -Sizes @(16, 20, 24, 32, 40, 48, 64, 128, 256) -Path (Join-Path $OutDir "icon.ico")

Get-ChildItem $OutDir | Select-Object Name, Length
