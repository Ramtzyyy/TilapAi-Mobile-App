param(
    [string]$VersionTag
)

$ErrorActionPreference = "Stop"

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $scriptRoot

try {
    # Prefer local training venv interpreter; otherwise fall back to python/py.
    $venvPython = Join-Path $scriptRoot ".venv-train\Scripts\python.exe"
    if (Test-Path $venvPython) {
        $pythonExe = $venvPython
        $pythonBaseArgs = @()
    }
    elseif (Get-Command python -ErrorAction SilentlyContinue) {
        $pythonExe = "python"
        $pythonBaseArgs = @()
    }
    elseif (Get-Command py -ErrorAction SilentlyContinue) {
        $pythonExe = "py"
        $pythonBaseArgs = @("-3")
    }
    else {
        throw "Python is not available in PATH (python/py), and local venv python was not found."
    }

    if ([string]::IsNullOrWhiteSpace($VersionTag)) {
        $VersionTag = (Get-Date).ToUniversalTime().ToString("yyyyMMdd-HHmmss")
    }

    Write-Host "Running training pipeline..."
    Write-Host "Using Python command: $pythonExe $($pythonBaseArgs -join ' ')"
    & $pythonExe @pythonBaseArgs train_model.py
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

    if (Test-Path $versionedModel) {
        throw "Versioned model already exists for tag '$VersionTag': $versionedModel"
    }
    if (Test-Path $versionedMetadata) {
        throw "Versioned metadata already exists for tag '$VersionTag': $versionedMetadata"
    }

    Copy-Item -Path $latestModel -Destination $versionedModel
    Copy-Item -Path $latestMetadata -Destination $versionedMetadata

    Write-Host "Training complete."
    Write-Host "Latest model: $latestModel"
    Write-Host "Latest metadata: $latestMetadata"
    Write-Host "Versioned model backup: $versionedModel"
    Write-Host "Versioned metadata backup: $versionedMetadata"
}
finally {
    Pop-Location
}
