import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:workstream_b/ocr/ocr_engine.dart' as b;
import 'package:workstream_b/ocr/ocr_result.dart' as b;
import 'package:workstream_b/ocr/paddle_ocr_engine.dart' as b;

import '../config/app_config.dart';
import '../models/bounding_box.dart';
import '../models/ocr_result.dart';
import '../models/preprocess_result.dart';
import 'photo_store.dart';
import 'preprocessing_api.dart';
import 'scan_pipeline.dart';

/// Memetakan `OcrResult` milik Workstream B ke model kontrak C.
///
/// Perbedaan yang ditangani: `bbox` di B bertipe `Map<String, int>`,
/// `status` berupa String bebas, `engine` bukan `mlkit|tesseract`.
OcrResult mapPaddleResult(b.OcrResult source) => OcrResult(
      imageId: source.imageId,
      engine: source.engine,
      fullText: source.fullText,
      lines: List.unmodifiable(
        source.lines.map(
          (l) => OcrLine(
            text: l.text,
            confidence: l.confidence,
            bbox: BoundingBox.fromJson(l.bbox),
            lowConfidence: l.lowConfidence,
          ),
        ),
      ),
      avgConfidence: source.avgConfidence,
      processingMs: source.processingMs,
      status: OcrStatus.parse(source.status),
    );

/// `ScanPipeline` nyata: server A (preprocessing) + `PaddleOcrEngine` (B).
class ServerScanPipeline implements ScanPipeline {
  ServerScanPipeline({
    required this.preprocessingApi,
    required this.ocrEngine,
    required this.ocrBaseUrl,
    required this.photoStore,
    required this.ocrEngineMaxWait,
    http.Client? healthClient,
    Duration? ocrSafetyTimeout,
    this.healthTimeout = AppConfig.serverHealthTimeout,
    Stopwatch Function()? stopwatchFactory,
  })  : ocrSafetyTimeout = ocrSafetyTimeout ??
            ocrEngineMaxWait + AppConfig.ocrClientSafetyMargin,
        _health = healthClient ?? http.Client(),
        _stopwatch = stopwatchFactory ?? Stopwatch.new;

  final PreprocessingApi preprocessingApi;
  final b.OcrEngine ocrEngine;
  final String ocrBaseUrl;
  final PhotoStore photoStore;
  final Duration ocrSafetyTimeout;
  final Duration healthTimeout;

  /// Batas tunggu yang diberikan ke engine B (`ocr_timeout_ms`); kegagalan
  /// setelah selama ini dianggap timeout.
  final Duration ocrEngineMaxWait;

  final http.Client _health;
  final Stopwatch Function() _stopwatch;

  @override
  Future<PreprocessResult> preprocess({
    required String imageId,
    required String originalImagePath,
  }) async {
    final Uint8List original;
    try {
      original = await File(originalImagePath).readAsBytes();
    } catch (e) {
      throw ScanPipelineException(
        'Foto asli tidak bisa dibaca',
        kind: ScanFailureKind.rejected,
        cause: e,
      );
    }

    if (original.isEmpty) {
      throw const ScanPipelineException(
        'Foto asli kosong',
        kind: ScanFailureKind.rejected,
      );
    }

    final response = await preprocessingApi.preprocessAuto(
      imageBytes: original,
      imageId: imageId,
    );

    final String processedPath;
    try {
      processedPath =
          await photoStore.saveProcessed(imageId, response.imageBytes);
    } on PhotoStoreException catch (e) {
      throw ScanPipelineException(
        'Foto hasil perapian tidak bisa disimpan',
        kind: ScanFailureKind.unavailable,
        cause: e,
      );
    }

    final h = response.headers;
    return PreprocessResult(
      // image_id dikirim ke server; tetap pakai milik C agar konsisten.
      imageId: imageId,
      processedImagePath: processedPath,
      originalImagePath: originalImagePath,
      cropBox: h.cropBox,
      skewAngleDeg: h.skewAngleDeg,
      preprocessingMs: h.preprocessingMs,
      timestamp: (h.timestamp ?? DateTime.now()).toUtc(),
    );
  }

  @override
  Future<OcrResult> recognize({
    required String imageId,
    required String imagePath,
  }) async {
    await _ensureOcrReachable();

    final watch = _stopwatch()..start();
    try {
      final result = await ocrEngine
          .recognize(imagePath: imagePath, imageId: imageId)
          .timeout(ocrSafetyTimeout);
      return mapPaddleResult(result);
    } on TimeoutException catch (e) {
      // Pengaman C: engine B tidak memberi jawaban sama sekali.
      throw ScanPipelineException(
        'Server OCR tidak menjawab',
        kind: ScanFailureKind.timeout,
        cause: e,
      );
    } on b.PaddleOcrException catch (e) {
      // B melempar exception (bukan status "timeout") saat batas tunggunya
      // habis. Dikenali dari pesan atau dari lamanya waktu berjalan.
      final timedOut = e.message.contains('Waktu tunggu OCR habis') ||
          watch.elapsed >= ocrEngineMaxWait;
      if (timedOut) {
        return OcrResult.failed(
          imageId: imageId,
          status: OcrStatus.timeout,
          engine: 'PaddleOCR',
          processingMs: watch.elapsedMilliseconds,
        );
      }
      if (_looksUnreachable(e.message)) {
        throw ScanPipelineException(
          'Koneksi ke server OCR terputus',
          kind: ScanFailureKind.unreachable,
          cause: e,
        );
      }
      return OcrResult.failed(
        imageId: imageId,
        status: OcrStatus.error,
        engine: 'PaddleOCR',
        processingMs: watch.elapsedMilliseconds,
      );
    } on ScanPipelineException {
      rethrow;
    } catch (e) {
      throw ScanPipelineException('OCR gagal', cause: e);
    }
  }

  /// Cek cepat `/health` agar server mati terdeteksi dalam hitungan detik,
  /// bukan setelah B menunggu sampai batasnya.
  Future<void> _ensureOcrReachable() async {
    try {
      final response = await _health
          .get(Uri.parse('$ocrBaseUrl/health'))
          .timeout(healthTimeout);
      if (response.statusCode == 200) return;
      throw ScanPipelineException(
        'Server OCR tidak sehat (${response.statusCode})',
        kind: ScanFailureKind.unreachable,
      );
    } on ScanPipelineException {
      rethrow;
    } catch (e) {
      throw ScanPipelineException(
        'Server OCR tidak terjangkau',
        kind: ScanFailureKind.unreachable,
        cause: e,
      );
    }
  }

  static bool _looksUnreachable(String message) {
    const hints = [
      'Tidak dapat terhubung',
      'Koneksi ke backend terputus',
      'Waktu koneksi upload habis',
      'SocketException',
      'ClientException',
      'Connection refused',
    ];
    return hints.any(message.contains);
  }

  Future<void> close() async {
    _health.close();
    preprocessingApi.close();
    await ocrEngine.close();
  }
}
