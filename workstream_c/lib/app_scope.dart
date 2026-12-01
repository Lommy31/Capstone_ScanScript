import 'package:flutter/widgets.dart';

import 'config/app_config.dart';
import 'data/history_repository.dart';
import 'services/camera_service.dart';
import 'services/confidence_flagger.dart';
import 'services/image_input_service.dart';
import 'services/photo_store.dart';
import 'services/scan_pipeline.dart';
import 'services/scan_requests.dart';
import 'services/text_export_service.dart';

/// Semua dependency aplikasi di satu tempat. Test cukup membuat instance
/// dengan versi palsu (in-memory repository, fake image input, mock pipeline).
class AppDependencies {
  AppDependencies({
    required this.config,
    required this.history,
    required this.pipeline,
    required this.imageInput,
    required this.settingsLauncher,
    required this.photoStore,
    required this.exporter,
    required this.camera,
    DateTime Function()? clock,
  })  : flagger = ConfidenceFlagger(config),
        scanRequests = ScanRequests(),
        clock = clock ?? DateTime.now;

  final AppConfig config;
  final HistoryRepository history;
  final ScanPipeline pipeline;
  final ImageInputService imageInput;
  final AppSettingsLauncher settingsLauncher;

  /// Penyimpanan foto scan di folder app.
  final PhotoStore photoStore;

  /// Salin ke clipboard & simpan .txt.
  final TextExportService exporter;

  /// Kamera di dalam app (layar Pindai).
  final CameraService camera;

  /// Permintaan membuka kamera dari luar shell ("Scan ulang" di Hasil).
  final ScanRequests scanRequests;
  final ConfidenceFlagger flagger;

  /// Sumber "sekarang" (bisa dipalsukan di test untuk label waktu).
  final DateTime Function() clock;
}

/// Menyediakan [AppDependencies] ke seluruh widget tree.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.deps, required super.child});

  final AppDependencies deps;

  static AppDependencies of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope tidak ditemukan di atas widget ini');
    if (scope == null) {
      throw FlutterError('AppScope tidak ditemukan di atas widget ini');
    }
    return scope.deps;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => oldWidget.deps != deps;
}
