import 'package:flutter/foundation.dart';

/// Alamat server Workstream A (preprocessing) dan B (PaddleOCR).
///
/// Diatur saat build/run, mis.:
/// ```
/// flutter run \
///   --dart-define=SCANSCRIPT_PREPROCESS_URL=http://192.168.1.10:8000 \
///   --dart-define=SCANSCRIPT_OCR_URL=http://192.168.1.10:8002
/// ```
/// Default disamakan dengan alamat yang dipakai Workstream B.
@immutable
class ServerConfig {
  const ServerConfig({
    required this.preprocessBaseUrl,
    required this.ocrBaseUrl,
  });

  static const String defaultPreprocessUrl = 'http://192.168.100.8:8000';
  static const String defaultOcrUrl = 'http://192.168.100.8:8002';

  factory ServerConfig.fromEnvironment() => ServerConfig(
        preprocessBaseUrl: _trim(
          const String.fromEnvironment(
            'SCANSCRIPT_PREPROCESS_URL',
            defaultValue: defaultPreprocessUrl,
          ),
        ),
        ocrBaseUrl: _trim(
          const String.fromEnvironment(
            'SCANSCRIPT_OCR_URL',
            defaultValue: defaultOcrUrl,
          ),
        ),
      );

  final String preprocessBaseUrl;
  final String ocrBaseUrl;

  static String _trim(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}
