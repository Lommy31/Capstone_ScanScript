import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/config/app_config.dart';

void main() {
  test('fromJson membaca config bersama', () {
    final c = AppConfig.fromJson({
      'low_confidence_threshold': 0.65,
      'ocr_timeout_ms': 4000,
      'max_skew_correction_deg': 15,
    });
    expect(c.lowConfidenceThreshold, 0.65);
    expect(c.ocrTimeout, const Duration(seconds: 4));
    expect(c.maxSkewCorrectionDeg, 15.0);
  });

  test('field hilang / di luar rentang → FormatException', () {
    expect(() => AppConfig.fromJson({}), throwsFormatException);
    expect(
      () => AppConfig.fromJson({
        'low_confidence_threshold': 1.5,
        'ocr_timeout_ms': 4000,
        'max_skew_correction_deg': 15,
      }),
      throwsFormatException,
    );
  });

  test('load() membaca isi asset config', () async {
    String? requested;
    final c = await AppConfig.load(
      loadString: (key) async {
        requested = key;
        return '{"low_confidence_threshold":0.5,"ocr_timeout_ms":2000,'
            '"max_skew_correction_deg":10}';
      },
    );
    expect(requested, AppConfig.assetPath);
    expect(c.lowConfidenceThreshold, 0.5);
    expect(c.ocrTimeoutMs, 2000);
  });

  test('assets/config.json sama dengan config bersama di workstream_b', () {
    Map<String, dynamic> read(String path) =>
        jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

    final own = AppConfig.fromJson(read('assets/config.json'));
    final shared = File('../workstream_b/assets/config.json');
    // Bila workstream_b tidak ada di sebelah folder ini, lewati perbandingan.
    if (!shared.existsSync()) return;
    expect(
      own.toJson(),
      AppConfig.fromJson(read(shared.path)).toJson(),
      reason: 'Salinan config di workstream_c harus disamakan',
    );
  });
}
