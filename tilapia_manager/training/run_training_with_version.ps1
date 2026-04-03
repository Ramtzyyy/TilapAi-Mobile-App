param(
    [string]$VersionTag
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw "Python is not available in PATH. Activate your training venv first."
}

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $scriptRoot

try {
    if ([string]::IsNullOrWhiteSpace($VersionTag)) {
        $VersionTag = (Get-Date).ToUniversalTime().ToString("yyyyMMdd-HHmmss")
    }

    Write-Host "Running training pipeline..."
    python train_model.py
    if ($LASTEXITCODE -ne 0) {
        throw "Training failed with exit code $LASTEXITCODE"
    }

    $modelDir = Join-Path $scriptRoot "..\assets\model"
    $archiveDir = Join-Path $modelDir "archive"
    New-Item -ItemType Directory -Path $archiveDir -Force | Out-Null

    $latestModel = Join-Path $modelDir "tilapia.tflite"
    $latestMetadata = Join-Path $modelDir "tilapia_metadata.json"

    if (-not (Test-Path $latestModel)) {
        throw "Expected model not found: $latestModel"
    }
    if (-not (Test-Path $latestMetadata)) {
        throw "Expected metadata not found: $latestMetadata"
    }

    $versionedModel = Join-Path $archiveDir ("tilapia_{0}.tflite" -f $VersionTag)
    $versionedMetadata = Join-Path $archiveDir ("tilapia_metadata_{0}.json" -f $VersionTag)

    Copy-Item -Path $latestModel -Destination $versionedModel -Force
    Copy-Item -Path $latestMetadata -Destination $versionedMetadata -Force

    Write-Host "Training complete."
    Write-Host "Latest model: $latestModel"
    Write-Host "Latest metadata: $latestMetadata"
    Write-Host "Versioned model backup: $versionedModel"
    Write-Host "Versioned metadata backup: $versionedMetadata"
}
finally {
    Pop-Location
}
