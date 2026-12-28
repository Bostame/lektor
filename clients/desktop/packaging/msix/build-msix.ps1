# Builds an unsigned Microsoft Store-ready x64 MSIX package for Lektor Desktop
# using the Windows SDK's built-in makeappx.exe. Microsoft Partner Center automatically
# signs the certified MSIX package with Microsoft's Store certificate.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    [string]$ExePath = "clients/desktop/target/release/lektor-desktop.exe",
    [string]$SourceIcon = "clients/desktop/src-tauri/icons/512x512.png",
    [string]$OutputPath = ""
)

$ErrorActionPreference = "Stop"

# Normalize SemVer (e.g. "v0.8.2" or "0.8.2") to strict 4-part MSIX version "0.8.2.0"
$cleanVer = $Version.Trim().TrimStart("v")
if ($cleanVer -notmatch '^(\d+)\.(\d+)\.(\d+)$') {
    throw "Invalid SemVer '$Version' for MSIX packaging (expected MAJOR.MINOR.PATCH)."
}
$msixVersion = "$cleanVer.0"

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = "dist-windows/Lektor-Windows-x64-v$cleanVer.msix"
}

$repoRoot = (Get-Location).Path
$exeFull = Resolve-Path $ExePath
$iconFull = Resolve-Path $SourceIcon
$templatePath = Resolve-Path "clients/desktop/packaging/msix/AppxManifest.xml.template"

# Locate newest Windows 10/11 SDK x64 makeappx.exe
$makeappx = Get-ChildItem -Path "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\makeappx.exe" -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending |
    Select-Object -First 1 -ExpandProperty FullName
if (-not $makeappx) {
    $cmd = Get-Command makeappx.exe -ErrorAction SilentlyContinue
    if ($cmd) { $makeappx = $cmd.Source }
}
if (-not $makeappx) {
    throw "Windows SDK makeappx.exe not found. Ensure Windows 10/11 SDK is installed."
}

$stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("lektor-msix-stage-" + [Guid]::NewGuid().ToString("N"))
$assetsDir = Join-Path $stageDir "Assets"
New-Item -ItemType Directory -Force -Path $assetsDir | Out-Null

try {
    # 1. Stage executable, Apache-2.0 legal files, and any sidecar DLLs next to the binary
    Copy-Item -Path $exeFull.Path -Destination (Join-Path $stageDir "lektor-desktop.exe")
    $exeDir = Split-Path -Parent $exeFull.Path
    Get-ChildItem -Path $exeDir -Filter "*.dll" -File -ErrorAction SilentlyContinue | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination (Join-Path $stageDir $_.Name)
    }
    foreach ($legal in @("LICENSE", "NOTICE")) {
        $legalPath = Join-Path $repoRoot $legal
        if (Test-Path $legalPath) {
            Copy-Item -Path $legalPath -Destination (Join-Path $stageDir $legal)
        }
    }

    # 2. Render AppxManifest.xml with exact 4-part MSIX version
    $manifestText = (Get-Content -Raw -Encoding UTF8 $templatePath.Path).Replace("__MSIX_VERSION__", $msixVersion)
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $stageDir "AppxManifest.xml"), $manifestText, $utf8NoBom)

    # 3. Generate all required Microsoft Store PNG tile & splash assets from 512x512.png
    Add-Type -AssemblyName System.Drawing
    $srcImg = [System.Drawing.Image]::FromFile($iconFull.Path)
    try {
        function Save-ScaledAsset {
            param([string]$FileName, [int]$CanvasW, [int]$CanvasH, [double]$IconScale = 1.0)
            $bmp = New-Object System.Drawing.Bitmap($CanvasW, $CanvasH, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            try {
                $g.Clear([System.Drawing.Color]::Transparent)
                $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
                $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $side = [int][Math]::Round([Math]::Min($CanvasW, $CanvasH) * $IconScale)
                $x = [int][Math]::Floor(($CanvasW - $side) / 2.0)
                $y = [int][Math]::Floor(($CanvasH - $side) / 2.0)
                $g.DrawImage($srcImg, $x, $y, $side, $side)
                $bmp.Save((Join-Path $assetsDir $FileName), [System.Drawing.Imaging.ImageFormat]::Png)
            } finally {
                $g.Dispose()
                $bmp.Dispose()
            }
        }

        Save-ScaledAsset "StoreLogo.png" 50 50 0.92
        Save-ScaledAsset "Square44x44Logo.png" 44 44 0.92
        Save-ScaledAsset "Square44x44Logo.targetsize-44_altform-unplated.png" 44 44 0.96
        Save-ScaledAsset "Square44x44Logo.targetsize-256_altform-unplated.png" 256 256 0.96
        Save-ScaledAsset "SmallTile.png" 71 71 0.80
        Save-ScaledAsset "Square150x150Logo.png" 150 150 0.62
        Save-ScaledAsset "Wide310x150Logo.png" 310 150 0.66
        Save-ScaledAsset "LargeTile.png" 310 310 0.56
        Save-ScaledAsset "SplashScreen.png" 620 300 0.52
    } finally {
        $srcImg.Dispose()
    }

    # 4. Pack unsigned MSIX (Microsoft Store re-signs automatically on certification)
    $outParent = Split-Path -Parent $OutputPath
    if (-not [string]::IsNullOrWhiteSpace($outParent)) {
        New-Item -ItemType Directory -Force -Path $outParent | Out-Null
    }
    Write-Host "==> Packing MSIX ($msixVersion) with $makeappx..."
    & $makeappx pack /v /o /d $stageDir /p $OutputPath
    if ($LASTEXITCODE -ne 0) {
        throw "makeappx.exe failed with exit code $LASTEXITCODE"
    }
    Write-Host "==> Created Microsoft Store package: $OutputPath"
} finally {
    if (Test-Path $stageDir) {
        Remove-Item -Recurse -Force $stageDir -ErrorAction SilentlyContinue
    }
}
