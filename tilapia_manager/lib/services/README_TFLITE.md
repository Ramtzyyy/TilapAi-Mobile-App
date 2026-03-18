# TensorFlow Lite Model Integration Guide

## Overview
Your tilapia.tflite model has been integrated into the app. The model is located at:
- **Path**: `assets/model/tilapia.tflite`
- **Service Class**: `lib/services/tilapia_detector.dart`
- **Usage**: Automatically loaded when scanning fish

## Model Configuration

### Important: Adjust These Parameters Based on Your Model

The current implementation makes some assumptions about your model. You may need to adjust these based on how you trained your model:

### 1. Input Shape (`tilapia_detector.dart` line 13-14)

```dart
static const int inputSize = 224;  // Change this to your model's input size
static const int numChannels = 3;  // RGB channels
```

**Common input sizes**: 96, 128, 192, 224, 320, 416, 512, 640

To check your model's input shape, you can:
- Look at your training code/configuration
- Use Netron (https://netron.app) to visualize your model
- Check the console output when the app runs (it prints input/output shapes)

### 2. Image Normalization (`tilapia_detector.dart` line 62)

The current code normalizes pixels to [0, 1]:
```dart
double r = img.getRed(pixel) / 255.0;
double g = img.getGreen(pixel) / 255.0;
double b = img.getBlue(pixel) / 255.0;
```

**If your model was trained with different normalization**:
- For [-1, 1] range: `(value / 127.5) - 1.0`
- For [0, 1] range: `value / 255.0` (current)
- For unnormalized: `value` (0-255)
- Custom normalization: Adjust based on your training preprocessing

### 3. Output Format (`tilapia_detector.dart` line 82-84)

Current assumption: Model outputs a single value for fish size
```dart
var output = List.filled(1, 0.0).reshape([1, 1]);
```

**If your model outputs different format**:

**a) Multiple values (size, confidence, class)**:
```dart
var output = List.filled(3, 0.0).reshape([1, 3]);
```

**b) Bounding box + size (4 coords + 1 size)**:
```dart
var output = List.filled(5, 0.0).reshape([1, 5]);
```

**c) Classification output (size ranges as classes)**:
```dart
var output = List.filled(5, 0.0).reshape([1, 5]); // 5 classes
```

### 4. Output Parsing (`tilapia_detector.dart` line 121-138)

Update `_parseModelOutput` method based on your model's output:

**Example for regression (direct size prediction)**:
```dart
double _parseModelOutput(List output) {
  double rawOutput = output[0][0];
  // If model outputs normalized values (0-1), denormalize:
  double size = rawOutput * MAX_SIZE; // e.g., * 50.0 for 0-50cm range
  return size.clamp(1.0, 50.0);
}
```

**Example for classification (size ranges)**:
```dart
double _parseModelOutput(List output) {
  // output[0] contains probabilities for each class
  List<double> probabilities = output[0].cast<double>();
  
  // Find class with highest probability
  int maxIndex = 0;
  double maxProb = probabilities[0];
  for (int i = 1; i < probabilities.length; i++) {
    if (probabilities[i] > maxProb) {
      maxProb = probabilities[i];
      maxIndex = i;
    }
  }
  
  // Map class index to size ranges
  // Example: 0 = 0-5cm, 1 = 5-10cm, 2 = 10-15cm, etc.
  List<double> sizeCenters = [2.5, 7.5, 12.5, 17.5, 25.0];
  return sizeCenters[maxIndex];
}
```

**Example for bounding box + size**:
```dart
double _parseModelOutput(List output) {
  // output[0] contains [x, y, width, height, size]
  double x = output[0][0];
  double y = output[0][1];
  double width = output[0][2];
  double height = output[0][3];
  double size = output[0][4];
  
  // Use size directly or calculate from bounding box
  return size * MAX_SIZE; // Denormalize if needed
}
```

## Testing Your Model

### 1. Check Console Output
When you run the app and scan a fish, check the debug console for:
```
TFLite model loaded successfully
Model input shape: ...
Model output shape: ...
```

This will help you understand your model's expected input/output format.

### 2. Test with Known Images
Take a photo of a fish with known size and verify the prediction is reasonable.

### 3. Adjust Feed Stage Thresholds
The feed stage is determined by size ranges in `_getFeedStageInfo` method:
- Fry: < 2.5 cm
- Booster: 2.5-5 cm
- Starter: 5-10 cm
- Grower: 10-20 cm
- Finisher: > 20 cm

Adjust these ranges based on your tilapia farming practices.

## Common Issues & Solutions

### Issue: "Model not loaded" error
**Solution**: Make sure `assets/model/tilapia.tflite` exists and is listed in `pubspec.yaml`

### Issue: Wrong predictions/sizes
**Solutions**:
1. Check input normalization matches training
2. Verify output parsing logic
3. Check if denormalization is correct
4. Ensure input size matches model

### Issue: App crashes during inference
**Solutions**:
1. Check input/output tensor shapes match your model
2. Verify data types (float32 vs int8)
3. Look for out-of-range values

### Issue: Slow predictions
**Solutions**:
1. Use smaller input size (e.g., 224 instead of 416)
2. Optimize model (quantization)
3. Reduce image quality in scan_screen.dart

## Model Performance Tips

### 1. Image Quality
In `scan_screen.dart`, adjust capture quality:
```dart
final XFile? image = await _picker.pickImage(
  source: source,
  imageQuality: 85,  // Reduce to 70-80 for faster processing
  maxWidth: 1920,    // Reduce to 1280 for faster processing
  maxHeight: 1080,
);
```

### 2. Model Quantization
If predictions are slow, consider quantizing your model to int8:
```python
# In your training code
converter.optimizations = [tf.lite.Optimize.DEFAULT]
converter.target_spec.supported_types = [tf.int8]
```

### 3. Caching
The model is loaded once and reused. Make sure to call `dispose()` when done.

## Firestore Data Structure

Scan results are saved to:
```
users/{uid}/scans/{scanId}
  - size: double (in cm)
  - confidence: double (%)
  - stage: string (Fry/Booster/Starter/Grower/Finisher)
  - stageNumber: int (1-5)
  - feedType: string
  - feedAmount: string
  - feedFrequency: string
  - nextStage: string
  - daysToNextStage: int
  - imageUrl: string (optional)
  - scannedAt: Timestamp
```

## Next Steps

1. **Test the integration**: Run the app and try scanning
2. **Adjust parameters**: Based on test results, modify the configuration
3. **Monitor accuracy**: Keep track of predictions vs actual sizes
4. **Iterate**: Improve model or preprocessing as needed

## Need Help?

Check the console logs for detailed error messages and model information. The app will print:
- Model loading status
- Input/output tensor shapes
- Any inference errors

Good luck with your tilapia detection! 🐟
