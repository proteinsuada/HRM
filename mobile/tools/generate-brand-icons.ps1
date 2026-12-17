$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$taskMobileRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$taskLogoPath = Join-Path $taskMobileRoot 'assets\branding\pg-management-logo.png'
$taskAdaptivePath = Join-Path $taskMobileRoot 'assets\branding\pg-management-adaptive.png'
if (-not (Test-Path -LiteralPath $taskLogoPath) -or -not (Test-Path -LiteralPath $taskAdaptivePath)) {
    throw 'Both PG Management master PNGs must be present in assets/branding.'
}

function Write-BrandIcon {
    param([System.Drawing.Image]$Source, [int]$Size, [string]$RelativePath)
    $taskDestination = Join-Path $taskMobileRoot $RelativePath
    New-Item -ItemType Directory -Path (Split-Path -Parent $taskDestination) -Force | Out-Null
    $taskBitmap = [System.Drawing.Bitmap]::new($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $taskGraphics = [System.Drawing.Graphics]::FromImage($taskBitmap)
    try {
        $taskGraphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $taskGraphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $taskGraphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $taskGraphics.DrawImage($Source, [System.Drawing.Rectangle]::new(0, 0, $Size, $Size))
        $taskBitmap.Save($taskDestination, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $taskGraphics.Dispose()
        $taskBitmap.Dispose()
    }
}

$taskLogo = [System.Drawing.Image]::FromFile($taskLogoPath)
$taskAdaptive = [System.Drawing.Image]::FromFile($taskAdaptivePath)
try {
    if ($taskLogo.Width -ne $taskLogo.Height -or $taskAdaptive.Width -ne $taskAdaptive.Height) {
        throw 'Launcher icon masters must be square.'
    }
    $taskAndroidSizes = @(
        @{Density='mdpi'; Icon=48; Adaptive=108},
        @{Density='hdpi'; Icon=72; Adaptive=162},
        @{Density='xhdpi'; Icon=96; Adaptive=216},
        @{Density='xxhdpi'; Icon=144; Adaptive=324},
        @{Density='xxxhdpi'; Icon=192; Adaptive=432}
    )
    foreach ($taskSize in $taskAndroidSizes) {
        $taskFolder = "android\app\src\main\res\mipmap-$($taskSize.Density)"
        Write-BrandIcon $taskLogo $taskSize.Icon "$taskFolder\ic_launcher.png"
        Write-BrandIcon $taskAdaptive $taskSize.Adaptive "$taskFolder\ic_launcher_foreground.png"
    }
    Write-BrandIcon $taskLogo 256 'android\app\src\main\res\drawable-nodpi\pg_splash_logo.png'
    $taskIosFolder = 'ios\Runner\Assets.xcassets\AppIcon.appiconset'
    $taskContents = Get-Content -LiteralPath (Join-Path $taskMobileRoot "$taskIosFolder\Contents.json") -Raw | ConvertFrom-Json
    foreach ($taskSlot in $taskContents.images) {
        if (-not $taskSlot.filename) { continue }
        $taskPoints = [double]::Parse(($taskSlot.size -split 'x')[0], [System.Globalization.CultureInfo]::InvariantCulture)
        $taskScale = [double]::Parse($taskSlot.scale.TrimEnd('x'), [System.Globalization.CultureInfo]::InvariantCulture)
        Write-BrandIcon $taskLogo ([int]($taskPoints * $taskScale)) "$taskIosFolder\$($taskSlot.filename)"
    }
    foreach ($taskSize in @(192,512)) {
        Write-BrandIcon $taskLogo $taskSize "web\icons\Icon-$taskSize.png"
        Write-BrandIcon $taskLogo $taskSize "web\icons\Icon-maskable-$taskSize.png"
    }
    Write-BrandIcon $taskLogo 32 'web\favicon.png'
    Write-Host 'Generated PG Management Android, iOS and Web icons from the master artwork.'
} finally {
    $taskLogo.Dispose()
    $taskAdaptive.Dispose()
}
