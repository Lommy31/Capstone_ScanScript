"""
Uji PaddleOCR (PP-OCRv5) di laptop (CPU) untuk gambar di eval/samples.

Install (sekali, di terminal VS Code):
    python -m venv .venv-paddle
    .venv-paddle\\Scripts\\activate          (Windows)
    pip install paddlepaddle paddleocr

Pemakaian (dari folder utama repo):
    python paddle_test.py eval/samples                 # model lang="en"
    python paddle_test.py eval/samples --lang default  # model default PP-OCRv5

Output:
    eval/results/paddle_<lang>/<nama>.txt        → teks, siap untuk compare_engines.py
    eval/results/paddle_<lang>/<nama>.boxes.json → teks + skor + polygon tiap baris
    eval/paddle_<lang>_timing.csv                → waktu tiap gambar
"""

import argparse
import csv
import json
import statistics
import sys
import time
from pathlib import Path

IMAGE_EXT = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}


def get_field(res, key):
    """Ambil field hasil PaddleOCR 3.x (format bisa sedikit berbeda antar versi)."""
    try:
        return res[key]
    except Exception:
        pass
    data = getattr(res, "json", None)
    if callable(data):
        data = data()
    if isinstance(data, dict):
        data = data.get("res", data)
        return data.get(key, [])
    return []


def to_list(value):
    return value.tolist() if hasattr(value, "tolist") else list(value)

def sort_reading_order(texts, scores, polys):
    """Urutkan teks berdasarkan posisi kiri ke kanan."""
    items = []

    for i, txt in enumerate(texts):
        poly = polys[i] if i < len(polys) else None

        if poly is not None:
            x_min = min(float(point[0]) for point in poly)
            y_min = min(float(point[1]) for point in poly)
        else:
            x_min = float(i)
            y_min = 0

        score = scores[i] if i < len(scores) else None

        items.append({
            "text": txt,
            "score": score,
            "polygon": poly,
            "x": x_min,
            "y": y_min,
        })

    items.sort(key=lambda item: (item["y"], item["x"]))

    return (
        [item["text"] for item in items],
        [item["score"] for item in items],
        [item["polygon"] for item in items],
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("images", help="folder gambar uji (atau satu file)")
    ap.add_argument("--lang", default="en", help='"en", "latin", atau "default" (model bawaan PP-OCRv5)')
    ap.add_argument("--runs", type=int, default=2, help="jumlah run terukur (di luar 1 pemanasan)")
    ap.add_argument("--eval-dir", default="eval")
    args = ap.parse_args()

    try:
        from paddleocr import PaddleOCR
    except ImportError:
        sys.exit("PaddleOCR belum terpasang. Jalankan: pip install paddlepaddle paddleocr")

    src = Path(args.images)
    images = [src] if src.is_file() else sorted(p for p in src.iterdir() if p.suffix.lower() in IMAGE_EXT)
    if not images:
        sys.exit(f"Tidak ada gambar di {src}")

    options = dict(
        use_doc_orientation_classify=False,
        use_doc_unwarping=False,
        use_textline_orientation=False,
    )
    if args.lang != "default":
        options["lang"] = args.lang

    print(f"Memuat PaddleOCR ({args.lang})... (pertama kali akan mengunduh model)")
    t0 = time.perf_counter()
    ocr = PaddleOCR(**options)
    print(f"Model siap dalam {time.perf_counter() - t0:.1f} s")

    name = f"paddle_{args.lang}"
    out_dir = Path(args.eval_dir) / "results" / name
    out_dir.mkdir(parents=True, exist_ok=True)
    rows = []

    for img in images:
        times = []
        res = None
        for run in range(args.runs + 1):
            t = time.perf_counter()
            res = ocr.predict(str(img))[0]
            ms = (time.perf_counter() - t) * 1000
            if run > 0:
                times.append(ms)
            rows.append({"file": img.name, "run": run, "warmup": run == 0, "ms": round(ms)})

        texts = [str(x) for x in to_list(get_field(res, "rec_texts"))]
        scores = [float(x) for x in to_list(get_field(res, "rec_scores"))]
        polys = [to_list(p) for p in to_list(get_field(res, "rec_polys"))]
        texts, scores, polys = sort_reading_order(texts, scores, polys)

        med = statistics.median(times) if times else float("nan")
        print(f"\n=== {img.name} | median {med:.0f} ms | {len(texts)} baris ===")
        for i, txt in enumerate(texts, 1):
            sc = scores[i - 1] if i - 1 < len(scores) else None
            print(f"{i:2}. {txt}" + (f"   (score {sc:.3f})" if sc is not None else ""))

        (out_dir / f"{img.stem}.txt").write_text("\n".join(texts) + "\n", encoding="utf-8")
        boxes = [
            {"text": texts[i],
             "score": scores[i] if i < len(scores) else None,
             "polygon": [[round(float(x)), round(float(y))] for x, y in polys[i]] if i < len(polys) else None}
            for i in range(len(texts))
        ]
        (out_dir / f"{img.stem}.boxes.json").write_text(
            json.dumps({"file": img.name, "median_ms": round(med), "lines": boxes}, indent=2, ensure_ascii=False),
            encoding="utf-8")

    csv_path = Path(args.eval_dir) / f"{name}_timing.csv"
    with open(csv_path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["file", "run", "warmup", "ms"])
        w.writeheader()
        w.writerows(rows)
    print(f"\nTersimpan: {out_dir}/  dan  {csv_path}")
    print("Lanjut: python compare_engines.py")


if __name__ == "__main__":
    main()
