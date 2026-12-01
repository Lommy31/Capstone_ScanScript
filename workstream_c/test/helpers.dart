import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/app.dart';
import 'package:workstream_c/app_scope.dart';
import 'package:workstream_c/config/app_config.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/services/camera_service.dart';
import 'package:workstream_c/services/image_input_service.dart';
import 'package:workstream_c/services/mock_scan_pipeline.dart';
import 'package:workstream_c/services/photo_store.dart';
import 'package:workstream_c/services/scan_pipeline.dart';
import 'package:workstream_c/services/text_export_service.dart';

const testConfig = AppConfig(
  lowConfidenceThreshold: 0.65,
  ocrTimeoutMs: 4000,
  maxSkewCorrectionDeg: 15,
);

/// "Sekarang" yang tetap: Senin 23 Nov 2026 15.00.
final fixedNow = DateTime(2026, 11, 23, 15);

class FakeImageInput implements ImageInputService {
  FakeImageInput([Iterable<ImagePickResult> results = const []])
      : _results = Queue.of(results);

  final Queue<ImagePickResult> _results;
  final List<ImageSourceKind> requests = [];

  void enqueue(ImagePickResult r) => _results.add(r);

  @override
  Future<ImagePickResult> pick(ImageSourceKind source) async {
    requests.add(source);
    return _results.isEmpty ? const ImagePickCancelled() : _results.removeFirst();
  }
}

/// Kamera palsu: [failure] dilempar saat dibuka (mis.
/// `CameraPermissionDenied()`), jepretan mengembalikan [capturePath].
class FakeCameraService implements CameraService {
  FakeCameraService({this.failure, this.capturePath = '/tmp/kamera.jpg'});

  Object? failure;
  bool captureFails = false;
  String capturePath;
  int opened = 0;
  int captures = 0;
  int disposed = 0;

  @override
  CameraSession open() {
    opened++;
    return _FakeCameraSession(this);
  }
}

class _FakeCameraSession implements CameraSession {
  _FakeCameraSession(this.service);
  final FakeCameraService service;

  @override
  Future<void> initialize() async {
    final failure = service.failure;
    if (failure != null) throw failure;
  }

  @override
  double get previewAspectRatio => 3 / 4;

  @override
  Widget buildPreview() => const ColoredBox(color: Color(0xFF555555));

  @override
  Future<String> takePicture() async {
    if (service.captureFails) throw const CameraUnavailable('simulasi');
    service.captures++;
    return service.capturePath;
  }

  @override
  Future<void> dispose() async => service.disposed++;
}

class FakeSettingsLauncher implements AppSettingsLauncher {
  int calls = 0;

  @override
  Future<bool> open() async {
    calls++;
    return true;
  }
}

/// Repository yang bisa diatur gagal / tertahan, lalu meneruskan ke
/// [InMemoryHistoryRepository].
class ControllableHistoryRepository extends InMemoryHistoryRepository {
  ControllableHistoryRepository([super.seed]);

  int failuresLeft = 0;

  /// Kegagalan untuk `all()` (dipakai layar Riwayat), terpisah dari
  /// `recent()` (Beranda).
  int allFailuresLeft = 0;
  Completer<void>? gate;

  @override
  Future<List<ScanRecord>> recent({int limit = 3}) async {
    final g = gate;
    if (g != null) await g.future;
    if (failuresLeft > 0) {
      failuresLeft--;
      throw const HistoryException('simulasi gagal');
    }
    return super.recent(limit: limit);
  }

  @override
  Future<List<ScanRecord>> all() async {
    final g = gate;
    if (g != null) await g.future;
    if (allFailuresLeft > 0) {
      allFailuresLeft--;
      throw const HistoryException('simulasi gagal');
    }
    return super.all();
  }
}

/// PhotoStore tanpa I/O sungguhan (I/O file tidak selesai di dalam
/// `testWidgets` yang memakai waktu palsu).
class FakePhotoStore implements PhotoStore {
  final List<String> imported = [];
  final List<String> deleted = [];
  bool failImport = false;

  /// Path yang dianggap sudah dihapus dari luar app.
  final Set<String> missingPaths = {};

  @override
  Future<String> importOriginal(String sourcePath, String imageId) async {
    if (failImport) throw const PhotoStoreException('simulasi gagal');
    imported.add(imageId);
    return '/app/scans/$imageId/original.jpg';
  }

  @override
  Future<String> saveProcessed(String imageId, List<int> bytes) async =>
      '/app/scans/$imageId/processed.png';

  @override
  Future<void> deleteScan(String imageId) async => deleted.add(imageId);

  @override
  Future<bool> exists(String path) async =>
      path.isNotEmpty && !missingPaths.contains(path);
}

/// Ekspor palsu: clipboard & file dicatat di memori, kegagalan bisa diantre.
class FakeTextExporter implements TextExportService {
  String? clipboard;
  bool copyFails = false;
  final List<({String fileName, Uint8List bytes})> saved = [];
  final Queue<ExportException> saveFailures = Queue();

  @override
  Future<void> copyToClipboard(String text) async {
    if (copyFails) {
      throw const ExportException(ExportFailureKind.failed, 'simulasi');
    }
    clipboard = text;
  }

  @override
  Future<String> saveTxt({
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (saveFailures.isNotEmpty) throw saveFailures.removeFirst();
    saved.add((fileName: fileName, bytes: bytes));
    return 'Download/ScanScript/$fileName';
  }
}

AppDependencies buildDeps({
  HistoryRepository? history,
  ImageInputService? imageInput,
  AppSettingsLauncher? settings,
  ScanPipeline? pipeline,
  PhotoStore? photoStore,
  TextExportService? exporter,
  CameraService? camera,
}) =>
    AppDependencies(
      config: testConfig,
      history: history ?? InMemoryHistoryRepository(),
      pipeline: pipeline ?? MockScanPipeline(delay: Duration.zero),
      imageInput: imageInput ?? FakeImageInput(),
      settingsLauncher: settings ?? FakeSettingsLauncher(),
      photoStore: photoStore ?? FakePhotoStore(),
      exporter: exporter ?? FakeTextExporter(),
      camera: camera ?? FakeCameraService(),
      clock: () => fixedNow,
    );

/// Ukuran layar HP (logis 360×780) supaya tata letak mirip perangkat.
void usePhoneSize(WidgetTester tester, {Size logical = const Size(360, 780)}) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = logical * 3;
  addTearDown(tester.view.reset);
}

Future<void> pumpApp(WidgetTester tester, AppDependencies deps) async {
  await tester.pumpWidget(ScanScriptApp(key: UniqueKey(), deps: deps));
  await tester.pumpAndSettle();
}

/// Finder untuk widget di dalam bottom sheet status.
Finder inSheet(Finder finder) => find.descendant(
      of: find.byType(BottomSheet),
      matching: finder,
    );

/// Tunggu animasi sambil memastikan tidak ada error layout (overflow, dsb.).
Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Widget wrapWithScope(AppDependencies deps, Widget child) => AppScope(
      deps: deps,
      child: MaterialApp(home: Scaffold(body: child)),
    );
