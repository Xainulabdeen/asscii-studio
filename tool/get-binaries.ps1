# Fetches what is too large to keep in git: FFmpeg, ONNX Runtime and the depth
# model. About 250 MB. Files that are already there are left alone unless -Force.
#
#   powershell -ExecutionPolicy Bypass -File tool\get-binaries.ps1
param([switch]$Force)

$ErrorActionPreference = 'Stop'
# The progress bar makes downloads in Windows PowerShell many times slower.
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol =
    [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$thirdParty = Join-Path (Split-Path $PSScriptRoot -Parent) 'third_party'
$work = Join-Path ([IO.Path]::GetTempPath()) ('ascii-studio-' + [Guid]::NewGuid())

# BtbN rebuilds "latest" often, so there is no fixed checksum for FFmpeg.
$ffmpegUrl = 'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-n9.1-latest-win64-lgpl-shared-9.1.zip'
$onnxUrl = 'https://github.com/microsoft/onnxruntime/releases/download/v1.28.0/onnxruntime-win-x64-1.28.0.zip'
$onnxSha = '18370c375f07357fa5874344a9d9ac17e6b6fe1eb18b1dd209d79483b4470257'
$modelUrl = 'https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/main/onnx/model.onnx'
$modelSha = 'afb6a5c28f3b6bf1618c6e43f02073ef9dfdc70e937502d51603e57b0a1df10c'

function Save-Url($url, $path) {
    Write-Host "Downloading $url"
    Invoke-WebRequest -Uri $url -OutFile $path -UseBasicParsing
}

# Unpacks a zip into its own new folder and returns the wanted file from it.
function Get-FromZip($url, $name, $wanted) {
    $zip = Join-Path $work "$name.zip"
    Save-Url $url $zip
    $to = Join-Path $work $name
    Expand-Archive -LiteralPath $zip -DestinationPath $to
    $found = Get-ChildItem -LiteralPath $to -Recurse -Filter $wanted | Select-Object -First 1
    if (-not $found) { throw "$wanted is not in $url" }
    return $found
}

function Assert-Sha256($path, $expected) {
    $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    if ($actual -ne $expected) { throw "$path is not the expected file (SHA-256 $actual)." }
}

New-Item -ItemType Directory -Path $work | Out-Null
try {
    $ffmpeg = Join-Path $thirdParty 'ffmpeg'
    if ($Force -or -not (Test-Path (Join-Path $ffmpeg 'ffprobe.exe'))) {
        $bin = (Get-FromZip $ffmpegUrl 'ffmpeg' 'ffmpeg.exe').Directory.FullName
        Get-ChildItem -LiteralPath $bin -Filter '*.dll' | Copy-Item -Destination $ffmpeg -Force
        Copy-Item -LiteralPath (Join-Path $bin 'ffmpeg.exe') -Destination $ffmpeg -Force
        # Last, so a copy that stopped halfway is done again next time.
        Copy-Item -LiteralPath (Join-Path $bin 'ffprobe.exe') -Destination $ffmpeg -Force
    } else {
        Write-Host 'FFmpeg is already there.'
    }

    $runtime = Join-Path $thirdParty 'onnxruntime\onnxruntime.dll'
    if ($Force -or -not (Test-Path $runtime)) {
        $made = (Get-FromZip $onnxUrl 'onnxruntime' 'onnxruntime.dll').FullName
        Assert-Sha256 $made $onnxSha
        Copy-Item -LiteralPath $made -Destination $runtime -Force
    } else {
        Write-Host 'ONNX Runtime is already there.'
    }

    $model = Join-Path $thirdParty 'depth\depth_anything_v2_small.onnx'
    if ($Force -or -not (Test-Path $model)) {
        $made = Join-Path $work 'model.onnx'
        Save-Url $modelUrl $made
        Assert-Sha256 $made $modelSha
        Copy-Item -LiteralPath $made -Destination $model -Force
    } else {
        Write-Host 'The depth model is already there.'
    }
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host 'Done. Next: flutter pub get, then flutter run -d windows'
