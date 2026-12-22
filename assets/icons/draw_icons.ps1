param([string]$OutDir)
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

function New-Canvas { $b = New-Object System.Drawing.Bitmap 256, 256; $g = [System.Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.Clear([System.Drawing.Color]::Transparent); return @($b, $g) }
function C([string]$hex, [int]$a = 255) { $c = [System.Drawing.ColorTranslator]::FromHtml($hex); return [System.Drawing.Color]::FromArgb($a, $c) }
function Grad($x, $y, $w, $h, $top, $bottom) { $r = New-Object System.Drawing.RectangleF $x, $y, $w, $h; return New-Object System.Drawing.Drawing2D.LinearGradientBrush $r, (C $top), (C $bottom), 90 }
function Pen($hex, $width) { $p = New-Object System.Drawing.Pen (C $hex), $width; $p.LineJoin = 'Round'; $p.StartCap = 'Round'; $p.EndCap = 'Round'; return $p }
function Star($cx, $cy, $r1, $r2) {
	$pts = New-Object 'System.Drawing.PointF[]' 10
	for ($i = 0; $i -lt 10; $i++) { $a = -[Math]::PI / 2 + $i * [Math]::PI / 5; $r = if ($i % 2 -eq 0) { $r1 } else { $r2 }; $pts[$i] = New-Object System.Drawing.PointF ($cx + [Math]::Cos($a) * $r), ($cy + [Math]::Sin($a) * $r) }
	$p = New-Object System.Drawing.Drawing2D.GraphicsPath; $p.AddPolygon($pts); return $p
}
function Shine($g, $x, $y, $w, $h, $alpha = 110) { $b = New-Object System.Drawing.SolidBrush (C '#FFFFFF' $alpha); $g.FillEllipse($b, $x, $y, $w, $h) }
function Save($b, $g, $name) { $g.Dispose(); $b.Save((Join-Path $OutDir "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose() }

# ---------- Moneda ----------
$b, $g = New-Canvas
$g.FillEllipse((Grad 14 14 228 228 '#FFE766' '#E8860C'), 14, 14, 228, 228)
$g.DrawEllipse((Pen '#4A2500' 12), 14, 14, 228, 228)
$g.FillEllipse((Grad 50 50 156 156 '#F7A21B' '#FFD84A'), 50, 50, 156, 156)
$g.DrawEllipse((Pen '#B85E00' 8), 50, 50, 156, 156)
$s = Star 128 132 58 24
$g.FillPath((Grad 70 70 116 116 '#FFFBD6' '#FFC93C'), $s); $g.DrawPath((Pen '#B85E00' 7), $s)
Shine $g 44 30 120 46 120
Save $b $g 'coin'

# ---------- Trofeo ----------
$b, $g = New-Canvas
$dark = Pen '#4A2500' 28; $gold = Pen '#FFC93C' 14
foreach ($x in 18, 166) { $g.DrawArc($dark, $x, 52, 72, 76, 0, 360) }
foreach ($x in 18, 166) { $g.DrawArc($gold, $x, 52, 72, 76, 0, 360) }
$cup = New-Object System.Drawing.Drawing2D.GraphicsPath
$cup.AddLine(46, 30, 210, 30)
$cup.AddBezier(210, 30, 212, 118, 178, 168, 128, 168)
$cup.AddBezier(128, 168, 78, 168, 44, 118, 46, 30)
$cup.CloseFigure()
$g.FillPath((Grad 30 30 196 140 '#FFE766' '#E8860C'), $cup); $g.DrawPath((Pen '#4A2500' 12), $cup)
$g.FillRectangle((Grad 0 0 1 1 '#C9710A' '#C9710A'), 110, 166, 36, 30); $g.DrawRectangle((Pen '#4A2500' 10), 110, 166, 36, 30)
$base = New-Object System.Drawing.Drawing2D.GraphicsPath; $base.AddRectangle((New-Object System.Drawing.RectangleF 66, 194, 124, 42))
$g.FillPath((Grad 66 194 124 42 '#8A4B2A' '#4E2410'), $base); $g.DrawPath((Pen '#2A1206' 12), $base)
$g.FillRectangle((Grad 0 0 1 1 '#FFD84A' '#FFD84A'), 98, 208, 60, 12)
$s = Star 128 92 38 16
$g.FillPath((Grad 54 54 76 76 '#FFFFFF' '#FFE27A'), $s); $g.DrawPath((Pen '#B85E00' 6), $s)
Shine $g 62 40 40 80 100
Save $b $g 'trophy'

# ---------- Rebirth (dos flechas en cÃ­rculo) ----------
$b, $g = New-Canvas
$rect = New-Object System.Drawing.RectangleF 50, 50, 156, 156
foreach ($start in 200, 20) {
	$g.DrawArc((Pen '#2B0B4A' 58), $rect, $start, 115)
}
foreach ($start in 200, 20) {
	$pen = New-Object System.Drawing.Pen ((Grad 30 30 196 196 '#E39BFF' '#7B2FF7')), 40; $pen.StartCap = 'Round'
	$g.DrawArc($pen, $rect, $start, 115)
}
foreach ($end in 315, 135) {
	$a = $end * [Math]::PI / 180; $cx = 128 + [Math]::Cos($a) * 78; $cy = 128 + [Math]::Sin($a) * 78
	$t = $a + [Math]::PI / 2
	$tip = New-Object System.Drawing.PointF ($cx + [Math]::Cos($t) * 62), ($cy + [Math]::Sin($t) * 62)
	$l = New-Object System.Drawing.PointF ($cx + [Math]::Cos($a) * 38), ($cy + [Math]::Sin($a) * 38)
	$r = New-Object System.Drawing.PointF ($cx - [Math]::Cos($a) * 38), ($cy - [Math]::Sin($a) * 38)
	$tri = New-Object System.Drawing.Drawing2D.GraphicsPath; $tri.AddPolygon(@($tip, $l, $r))
	$g.FillPath((Grad 20 20 216 216 '#F0B8FF' '#8D3BFF'), $tri); $g.DrawPath((Pen '#2B0B4A' 10), $tri)
}
Shine $g 70 36 90 28 90
Save $b $g 'rebirth'

# ---------- Huella ----------
$b, $g = New-Canvas
$fill = Grad 20 20 216 216 '#9CF0FF' '#1E7BFF'; $line = Pen '#0B2A5A' 12
$g.FillEllipse($fill, 62, 112, 132, 112); $g.DrawEllipse($line, 62, 112, 132, 112)
foreach ($t in @(@(26, 82, 50, 64), @(70, 30, 52, 68), @(134, 30, 52, 68), @(180, 82, 50, 64))) {
	$g.FillEllipse($fill, $t[0], $t[1], $t[2], $t[3]); $g.DrawEllipse($line, $t[0], $t[1], $t[2], $t[3])
}
Shine $g 84 124 60 24 120
Save $b $g 'paw'

# ---------- Flecha de mejora ----------
$b, $g = New-Canvas
$arrow = New-Object System.Drawing.Drawing2D.GraphicsPath
$arrow.AddPolygon(@(
	(New-Object System.Drawing.PointF 128, 16), (New-Object System.Drawing.PointF 236, 124),
	(New-Object System.Drawing.PointF 170, 124), (New-Object System.Drawing.PointF 170, 236),
	(New-Object System.Drawing.PointF 86, 236), (New-Object System.Drawing.PointF 86, 124),
	(New-Object System.Drawing.PointF 20, 124)))
$g.FillPath((Grad 16 16 224 224 '#C6FF7A' '#18A84A'), $arrow); $g.DrawPath((Pen '#0B3D1A' 14), $arrow)
Shine $g 96 52 40 120 90
Save $b $g 'upgrade'

# ---------- Medalla ----------
$b, $g = New-Canvas
$left = New-Object System.Drawing.Drawing2D.GraphicsPath; $left.AddPolygon(@((New-Object System.Drawing.PointF 62, 10), (New-Object System.Drawing.PointF 120, 10), (New-Object System.Drawing.PointF 140, 120), (New-Object System.Drawing.PointF 96, 120)))
$right = New-Object System.Drawing.Drawing2D.GraphicsPath; $right.AddPolygon(@((New-Object System.Drawing.PointF 194, 10), (New-Object System.Drawing.PointF 136, 10), (New-Object System.Drawing.PointF 116, 120), (New-Object System.Drawing.PointF 160, 120)))
$g.FillPath((Grad 0 0 256 130 '#FF6B6B' '#C2183A'), $left); $g.DrawPath((Pen '#3A0A14' 10), $left)
$g.FillPath((Grad 0 0 256 130 '#6BC1FF' '#1F5FD1'), $right); $g.DrawPath((Pen '#0B1F4A' 10), $right)
$g.FillEllipse((Grad 50 92 156 156 '#FFE766' '#E8860C'), 50, 92, 156, 156); $g.DrawEllipse((Pen '#4A2500' 12), 50, 92, 156, 156)
$s = Star 128 172 48 20
$g.FillPath((Grad 120 120 100 100 '#FFFBD6' '#FFC93C'), $s); $g.DrawPath((Pen '#B85E00' 6), $s)
Shine $g 76 104 80 30 110
Save $b $g 'medal'

# ---------- Carrito ----------
$b, $g = New-Canvas
$basket = New-Object System.Drawing.Drawing2D.GraphicsPath
$basket.AddPolygon(@((New-Object System.Drawing.PointF 50, 66), (New-Object System.Drawing.PointF 236, 66), (New-Object System.Drawing.PointF 206, 166), (New-Object System.Drawing.PointF 76, 166)))
$g.DrawLines((Pen '#0B3D1A' 26), @((New-Object System.Drawing.PointF 14, 36), (New-Object System.Drawing.PointF 46, 36), (New-Object System.Drawing.PointF 80, 186), (New-Object System.Drawing.PointF 210, 186)))
$g.DrawLines((Pen '#E8FFE0' 12), @((New-Object System.Drawing.PointF 14, 36), (New-Object System.Drawing.PointF 46, 36), (New-Object System.Drawing.PointF 80, 186), (New-Object System.Drawing.PointF 210, 186)))
$g.FillPath((Grad 50 66 186 100 '#C6FF7A' '#18A84A'), $basket); $g.DrawPath((Pen '#0B3D1A' 12), $basket)
foreach ($x in 82, 182) { $g.FillEllipse((Grad 0 196 1 44 '#5A5A66' '#24242C'), $x, 196, 40, 40); $g.DrawEllipse((Pen '#101014' 9), $x, 196, 40, 40) }
Shine $g 80 76 90 22 110
Save $b $g 'cart'

"ok"


# ---------- Engranaje (Ajustes) ----------
$b, $g = New-Canvas
$gear = New-Object System.Drawing.Drawing2D.GraphicsPath
$pts = New-Object 'System.Drawing.PointF[]' 48
for ($i = 0; $i -lt 48; $i++) {
	$tooth = [Math]::Floor($i / 3) % 2
	$r = if ($tooth -eq 0) { 112 } else { 86 }
	$a = ($i / 48) * 2 * [Math]::PI + [Math]::PI / 48
	$pts[$i] = New-Object System.Drawing.PointF (128 + [Math]::Cos($a) * $r), (128 + [Math]::Sin($a) * $r)
}
$gear.AddPolygon($pts)
$gear.AddEllipse(88, 88, 80, 80)
$gear.FillMode = 'Alternate'
$g.FillPath((Grad 16 16 224 224 '#B8E4FF' '#2E6FD8'), $gear); $g.DrawPath((Pen '#0B1F4A' 12), $gear)
Shine $g 70 40 80 26 100
Save $b $g 'gear'
