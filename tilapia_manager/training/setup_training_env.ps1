param(
    [string]$VenvDir = ".venv-train"
)

$ErrorActionPreference = "Stop"

Write-Host "Setting up training environment in '$VenvDir'..."

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw "Python is not available in PATH. Install Python 3.10+ first."
}

python -m venv $VenvDir

$activateScript = Join-Path $VenvDir "Scripts\Activate.ps1"
if (-not (Test-Path $activateScript)) {
    throw "Could not find activation script at $activateScript"
}

. $activateScript

python -m pip install --upgrade pip
pip install -r requirements-train.txt

Write-Host "Training environment is ready."
Write-Host "Next steps:"
Write-Host "  1) .\$VenvDir\Scripts\Activate.ps1"
Write-Host "  2) python train_model.py"
