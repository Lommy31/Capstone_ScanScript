import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

class AppConfig {
  static const String preprocessingBaseUrl = 'http://192.168.100.8:8000';

  static const String ocrBaseUrl = 'http://192.168.100.8:8002';

  static const String resultReceiverBaseUrl = 'http://192.168.100.8:8001';

  final double lowConfidenceThreshold;
  final int ocrTimeoutMs;
  final double maxSkewCorrectionDeg;

  const AppConfig({
    required this.lowConfidenceThreshold,
    required this.ocrTimeoutMs,
    required this.maxSkewCorrectionDeg,
  });

  factory AppConfig.fromJson(Map<String, dynamic> json) => AppConfig(
    lowConfidenceThreshold: (json['low_confidence_threshold'] as num)
        .toDouble(),
    ocrTimeoutMs: (json['ocr_timeout_ms'] as num).toInt(),
    maxSkewCorrectionDeg: (json['max_skew_correction_deg'] as num).toDouble(),
  );

  static Future<AppConfig> load() async {
    final raw = await rootBundle.loadString('assets/config.json');

    return AppConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }
}
