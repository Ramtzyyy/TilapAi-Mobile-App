# convert_heic.py — run once to convert all .heic → .jpg
import os
from PIL import Image
import pillow_heif

# Register HEIC support with Pillow
pillow_heif.register_heif_opener()

dataset_dir = r"C:\Users\ramilou\Documents\TilapAi-Manager\tilapia_manager\training\dataset"

count = 0
for root, dirs, files in os.walk(dataset_dir):
    for f in files:
        if f.lower().endswith(('.heic', '.heif')):
            heic_path = os.path.join(root, f)
            jpg_path = os.path.splitext(heic_path)[0] + '.jpg'
            img = Image.open(heic_path)
            img.convert('RGB').save(jpg_path, 'JPEG', quality=95)
            os.remove(heic_path)  # delete original .heic
            count += 1
            print(f"Converted: {f}")

print(f"\nDone! Converted {count} HEIC files to JPG.")
