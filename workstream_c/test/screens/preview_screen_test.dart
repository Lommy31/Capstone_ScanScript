import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/app_routes.dart';
import 'package:workstream_c/app_scope.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/screens/result/result_screen.dart';
import 'package:workstream_c/screens/scan/preview_controller.dart';
import 'package:workstream_c/screens/scan/preview_screen.dart';
import 'package:workstream_c/screens/scan/scan_flow_result.dart';
import 'package:workstream_c/services/mock_scan_pipeline.dart';
import 'package:workstream_c/theme/app_theme.dart';
import 'package:workstream_c/widgets/app_button.dart';
import 'package:workstream_c/widgets/processing_panel.dart';
import 'package:workstream_c/widgets/view_toggle.dart';

import '../helpers.dart';

const _step = Duration(seconds: 1);

/// Lingkungan test: host dengan tombol "Buka" yang membuka Preview dan
/// mencatat [ScanFlowResult] yang dikembalikan.
class _Harness {
  _Harness({
    MockScenario scenario = MockScenario.lowConfidence,
    Duration delay = _step,
  }) : pipeline = MockScanPipeline(scenario: scenario, delay: delay);

  final MockScanPipeline pipeline;
  final history = InMemoryHistoryRepository();
  final photos = FakePhotoStore();
  final results = <ScanFlowResult?>[];
  bool returned = false;

  late final AppDependencies deps = buildDeps(
    pipeline: pipeline,
    history: history,
    photoStore: photos,
  );

  /// Membuka Preview; preprocessing (mock) masih berjalan setelah ini.
  Future<void> open(WidgetTester tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(
      AppScope(
        deps: deps,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    final r = await AppRoutes.openScanFlow(context, '/src/a.jpg');
                    results.add(r);
                    returned = true;
                  },
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // transisi route
  }

  /// Menyelesaikan preprocessing mock.
  Future<void> finishPreprocess(WidgetTester tester) async {
    await tester.pump(pipeline.delay);
    await settle(tester);
  }

  /// Menekan "Proses" lalu menunggu OCR mock selesai.
  Future<void> processToEnd(WidgetTester tester) async {
    await tester.tap(find.text(PreviewStrings.process));
    await tester.pump();
    await tester.pump(_step);
    await settle(tester);
  }
}

AppButton _button(WidgetTester tester, String label) => tester.widget<AppButton>(
      find.widgetWithText(AppButton, label),
    );

ViewToggle<PreviewView> _toggle(WidgetTester tester) =>
    tester.widget<ViewToggle<PreviewView>>(find.byType(ViewToggle<PreviewView>));

void main() {
  group('Preview', () {
    testWidgets('menyalin foto & merapikan, lalu "Hasil" terpilih',
        (tester) async {
      final h = _Harness();
      await h.open(tester);

      expect(find.text(PreviewStrings.title), findsOneWidget);
      expect(find.text(PreviewStrings.tidying), findsOneWidget);
      expect(_toggle(tester).onChanged, isNull,
          reason: 'toggle nonaktif selama perapian');
      expect(h.photos.imported, hasLength(1),
          reason: 'foto disalin ke folder app');

      await h.finishPreprocess(tester);

      expect(find.text(PreviewStrings.tidying), findsNothing);
      expect(_toggle(tester).selected, PreviewView.hasil);
      expect(_button(tester, PreviewStrings.process).onPressed, isNotNull);
      expect(_button(tester, PreviewStrings.retake).onPressed, isNotNull);

      await tester.tap(find.text(PreviewStrings.asli));
      await settle(tester);
      expect(_toggle(tester).selected, PreviewView.asli);
    });

    testWidgets('perapian tidak tersedia → banner, foto asli tetap diproses',
        (tester) async {
      final h = _Harness(scenario: MockScenario.preprocessUnavailable);
      await h.open(tester);
      await h.finishPreprocess(tester);

      expect(find.text(PreviewStrings.unavailable), findsOneWidget);
      expect(_toggle(tester).selected, PreviewView.asli);
      expect(_toggle(tester).onChanged, isNull);
      expect(_button(tester, PreviewStrings.process).onPressed, isNotNull);
    });

    testWidgets('foto tidak bisa dirapikan → Proses nonaktif, Ulangi utama',
        (tester) async {
      final h = _Harness(scenario: MockScenario.preprocessFailure);
      await h.open(tester);
      await h.finishPreprocess(tester);

      expect(find.text(PreviewStrings.rejectedTitle), findsOneWidget);
      expect(find.byType(ViewToggle<PreviewView>), findsNothing);
      expect(_button(tester, PreviewStrings.process).onPressed, isNull);
      expect(
        _button(tester, PreviewStrings.retake).variant,
        AppButtonVariant.primary,
      );
    });

    testWidgets('"Ulangi" mengembalikan ScanFlowRetake & menghapus salinan',
        (tester) async {
      final h = _Harness();
      await h.open(tester);
      await h.finishPreprocess(tester);

      await tester.tap(find.text(PreviewStrings.retake));
      await settle(tester);

      expect(h.results.single, isA<ScanFlowRetake>());
      expect(h.photos.deleted, hasLength(1));
    });

    testWidgets('kembali tanpa memproses → null & salinan foto dihapus',
        (tester) async {
      final h = _Harness();
      await h.open(tester);
      await h.finishPreprocess(tester);

      await tester.pageBack();
      await settle(tester);

      expect(h.returned, isTrue);
      expect(h.results.single, isNull);
      expect(h.photos.deleted, hasLength(1));
    });
  });

  group('Processing', () {
    testWidgets('loading: panel status, tombol nonaktif, "Batal" tersedia',
        (tester) async {
      final h = _Harness();
      await h.open(tester);
      await h.finishPreprocess(tester);

      await tester.tap(find.text(PreviewStrings.process));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(PreviewStrings.reading), findsOneWidget);
      expect(find.text('Batal'), findsOneWidget);
      expect(find.byType(ViewToggle<PreviewView>), findsNothing);
      expect(_button(tester, PreviewStrings.process).onPressed, isNull);
      expect(_button(tester, PreviewStrings.retake).onPressed, isNull);

      await tester.pump(_step);
      await settle(tester);
    });

    testWidgets('sukses → catatan tersimpan, layar Hasil, ScanFlowDone',
        (tester) async {
      final h = _Harness();
      await h.open(tester);
      await h.finishPreprocess(tester);
      await h.processToEnd(tester);

      expect(find.byType(ResultScreen), findsOneWidget);
      final saved = await h.history.all();
      expect(saved, hasLength(1));
      expect(saved.single.flaggedLineCount, 2,
          reason: 'threshold 0.65 dari config, mock punya 2 baris 0.48');
      expect(saved.single.originalImagePath, startsWith('/app/scans/'));
      final done = h.results.single;
      expect(done, isA<ScanFlowDone>());
      expect((done as ScanFlowDone).savedRecordId, saved.single.id);
      expect(h.photos.deleted, isEmpty, reason: 'foto milik catatan tersimpan');
    });

    testWidgets('Batal → kembali ke Preview, hasil OCR diabaikan',
        (tester) async {
      final h = _Harness();
      await h.open(tester);
      await h.finishPreprocess(tester);

      await tester.tap(find.text(PreviewStrings.process));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Batal'));
      await tester.pump();
      await tester.pump(_step); // OCR mock selesai setelah dibatalkan
      await settle(tester);

      expect(find.byType(PreviewScreen), findsOneWidget);
      expect(find.byType(ViewToggle<PreviewView>), findsOneWidget);
      expect(await h.history.all(), isEmpty);
      expect(find.byType(ResultScreen), findsNothing);
    });

    testWidgets('timeout → sheet "Pemrosesan terlalu lama" → Coba lagi',
        (tester) async {
      final h = _Harness(scenario: MockScenario.timeout);
      await h.open(tester);
      await h.finishPreprocess(tester);
      await h.processToEnd(tester);

      expect(find.text(PreviewStrings.timeoutTitle), findsOneWidget);
      expect(inSheet(find.text(PreviewStrings.changeImage)), findsOneWidget);
      expect(inSheet(find.text(PreviewStrings.typeManually)), findsOneWidget);

      h.pipeline.scenario = MockScenario.lowConfidence;
      await tester.tap(inSheet(find.text(PreviewStrings.retry)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(_step);
      await settle(tester);

      expect(find.byType(ResultScreen), findsOneWidget);
      expect(await h.history.all(), hasLength(1));
    });

    testWidgets('error → sheet "Gambar tidak bisa dibaca" → Ketik sendiri',
        (tester) async {
      final h = _Harness(scenario: MockScenario.error);
      await h.open(tester);
      await h.finishPreprocess(tester);
      await h.processToEnd(tester);

      expect(find.text(PreviewStrings.errorTitle), findsOneWidget);
      expect(find.text(PreviewStrings.errorBody), findsOneWidget);

      await tester.tap(inSheet(find.text(PreviewStrings.typeManually)));
      await settle(tester);

      expect(find.byType(ResultScreen), findsOneWidget);
      final saved = (await h.history.all()).single;
      expect(saved.ocrResult.status, OcrStatus.error);
      expect(saved.text, isEmpty);
    });

    testWidgets('error → "Ganti gambar" mengembalikan ScanFlowChangeImage',
        (tester) async {
      final h = _Harness(scenario: MockScenario.error);
      await h.open(tester);
      await h.finishPreprocess(tester);
      await h.processToEnd(tester);

      await tester.tap(inSheet(find.text(PreviewStrings.changeImage)));
      await settle(tester);

      expect(h.results.single, isA<ScanFlowChangeImage>());
      expect(await h.history.all(), isEmpty);
    });

    testWidgets('server OCR tak terjangkau → pesan khusus, tanpa crash',
        (tester) async {
      final h = _Harness(scenario: MockScenario.unreachable);
      await h.open(tester);
      await h.finishPreprocess(tester);
      await h.processToEnd(tester);

      expect(find.text(PreviewStrings.unreachableTitle), findsOneWidget);
      expect(inSheet(find.text(PreviewStrings.changeImage)), findsNothing);

      await tester.tap(inSheet(find.byIcon(Icons.close_rounded)));
      await settle(tester);
      expect(find.byType(PreviewScreen), findsOneWidget);
      expect(_button(tester, PreviewStrings.process).onPressed, isNotNull);
    });

    testWidgets('layar kecil: proses lama → catatan batas waktu, tanpa overflow',
        (tester) async {
      final h = _Harness(delay: const Duration(seconds: 10));
      await h.open(tester);
      usePhoneSize(tester, logical: const Size(320, 568));
      await h.finishPreprocess(tester);

      await tester.tap(find.text(PreviewStrings.process));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));

      expect(find.text(PreviewStrings.reading), findsOneWidget);
      expect(
        find.text(ProcessingPanel.longWaitText(testConfig.ocrTimeout)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.byType(ResultScreen), findsOneWidget);
    });
  });

  test('teks "bisa lama" memakai batas tunggu dari config', () {
    expect(
      ProcessingPanel.longWaitText(const Duration(seconds: 60)),
      contains('1 menit'),
    );
    expect(
      ProcessingPanel.longWaitText(testConfig.ocrTimeout),
      contains('4 detik'),
    );
  });

  testWidgets('ProcessingPanel menampilkan catatan setelah 5 detik',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProcessingPanel(
            label: PreviewStrings.reading,
            maxWait: testConfig.ocrTimeout,
            onCancel: () {},
          ),
        ),
      ),
    );
    final note = ProcessingPanel.longWaitText(testConfig.ocrTimeout);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text(note), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(note), findsOneWidget);
  });
}
