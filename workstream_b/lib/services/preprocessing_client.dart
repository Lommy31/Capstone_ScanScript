import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';

class PreprocessResult {
  final Uint8List imageBytes;
  final String imageId;
  final int preprocessingMs;
  final String method;
  final int originalWidth;
  final int originalHeight;
  final String cropBox;
  final double skewAngleDeg;

  // Metadata tambahan untuk Automatic Preprocessing
  final double? selectionScore;
  final int candidateCount;

  const PreprocessResult({
    required this.imageBytes,
    required this.imageId,
    required this.preprocessingMs,
    required this.method,
    required this.originalWidth,
    required this.originalHeight,
    required this.cropBox,
    required this.skewAngleDeg,
    this.selectionScore,
    this.candidateCount = 0,
  });
}

class PreprocessingException implements Exception {
  final String message;

  const PreprocessingException(this.message);

  @override
  String toString() => message;
}

class PreprocessingNetworkException extends PreprocessingException {
  const PreprocessingNetworkException(super.message);
}

class PreprocessingTimeoutException extends PreprocessingException {
  const PreprocessingTimeoutException(super.message);
}

class PoorQualityException extends PreprocessingException {
  final List<String> reasons;

  const PoorQualityException({required String message, this.reasons = const []})
    : super(message);
}

class PreprocessingClient {
  final http.Client _client;

  PreprocessingClient({http.Client? client})
    : _client = client ?? http.Client();

  String get _baseUrl =>
      AppConfig.preprocessingBaseUrl.replaceFirst(RegExp(r'/+$'), '');

  // Memeriksa koneksi ke server Workstream A
  Future<bool> checkHealth() async {
    try {
      final response = await _client
          .get(Uri.parse('$_baseUrl/health'))
          .timeout(const Duration(seconds: 8));

      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // MANUAL PREPROCESSING
  Future<PreprocessResult> preprocessImage({
    required String imagePath,
    required String imageId,
    String method = 'contrast_binarization',
  }) async {
    const allowedMethods = [
      'original',
      'contrast',
      'binarization',
      'contrast_binarization',
      'deskew',
      'deskew_contrast_binarization',
    ];

    if (!allowedMethods.contains(method)) {
      throw const PreprocessingException('Metode preprocessing tidak valid.');
    }

    return _sendPreprocessingRequest(
      imagePath: imagePath,
      imageId: imageId,
      endpoint: '/preprocess',
      queryParameters: {'method': method},
      timeout: const Duration(seconds: 8),
      fallbackMethod: method,
    );
  }

  // AUTOMATIC PREPROCESSING
  Future<PreprocessResult> preprocessImageAuto({
    required String imagePath,
    required String imageId,
  }) async {
    return _sendPreprocessingRequest(
      imagePath: imagePath,
      imageId: imageId,
      endpoint: '/preprocess/auto',
      timeout: const Duration(seconds: 45),
      fallbackMethod: 'automatic',
    );
  }

  // REQUEST HELPER
  Future<PreprocessResult> _sendPreprocessingRequest({
    required String imagePath,
    required String imageId,
    required String endpoint,
    Map<String, String>? queryParameters,
    required Duration timeout,
    required String fallbackMethod,
  }) async {
    try {
      final normalizedImageId = imageId.trim();

      if (normalizedImageId.isEmpty) {
        throw const PreprocessingException('Image ID tidak boleh kosong.');
      }

      final imageFile = File(imagePath);

      if (!await imageFile.exists()) {
        throw const PreprocessingException('File gambar tidak ditemukan.');
      }

      final imageBytes = await imageFile.readAsBytes();

      final uri = Uri.parse('$_baseUrl$endpoint').replace(
        queryParameters: {...?queryParameters, 'image_id': normalizedImageId},
      );

      final response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/octet-stream',
              'Accept': 'application/octet-stream',
            },
            body: imageBytes,
          )
          .timeout(timeout);

      // Menangani gambar yang tidak memenuhi persyaratan kualitas
      if (response.statusCode == 422) {
        try {
          final body = jsonDecode(response.body);

          if (body is Map<String, dynamic> && body['error'] == 'poor_quality') {
            final reasons =
                (body['reasons'] as List?)
                    ?.map((reason) => reason.toString())
                    .toList() ??
                [];

            throw PoorQualityException(
              message:
                  body['message']?.toString() ??
                  'Kualitas gambar tidak memenuhi persyaratan.',
              reasons: reasons,
            );
          }
        } on PoorQualityException {
          rethrow;
        } on FormatException {
          // Respons bukan JSON yang valid.
        }
      }

      // Memastikan server memberikan respons sukses
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw PreprocessingException(
          'Preprocessing gagal (${response.statusCode}): '
          '${response.body}',
        );
      }

      final headers = response.headers;
      final responseImageId = headers['x-image-id'];

      if (responseImageId == null || responseImageId != normalizedImageId) {
        throw const PreprocessingException(
          'Image ID dari server Workstream A tidak sesuai.',
        );
      }

      return PreprocessResult(
        imageBytes: response.bodyBytes,
        imageId: responseImageId,
        preprocessingMs: int.tryParse(headers['x-preprocessing-ms'] ?? '') ?? 0,
        method: headers['x-method'] ?? fallbackMethod,
        originalWidth: int.tryParse(headers['x-original-width'] ?? '') ?? 0,
        originalHeight: int.tryParse(headers['x-original-height'] ?? '') ?? 0,
        cropBox: headers['x-crop-box'] ?? '',
        skewAngleDeg: double.tryParse(headers['x-skew-angle-deg'] ?? '') ?? 0.0,
        selectionScore: double.tryParse(headers['x-selection-score'] ?? ''),
        candidateCount: int.tryParse(headers['x-candidate-count'] ?? '') ?? 0,
      );
    } on PoorQualityException {
      rethrow;
    } on PreprocessingNetworkException {
      rethrow;
    } on PreprocessingTimeoutException {
      rethrow;
    } on PreprocessingException {
      rethrow;
    } on TimeoutException {
      throw const PreprocessingTimeoutException(
        'Preprocessing melewati batas waktu. '
        'Periksa koneksi atau kondisi server Workstream A.',
      );
    } on SocketException {
      throw const PreprocessingNetworkException(
        'Tidak dapat terhubung ke server Workstream A. '
        'Periksa Wi-Fi dan server.',
      );
    } on HttpException catch (e) {
      throw PreprocessingException('Kesalahan HTTP: $e');
    } on Exception catch (e) {
      throw PreprocessingException('Terjadi kesalahan preprocessing: $e');
    }
  }

  void close() {
    _client.close();
  }
}
