import json
import os
import time
import uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import cv2
import numpy as np

from preprocessing.preprocessing import preprocess_image


# ============================================================
# KONFIGURASI SERVER
# ============================================================

ROOT_DIR = Path(__file__).resolve().parent
IMAGE_DIR = ROOT_DIR / "experiments" / "preprocessed"
UPLOAD_DIR = ROOT_DIR / "experiments" / "uploads"

HOST = "0.0.0.0"
PORT = 8000
MAX_UPLOAD_BYTES = 15_000_000  # 15 MB

ALLOWED_METHODS = (
    "original",
    "contrast",
    "binarization",
    "contrast_binarization",
    "deskew",
    "deskew_contrast_binarization",
)

ALLOWED_TYPES = (
    "image/jpeg",
    "image/png",
    "application/octet-stream",
)

QUALITY_CHECK_ENABLED = (
    os.getenv("QUALITY_CHECK", "1").lower() not in ("0", "false", "no")
)

MIN_BRIGHTNESS = 50
MAX_BRIGHTNESS = 248
MIN_CONTRAST = 12
MIN_SHARPNESS = 20
QUALITY_CHECK_MAX_SIDE = 1000


# ============================================================
# PENILAIAN KUALITAS GAMBAR UNTUK AUTOMATIC MODE
# ============================================================

def calculate_image_quality(image):
    """
    Menghitung skor kualitas gambar secara heuristik.

    Catatan:
    - Skor ini bukan ukuran akurasi OCR.
    - Bobot dan target foreground merupakan nilai awal.
    - Hasilnya perlu dievaluasi menggunakan dataset berlabel.
    """
    if image is None or image.size == 0:
        raise ValueError("Gambar kosong atau tidak valid.")

    # Pastikan gambar grayscale.
    if len(image.shape) == 3:
        gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    else:
        gray = image

    # 1. Kontras gambar.
    contrast = float(np.std(gray))
    contrast_score = min(contrast / 64.0, 1.0)

    # 2. Ketajaman gambar.
    laplacian = cv2.Laplacian(gray, cv2.CV_64F)
    sharpness = float(laplacian.var())

    # Normalisasi logaritmik agar nilai ekstrem tidak terlalu dominan.
    sharpness_score = min(
        np.log1p(sharpness) / np.log1p(1000.0),
        1.0,
    )

    # 3. Rasio piksel gelap sebagai perkiraan area foreground/tulisan.
    foreground_ratio = float(np.mean(gray < 200))

    # Nilai awal: rasio foreground ideal diasumsikan sekitar 12%.
    foreground_score = max(
        0.0,
        1.0 - abs(foreground_ratio - 0.12) / 0.12,
    )

    # Bobot awal; perlu disesuaikan berdasarkan hasil evaluasi.
    total_score = (
        0.30 * contrast_score
        + 0.40 * sharpness_score
        + 0.30 * foreground_score
    )

    return {
        "score": round(total_score, 4),
        "contrast": round(contrast, 2),
        "sharpness": round(sharpness, 2),
        "foreground_ratio": round(foreground_ratio, 4),
    }

def check_photo_quality(image):
    """
    Memeriksa apakah foto asli layak diproses sebelum preprocessing.
    """
    if image is None or image.size == 0:
        return {
            "valid": False,
            "reasons": ["invalid_image"],
            "message": "Gambar kosong atau tidak valid.",
            "metrics": {},
        }

    # Pastikan grayscale.
    if len(image.shape) == 3:
        gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    else:
        gray = image

    # Perkecil agar ukuran foto tidak memengaruhi nilai ketajaman.
    height, width = gray.shape[:2]
    max_side = max(height, width)

    if max_side > QUALITY_CHECK_MAX_SIDE:
        scale = QUALITY_CHECK_MAX_SIDE / max_side
        gray = cv2.resize(
            gray,
            (max(1, int(width * scale)), max(1, int(height * scale))),
            interpolation=cv2.INTER_AREA,
        )

    brightness = float(np.mean(gray))
    contrast = float(np.std(gray))
    sharpness = float(cv2.Laplacian(gray, cv2.CV_64F).var())
    foreground_ratio = float(np.mean(gray < 200))

    reasons = []

    if brightness < MIN_BRIGHTNESS:
        reasons.append("too_dark")

    if foreground_ratio < 0.001 or (
        brightness > MAX_BRIGHTNESS and contrast < MIN_CONTRAST
    ):
        reasons.append("blank")
    elif contrast < MIN_CONTRAST:
        reasons.append("low_contrast")

    if sharpness < MIN_SHARPNESS:
        reasons.append("blurry")

    messages = {
        "too_dark": "Foto terlalu gelap.",
        "blank": "Foto terlalu terang atau tidak berisi tulisan.",
        "low_contrast": "Tulisan pada foto kurang kontras.",
        "blurry": "Foto terlalu buram.",
    }

    return {
        "valid": len(reasons) == 0,
        "reasons": reasons,
        "message": messages[reasons[0]] if reasons else None,
        "metrics": {
            "brightness": round(brightness, 2),
            "contrast": round(contrast, 2),
            "sharpness": round(sharpness, 2),
            "foreground_ratio": round(foreground_ratio, 4),
        },
    }

# ============================================================
# HTTP REQUEST HANDLER
# ============================================================

class PreprocessingHandler(BaseHTTPRequestHandler):
    """Menangani health check dan permintaan preprocessing gambar."""

    # --------------------------------------------------------
    # GET: HEALTH CHECK DAN GAMBAR HASIL EKSPERIMEN
    # --------------------------------------------------------

    def do_GET(self):
        if self.path == "/health":
            return self._send_json(
                200,
                {
                    "status": "ok",
                    "methods": list(ALLOWED_METHODS),
                    "max_upload_bytes": MAX_UPLOAD_BYTES,
                    "auto_endpoint": True,
                },
            )

        # Endpoint lama untuk mengambil gambar hasil eksperimen.
        prefix = "/preprocessed-image/"

        if not self.path.startswith(prefix):
            self.send_error(404, "Endpoint not found")
            return

        image_number = self.path[len(prefix):]

        if not image_number.isdigit():
            self.send_error(400, "Image number must be a number")
            return

        number = int(image_number)

        if not 1 <= number <= 10:
            self.send_error(404, "Image number must be between 1 and 10")
            return

        image_path = IMAGE_DIR / f"preprocessed_{number:02d}.png"

        if not image_path.is_file():
            self.send_error(404, "Preprocessed image not found")
            return

        image_data = image_path.read_bytes()

        self.send_response(200)
        self.send_header("Content-Type", "image/png")
        self.send_header("Content-Length", str(len(image_data)))
        self.end_headers()
        self.wfile.write(image_data)

    # --------------------------------------------------------
    # POST: ROUTING KE MANUAL MODE ATAU AUTOMATIC MODE
    # --------------------------------------------------------

    def do_POST(self):
        parsed_url = urlparse(self.path)

        if parsed_url.path == "/preprocess/auto":
            return self._handle_auto_preprocess(parsed_url)

        if parsed_url.path == "/preprocess":
            return self._handle_manual_preprocess(parsed_url)

        return self._send_json(
            404,
            {
                "error": "not_found",
                "message": "Endpoint not found",
            },
        )

    # --------------------------------------------------------
    # MANUAL MODE: SATU METODE DIPILIH OLEH KLIEN
    # --------------------------------------------------------

    def _handle_manual_preprocess(self, parsed_url):
        params = parse_qs(parsed_url.query)

        method = params.get("method", ["contrast_binarization"])[0]

        if method not in ALLOWED_METHODS:
            return self._send_json(
                400,
                {
                    "error": "unknown_method",
                    "message": f"Method '{method}' tidak dikenal",
                    "allowed_methods": list(ALLOWED_METHODS),
                },
            )

        validation = self._validate_upload()
        if validation["error"] is not None:
            status, payload = validation["error"]
            return self._send_json(status, payload)

        length = validation["length"]
        start_time = time.perf_counter()

        try:
            raw_image = self.rfile.read(length)

            if len(raw_image) != length:
                return self._send_json(
                    400,
                    {"error": "incomplete_body"},
                )

            image = self._decode_image(raw_image)

            if image is None:
                return self._send_json(
                    400,
                    {
                        "error": "invalid_image",
                        "message": "File tidak dapat dibaca sebagai gambar",
                    },
                )

            original_height, original_width = image.shape[:2]
            
            # Periksa kualitas gambar asli sebelum preprocessing.
            if QUALITY_CHECK_ENABLED:
                quality_check = check_photo_quality(image)

                if not quality_check["valid"]:
                    return self._send_json(
                        422,
                        {
                            "error": "poor_quality",
                            "message": quality_check["message"],
                            "reasons": quality_check["reasons"],
                            "metrics": quality_check["metrics"],
                        },
                    )

            processed, skew_angle = preprocess_image(
                image,
                method=method,
                return_skew=True,
            )

            success, encoded_png = cv2.imencode(".png", processed)

            if not success:
                raise RuntimeError("PNG encoding failed")

            png_bytes = encoded_png.tobytes()

            image_id = self._get_image_id(params)
            if image_id is None:
                return self._send_json(
                    400,
                    {"error": "invalid_image_id"},
                )

            save_requested = params.get("save", ["0"])[0]
            if save_requested not in ("0", "1"):
                return self._send_json(
                    400,
                    {"error": "invalid_save_parameter"},
                )

            if save_requested == "1":
                UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
                (UPLOAD_DIR / f"{image_id}_original.bin").write_bytes(raw_image)
                (UPLOAD_DIR / f"{image_id}_{method}.png").write_bytes(png_bytes)

            preprocessing_ms = int(
                (time.perf_counter() - start_time) * 1000
            )
            timestamp = self._get_timestamp()

            self._send_image_response(
                png_bytes=png_bytes,
                image_id=image_id,
                preprocessing_ms=preprocessing_ms,
                method=method,
                original_width=original_width,
                original_height=original_height,
                skew_angle=skew_angle,
                timestamp=timestamp,
            )

        except (ValueError, UnicodeError) as exc:
            print(f"[ERROR] Invalid preprocessing request: {exc}")
            return self._send_json(
                400,
                {"error": "invalid_request"},
            )

        except Exception as exc:
            print(f"[ERROR] Preprocessing failed: {exc}")
            return self._send_json(
                500,
                {
                    "error": "processing_failed",
                    "message": "Terjadi kesalahan saat memproses gambar",
                },
            )

    # --------------------------------------------------------
    # AUTOMATIC MODE: COBA ENAM METODE, PILIH SATU HASIL
    # --------------------------------------------------------

    def _handle_auto_preprocess(self, parsed_url):
        start_time = time.perf_counter()

        validation = self._validate_upload()
        if validation["error"] is not None:
            status, payload = validation["error"]
            return self._send_json(status, payload)

        length = validation["length"]

        try:
            raw_image = self.rfile.read(length)

            if len(raw_image) != length:
                return self._send_json(
                    400,
                    {"error": "incomplete_body"},
                )

            image = self._decode_image(raw_image)

            if image is None:
                return self._send_json(
                    400,
                    {
                        "error": "invalid_image",
                        "message": "File tidak dapat dibaca sebagai gambar",
                    },
                )

            original_height, original_width = image.shape[:2]
            
            # Periksa kualitas gambar asli sebelum mencoba semua metode.
            if QUALITY_CHECK_ENABLED:
                quality_check = check_photo_quality(image)

                if not quality_check["valid"]:
                    return self._send_json(
                        422,
                        {
                            "error": "poor_quality",
                            "message": quality_check["message"],
                            "reasons": quality_check["reasons"],
                            "metrics": quality_check["metrics"],
                        },
                    )

            # Proses kandidat satu per satu agar tidak menyimpan keenam
            # gambar sekaligus di memori.
            selected_image = None
            selected_method = None
            selected_skew_angle = 0.0
            selected_quality = None

            for method in ALLOWED_METHODS:
                processed, skew_angle = preprocess_image(
                    image,
                    method=method,
                    return_skew=True,
                )

                quality = calculate_image_quality(processed)

                print(
                    f"[AUTO] candidate={method}, "
                    f"score={quality['score']}"
                )

                if (
                    selected_quality is None
                    or quality["score"] > selected_quality["score"]
                ):
                    selected_image = processed
                    selected_method = method
                    selected_skew_angle = skew_angle
                    selected_quality = quality

            if selected_image is None:
                raise RuntimeError("Tidak ada kandidat preprocessing.")

            success, encoded_png = cv2.imencode(
                ".png",
                selected_image,
            )

            if not success:
                raise RuntimeError("PNG encoding failed")

            png_bytes = encoded_png.tobytes()

            params = parse_qs(parsed_url.query)

            image_id = self._get_image_id(params)
            if image_id is None:
                return self._send_json(
                    400,
                    {"error": "invalid_image_id"},
                )

            save_requested = params.get("save", ["0"])[0]
            if save_requested not in ("0", "1"):
                return self._send_json(
                    400,
                    {"error": "invalid_save_parameter"},
                )

            if save_requested == "1":
                UPLOAD_DIR.mkdir(parents=True, exist_ok=True)

                (UPLOAD_DIR / f"{image_id}_original.bin").write_bytes(raw_image)
                (
                    UPLOAD_DIR
                    / f"{image_id}_auto_{selected_method}.png"
                ).write_bytes(png_bytes)

            preprocessing_ms = int(
                (time.perf_counter() - start_time) * 1000
            )
            timestamp = self._get_timestamp()

            self._send_image_response(
                png_bytes=png_bytes,
                image_id=image_id,
                preprocessing_ms=preprocessing_ms,
                method=selected_method,
                original_width=original_width,
                original_height=original_height,
                skew_angle=selected_skew_angle,
                timestamp=timestamp,
                selection_score=selected_quality["score"],
                candidate_count=len(ALLOWED_METHODS),
            )

            print(
                f"[AUTO] image_id={image_id}, "
                f"selected={selected_method}, "
                f"score={selected_quality['score']}, "
                f"candidates={len(ALLOWED_METHODS)}, "
                f"time={preprocessing_ms}ms"
            )

        except (ValueError, UnicodeError) as exc:
            print(f"[ERROR] Invalid auto preprocessing request: {exc}")
            return self._send_json(
                400,
                {"error": "invalid_request"},
            )

        except Exception as exc:
            print(f"[ERROR] Auto preprocessing failed: {exc}")
            return self._send_json(
                500,
                {
                    "error": "processing_failed",
                    "message": "Terjadi kesalahan saat automatic preprocessing",
                },
            )

    # --------------------------------------------------------
    # HELPER: VALIDASI UPLOAD
    # --------------------------------------------------------

    def _validate_upload(self):
        content_type = (
            (self.headers.get("Content-Type") or "")
            .split(";")[0]
            .strip()
            .lower()
        )

        if content_type not in ALLOWED_TYPES:
            return {
                "length": None,
                "error": (
                    415,
                    {
                        "error": "unsupported_type",
                        "message": (
                            "Gunakan JPEG, PNG, atau application/octet-stream"
                        ),
                    },
                ),
            }

        content_length = self.headers.get("Content-Length")

        if content_length is None:
            self.close_connection = True
            return {
                "length": None,
                "error": (411, {"error": "length_required"}),
            }

        try:
            length = int(content_length)
        except ValueError:
            self.close_connection = True
            return {
                "length": None,
                "error": (400, {"error": "invalid_content_length"}),
            }

        if length <= 0:
            return {
                "length": None,
                "error": (400, {"error": "empty_body"}),
            }

        if length > MAX_UPLOAD_BYTES:
            self.close_connection = True
            return {
                "length": None,
                "error": (
                    413,
                    {
                        "error": "too_large",
                        "message": "Ukuran gambar maksimal 15 MB",
                    },
                ),
            }

        return {"length": length, "error": None}

    # --------------------------------------------------------
    # HELPER: DECODE GAMBAR DAN METADATA
    # --------------------------------------------------------

    @staticmethod
    def _decode_image(raw_image):
        image_array = np.frombuffer(raw_image, dtype=np.uint8)
        return cv2.imdecode(image_array, cv2.IMREAD_GRAYSCALE)

    @staticmethod
    def _get_image_id(params):
        requested_id = params.get("image_id", [None])[0]

        try:
            if not requested_id:
                return None
            
            return str(uuid.UUID(requested_id))

        except (ValueError, AttributeError, TypeError):
            return None

    @staticmethod
    def _get_timestamp():
        return (
            datetime.now(timezone.utc)
            .astimezone()
            .isoformat(timespec="seconds")
        )

    # --------------------------------------------------------
    # HELPER: KIRIM GAMBAR HASIL PREPROCESSING
    # --------------------------------------------------------

    def _send_image_response(
        self,
        png_bytes,
        image_id,
        preprocessing_ms,
        method,
        original_width,
        original_height,
        skew_angle,
        timestamp,
        selection_score=None,
        candidate_count=None,
    ):
        self.send_response(200)
        self.send_header("Content-Type", "image/png")
        self.send_header("Content-Length", str(len(png_bytes)))
        self.send_header("X-Image-Id", image_id)
        self.send_header("X-Preprocessing-Ms", str(preprocessing_ms))
        self.send_header("X-Method", method)
        self.send_header("X-Original-Width", str(original_width))
        self.send_header("X-Original-Height", str(original_height))
        self.send_header(
            "X-Crop-Box",
            f"0,0,{original_width},{original_height}",
        )
        self.send_header("X-Skew-Angle-Deg", str(round(skew_angle, 2)))
        self.send_header("X-Timestamp", timestamp)

        if selection_score is not None:
            self.send_header("X-Selection-Score", str(selection_score))

        if candidate_count is not None:
            self.send_header("X-Candidate-Count", str(candidate_count))

        self.end_headers()
        self.wfile.write(png_bytes)

    # --------------------------------------------------------
    # HELPER: JSON RESPONSE DAN HTTP LOG
    # --------------------------------------------------------

    def _send_json(self, status, payload):
        data = json.dumps(payload).encode("utf-8")

        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))

        if status in (411, 413):
            self.send_header("Connection", "close")

        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format, *args):
        print(f"[HTTP] {args[0]}")


# ============================================================
# MENJALANKAN SERVER
# ============================================================

if __name__ == "__main__":
    server = ThreadingHTTPServer(
        (HOST, PORT),
        PreprocessingHandler,
    )

    print(f"Preprocessing server berjalan di {HOST}:{PORT}.")
    print("Health: GET http://<IP-LAPTOP>:8000/health")
    print("Manual: POST http://<IP-LAPTOP>:8000/preprocess?method=<method>")
    print("Auto:   POST http://<IP-LAPTOP>:8000/preprocess/auto")
    print("Tekan Ctrl+C untuk menghentikan server.")

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nServer dihentikan.")
    finally:
        server.server_close()
