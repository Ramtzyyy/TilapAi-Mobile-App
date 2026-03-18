from pathlib import Path

from PIL import Image
import pillow_heif


pillow_heif.register_heif_opener()

EXTS = {".heic", ".heif"}


def main() -> None:
    root = Path(__file__).resolve().parent / "dataset"
    files = [p for p in root.rglob("*") if p.is_file() and p.suffix.lower() in EXTS]

    converted = 0
    skipped = 0
    failed = 0
    errors: list[str] = []

    for path in files:
        out_path = path.with_suffix(".jpg")
        if out_path.exists():
            skipped += 1
            continue

        try:
            with Image.open(path) as img:
                img.convert("RGB").save(out_path, "JPEG", quality=95)
            converted += 1
        except Exception as exc:  # noqa: BLE001
            failed += 1
            errors.append(f"{path}: {exc}")

    print(f"TOTAL={len(files)} CONVERTED={converted} SKIPPED={skipped} FAILED={failed}")
    if errors:
        print("---ERRORS---")
        for line in errors[:20]:
            print(line)


if __name__ == "__main__":
    main()
