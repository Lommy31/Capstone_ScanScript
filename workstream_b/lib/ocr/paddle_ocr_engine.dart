import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import 'ocr_engine.dart';
import 'ocr_result.dart';

class PaddleOcrException implements Exception {
  final String message;

  const PaddleOcrException(this.message);

  @override
  String toString() => message;
}

class PaddleOcrEngine implements OcrEngine {
  static const String defaultBaseUrl = AppConfig.ocrBaseUrl;

  static const Duration requestTimeout = Duration(seconds: 8);
  static const Duration pollingInterval = Duration(milliseconds: 400);
  static const Duration cancellationTimeout = Duration(seconds: 3);

  final Duration maxProcessingDuration;
  final String baseUrl;
  final http.Client _client;

  PaddleOcrEngine({
    this.baseUrl = defaultBaseUrl,
    http.Client? client,
    this.maxProcessingDuration = const Duration(seconds: 60),
  }) : _client = client ?? http.Client();

  Uri _buildUri(String path) {
    final normalizedBaseUrl =
        baseUrl.replaceFirst(RegExp(r'/+$'), '');

    return Uri.parse('$normalizedBaseUrl$path');
  }

  @override
  Future<OcrResult> recognize({
    required String imagePath,
    required String imageId,
  }) async {
    final stopwatch = Stopwatch()..start();
    String? jobId;

    try {
      if (imageId.trim().isEmpty) {
        throw const PaddleOcrException(
          'Image ID tidak boleh kosong.',
        );
      }

      if (maxProcessingDuration <= Duration.zero) {
        throw const PaddleOcrException(
          'Batas waktu pemrosesan OCR harus lebih dari 0.',
        );
      }

      final imageFile = File(imagePath);

      if (!await imageFile.exists()) {
        throw const PaddleOcrException(
          'File gambar tidak ditemukan.',
        );
      }

      _checkRemainingTime(stopwatch);

      jobId = await _submitImage(
        imagePath: imagePath,
        imageId: imageId,
        stopwatch: stopwatch,
      );

      return await _waitForResult(
        jobId: jobId,
        imageId: imageId,
        stopwatch: stopwatch,
      );
    } on TimeoutException {
      if (jobId != null) {
        await _cancelJob(jobId);
      }

      return _failureResult(
        imageId: imageId,
        status: 'timeout',
        reason: 'Waktu pemrosesan OCR melebihi batas '
            '${maxProcessingDuration.inSeconds} detik.',
        processingMs: stopwatch.elapsedMilliseconds,
      );
    } on SocketException catch (e) {
      if (jobId != null) {
        await _cancelJob(jobId);
      }

      return _failureResult(
        imageId: imageId,
        status: 'error',
        reason: 'Tidak dapat terhubung ke backend PaddleOCR: $e',
        processingMs: stopwatch.elapsedMilliseconds,
      );
    } on PaddleOcrException catch (e) {
      if (jobId != null) {
        await _cancelJob(jobId);
      }

      return _failureResult(
        imageId: imageId,
        status: 'error',
        reason: e.message,
        processingMs: stopwatch.elapsedMilliseconds,
      );
    } catch (e) {
      if (jobId != null) {
        await _cancelJob(jobId);
      }

      return _failureResult(
        imageId: imageId,
        status: 'error',
        reason: 'Terjadi kesalahan saat OCR: $e',
        processingMs: stopwatch.elapsedMilliseconds,
      );
    } finally {
      stopwatch.stop();
    }
  }

  Future<String> _submitImage({
    required String imagePath,
    required String imageId,
    required Stopwatch stopwatch,
  }) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        _buildUri('/ocr/jobs'),
      );

      request.fields['image_id'] = imageId;

      request.files.add(
        await http.MultipartFile.fromPath('file', imagePath),
      );

      // Batas waktu upload mengikuti sisa waktu OCR keseluruhan.
      final streamedResponse = await _client
          .send(request)
          .timeout(_requestDuration(_remainingTime(stopwatch)));

      // Hitung ulang sisa waktu setelah proses upload selesai.
      final response = await http.Response.fromStream(
        streamedResponse,
      ).timeout(
        _requestDuration(_remainingTime(stopwatch)),
      );

      if (response.statusCode != 200) {
        throw PaddleOcrException(
          'Upload OCR gagal (${response.statusCode}): '
          '${response.body}',
        );
      }

      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) {
        throw const PaddleOcrException(
          'Format respons upload OCR tidak valid.',
        );
      }

      final jobId = decoded['job_id']?.toString();

      if (jobId == null || jobId.isEmpty) {
        throw const PaddleOcrException(
          'Backend tidak mengembalikan job_id.',
        );
      }

      return jobId;
    } on TimeoutException {
      rethrow;
    } on SocketException {
      rethrow;
    } on PaddleOcrException {
      rethrow;
    } catch (e) {
      throw PaddleOcrException(
        'Gagal mengirim gambar: $e',
      );
    }
  }

  Future<OcrResult> _waitForResult({
    required String jobId,
    required String imageId,
    required Stopwatch stopwatch,
  }) async {
    while (stopwatch.elapsed < maxProcessingDuration) {
      final remaining = _remainingTime(stopwatch);

      try {
        final response = await _client
            .get(_buildUri('/ocr/jobs/$jobId'))
            .timeout(_requestDuration(remaining));

        if (response.statusCode != 200) {
          throw PaddleOcrException(
            'Gagal mengambil status OCR '
            '(${response.statusCode}): ${response.body}',
          );
        }

        final decoded = jsonDecode(response.body);

        if (decoded is! Map<String, dynamic>) {
          throw const PaddleOcrException(
            'Format respons status OCR tidak valid.',
          );
        }

        final status = decoded['status']?.toString();

        if (status == 'completed') {
          final resultData =
              decoded['result'] as Map<String, dynamic>?;

          if (resultData == null) {
            throw const PaddleOcrException(
              'Hasil OCR kosong dari backend.',
            );
          }

          final updatedResult =
              Map<String, dynamic>.from(resultData);

          // Pastikan ID hasil OCR sama dengan ID yang dikirim.
          final returnedImageId =
              updatedResult['image_id']?.toString();

          if (returnedImageId != imageId) {
            throw PaddleOcrException(
              'Image ID hasil OCR tidak sesuai. '
              'Dikirim: $imageId, diterima: $returnedImageId',
            );
          }

          // Waktu ini mencakup upload dan polling dari Flutter.
          updatedResult['processing_ms'] =
              stopwatch.elapsedMilliseconds;

          return OcrResult.fromJson(updatedResult);
        }

        if (status == 'failed') {
          return _failureResult(
            imageId: imageId,
            status: 'failed',
            reason: decoded['error']?.toString() ??
                'Proses PaddleOCR gagal.',
            processingMs: stopwatch.elapsedMilliseconds,
          );
        }

        if (status == 'timeout') {
          return _failureResult(
            imageId: imageId,
            status: 'timeout',
            reason: decoded['error']?.toString() ??
                'Waktu pemrosesan OCR habis.',
            processingMs: stopwatch.elapsedMilliseconds,
          );
        }

        if (status == 'cancelled') {
          return _failureResult(
            imageId: imageId,
            status: 'cancelled',
            reason: decoded['error']?.toString() ??
                'Proses OCR dibatalkan.',
            processingMs: stopwatch.elapsedMilliseconds,
          );
        }

        if (status != 'pending' && status != 'processing') {
          throw PaddleOcrException(
            'Status OCR tidak dikenal: $status',
          );
        }
      } on TimeoutException {
        // Timeout satu request tidak langsung mengakhiri OCR.
        // Polling dilanjutkan selama batas waktu keseluruhan tersedia.
      } on SocketException {
        rethrow;
      } on http.ClientException catch (e) {
        debugPrint('[PaddleOCR] Kesalahan polling: $e');
      }

      final remainingAfterRequest = _remainingTime(stopwatch);

      if (remainingAfterRequest <= Duration.zero) {
        break;
      }

      final delay = remainingAfterRequest < pollingInterval
          ? remainingAfterRequest
          : pollingInterval;

      await Future.delayed(delay);
    }

    await _cancelJob(jobId);

    return _failureResult(
      imageId: imageId,
      status: 'timeout',
      reason: 'Waktu tunggu OCR melebihi batas '
          '${maxProcessingDuration.inSeconds} detik.',
      processingMs: stopwatch.elapsedMilliseconds,
    );
  }

  Future<void> _cancelJob(String jobId) async {
    try {
      await _client
          .post(
            _buildUri('/ocr/jobs/$jobId/cancel'),
          )
          .timeout(cancellationTimeout);

      debugPrint('[PaddleOCR] Job $jobId dibatalkan.');
    } catch (e) {
      debugPrint(
        '[PaddleOCR] Gagal membatalkan job $jobId: $e',
      );
    }
  }

  OcrResult _failureResult({
    required String imageId,
    required String status,
    required String reason,
    required int processingMs,
  }) {
    return OcrResult(
      imageId: imageId,
      engine:
          'PaddleOCR-PP-OCRv5_mobile_det+PP-OCRv6_medium_rec',
      fullText: '',
      lines: [],
      processingMs: processingMs,
      status: status,
      avgConfidence: null,
      errorReason: reason,
    );
  }

  Duration _remainingTime(Stopwatch stopwatch) {
    return maxProcessingDuration - stopwatch.elapsed;
  }

  void _checkRemainingTime(Stopwatch stopwatch) {
    if (_remainingTime(stopwatch) <= Duration.zero) {
      throw TimeoutException(
        'Waktu pemrosesan OCR habis.',
      );
    }
  }

  Duration _requestDuration(Duration remainingTime) {
    if (remainingTime <= Duration.zero) {
      throw TimeoutException(
        'Waktu pemrosesan OCR habis.',
      );
    }

    return remainingTime < requestTimeout
        ? remainingTime
        : requestTimeout;
  }

  @override
  Future<void> close() async {
    _client.close();
  }
}
