"""
Script to re-export your tilapia model with TFLite compatibility
This fixes the FULLY_CONNECTED version 12 error
"""

import tensorflow as tf
import os

# ============================================
# CONFIGURATION - Update this path
# ============================================

# Path to your trained model (from your Google Drive)
MODEL_PATH = "/content/drive/MyDrive/tilapia_model/tilapia_final.keras"  
# Or if testing locally: "C:/path/to/tilapia_final.keras"

# Output path for the compatible TFLite model
OUTPUT_PATH = "tilapia.tflite"

# ============================================
# RE-EXPORT WITH COMPATIBILITY SETTINGS
# ============================================

def re_export_model():
    print("="*60)
    print("TilapiaAI Model Re-Exporter")
    print("="*60)
    print(f"TensorFlow version: {tf.__version__}\n")
    
    # Load the trained model
    print(f"📂 Loading model from: {MODEL_PATH}")
    try:
        model = tf.keras.models.load_model(MODEL_PATH)
        print("✅ Model loaded successfully")
        print(f"   Input shape:  {model.input_shape}")
        print(f"   Output shape: {model.output_shape}")
    except Exception as e:
        print(f"❌ Error loading model: {e}")
        print("\n💡 Tips:")
        print("   - Make sure MODEL_PATH points to your .keras file")
        print("   - If on Google Colab, mount drive first: drive.mount('/content/drive')")
        return
    
    print("\n🔄 Converting to TFLite with compatibility settings...")
    
    # Create converter
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    
    # ⚠️ CRITICAL: Set compatibility flags
    # This ensures the model uses ONLY standard TFLite operations
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    converter.target_spec.supported_ops = [
        tf.lite.OpsSet.TFLITE_BUILTINS  # Use only standard ops
    ]
    
    # Optional: Smaller file size with minimal accuracy loss
    # Uncomment if you want quantization:
    # converter.target_spec.supported_types = [tf.float16]
    
    # Convert
    try:
        tflite_model = converter.convert()
        print("✅ Conversion successful!")
        
        # Save
        with open(OUTPUT_PATH, 'wb') as f:
            f.write(tflite_model)
        
        file_size_mb = os.path.getsize(OUTPUT_PATH) / (1024 * 1024)
        print(f"✅ Model saved: {OUTPUT_PATH}")
        print(f"   File size: {file_size_mb:.2f} MB")
        
        print("\n" + "="*60)
        print("✅ SUCCESS! Next steps:")
        print("="*60)
        print("1. Copy this file to your Flutter project:")
        print("   tilapia_manager/assets/model/tilapia.tflite")
        print("   (Replace the existing file)")
        print("\n2. In Flutter project directory, run:")
        print("   flutter clean")
        print("   flutter pub get")
        print("   flutter run")
        print("="*60)
        
    except Exception as e:
        print(f"❌ Conversion failed: {e}")
        print("\n💡 Troubleshooting:")
        print("   - Try removing 'converter.optimizations' line")
        print("   - Check if model uses custom layers")

if __name__ == "__main__":
    # Verify path before running
    if "path/to" in MODEL_PATH or not os.path.exists(MODEL_PATH):
        print("⚠️  WARNING: MODEL_PATH not set or file not found!")
        print(f"   Current path: {MODEL_PATH}")
        print("\n📝 Please edit MODEL_PATH in this script to point to:")
        print("   /content/drive/MyDrive/tilapia_model/tilapia_final.keras")
        print("   (or tilapia_best.keras)")
        print("\n🔧 Update line 14 in re_export_model.py")
    else:
        re_export_model()

