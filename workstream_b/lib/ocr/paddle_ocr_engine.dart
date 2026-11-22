import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

import 'ocr_engine.dart';
import 'ocr_result.dart';

class PaddleOcrException implements Exception {
  final String message;

  const PaddleOcrException(this.message);

  @override
  String toString() => message;
}

class PaddleOcrEngine implements OcrEngine {
  static const String defaultBaseUrl = 'http://192.168.100.8:8002';

  static const Duration requestTimeout = Duration(seconds: 8);

  static const Duration pollingInterval = Duration(seconds: 2);

  // Batas waktu menunggu job, bukan target waktu OCR.
  static const Duration maxProcessingDuration = Duration(minutes: 4);

  final String baseUrl;
  final http.Client _client;

  PaddleOcrEngine({this.baseUrl = defaultBaseUrl, http.Client? client})
    : _client = client ?? http.Client();

  @override
  Future<OcrResult> recognize({
    required String imagePath,
    required String imageId,
  }) async {
    final imageFile = File(imagePath);

    if (!await imageFile.exists()) {
      throw const PaddleOcrException('File gambar tidak ditemukan.');
    }

    final jobId = await _submitImage(imagePath: imagePath, imageId: imageId);

    return _waitForResult(jobId);
  }

  Future<String> _submitImage({
    required String imagePath,
    required String imageId,
  }) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/ocr/jobs'),
      );

      request.fields['image_id'] = imageId;

      request.files.add(await http.MultipartFile.fromPath('file', imagePath));

      final streamedResponse = await _client
          .send(request)
          .timeout(requestTimeout);

      final response = await http.Response.fromStream(streamedResponse)
          .timeout(requestTimeout);

      if (response.statusCode != 200) {
        throw PaddleOcrException(
          'Upload OCR gagal '
          '(${response.statusCode}): ${response.body}',
        );
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      final jobId = data['job_id'] as String?;

      if (jobId == null || jobId.isEmpty) {
        throw const PaddleOcrException('Backend tidak mengembalikan job_id.');
      }

      return jobId;
    } on TimeoutException {
      throw const PaddleOcrException('Waktu koneksi upload habis.');
    } on SocketException {
      throw const PaddleOcrException(
        'Tidak dapat terhubung ke backend PaddleOCR. '
        'Periksa Wi-Fi dan server laptop.',
      );
    } on PaddleOcrException {
      rethrow;
    } catch (e) {
      throw PaddleOcrException('Gagal mengirim gambar: $e');
    }
  }

  Future<OcrResult> _waitForResult(String jobId) async {
    final stopwatch = Stopwatch()..start();

    while (stopwatch.elapsed < maxProcessingDuration) {
      try {
        final response = await _client
            .get(Uri.parse('$baseUrl/ocr/jobs/$jobId'))
            .timeout(requestTimeout);

        if (response.statusCode != 200) {
          throw PaddleOcrException(
            'Gagal mengambil status OCR '
            '(${response.statusCode}): ${response.body}',
          );
        }

        final data = jsonDecode(response.body) as Map<String, dynamic>;

        final status = data['status'] as String?;

        if (status == 'completed') {
          final resultData = data['result'] as Map<String, dynamic>?;

          if (resultData == null) {
            throw const PaddleOcrException('Hasil OCR kosong dari backend.');
          }

          return _parseResult(resultData);
        }

        if (status == 'failed') {
          throw PaddleOcrException(
            'Proses PaddleOCR gagal: '
            '${data['error'] ?? 'Kesalahan tidak diketahui'}',
          );
        }

        if (status != 'pending' && status != 'processing') {
          throw PaddleOcrException('Status OCR tidak dikenal: $status');
        }
      } on TimeoutException {
        // Coba polling kembali jika request timeout.
      } on http.ClientException catch (e) {
        debugPrint('POLLING CLIENT EXCEPTION: $e');
      } on SocketException {
        throw const PaddleOcrException(
          'Koneksi ke backend terputus saat OCR berjalan.',
        );
      }

      debugPrint('POLLING: mencoba kembali job $jobId');

      await Future.delayed(pollingInterval);
    }

    throw const PaddleOcrException(
      'Waktu tunggu OCR habis. Silakan coba kembali.',
    );
  }

  OcrResult _parseResult(Map<String, dynamic> data) {
    final rawLines = data['lines'] as List<dynamic>? ?? [];

    final lines = rawLines.map((item) {
      final line = item as Map<String, dynamic>;
      final rawBox = line['bbox'] as Map<String, dynamic>? ?? {};

      final bbox = <String, int>{
        'x': (rawBox['x'] as num?)?.toInt() ?? 0,
        'y': (rawBox['y'] as num?)?.toInt() ?? 0,
        'width': (rawBox['width'] as num?)?.toInt() ?? 0,
        'height': (rawBox['height'] as num?)?.toInt() ?? 0,
      };

      return OcrLine(
        text: line['text']?.toString() ?? '',
        bbox: bbox,
        confidence: (line['confidence'] as num?)?.toDouble(),
        lowConfidence: line['low_confidence'] as bool? ?? false,
      );
    }).toList();

    return OcrResult(
      imageId: data['image_id']?.toString() ?? '',
      engine: data['engine']?.toString() ?? 'PaddleOCR',
      fullText: data['full_text']?.toString() ?? '',
      lines: lines,
      processingMs: (data['processing_ms'] as num?)?.toInt() ?? 0,
      status: data['status'] == 'ok' || data['status'] == 'success'
          ? 'ok'
          : data['status'] == 'timeout'
          ? 'timeout'
          : 'error',
      avgConfidence: (data['avg_confidence'] as num?)?.toDouble(),
    );
  }

  @override
  Future<void> close() async {
    _client.close();
  }
}
