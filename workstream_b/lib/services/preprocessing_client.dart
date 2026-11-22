
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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

class PreprocessingClient {
  static const String baseUrl = 'http://192.168.100.8:8000';

  final http.Client _client;

  PreprocessingClient({http.Client? client})
      : _client = client ?? http.Client();

  // Memeriksa koneksi ke server Workstream A
  Future<bool> checkHealth() async {
    try {
      final response = await _client
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 8));

      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // MANUAL PREPROCESSING
  Future<PreprocessResult> preprocessImage({
    required String imagePath,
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
      throw const PreprocessingException(
        'Metode preprocessing tidak valid.',
      );
    }

    return _sendPreprocessingRequest(
      imagePath: imagePath,
      endpoint: '/preprocess',
      queryParameters: {'method': method},
      timeout: const Duration(seconds: 8),
      fallbackMethod: method,
    );
  }

  // AUTOMATIC PREPROCESSING
  Future<PreprocessResult> preprocessImageAuto({
    required String imagePath,
  }) async {
    return _sendPreprocessingRequest(
      imagePath: imagePath,
      endpoint: '/preprocess/auto',
      timeout: const Duration(seconds: 45),
      fallbackMethod: 'automatic',
    );
  }

  // REQUEST HELPER
  Future<PreprocessResult> _sendPreprocessingRequest({
    required String imagePath,
    required String endpoint,
    Map<String, String>? queryParameters,
    required Duration timeout,
    required String fallbackMethod,
  }) async {
    try {
      final imageFile = File(imagePath);

      if (!await imageFile.exists()) {
        throw const PreprocessingException(
          'File gambar tidak ditemukan.',
        );
      }

      final imageBytes = await imageFile.readAsBytes();

      var uri = Uri.parse('$baseUrl$endpoint');

      if (queryParameters != null) {
        uri = uri.replace(queryParameters: queryParameters);
      }

      final response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/octet-stream',
            },
            body: imageBytes,
          )
          .timeout(timeout);

      if (response.statusCode != 200) {
        throw PreprocessingException(
          'Preprocessing gagal (${response.statusCode}): '
          '${response.body}',
        );
      }

      final headers = response.headers;

      return PreprocessResult(
        imageBytes: response.bodyBytes,
        imageId: headers['x-image-id'] ?? '',
        preprocessingMs:
            int.tryParse(headers['x-preprocessing-ms'] ?? '') ?? 0,
        method: headers['x-method'] ?? fallbackMethod,
        originalWidth:
            int.tryParse(headers['x-original-width'] ?? '') ?? 0,
        originalHeight:
            int.tryParse(headers['x-original-height'] ?? '') ?? 0,
        cropBox: headers['x-crop-box'] ?? '',
        skewAngleDeg:
            double.tryParse(headers['x-skew-angle-deg'] ?? '') ?? 0.0,
        selectionScore:
            double.tryParse(headers['x-selection-score'] ?? ''),
        candidateCount:
            int.tryParse(headers['x-candidate-count'] ?? '') ?? 0,
      );
    } on PreprocessingException {
      rethrow;
    } on SocketException {
      throw const PreprocessingException(
        'Tidak dapat terhubung ke server Workstream A. '
        'Periksa Wi-Fi dan server.',
      );
    } on HttpException catch (e) {
      throw PreprocessingException(
        'Kesalahan HTTP: $e',
      );
    } on Exception catch (e) {
      throw PreprocessingException(
        'Terjadi kesalahan preprocessing: $e',
      );
    }
  }

  void close() {
    _client.close();
  }
}
