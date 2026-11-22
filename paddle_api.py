import os

# Harus disetel sebelum mengimpor PaddleOCR.
os.environ["PADDLE_PDX_ENABLE_MKLDNN_BYDEFAULT"] = "False"

import tempfile
import uuid
import time
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from typing import Any

from fastapi import FastAPI, UploadFile, File, Form, HTTPException
from fastapi.responses import JSONResponse
from paddleocr import PaddleOCR

app = FastAPI(
    title="ScanScript PaddleOCR API",
    description="Backend OCR untuk ScanScript Workstream B",
    version="1.0.0",
)

# Satu worker agar satu model PaddleOCR tidak dipanggil bersamaan.
executor = ThreadPoolExecutor(max_workers=1)

ocr_engine = None
jobs: dict[str, dict[str, Any]] = {}

LOW_CONFIDENCE_THRESHOLD = 0.65


def get_ocr_engine():
    """Memuat model PaddleOCR satu kali."""
    global ocr_engine

    if ocr_engine is None:
        ocr_engine = PaddleOCR(
            text_detection_model_name="PP-OCRv5_mobile_det",
            text_recognition_model_name="PP-OCRv6_medium_rec",
            use_doc_orientation_classify=False,
            use_doc_unwarping=False,
            use_textline_orientation=False,
            text_det_limit_side_len=960,
            text_det_limit_type="max",
        )

    return ocr_engine


def polygon_to_bbox(polygon):
    """Mengubah polygon menjadi bounding box x, y, width, height."""
    if polygon is None:
        return {"x": 0, "y": 0, "width": 0, "height": 0}

    points = polygon.tolist() if hasattr(polygon, "tolist") else polygon

    # Format polygon: [[x1,y1], [x2,y2], ...]
    if (
        isinstance(points, (list, tuple))
        and len(points) > 0
        and isinstance(points[0], (list, tuple))
    ):
        xs = [float(point[0]) for point in points]
        ys = [float(point[1]) for point in points]

        left = min(xs)
        top = min(ys)
        right = max(xs)
        bottom = max(ys)

    # Format box: [x1, y1, x2, y2]
    elif isinstance(points, (list, tuple)) and len(points) >= 4:
        left, top, right, bottom = map(float, points[:4])

    else:
        return {"x": 0, "y": 0, "width": 0, "height": 0}

    return {
        "x": round(left),
        "y": round(top),
        "width": round(right - left),
        "height": round(bottom - top),
    }


def group_text_into_lines(texts, scores, polygons):
    """
    Mengelompokkan text boxes berdasarkan posisi vertikal.
    Teks dalam satu baris diurutkan dari kiri ke kanan.
    """

    words = []

    for index, text in enumerate(texts):
        if not str(text).strip():
            continue

        polygon = polygons[index] if index < len(polygons) else None

        bbox = polygon_to_bbox(polygon)

        confidence = float(scores[index]) if index < len(scores) else None

        x_center = bbox["x"] + bbox["width"] / 2
        y_center = bbox["y"] + bbox["height"] / 2

        words.append(
            {
                "text": str(text).strip(),
                "bbox": bbox,
                "confidence": confidence,
                "x_center": x_center,
                "y_center": y_center,
                "height": bbox["height"],
            }
        )

    # Urutkan berdasarkan posisi vertikal.
    words.sort(key=lambda item: item["y_center"])

    grouped = []

    for word in words:
        matched_group = None

        for group in grouped:
            avg_y = sum(item["y_center"] for item in group) / len(group)

            avg_height = sum(item["height"] for item in group) / len(group)

            tolerance = max(15, avg_height * 0.6)

            if abs(word["y_center"] - avg_y) <= tolerance:
                matched_group = group
                break

        if matched_group is None:
            grouped.append([word])
        else:
            matched_group.append(word)

    result = []

    for group in grouped:
        # Urutkan kata dari kiri ke kanan.
        group.sort(key=lambda item: item["x_center"])

        line_text = " ".join(item["text"] for item in group)

        left = min(item["bbox"]["x"] for item in group)
        top = min(item["bbox"]["y"] for item in group)

        right = max(item["bbox"]["x"] + item["bbox"]["width"] for item in group)

        bottom = max(item["bbox"]["y"] + item["bbox"]["height"] for item in group)

        confidences = [
            item["confidence"] for item in group if item["confidence"] is not None
        ]

        line_confidence = sum(confidences) / len(confidences) if confidences else None

        result.append(
            {
                "text": line_text,
                "bbox": {
                    "x": left,
                    "y": top,
                    "width": right - left,
                    "height": bottom - top,
                },
                "confidence": line_confidence,
                "low_confidence": (
                    line_confidence is not None
                    and line_confidence < LOW_CONFIDENCE_THRESHOLD
                ),
            }
        )

    return result

def run_ocr(job_id: str, image_path: str, image_id: str):
    """Menjalankan OCR di background."""
    jobs[job_id]["status"] = "processing"

    start_time = time.perf_counter()

    try:
        engine = get_ocr_engine()

        # Mengecek ukuran gambar sebelum OCR
        from PIL import Image

        with Image.open(image_path) as img:
            print(f"[Paddle] Image size: {img.size}")

        predict_start = time.perf_counter()

        prediction = engine.predict(input=image_path)

        predict_ms = round((time.perf_counter() - predict_start) * 1000)

        print(f"[Paddle] Predict time: {predict_ms} ms")
        
        
        if not prediction:
            prediction_data = {}
        else:
            prediction_data = prediction[0]
            
        texts = prediction_data.get("rec_texts", []) or []
        scores = prediction_data.get("rec_scores", []) or []
            
        # Ambil bounding box, gunakan rec_boxes jika rec_polys tidak tersedia.
        polygons = prediction_data.get("rec_polys", None)

        if polygons is None:
            polygons = prediction_data.get("rec_boxes", []) or []

        # Filter hasil OCR berdasarkan teks dan confidence.
        filtered_results = []

        for i, text in enumerate(texts):
            if not str(text).strip():
                continue

            score = float(scores[i]) if i < len(scores) else None
            polygon = polygons[i] if polygons is not None and i < len(polygons) else None

            # Buang teks dengan confidence rendah.
            if score is not None and score < 0.5:
                continue

            filtered_results.append((text, score, polygon))

        texts = [item[0] for item in filtered_results]
        scores = [item[1] for item in filtered_results]
        polygons = [item[2] for item in filtered_results]

        # LOG HASIL MENTAH OCR
        print("\n========== RAW OCR TEXT ==========")

        for i, text in enumerate(texts):
            score = scores[i] if i < len(scores) else None
            print(f"[{i}] Text: {text} | Confidence: {score}")

        print("==================================\n")

        # Fallback jika model memberikan rec_boxes.
        if polygons is None:
            polygons = prediction_data.get("rec_boxes", []) or []

        # Fallback jika model memberikan rec_boxes.
        if polygons is None:
            polygons = prediction_data.get("rec_boxes", []) or []

        # Mengelompokkan hasil deteksi menjadi baris tulisan.
        lines = group_text_into_lines(texts, scores, polygons)

        # Menggabungkan seluruh baris menjadi teks lengkap.
        full_text = "\n".join(line["text"] for line in lines)

        valid_scores = [
            line["confidence"] for line in lines if line["confidence"] is not None
        ]

        avg_confidence = sum(valid_scores) / len(valid_scores) if valid_scores else None

        processing_ms = predict_ms

        result = {
            "image_id": image_id,
            "engine": "PaddleOCR-PP-OCRv5_mobile",
            "full_text": full_text,
            "lines": lines,
            "processing_ms": processing_ms,
            "status": "ok",
            "avg_confidence": avg_confidence,
        }

        jobs[job_id] = {
            "status": "completed",
            "result": result,
            "error": None,
        }

    except Exception as error:
        jobs[job_id] = {
            "status": "error",
            "result": None,
            "error": str(error),
        }

    finally:
        try:
            os.remove(image_path)
        except OSError:
            pass


@app.get("/health")
def health():
    return {
        "status": "ok",
        "service": "ScanScript PaddleOCR API",
    }


@app.post("/ocr/jobs")
async def create_ocr_job(
    file: UploadFile = File(...),
    image_id: str = Form(default=""),
):
    if not file.filename:
        raise HTTPException(
            status_code=400,
            detail="Nama file gambar tidak valid.",
        )

    suffix = Path(file.filename).suffix.lower()

    if suffix not in [".jpg", ".jpeg", ".png", ".bmp", ".webp"]:
        raise HTTPException(
            status_code=400,
            detail="Format gambar tidak didukung.",
        )

    image_bytes = await file.read()

    if not image_bytes:
        raise HTTPException(
            status_code=400,
            detail="File gambar kosong.",
        )

    if len(image_bytes) > 15 * 1024 * 1024:
        raise HTTPException(
            status_code=413,
            detail="Ukuran gambar maksimal 15 MB.",
        )

    job_id = str(uuid.uuid4())
    actual_image_id = image_id or job_id

    with tempfile.NamedTemporaryFile(
        delete=False,
        suffix=suffix,
    ) as temp_file:
        temp_file.write(image_bytes)
        image_path = temp_file.name

    jobs[job_id] = {
        "status": "pending",
        "result": None,
        "error": None,
    }

    executor.submit(
        run_ocr,
        job_id,
        image_path,
        actual_image_id,
    )

    return {
        "job_id": job_id,
        "image_id": actual_image_id,
        "status": "pending",
        "message": "Pekerjaan OCR berhasil diterima.",
    }


@app.get("/ocr/jobs/{job_id}")
def get_ocr_job(job_id: str):
    job = jobs.get(job_id)

    if job is None:
        raise HTTPException(
            status_code=404,
            detail="Job OCR tidak ditemukan.",
        )

    response = {
        "job_id": job_id,
        "status": job["status"],
    }

    if job["status"] == "completed":
        response["result"] = job["result"]

    elif job["status"] == "failed":
        response["error"] = job["error"]

    return JSONResponse(content=response)
