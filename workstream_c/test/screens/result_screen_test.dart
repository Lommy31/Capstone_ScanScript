import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/app_scope.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/screens/result/result_screen.dart';
import 'package:workstream_c/services/text_export_service.dart';
import 'package:workstream_c/theme/app_theme.dart';
import 'package:workstream_c/widgets/app_button.dart';

import '../helpers.dart';
import 'result_fixtures.dart';

/// Host dengan tombol "Buka" yang mendorong ResultScreen ke atasnya.
class _Harness {
  _Harness({HistoryRepository? history})
      : history = history ?? InMemoryHistoryRepository();

  final HistoryRepository history;
  final exporter = FakeTextExporter();
  late final AppDependencies deps =
      buildDeps(history: history, exporter: exporter);

  Future<void> open(
    WidgetTester tester,
    ScanRecord record, {
    bool fromHistory = false,
    bool startTyping = false,
  }) async {
    usePhoneSize(tester);
    await history.save(record);
    await tester.pumpWidget(
      AppScope(
        deps: deps,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ResultScreen(
                        record: record,
                        fromHistory: fromHistory,
                        startTyping: startTyping,
                      ),
                    ),
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka'));
    await settle(tester);
  }
}

Finder get _editor => find.byType(TextField);

String _editorText(WidgetTester tester) =>
    tester.widget<TextField>(_editor).controller?.text ?? '';

Future<void> _unfocus(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await settle(tester);
}

AppButton _button(WidgetTester tester, String label) =>
    tester.widget<AppButton>(find.widgetWithText(AppButton, label));

void main() {
  group('Layar Hasil – tampilan', () {
    testWidgets('normal: teks bisa diedit, banner 2 baris, status tersimpan',
        (tester) async {
      final h = _Harness();
      await h.open(tester, sampleRecord());

      expect(find.text(ResultStrings.title), findsOneWidget);
      expect(find.text(ResultStrings.saved), findsOneWidget);
      expect(find.text(ResultStrings.flagged(2)), findsOneWidget);
      expect(_editorText(tester), startsWith('Fotosintesis adalah proses'));
      expect(find.text(ResultStrings.copy), findsOneWidget);
      expect(find.text(ResultStrings.saveTxt), findsOneWidget);
    });

    testWidgets('highlight: baris bertanda disorot di dalam editor',
        (tester) async {
      final h = _Harness();
      await h.open(tester, sampleRecord());

      final editable = tester.widget<EditableText>(find.byType(EditableText));
      final span = editable.controller.buildTextSpan(
        context: tester.element(find.byType(EditableText)),
        withComposing: false,
      );
      final highlighted = <String>[];
      span.visitChildren((child) {
        if (child is TextSpan &&
            child.style?.backgroundColor != null &&
            child.text != null) {
          highlighted.add(child.text ?? '');
        }
        return true;
      });
      expect(highlighted, hasLength(2));
      expect(highlighted.first, startsWith('Reaksi terang'));
    });

    testWidgets('mengedit baris bertanda → banner berkurang & autosave',
        (tester) async {
      final h = _Harness();
      final record = sampleRecord();
      await h.open(tester, record);

      final fixed = _editorText(tester)
          .replaceFirst('tilakaid', 'tilakoid')
          .replaceFirst('strama', 'stroma');
      await tester.enterText(_editor, fixed);
      await tester.pump();

      expect(find.text(ResultStrings.saving), findsOneWidget);
      expect(find.text(ResultStrings.allChecked), findsOneWidget);
      expect(find.text(ResultStrings.copy), findsNothing,
          reason: 'tombol disembunyikan saat mengetik');

      await tester.pump(const Duration(seconds: 1));
      await _unfocus(tester);

      expect(find.text(ResultStrings.saved), findsOneWidget);
      final saved = await h.history.findById(record.id);
      expect(saved?.editedText, fixed);
      expect(saved?.flaggedLineCount, 0);
    });

    testWidgets('semua jelas → pill hijau', (tester) async {
      await _Harness().open(tester, sampleRecord(flagged: false));
      expect(find.text(ResultStrings.allClear), findsOneWidget);
      expect(find.textContaining('perlu dicek'), findsNothing);
    });

    testWidgets('tanpa confidence → tanpa penanda & tanpa pill, tidak crash',
        (tester) async {
      await _Harness().open(tester, sampleRecord(withConfidence: false));
      expect(find.textContaining('perlu dicek'), findsNothing);
      expect(find.text(ResultStrings.allClear), findsNothing);
      expect(_editorText(tester), isNotEmpty);
    });

    testWidgets('dari Riwayat & pernah diedit → "versi terakhir"',
        (tester) async {
      await _Harness().open(
        tester,
        sampleRecord(editedText: 'Versi editan'),
        fromHistory: true,
      );
      expect(find.text(ResultStrings.lastSavedVersion), findsOneWidget);
      expect(_editorText(tester), 'Versi editan');
    });

    testWidgets('kosong → pesan jelas; "Ketik sendiri" membuka editor',
        (tester) async {
      await _Harness().open(tester, sampleRecord(fullTextOverride: ''));

      expect(find.text(ResultStrings.emptyTitle), findsOneWidget);
      expect(find.text(ResultStrings.emptyBody), findsOneWidget);
      expect(_editor, findsNothing);

      await tester.tap(find.text(ResultStrings.typeManually));
      await settle(tester);

      expect(_editor, findsOneWidget);
      expect(find.text(ResultStrings.editorHint), findsOneWidget);
    });

    testWidgets('"Ketik sendiri" dari Processing → langsung editor kosong',
        (tester) async {
      await _Harness().open(
        tester,
        sampleRecord(fullTextOverride: ''),
        startTyping: true,
      );
      expect(find.text(ResultStrings.emptyTitle), findsNothing);
      expect(_editor, findsOneWidget);
    });

    testWidgets('kosong → "Scan ulang" kembali ke awal & minta kamera',
        (tester) async {
      final h = _Harness();
      await h.open(tester, sampleRecord(fullTextOverride: ''));

      await tester.tap(find.text(ResultStrings.rescan));
      await settle(tester);

      expect(find.byType(ResultScreen), findsNothing);
      expect(h.deps.scanRequests.cameraRequests, 1);
    });

    testWidgets('tidak overflow di layar kecil', (tester) async {
      final h = _Harness();
      await h.open(tester, sampleRecord());
      usePhoneSize(tester, logical: const Size(320, 568));
      await settle(tester);
      await tester.enterText(_editor, '${_editorText(tester)}\nBaris baru');
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('Ekspor', () {
    testWidgets('Salin → clipboard berisi teks editan terbaru + toast',
        (tester) async {
      final h = _Harness();
      await h.open(tester, sampleRecord());
      await tester.enterText(_editor, 'Teks sudah dikoreksi');
      await tester.pump(const Duration(seconds: 1));
      await _unfocus(tester);

      await tester.tap(find.text(ResultStrings.copy));
      await settle(tester);

      expect(h.exporter.clipboard, 'Teks sudah dikoreksi');
      expect(find.text(ResultStrings.copied), findsOneWidget);
    });

    testWidgets('Simpan .txt → file UTF-8 + toast lokasi', (tester) async {
      final h = _Harness();
      await h.open(tester, sampleRecord());

      await tester.tap(find.text(ResultStrings.saveTxt));
      await settle(tester);

      final file = h.exporter.saved.single;
      expect(utf8.decode(file.bytes), '${_editorText(tester)}\n');
      expect(utf8.decode(file.bytes), contains('CO₂'));
      expect(
        find.text(ResultStrings.savedAt('Download/ScanScript/${file.fileName}')),
        findsOneWidget,
      );
    });

    testWidgets('Simpan gagal → sheet; "Coba lagi" berhasil', (tester) async {
      final h = _Harness();
      h.exporter.saveFailures.add(const ExportException(ExportFailureKind.failed));
      await h.open(tester, sampleRecord());

      await tester.tap(find.text(ResultStrings.saveTxt));
      await settle(tester);

      expect(find.text(ResultStrings.exportFailedTitle), findsOneWidget);
      expect(find.text(ResultStrings.exportFailedBody), findsOneWidget);

      await tester.tap(inSheet(find.text(ResultStrings.retry)));
      await settle(tester);

      expect(h.exporter.saved, hasLength(1));
      expect(find.text(ResultStrings.exportFailedTitle), findsNothing);
    });

    testWidgets('Simpan gagal (izin / penuh) → pesan sesuai; "Salin saja"',
        (tester) async {
      final h = _Harness();
      h.exporter.saveFailures
        ..add(const ExportException(ExportFailureKind.permissionDenied))
        ..add(const ExportException(ExportFailureKind.storageFull));
      await h.open(tester, sampleRecord());

      await tester.tap(find.text(ResultStrings.saveTxt));
      await settle(tester);
      expect(find.text(ResultStrings.exportDeniedBody), findsOneWidget);

      await tester.tap(inSheet(find.text(ResultStrings.retry)));
      await settle(tester);
      expect(find.text(ResultStrings.exportFullBody), findsOneWidget);

      await tester.tap(inSheet(find.text(ResultStrings.copyOnly)));
      await settle(tester);
      expect(h.exporter.clipboard, startsWith('Fotosintesis'));
      expect(h.exporter.saved, isEmpty);
    });

    testWidgets('Salin gagal → toast, tidak crash', (tester) async {
      final h = _Harness();
      h.exporter.copyFails = true;
      await h.open(tester, sampleRecord());
      await tester.tap(find.text(ResultStrings.copy));
      await settle(tester);
      expect(find.text(ResultStrings.copyFailed), findsOneWidget);
    });

    testWidgets('teks kosong di editor → Salin & Simpan nonaktif',
        (tester) async {
      await _Harness().open(
        tester,
        sampleRecord(fullTextOverride: ''),
        startTyping: true,
      );
      await _unfocus(tester);
      expect(_button(tester, ResultStrings.copy).onPressed, isNull);
      expect(_button(tester, ResultStrings.saveTxt).onPressed, isNull);
    });
  });

  group('Keluar layar', () {
    testWidgets('editan langsung disimpan saat kembali', (tester) async {
      final h = _Harness();
      final record = sampleRecord();
      await h.open(tester, record);

      await tester.enterText(_editor, 'Disimpan saat keluar');
      await tester.pump();
      await tester.pageBack();
      await settle(tester);

      expect(find.byType(ResultScreen), findsNothing);
      expect(
        (await h.history.findById(record.id))?.editedText,
        'Disimpan saat keluar',
      );
    });

    testWidgets('gagal simpan saat keluar → konfirmasi; bisa keluar tanpa simpan',
        (tester) async {
      final history = FailingSaveHistory()..failing = false;
      final h = _Harness(history: history);
      await h.open(tester, sampleRecord());
      history.failing = true;

      await tester.enterText(_editor, 'Tidak akan tersimpan');
      await tester.pump();
      await tester.pageBack();
      await settle(tester);

      expect(find.text(ResultStrings.unsavedTitle), findsOneWidget);
      expect(find.byType(ResultScreen), findsOneWidget);

      await tester.tap(inSheet(find.text(ResultStrings.leaveWithoutSaving)));
      await settle(tester);
      expect(find.byType(ResultScreen), findsNothing);
    });

    testWidgets('tombol X menutup ke layar awal', (tester) async {
      final h = _Harness();
      await h.open(tester, sampleRecord());
      await tester.tap(find.byTooltip(ResultStrings.close));
      await settle(tester);
      expect(find.byType(ResultScreen), findsNothing);
      expect(find.text('Buka'), findsOneWidget);
    });
  });
}
