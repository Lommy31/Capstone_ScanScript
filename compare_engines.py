
import re
import json
import csv
from pathlib import Path

GT_FILE = Path("eval/ground_truth.txt")
OCR_DIR = Path("eval/results/paddle_en")
OUTPUT_FILE = Path("eval/paddle_evaluation.csv")


def parse_ground_truth(path):
    content = path.read_text(encoding="utf-8")
    sections = re.split(r"\[([^\]]+)\]\s*", content)

    ground_truth = {}
    for i in range(1, len(sections), 2):
        filename = sections[i].strip()
        text = sections[i + 1].strip()
        ground_truth[filename] = text

    return ground_truth


def normalize(text):
    text = text.lower()
    text = re.sub(r"\s+", " ", text)
    return text.strip()


def edit_distance(a, b):
    previous = list(range(len(b) + 1))

    for i, char_a in enumerate(a, 1):
        current = [i]

        for j, char_b in enumerate(b, 1):
            current.append(min(
                current[-1] + 1,
                previous[j] + 1,
                previous[j - 1] + (char_a != char_b)
            ))

        previous = current

    return previous[-1]


def calculate_metrics(reference, prediction):
    ref = normalize(reference)
    pred = normalize(prediction)

    cer = edit_distance(ref, pred) / max(len(ref), 1)

    ref_words = ref.split()
    pred_words = pred.split()

    wer = edit_distance(ref_words, pred_words) / max(len(ref_words), 1)

    return cer * 100, wer * 100


def main():
    ground_truth = parse_ground_truth(GT_FILE)
    results = []

    for filename, reference in ground_truth.items():
        txt_file = OCR_DIR / (Path(filename).stem + ".txt")
        json_file = OCR_DIR / (Path(filename).stem + ".boxes.json")

        if not txt_file.exists():
            print(f"File OCR tidak ditemukan: {txt_file}")
            continue

        prediction = txt_file.read_text(encoding="utf-8")

        cer, wer = calculate_metrics(reference, prediction)

        data = json.loads(json_file.read_text(encoding="utf-8"))
        processing_ms = data.get("median_ms", 0)

        results.append({
            "file": filename,
            "CER_percent": round(cer, 2),
            "WER_percent": round(wer, 2),
            "processing_seconds": round(processing_ms / 1000, 2)
        })

    if results:
        with OUTPUT_FILE.open("w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=results[0].keys())
            writer.writeheader()
            writer.writerows(results)

        print("\n=== HASIL EVALUASI PADDLEOCR ===")
        for row in results:
            print(
                f"{row['file']}: "
                f"CER={row['CER_percent']}%, "
                f"WER={row['WER_percent']}%, "
                f"Time={row['processing_seconds']} s"
            )

        print(f"\nHasil disimpan di: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
