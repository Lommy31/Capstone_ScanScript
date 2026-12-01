import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workstream_b/ocr/paddle_ocr_engine.dart';

import 'app.dart';
import 'app_scope.dart';
import 'config/app_config.dart';
import 'config/server_config.dart';
import 'data/demo_records.dart';
import 'data/history_repository.dart';
import 'data/sqflite_history_repository.dart';
import 'services/camera_service.dart';
import 'services/image_input_service.dart';
import 'services/mock_scan_pipeline.dart';
import 'services/photo_store.dart';
import 'services/preprocessing_api.dart';
import 'services/scan_pipeline.dart';
import 'services/server_scan_pipeline.dart';
import 'services/text_export_service.dart';

/// `--dart-define=SCANSCRIPT_DEMO=true` → riwayat di memori berisi catatan
/// contoh + pipeline mock (tanpa server).
const bool _demoMode = bool.fromEnvironment('SCANSCRIPT_DEMO');

/// `--dart-define=SCANSCRIPT_MOCK=true` → pipeline mock, riwayat tetap sqflite.
const bool _mockPipeline = bool.fromEnvironment('SCANSCRIPT_MOCK');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final config = await AppConfig.load();

  final HistoryRepository history;
  if (_demoMode) {
    history = InMemoryHistoryRepository(demoRecords(DateTime.now()));
  } else {
    final dir = await getDatabasesPath();
    history = SqfliteHistoryRepository(
      factory: databaseFactory,
      path: p.join(dir, 'scanscript_history.db'),
    );
  }

  final photoStore = LocalPhotoStore(
    () async => Directory(
      p.join((await getApplicationDocumentsDirectory()).path, 'scans'),
    ),
  );

  final ScanPipeline pipeline;
  if (_demoMode || _mockPipeline) {
    pipeline = MockScanPipeline();
  } else {
    final servers = ServerConfig.fromEnvironment();
    pipeline = ServerScanPipeline(
      preprocessingApi: PreprocessingApi(
        baseUrl: servers.preprocessBaseUrl,
        timeout: AppConfig.preprocessTimeout,
      ),
      ocrEngine: PaddleOcrEngine(
        baseUrl: servers.ocrBaseUrl,
        maxProcessingDuration: config.ocrTimeout,
      ),
      ocrBaseUrl: servers.ocrBaseUrl,
      ocrEngineMaxWait: config.ocrTimeout,
      photoStore: photoStore,
    );
  }

  final deps = AppDependencies(
    config: config,
    history: history,
    pipeline: pipeline,
    imageInput: ImagePickerInputService(),
    settingsLauncher: const MethodChannelAppSettingsLauncher(),
    photoStore: photoStore,
    exporter: const PlatformTextExportService(),
    camera: const PluginCameraService(),
  );

  runApp(ScanScriptApp(deps: deps));
}
