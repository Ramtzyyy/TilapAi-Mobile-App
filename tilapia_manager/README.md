# tilapia_manager

A new Flutter project.

## ML Training Setup

To run the model training pipeline with a reproducible environment:

1. Open PowerShell and go to `training`:

	`cd training`

2. Create the dedicated training virtual environment and install packages:

	`./setup_training_env.ps1`

3. Activate the training environment:

	`./.venv-train/Scripts/Activate.ps1`

4. Run training:

	`python train_model.py`

Optional one-command workflow (train + versioned backup artifacts):

	`./run_training_with_version.ps1`

Optional explicit tag for the versioned backup:

	`./run_training_with_version.ps1 -VersionTag v1.0.0`

The training script will export:

- `assets/model/tilapia.tflite`
- `assets/model/tilapia_metadata.json`

The one-command workflow will also archive versioned artifacts in:

- `assets/model/archive/tilapia_<tag>.tflite`
- `assets/model/archive/tilapia_metadata_<tag>.json`

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
