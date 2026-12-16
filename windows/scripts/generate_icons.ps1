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
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.Clear([System.Drawing.Color]::Transparent)

    $s = [float]$Size

    # 1. Rounded Dark-Navy Card (#121726) with Solar Coral Border (#F97316)
    $margin = $s * 0.0625
    $cardSize = $s - ($margin * 2)
    $radius = $s * 0.203
    $cardPath = New-RoundedRectPath -x $margin -y $margin -w $cardSize -h $cardSize -r $radius

    $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 18, 23, 38))
    $g.FillPath($bgBrush, $cardPath)

    $borderPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(220, 249, 115, 22), [Math]::Max(1.2, $s * 0.02))
    $g.DrawPath($borderPen, $cardPath)

    # Horizontal Equatorial Disc (0 deg) centered at (s*0.5, s*0.523)
    $ringX = $s * 0.1015
    $ringY = $s * 0.406
    $ringW = $s * 0.797
    $ringH = $s * 0.234
    $ringRect = New-Object System.Drawing.RectangleF($ringX, $ringY, $ringW, $ringH)

    # 2. Back arc behind planet core (180..360 deg in GDI+ Y-down = top arc)
    $backBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.PointF($ringX, $ringY)),
        (New-Object System.Drawing.PointF(($ringX + $ringW), $ringY)),
        [System.Drawing.Color]::FromArgb(100, 251, 146, 60),
        [System.Drawing.Color]::FromArgb(100, 168, 85, 247)
    )
    $backPen = New-Object System.Drawing.Pen($backBrush, [Math]::Max(1.4, $s * 0.039))
    $backPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $backPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $g.DrawArc($backPen, $ringRect, 180.0, 180.0)

    # 3. Planet Core Halo (#3B234A -> #121726) + Coral Ring
    $coreR = $s * 0.218
    $coreX = ($s * 0.5) - $coreR
    $coreY = ($s * 0.492) - $coreR
    $coreD = $coreR * 2.0

    $corePath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $corePath.AddEllipse($coreX, $coreY, $coreD, $coreD)
    $pgb = New-Object System.Drawing.Drawing2D.PathGradientBrush($corePath)
    $pgb.CenterPoint = New-Object System.Drawing.PointF(($s * 0.46), ($s * 0.40))
    $pgb.CenterColor = [System.Drawing.Color]::FromArgb(255, 59, 35, 74)
    $pgb.SurroundColors = @([System.Drawing.Color]::FromArgb(255, 18, 23, 38))
    $g.FillPath($pgb, $corePath)

    $corePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 251, 146, 60), [Math]::Max(1.0, $s * 0.016))
    $g.DrawEllipse($corePen, $coreX, $coreY, $coreD, $coreD)

    # 4. Observatory "g" Glyph
    $fontSize = $s * 0.32
    $font = New-Object System.Drawing.Font("Segoe UI", $fontSize, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
    $textBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 255, 247, 237))
    $textRect = New-Object System.Drawing.RectangleF(0, ($s * -0.045), $s, $s)
    $g.DrawString("g", $font, $textBrush, $textRect, $sf)

    # 5. Front equatorial arc sweeping across lower foreground (0..180 deg in GDI+ Y-down = bottom arc)
    $frontBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.PointF($ringX, $ringY)),
        (New-Object System.Drawing.PointF(($ringX + $ringW), $ringY)),
        [System.Drawing.Color]::FromArgb(255, 251, 146, 60),
        [System.Drawing.Color]::FromArgb(255, 168, 85, 247)
    )
    $frontPen = New-Object System.Drawing.Pen($frontBrush, [Math]::Max(1.8, $s * 0.047))
    $frontPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $frontPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $g.DrawArc($frontPen, $ringRect, 0.0, 180.0)

    # 6. Horizon Orbital Graph Node Dots (Cosmic Violet right, Solar Amber left)
    $horizonY = $s * 0.523
    $dot1R = [Math]::Max(1.8, $s * 0.043)
    $dot1X = ($s * 0.891) - $dot1R
    $dot1Y = $horizonY - $dot1R
    $violetBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 168, 85, 247))
    $dotOutlinePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 18, 23, 38), [Math]::Max(1.0, $s * 0.012))
    $g.FillEllipse($violetBrush, $dot1X, $dot1Y, $dot1R * 2, $dot1R * 2)
    $g.DrawEllipse($dotOutlinePen, $dot1X, $dot1Y, $dot1R * 2, $dot1R * 2)

    $dot2R = [Math]::Max(1.3, $s * 0.031)
    $dot2X = ($s * 0.109) - $dot2R
    $dot2Y = $horizonY - $dot2R
    $amberBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 251, 146, 60))
    $g.FillEllipse($amberBrush, $dot2X, $dot2Y, $dot2R * 2, $dot2R * 2)
    $g.DrawEllipse($dotOutlinePen, $dot2X, $dot2Y, $dot2R * 2, $dot2R * 2)

    $dotOutlinePen.Dispose(); $amberBrush.Dispose(); $violetBrush.Dispose()
    $frontPen.Dispose(); $frontBrush.Dispose()
    $textBrush.Dispose(); $sf.Dispose(); $font.Dispose()
    $corePen.Dispose(); $pgb.Dispose(); $corePath.Dispose()
    $backPen.Dispose(); $backBrush.Dispose()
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
Save-PngIcon -Size 256 -Path (Join-Path $OutDir "icon.png")
Save-MultiSizeIco -Sizes @(32, 48, 128, 256) -Path (Join-Path $OutDir "icon.ico")

Get-ChildItem $OutDir | Select-Object Name, Length
