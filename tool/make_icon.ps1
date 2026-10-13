# ============================================================
# make_icon.ps1 —— 从像素画源图生成应用图标全套尺寸
#
# 用法（在项目根目录）：
#   powershell -ExecutionPolicy Bypass -File tool\make_icon.ps1
#
# 处理原则：
#   1. 只做"最近邻"整数倍放大 —— 像素保持锐利方块，绝不模糊
#   2. 圆角在源图像素网格上计算（阶梯状），放大后依然是像素风
#   3. 生成 Android 各密度 ic_launcher.png / ic_launcher_round.png
#      以及预览图 icon_preview.png（先看预览，确认后再覆盖 res）
#
# 输入：项目根目录的 zuopinjindu2.ico（也支持直接放 png/jpg 源图，用 -source 指定）
# 输出：项目根目录 icon_preview.png + tool\out\ 下的各尺寸 PNG
# ============================================================
param(
    [string]$source = "",          # 源图路径，默认找项目根目录的 zuopinjindu2.ico
    [double]$radiusRatio = 0,      # 圆角半径 = 源图边长的比例；0 = 不切圆角（系统遮罩自动裁形）
    [switch]$apply                 # 是否把结果写入 android/res（不加则只出预览）
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $PSScriptRoot   # 项目根目录
if ($source -eq "") {
    $source = Join-Path $root 'zuopinjindu2.ico'
}
if ($source -eq "") {
    $png = Get-ChildItem $root -File -Include *.png, *.jpg -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike 'icon_*' -and $_.Name -notlike 'pm_*' } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($png) { $source = $png.FullName }
}
if (-not (Test-Path $source)) { throw "找不到源图: $source" }
Write-Output "源图: $source"

# ---------- 1. 读出源位图（ico 需要解析条目） ----------
function Get-SourceBitmap([string]$path) {
    if ([IO.Path]::GetExtension($path).ToLower() -ne '.ico') {
        return New-Object System.Drawing.Bitmap($path)
    }
    $b = [IO.File]::ReadAllBytes($path)
    $n = [BitConverter]::ToUInt16($b, 4)
    $best = $null
    for ($i = 0; $i -lt $n; $i++) {
        $o = 6 + 16 * $i
        $w = [int]$b[$o];     if ($w -eq 0) { $w = 256 }
        $h = [int]$b[$o + 1]; if ($h -eq 0) { $h = 256 }
        $sz  = [BitConverter]::ToUInt32($b, $o + 8)
        $off = [BitConverter]::ToUInt32($b, $o + 12)
        $png = ($b[$off] -eq 0x89 -and $b[$off + 1] -eq 0x50 -and $b[$off + 2] -eq 0x4E)
        [Console]::WriteLine(("  条目: {0}x{1}  {2}B  PNG={3}" -f $w, $h, $sz, $png))
        if ($best -eq $null -or $sz -gt $best.Size) {
            $best = [pscustomobject]@{ W = $w; H = $h; Size = [int]$sz; Off = [int]$off; Png = $png }
        }
    }
    if ($best -eq $null) { throw 'ICO 里没有图像条目' }
    if ($best.Png) {
        $img = $b[$best.Off..($best.Off + $best.Size - 1)]
        $ms = New-Object System.IO.MemoryStream(, $img)
        return New-Object System.Drawing.Bitmap($ms)
    }
    # BMP 条目：交给 Icon 解码器，透明通道才正确；按最大尺寸请求
    $ic = New-Object System.Drawing.Icon($path, $best.W, $best.H)
    return $ic.ToBitmap()
}

$raw = Get-SourceBitmap $source
$max = [Math]::Max($raw.Width, $raw.Height)
# 非正方形就透明补齐成正方形（居中）
$src = New-Object System.Drawing.Bitmap($max, $max, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($src)
$g.Clear([System.Drawing.Color]::Transparent)
$g.DrawImage($raw, [int](($max - $raw.Width) / 2), [int](($max - $raw.Height) / 2))
$g.Dispose()
Write-Output ("源图尺寸: {0}x{1} -> 画布 {2}x{2}" -f $raw.Width, $raw.Height, $max)
$raw.Dispose()

$S = $max
# ---------- 2. 整数倍最近邻放大到 512 左右 ----------
$f = [Math]::Max(1, [int][Math]::Round(512.0 / $S))
if ($S * $f -gt 700) { $f = [Math]::Max(1, [int][Math]::Floor(512.0 / $S)) }
$N = $S * $f
Write-Output ("放大: {0}x -> {1}x{1}" -f $f, $N)

# ---------- 3. 读源像素 + 生成像素风圆角遮罩 ----------
$srcPx = New-Object 'object[,]' $S, $S
for ($y = 0; $y -lt $S; $y++) {
    for ($x = 0; $x -lt $S; $x++) { $srcPx[$x, $y] = $src.GetPixel($x, $y) }
}
# radiusRatio <= 0：不切圆角（Android 8+ 自适应图标由系统遮罩裁形）；
# 想要像素风圆角传 -radiusRatio 0.25 之类，半径按源图像素网格算。
$r = 0
if ($radiusRatio -gt 0) { $r = [Math]::Max(2, [int][Math]::Round($S * $radiusRatio)) }
$c0 = $r
$c1 = $S - 1 - $r
$mask = New-Object 'bool[,]' $S, $S
for ($y = 0; $y -lt $S; $y++) {
    for ($x = 0; $x -lt $S; $x++) {
        $inside = $true
        if ($x -lt $r -and $y -lt $r) {
            $dx = $x - $c0; $dy = $y - $c0
            if ($dx * $dx + $dy * $dy -gt $r * $r) { $inside = $false }
        } elseif ($x -ge ($S - $r) -and $y -lt $r) {
            $dx = $x - $c1; $dy = $y - $c0
            if ($dx * $dx + $dy * $dy -gt $r * $r) { $inside = $false }
        } elseif ($x -lt $r -and $y -ge ($S - $r)) {
            $dx = $x - $c0; $dy = $y - $c1
            if ($dx * $dx + $dy * $dy -gt $r * $r) { $inside = $false }
        } elseif ($x -ge ($S - $r) -and $y -ge ($S - $r)) {
            $dx = $x - $c1; $dy = $y - $c1
            if ($dx * $dx + $dy * $dy -gt $r * $r) { $inside = $false }
        }
        $mask[$x, $y] = $inside
    }
}
Write-Output ("圆角半径: {0} 源像素（放大后 {1}px）" -f $r, ($r * $f))

# ---------- 4. 生成放大+圆角结果 ----------
$out = New-Object System.Drawing.Bitmap($N, $N, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
for ($py = 0; $py -lt $N; $py++) {
    $sy = [int]($py / $f)
    for ($px = 0; $px -lt $N; $px++) {
        $sx = [int]($px / $f)
        # 注意：PS 5.1 无法解析"方法参数内嵌套逗号索引"，必须先取出变量
        $color = $srcPx[$sx, $sy]
        if ($mask[$sx, $sy]) { $out.SetPixel($px, $py, $color) }
    }
}

# ---------- 5. 输出预览 ----------
$preview = Join-Path $root 'icon_preview.png'
$out.Save($preview, [Drawing.Imaging.ImageFormat]::Png)
Write-Output ("预览图: {0} ({1} B)" -f $preview, (Get-Item $preview).Length)

# ---------- 6. 可选：写入 Android res ----------
# 渲染：源图整数倍 [k] 最近邻放大到 [art] 像素，居中画到 [canvas] 画布。
# 注意 PS 5.1 解析限制：方法参数里不能直接写 $a[$i,$j]，必须先取出变量。
function New-IconBitmap([int]$art, [int]$canvas) {
    $bmp = New-Object System.Drawing.Bitmap($canvas, $canvas, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $off = [int](($canvas - $art) / 2)
    $k = [int]($art / $S)
    for ($py = 0; $py -lt $art; $py++) {
        $sy = [int]($py / $k)
        $dy = $py + $off
        for ($px = 0; $px -lt $art; $px++) {
            $sx = [int]($px / $k)
            if ($mask[$sx, $sy]) {
                $color = $srcPx[$sx, $sy]
                $bmp.SetPixel($px + $off, $dy, $color)
            }
        }
    }
    return $bmp
}

if ($apply) {
    $resDir = Join-Path $root 'android\app\src\main\res'
    # 密度倍率（160dpi = 1.0）
    $densities = [ordered]@{ 'mdpi' = 1.0; 'hdpi' = 1.5; 'xhdpi' = 2.0; 'xxhdpi' = 3.0; 'xxxhdpi' = 4.0 }

    foreach ($d in $densities.Keys) {
        $dp = $densities[$d]

        # (1) 传统图标：规范 48dp × 倍率，取最接近的整数倍——像素网格完整优先于尺寸绝对精确。
        $target = [int](48 * $dp)
        $k = [Math]::Max(1, [int][Math]::Floor(($target / [double]$S) + 0.5))
        $size = $S * $k
        $dir = Join-Path $resDir "mipmap-$d"
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $bmp = New-IconBitmap $size $size
        $bmp.Save((Join-Path $dir 'ic_launcher.png'), [Drawing.Imaging.ImageFormat]::Png)
        $bmp.Save((Join-Path $dir 'ic_launcher_round.png'), [Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        [Console]::WriteLine(("  mipmap-{0}/ic_launcher: {1}x{1}（规范 {2}）" -f $d, $size, $target))

        # (2) 自适应图标前景：画面占 108dp 画布正中的 72dp 安全区（比例 72:108）。
        $k2 = [Math]::Max(1, [int][Math]::Floor((72 * $dp / [double]$S) + 0.5))
        $art = $S * $k2
        $canvas = [int]($art * 108 / 72)
        $fg = New-IconBitmap $art $canvas
        $fg.Save((Join-Path $dir 'ic_launcher_foreground.png'), [Drawing.Imaging.ImageFormat]::Png)
        $fg.Dispose()
        [Console]::WriteLine(("  mipmap-{0}/ic_launcher_foreground: {1}x{1}（画面 {2}px）" -f $d, $canvas, $art))
    }

    # (3) 背景色：取源图中线最左侧不透明像素（即画的边框色），与画风一致。
    $edge = $null
    $midY = [int]($S / 2)
    for ($x = 0; $x -lt $S; $x++) {
        $c = $srcPx[$x, $midY]
        if ($c.A -gt 0) { $edge = $c; break }
    }
    if ($edge -eq $null) { $edge = [System.Drawing.Color]::Black }
    $colorHex = '#{0:X2}{1:X2}{2:X2}' -f $edge.R, $edge.G, $edge.B
    $colorXml = @"
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- 自适应图标背景色，取自像素画边框 -->
    <color name="ic_launcher_background">$colorHex</color>
</resources>
"@
    [IO.File]::WriteAllText((Join-Path $resDir 'values\ic_launcher_background.xml'), $colorXml, (New-Object Text.UTF8Encoding($false)))

    # (4) Android 8.0+ 自适应图标（manifest 只引用 @mipmap/ic_launcher）。
    $adaptiveXml = @"
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
"@
    $anydpi = Join-Path $resDir 'mipmap-anydpi-v26'
    New-Item -ItemType Directory -Force -Path $anydpi | Out-Null
    [IO.File]::WriteAllText((Join-Path $anydpi 'ic_launcher.xml'), $adaptiveXml, (New-Object Text.UTF8Encoding($false)))
    [Console]::WriteLine("  背景色 $colorHex 已写入，自适应图标 mipmap-anydpi-v26/ic_launcher.xml 已生成")
    Write-Output '完成。重建 APK 后生效。'
}
$out.Dispose(); $src.Dispose()
