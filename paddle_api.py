import os

# Harus disetel sebelum mengimpor PaddleOCR.
os.environ["PADDLE_PDX_ENABLE_MKLDNN_BYDEFAULT"] = "False"

import tempfile
import uuid 
import time
import threading
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor, Future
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
job_futures: dict[str, Future] = {}

jobs_lock = threading.Lock()

def update_job(job_id: str, **updates):
    """Memperbarui data job dengan aman."""
    with jobs_lock:
        job = jobs.get(job_id)

        if job is None:
            return

        # Jangan menimpa status akhir yang sudah ditetapkan.
        if job["status"] in ("timeout", "cancelled"):
            return

        job.update(updates)

# Batas waktu khusus untuk proses prediksi PaddleOCR,
# tidak termasuk antrean job dan pemuatan model.
LOW_CONFIDENCE_THRESHOLD = 0.65
OCR_TIMEOUT_SECONDS = 60

def mark_job_timeout(job_id: str):
    """Mengubah status job menjadi timeout jika masih berjalan."""
    with jobs_lock:
        job = jobs.get(job_id)

        if job and job["status"] in ("pending", "processing"):
            job["status"] = "timeout"
            job["result"] = None
            job["error"] = (
                f"Proses OCR melebihi batas waktu "
                f"{OCR_TIMEOUT_SECONDS} detik."
            )
            
def is_job_terminal(job_id: str) -> bool:
    """Memeriksa apakah job sudah mencapai status akhir."""
    with jobs_lock:
        job = jobs.get(job_id)

        return (
            job is None
            or job["status"] in ("completed", "failed", "timeout", "cancelled")
        )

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
    update_job(job_id, status="processing")
    
    start_time = time.perf_counter()
    
    try:
        if is_job_terminal(job_id):
            return

        engine = get_ocr_engine()

        # Mengecek ukuran gambar sebelum OCR
        from PIL import Image

        with Image.open(image_path) as img:
            print(f"[Paddle] Image size: {img.size}")
            
            if is_job_terminal(job_id):
                return

        predict_start = time.perf_counter()

        timeout_timer = threading.Timer(
            OCR_TIMEOUT_SECONDS,
            mark_job_timeout,
            args=(job_id,),
        )

        timeout_timer.start()

        try:
            prediction = engine.predict(input=image_path)
        finally:
            timeout_timer.cancel()
            
        if is_job_terminal(job_id):
            return

        predict_ms = round((time.perf_counter() - predict_start) * 1000)

        print(f"[Paddle] Predict time: {predict_ms} ms")
        
        
        if not prediction:
            prediction_data = {}
        else:
            prediction_data = prediction[0]
            
        texts = prediction_data.get("rec_texts", []) or []
        scores = prediction_data.get("rec_scores", []) or []
            
        # Ambil bounding box, gunakan rec_boxes jika rec_polys tidak tersedia.
        polygons = prediction_data.get("rec_polys")

        if polygons is None or len(polygons) == 0:
            polygons = prediction_data.get("rec_boxes")

        if polygons is None:
            polygons = []
            
        
        # Filter hasil OCR berdasarkan teks, confidence, dan ukuran bounding box.
        candidates = []
        
        for i, text in enumerate(texts):
            if not str(text).strip():
                continue

            score = float(scores[i]) if i < len(scores) else None
            polygon = polygons[i] if polygons is not None and i < len(polygons) else None

            bbox = polygon_to_bbox(polygon)

            candidates.append((text, score, polygon, bbox))

        # Hitung tinggi median bounding box sebagai acuan ukuran teks.
        heights = [
            item[3]["height"]
            for item in candidates
            if item[3]["height"] > 0
        ]

        median_height = sorted(heights)[len(heights) // 2] if heights else 0

        filtered_results = []

        for text, score, polygon, bbox in candidates:
            is_low_confidence = (
                score is not None and score < LOW_CONFIDENCE_THRESHOLD
            )

            is_tiny_box = (
                median_height > 0
                and bbox["height"] < median_height * 0.40
            )

            # Buang hanya deteksi yang sekaligus kecil dan confidence-nya rendah.
            if is_low_confidence and is_tiny_box:
                print(
                    f"[Paddle] Noise diabaikan: {text} "
                    f"| Confidence: {score} "
                    f"| Height: {bbox['height']}"
                )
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

        # Mengelompokkan hasil deteksi menjadi baris tulisan.
        lines = group_text_into_lines(texts, scores, polygons)

        # Menggabungkan seluruh baris menjadi teks lengkap.
        full_text = "\n".join(line["text"] for line in lines)

        valid_scores = [
            line["confidence"] for line in lines if line["confidence"] is not None
        ]

        avg_confidence = sum(valid_scores) / len(valid_scores) if valid_scores else None

        processing_ms = round((time.perf_counter() - start_time) * 1000)

        status = (
            "low_confidence"
            if avg_confidence is not None
            and avg_confidence < LOW_CONFIDENCE_THRESHOLD
            else "success"
        )
        
        result = {
            "image_id": image_id,
            "engine": "PaddleOCR-PP-OCRv5_mobile_det+PP-OCRv6_medium_rec",
            "full_text": full_text,
            "lines": lines,
            "processing_ms": processing_ms,
            "status": status,
            "avg_confidence": avg_confidence,
            "error_reason": None,
        }

        update_job(
            job_id,
            status="completed",
            result=result,
            error=None,
        )

    except Exception as error:
        update_job(
            job_id,
            status="failed",
            result=None,
            error=str(error),
        )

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

    MAX_FILE_SIZE = 15 * 1024 * 1024

    image_bytes = await file.read(MAX_FILE_SIZE + 1)

    if not image_bytes:
        raise HTTPException(
            status_code=400,
            detail="File gambar kosong.",
        )

    if len(image_bytes) > MAX_FILE_SIZE:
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

    with jobs_lock:
        jobs[job_id] = {
            "status": "pending",
            "result": None,
            "error": None,
            "image_path": image_path,
        }

    future = executor.submit(
        run_ocr,
        job_id,
        image_path,
        actual_image_id,
    )
    with jobs_lock:
        job_futures[job_id] = future

    return {
        "job_id": job_id,
        "image_id": actual_image_id,
        "status": "pending",
        "message": "Pekerjaan OCR berhasil diterima.",
    }


@app.post("/ocr/jobs/{job_id}/cancel")
def cancel_ocr_job(job_id: str):
    """Membatalkan job OCR yang masih pending atau processing."""

    image_path_to_remove = None

    with jobs_lock:
        job = jobs.get(job_id)

        if job is None:
            raise HTTPException(
                status_code=404,
                detail="Job OCR tidak ditemukan.",
            )

        current_status = job["status"]

        # Job yang sudah mencapai status akhir tidak dapat dibatalkan.
        if current_status in ("completed", "failed", "timeout"):
            return JSONResponse(
                content={
                    "job_id": job_id,
                    "status": current_status,
                    "message": "Job sudah selesai dan tidak dapat dibatalkan.",
                }
            )

        if current_status == "cancelled":
            return JSONResponse(
                content={
                    "job_id": job_id,
                    "status": "cancelled",
                    "message": "Job sudah dibatalkan sebelumnya.",
                }
            )

        future = job_futures.get(job_id)

        # Jika masih antre, batalkan Future agar worker tidak menjalankannya.
        if future is not None and future.cancel():
            image_path_to_remove = job.get("image_path")

            message = "Job berhasil dibatalkan sebelum proses OCR dimulai."

        else:
            # Jika sudah berjalan, thread tidak dapat dihentikan paksa.
            message = (
                "Pembatalan diterima. Proses OCR yang sedang berjalan "
                "akan dihentikan setelah prediksi selesai."
            )

        job["status"] = "cancelled"
        job["result"] = None
        job["error"] = "Job OCR dibatalkan oleh pengguna."

    # File sementara dihapus langsung jika Future berhasil dibatalkan.
    if image_path_to_remove:
        try:
            os.remove(image_path_to_remove)
        except OSError:
            pass

    return JSONResponse(
        content={
            "job_id": job_id,
            "status": "cancelled",
            "message": message,
        }
    )

@app.get("/ocr/jobs/{job_id}")
def get_ocr_job(job_id: str):
    with jobs_lock:
        job = jobs.get(job_id)

        if job is not None:
            job = job.copy()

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

    elif job["status"] in ("failed", "timeout", "cancelled"):
        response["error"] = job["error"]

    return JSONResponse(content=response)
