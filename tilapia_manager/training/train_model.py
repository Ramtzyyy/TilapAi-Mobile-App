import tensorflow as tf
from tensorflow import keras
from tensorflow.keras import layers
from tensorflow.keras.callbacks import EarlyStopping, ReduceLROnPlateau
import matplotlib.pyplot as plt
import numpy as np
import os
import json
from datetime import datetime, timezone

# ========== CONFIGURATION ==========
DATASET_DIR = "dataset"          # folder with Fry/, Booster/, etc.
IMAGE_SIZE = (224, 224)           # must match app's inputSize (224)
BATCH_SIZE = 32
EPOCHS = 30                       # initial training epochs
FINE_TUNE_EPOCHS = 20             # fine-tuning epochs
MODEL_NAME = "tilapia"
HOLDOUT_SPLIT = 0.2               # 20% holdout, later split into val + test
VAL_FRACTION_OF_HOLDOUT = 0.5     # 10% val + 10% test from full dataset
AUG_ZOOM_FACTOR = (-0.65, 0.35)   # emphasize zoom-out (tiny fish) + zoom-in (close fish)
AUG_BRIGHTNESS_FACTOR = (-0.5, 0.5)  # darker and brighter scenes
AUG_CONTRAST_FACTOR = 0.4

# ========== 1. LOAD DATASET ==========
print("Loading dataset...")

train_ds = keras.utils.image_dataset_from_directory(
    DATASET_DIR,
    validation_split=HOLDOUT_SPLIT,
    subset="training",
    seed=42,
    image_size=IMAGE_SIZE,
    batch_size=BATCH_SIZE,
    label_mode="int",
)

holdout_ds = keras.utils.image_dataset_from_directory(
    DATASET_DIR,
    validation_split=HOLDOUT_SPLIT,
    subset="validation",
    seed=42,
    image_size=IMAGE_SIZE,
    batch_size=BATCH_SIZE,
    label_mode="int",
)

holdout_batches = int(tf.data.experimental.cardinality(holdout_ds).numpy())
if holdout_batches < 2:
    raise ValueError(
        "Holdout split produced fewer than 2 batches. Increase dataset size or reduce BATCH_SIZE."
    )

val_batches = max(1, int(round(holdout_batches * VAL_FRACTION_OF_HOLDOUT)))
if val_batches >= holdout_batches:
    val_batches = holdout_batches - 1

val_ds = holdout_ds.take(val_batches)
test_ds = holdout_ds.skip(val_batches)

print(f"Dataset batches -> train: {int(tf.data.experimental.cardinality(train_ds).numpy())}, "
      f"val: {int(tf.data.experimental.cardinality(val_ds).numpy())}, "
      f"test: {int(tf.data.experimental.cardinality(test_ds).numpy())}")

class_names = train_ds.class_names
print(f"Classes found: {class_names}")
print(f"  → Make sure order matches your app: ['Booster', 'Finisher', 'Fry', 'Grower', 'Starter']")
print(f"  → TensorFlow sorts them alphabetically!")

# ========== COMPUTE CLASS WEIGHTS (handle imbalance) ==========
print("\nComputing class weights...")
train_labels = []
for _, labels in train_ds.unbatch():
    train_labels.append(labels.numpy())
train_labels = np.array(train_labels)

from sklearn.utils.class_weight import compute_class_weight
class_weights_array = compute_class_weight('balanced', classes=np.unique(train_labels), y=train_labels)
class_weight_dict = dict(enumerate(class_weights_array))
print(f"Class weights: {dict(zip(class_names, class_weights_array))}")

# Count images per class
print("\nDataset distribution:")
for i, name in enumerate(class_names):
    count = np.sum(train_labels == i)
    print(f"  {name}: {count} training images")

# Performance optimization
AUTOTUNE = tf.data.AUTOTUNE
train_ds = train_ds.cache().shuffle(1000).prefetch(buffer_size=AUTOTUNE)
val_ds = val_ds.cache().prefetch(buffer_size=AUTOTUNE)
test_ds = test_ds.cache().prefetch(buffer_size=AUTOTUNE)

# ========== 2. BUILD MODEL (EfficientNetB0) ==========
print("Building model...")

# Data augmentation tuned for look-alike stages (e.g., Fry vs Booster):
# stronger scale variation and wider lighting variation.
data_augmentation = keras.Sequential([
    layers.RandomFlip("horizontal_and_vertical"),
    layers.RandomRotation(0.5),
    layers.RandomZoom(
        height_factor=AUG_ZOOM_FACTOR,
        width_factor=AUG_ZOOM_FACTOR,
        fill_mode="reflect",
    ),
    layers.RandomBrightness(
        factor=AUG_BRIGHTNESS_FACTOR,
        value_range=(0, 255),
    ),
    layers.RandomContrast(AUG_CONTRAST_FACTOR),
    layers.RandomTranslation(0.15, 0.15), # shift fish position in frame
])

# Use EfficientNetB0 pretrained on ImageNet (transfer learning)
base_model = keras.applications.EfficientNetB0(
    input_shape=(224, 224, 3),
    include_top=False,
    weights="imagenet",
)
base_model.trainable = False  # Freeze base model initially

# Build the full model
inputs = keras.Input(shape=(224, 224, 3))
x = data_augmentation(inputs)

# EfficientNet has built-in preprocessing (scales to [-1, 1])
x = keras.applications.efficientnet.preprocess_input(x)
x = base_model(x, training=False)
x = layers.GlobalAveragePooling2D()(x)
x = layers.Dropout(0.3)(x)
outputs = layers.Dense(len(class_names), activation="softmax")(x)

model = keras.Model(inputs, outputs)

model.compile(
    optimizer=keras.optimizers.Adam(learning_rate=0.001),
    loss="sparse_categorical_crossentropy",
    metrics=["accuracy"],
)

model.summary()

# ========== 3. TRAIN ==========
print(f"\nTraining for {EPOCHS} epochs (with early stopping)...")

early_stop = EarlyStopping(
    monitor="val_loss",
    patience=7,
    restore_best_weights=True,
    verbose=1,
)

reduce_lr = ReduceLROnPlateau(
    monitor="val_loss",
    factor=0.5,
    patience=3,
    min_lr=1e-6,
    verbose=1,
)

history = model.fit(
    train_ds,
    validation_data=val_ds,
    epochs=EPOCHS,
    callbacks=[early_stop, reduce_lr],
    class_weight=class_weight_dict,
)

# ========== 4. FINE-TUNE (optional, improves accuracy) ==========
print("\nFine-tuning...")
base_model.trainable = True

# Freeze all layers except the last 20
for layer in base_model.layers[:-20]:
    layer.trainable = False

model.compile(
    optimizer=keras.optimizers.Adam(learning_rate=0.0001),  # lower LR
    loss="sparse_categorical_crossentropy",
    metrics=["accuracy"],
)

early_stop_fine = EarlyStopping(
    monitor="val_loss",
    patience=5,
    restore_best_weights=True,
    verbose=1,
)

reduce_lr_fine = ReduceLROnPlateau(
    monitor="val_loss",
    factor=0.5,
    patience=2,
    min_lr=1e-7,
    verbose=1,
)

history_fine = model.fit(
    train_ds,
    validation_data=val_ds,
    epochs=FINE_TUNE_EPOCHS,
    callbacks=[early_stop_fine, reduce_lr_fine],
    class_weight=class_weight_dict,
)

# ========== 5. EVALUATE ==========
val_loss, val_accuracy = model.evaluate(val_ds)
test_loss, test_accuracy = model.evaluate(test_ds)
print(f"\nFinal Validation Accuracy: {val_accuracy * 100:.1f}%")
print(f"Final Validation Loss: {val_loss:.4f}")
print(f"Final Test Accuracy: {test_accuracy * 100:.1f}%")
print(f"Final Test Loss: {test_loss:.4f}")

# ========== 5b. CONFUSION MATRIX & PER-CLASS REPORT ==========
print("\nGenerating confusion matrix and per-class metrics...")

# Collect all predictions and true labels
y_true = []
y_pred = []
for images, labels in test_ds:
    predictions = model.predict(images, verbose=0)
    y_pred.extend(np.argmax(predictions, axis=1))
    y_true.extend(labels.numpy())

y_true = np.array(y_true)
y_pred = np.array(y_pred)

# Confusion Matrix
from sklearn.metrics import confusion_matrix, classification_report
cm = confusion_matrix(y_true, y_pred)

fig, ax = plt.subplots(figsize=(8, 6))
im = ax.imshow(cm, interpolation='nearest', cmap=plt.cm.Blues)
ax.set_title('Confusion Matrix')
plt.colorbar(im, ax=ax)
tick_marks = np.arange(len(class_names))
ax.set_xticks(tick_marks)
ax.set_xticklabels(class_names, rotation=45, ha='right')
ax.set_yticks(tick_marks)
ax.set_yticklabels(class_names)

# Add text annotations to each cell
thresh = cm.max() / 2.
for i in range(cm.shape[0]):
    for j in range(cm.shape[1]):
        ax.text(j, i, format(cm[i, j], 'd'),
                ha='center', va='center',
                color='white' if cm[i, j] > thresh else 'black')

ax.set_ylabel('Actual')
ax.set_xlabel('Predicted')
plt.tight_layout()
plt.savefig('confusion_matrix.png')
plt.close()
print('Confusion matrix saved to confusion_matrix.png')

# Classification Report
report = classification_report(y_true, y_pred, target_names=class_names)
print(f"\nClassification Report:\n{report}")

# Per-class accuracy
print("\nPer-Class Accuracy:")
for i, name in enumerate(class_names):
    mask = y_true == i
    if mask.sum() > 0:
        class_acc = (y_pred[mask] == i).sum() / mask.sum() * 100
        print(f"  {name}: {class_acc:.1f}% ({(y_pred[mask] == i).sum()}/{mask.sum()})")
    
    # Show what this class gets confused with
    misclassified = y_pred[mask & (y_pred != i)]
    if len(misclassified) > 0:
        from collections import Counter
        confused = Counter(misclassified)
        confused_str = ", ".join([f"{class_names[k]}: {v}" for k, v in confused.most_common()])
        print(f"    Confused with: {confused_str}")

# ========== 6. CONVERT TO TFLITE ==========
print("\nConverting to TFLite...")

converter = tf.lite.TFLiteConverter.from_keras_model(model)
converter.target_spec.supported_ops = [
    tf.lite.OpsSet.TFLITE_BUILTINS,
]
converter.optimizations = [tf.lite.Optimize.DEFAULT]

tflite_model = converter.convert()

# Save to your Flutter app's assets folder
output_path = os.path.join("..", "assets", "model", "tilapia.tflite")
with open(output_path, "wb") as f:
    f.write(tflite_model)

print(f"Model saved to: {output_path}")
print(f"Model size: {len(tflite_model) / 1024 / 1024:.1f} MB")

# ========== 6b. EXPORT MODEL METADATA ==========
metadata_path = os.path.join("..", "assets", "model", "tilapia_metadata.json")
metadata = {
    "model_name": MODEL_NAME,
    "model_file": "tilapia.tflite",
    "model_version": datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ"),
    "training_date_utc": datetime.now(timezone.utc).isoformat(),
    "dataset": {
        "path": DATASET_DIR,
        "holdout_split": HOLDOUT_SPLIT,
        "validation_fraction_of_holdout": VAL_FRACTION_OF_HOLDOUT,
        "approx_train_fraction": 1 - HOLDOUT_SPLIT,
        "approx_validation_fraction": HOLDOUT_SPLIT * VAL_FRACTION_OF_HOLDOUT,
        "approx_test_fraction": HOLDOUT_SPLIT * (1 - VAL_FRACTION_OF_HOLDOUT),
        "seed": 42,
        "class_names": class_names,
        "class_index_map": {name: i for i, name in enumerate(class_names)},
    },
    "input": {
        "image_size": list(IMAGE_SIZE),
        "num_channels": 3,
    },
    "training": {
        "batch_size": BATCH_SIZE,
        "epochs": EPOCHS,
        "fine_tune_epochs": FINE_TUNE_EPOCHS,
        "base_model": "EfficientNetB0",
        "augmentation": {
            "zoom_factor": list(AUG_ZOOM_FACTOR),
            "brightness_factor": list(AUG_BRIGHTNESS_FACTOR),
            "contrast_factor": AUG_CONTRAST_FACTOR,
        },
        "class_weights": {name: float(class_weights_array[i]) for i, name in enumerate(class_names)},
    },
    "evaluation": {
        "validation_accuracy": float(val_accuracy),
        "validation_loss": float(val_loss),
        "test_accuracy": float(test_accuracy),
        "test_loss": float(test_loss),
    },
    "runtime_contract": {
        "classifier_scope": "tilapia_stage_5_class",
        "confidence_threshold_percent": 60.0,
        "expected_preprocessing": {
            "fix_exif_orientation": True,
            "center_crop_square": True,
            "resize": [224, 224],
            "pixel_scale": "raw_0_255",
            "efficientnet_preprocess_baked_in_model": True,
            "rotation_search_degrees": [0, 90, 180, 270],
        },
        "notes": [
            "Model predicts stage class, not direct fish length regression.",
            "No explicit non-tilapia class in this version.",
        ],
    },
}

with open(metadata_path, "w", encoding="utf-8") as f:
    json.dump(metadata, f, indent=2)

print(f"Model metadata saved to: {metadata_path}")

# ========== 7. PLOT TRAINING RESULTS ==========
plt.figure(figsize=(12, 4))
plt.subplot(1, 2, 1)
plt.plot(history.history["accuracy"] + history_fine.history["accuracy"])
plt.plot(history.history["val_accuracy"] + history_fine.history["val_accuracy"])
plt.title("Accuracy")
plt.legend(["Train", "Validation"])

plt.subplot(1, 2, 2)
plt.plot(history.history["loss"] + history_fine.history["loss"])
plt.plot(history.history["val_loss"] + history_fine.history["val_loss"])
plt.title("Loss")
plt.legend(["Train", "Validation"])

plt.savefig("training_results.png")
plt.show()
print("Done! Training chart saved to training_results.png")
