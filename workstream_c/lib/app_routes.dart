import 'package:flutter/material.dart';

import 'models/scan_record.dart';
import 'services/image_input_service.dart';
import 'screens/result/result_screen.dart';
import 'screens/scan/camera_screen.dart';
import 'screens/scan/photo_viewer_screen.dart';
import 'screens/scan/preview_screen.dart';
import 'screens/scan/scan_flow_result.dart';

/// Navigasi terpusat (Navigator 1.0 + MaterialPageRoute).
abstract final class AppRoutes {
  /// Layar kamera di dalam app. `null` bila ditutup tanpa memilih foto.
  static Future<ImagePickResult?> openCamera(BuildContext context) {
    return Navigator.of(context).push<ImagePickResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const CameraScreen(),
      ),
    );
  }

  /// Membuka Preview → Processing → Hasil untuk gambar [imagePath].
  /// `null` bila pengguna kembali tanpa memproses.
  static Future<ScanFlowResult?> openScanFlow(
    BuildContext context,
    String imagePath,
  ) {
    return Navigator.of(context).push<ScanFlowResult>(
      MaterialPageRoute(builder: (_) => PreviewScreen(imagePath: imagePath)),
    );
  }

  /// Mengganti Preview dengan layar Hasil untuk catatan yang baru dibuat;
  /// [result] diteruskan ke pemanggil [openScanFlow].
  ///
  /// [persisted] `false` bila catatan gagal disimpan (layar Hasil akan
  /// mencoba lagi). [startTyping] langsung fokus ke editor ("Ketik sendiri").
  static Future<void> replaceWithNewResult(
    BuildContext context,
    ScanRecord record, {
    required ScanFlowResult result,
    bool persisted = true,
    bool startTyping = false,
  }) {
    return Navigator.of(context).pushReplacement<void, ScanFlowResult>(
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          record: record,
          persisted: persisted,
          startTyping: startTyping,
        ),
      ),
      result: result,
    );
  }

  /// Foto layar penuh.
  static Future<void> openPhoto(BuildContext context, String imagePath) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PhotoViewerScreen(imagePath: imagePath),
      ),
    );
  }

  /// Membuka layar Hasil untuk catatan yang sudah tersimpan (dari Beranda /
  /// Riwayat).
  static Future<void> openResult(BuildContext context, ScanRecord record) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ResultScreen(record: record, fromHistory: true),
      ),
    );
  }
}
