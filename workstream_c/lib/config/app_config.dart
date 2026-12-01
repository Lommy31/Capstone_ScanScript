import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Config bersama ScanScript (`assets/config.json`).
///
/// Satu-satunya tempat nilai threshold/timeout dibaca. Kode UI tidak boleh
/// menulis angka threshold sendiri; ambil dari instance [AppConfig] yang
/// disediakan lewat `AppScope`.
@immutable
class AppConfig {
  const AppConfig({
    required this.lowConfidenceThreshold,
    required this.ocrTimeoutMs,
    required this.maxSkewCorrectionDeg,
  });

  static const String assetPath = 'assets/config.json';

  // ---------------------------------------------------------------------------
  // Batas waktu jaringan khusus Workstream C (BUKAN bagian config bersama).
  //
  // Batas tunggu OCR = `ocr_timeout_ms` di config bersama (sekarang 60000)
  // dan diteruskan ke `PaddleOcrEngine(maxProcessingDuration: ...)` milik
  // Workstream B. C hanya menambah pengaman sedikit lebih panjang bila server
  // hang / tidak merespons sama sekali.
  // ---------------------------------------------------------------------------

  /// Selisih pengaman klien di atas batas tunggu OCR.
  static const Duration ocrClientSafetyMargin = Duration(seconds: 15);

  /// Batas satu permintaan ke server preprocessing (A). Mode otomatis A
  /// mencoba 6 metode; B memakai 45 detik untuk endpoint yang sama.
  static const Duration preprocessTimeout = Duration(seconds: 45);

  /// Batas cek `/health` server OCR sebelum mengirim gambar.
  static const Duration serverHealthTimeout = Duration(seconds: 5);

  /// Baris dengan confidence < nilai ini ditandai "perlu dicek".
  final double lowConfidenceThreshold;

  /// Batas waktu OCR sebelum status dianggap `timeout`.
  final int ocrTimeoutMs;

  /// Batas koreksi kemiringan (dipakai Workstream A).
  final double maxSkewCorrectionDeg;

  Duration get ocrTimeout => Duration(milliseconds: ocrTimeoutMs);

  /// Pengaman sisi klien: bila engine B tidak memberi jawaban sama sekali
  /// dalam waktu ini, hasil dianggap `timeout`.
  Duration get ocrClientSafetyTimeout => ocrTimeout + ocrClientSafetyMargin;

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final threshold = json['low_confidence_threshold'];
    final timeout = json['ocr_timeout_ms'];
    final skew = json['max_skew_correction_deg'];
    if (threshold is! num || timeout is! num || skew is! num) {
      throw const FormatException('config.json: field wajib hilang/salah tipe');
    }
    if (threshold < 0 || threshold > 1) {
      throw const FormatException(
        'config.json: low_confidence_threshold harus di antara 0 dan 1',
      );
    }
    if (timeout <= 0) {
      throw const FormatException('config.json: ocr_timeout_ms harus > 0');
    }
    return AppConfig(
      lowConfidenceThreshold: threshold.toDouble(),
      ocrTimeoutMs: timeout.toInt(),
      maxSkewCorrectionDeg: skew.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'low_confidence_threshold': lowConfidenceThreshold,
        'ocr_timeout_ms': ocrTimeoutMs,
        'max_skew_correction_deg': maxSkewCorrectionDeg,
      };

  /// Membaca config dari asset. Melempar [FormatException] bila isinya rusak
  /// supaya kesalahan config ketahuan saat development, bukan diam-diam
  /// memakai angka lain.
  ///
  /// [loadString] bisa diganti di test; default membaca `rootBundle`.
  static Future<AppConfig> load({
    Future<String> Function(String key)? loadString,
  }) async {
    final raw = await (loadString ?? rootBundle.loadString)(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('config.json harus berupa objek JSON');
    }
    return AppConfig.fromJson(decoded);
  }
}
