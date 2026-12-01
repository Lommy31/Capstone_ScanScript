import '../models/ocr_result.dart';
import '../models/preprocess_result.dart';

/// Jenis kegagalan pipeline, dipakai UI memilih pesan yang tepat.
enum ScanFailureKind {
  /// Server tidak bisa dihubungi (Wi-Fi, alamat salah, server mati).
  unreachable,

  /// Tidak ada jawaban dalam batas waktu.
  timeout,

  /// Server menolak gambar (A: 4xx, mis. `invalid_image`) →
  /// "Foto tidak bisa dirapikan".
  rejected,

  /// Server bermasalah (A: 5xx / respons aneh) → perapian tidak tersedia,
  /// foto asli tetap bisa diproses.
  unavailable,

  /// Kegagalan lain.
  failed,
}

/// Kegagalan di salah satu tahap pipeline (A atau B).
class ScanPipelineException implements Exception {
  const ScanPipelineException(
    this.message, {
    this.kind = ScanFailureKind.failed,
    this.cause,
  });

  final String message;
  final ScanFailureKind kind;
  final Object? cause;

  @override
  String toString() => 'ScanPipelineException(${kind.name}): $message';
}

/// Batas integrasi Workstream C dengan A (preprocessing) dan B (OCR).
///
/// UI hanya bergantung pada interface ini. Implementasi:
/// * [MockScanPipeline] – data contoh, untuk development & test.
/// * `ServerScanPipeline` – server A + `PaddleOcrEngine` dari B.
///
/// Kontrak perilaku:
/// * [preprocess] melempar [ScanPipelineException]; `rejected` berarti foto
///   tidak layak, jenis lain berarti foto asli tetap boleh diproses.
/// * [recognize] mengembalikan [OcrResult] (status `ok|timeout|error`) bila
///   engine memberi jawaban, dan melempar [ScanPipelineException] untuk
///   masalah transport (server tak terjangkau, tidak ada jawaban sama sekali).
///   Implementasi wajib memasang batas waktu sendiri sehingga tidak pernah
///   menggantung tanpa akhir.
abstract interface class ScanPipeline {
  Future<PreprocessResult> preprocess({
    required String imageId,
    required String originalImagePath,
  });

  Future<OcrResult> recognize({
    required String imageId,
    required String imagePath,
  });
}
