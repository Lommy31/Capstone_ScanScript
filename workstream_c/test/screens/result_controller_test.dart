import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/screens/result/result_controller.dart';
import 'package:workstream_c/services/confidence_flagger.dart';
import 'package:workstream_c/services/text_export_service.dart';

import '../helpers.dart';
import 'result_fixtures.dart';

ResultController _controller({
  ScanRecord? record,
  bool persisted = true,
  HistoryRepository? history,
  FakeTextExporter? exporter,
}) =>
    ResultController(
      record: record ?? sampleRecord(),
      persisted: persisted,
      history: history ?? InMemoryHistoryRepository(),
      flagger: const ConfidenceFlagger(testConfig),
      exporter: exporter ?? FakeTextExporter(),
      clock: () => fixedNow,
      autosaveDelay: Duration.zero,
    );

Future<void> _idle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  test('awal: 2 baris bertanda dari confidence + threshold config', () {
    final c = _controller();
    addTearDown(c.dispose);
    expect(c.flaggingEnabled, isTrue);
    expect(c.remainingFlags, 2);
    expect(c.saveStatus, SaveStatus.saved);
    expect(c.hasUnsavedChanges, isFalse);
  });

  test('edit → autosave: edited_text, updated_at, flagged_count tersimpan',
      () async {
    final history = InMemoryHistoryRepository();
    final c = _controller(history: history);
    addTearDown(c.dispose);

    c.text.text = c.text.text.replaceFirst('tilakaid', 'tilakoid');
    expect(c.saveStatus, SaveStatus.pending);
    expect(c.remainingFlags, 1);

    await _idle();

    final saved = await history.findById('rec-1');
    expect(saved?.editedText, contains('tilakoid'));
    expect(saved?.updatedAt, fixedNow);
    expect(saved?.createdAt, DateTime(2026, 11, 23, 14, 5));
    expect(saved?.flaggedLineCount, 1);
    expect(c.saveStatus, SaveStatus.saved);
    expect(c.hasUnsavedChanges, isFalse);
  });

  test('flush() menyimpan langsung tanpa menunggu jeda autosave', () async {
    final history = InMemoryHistoryRepository();
    final c = ResultController(
      record: sampleRecord(),
      persisted: true,
      history: history,
      flagger: const ConfidenceFlagger(testConfig),
      exporter: FakeTextExporter(),
      clock: () => fixedNow,
      autosaveDelay: const Duration(hours: 1),
    );
    addTearDown(c.dispose);

    c.text.text = 'Teks baru';
    expect(await c.flush(), isTrue);
    expect((await history.findById('rec-1'))?.editedText, 'Teks baru');
  });

  test('gagal simpan → status failed; Coba lagi berhasil', () async {
    final history = FailingSaveHistory();
    final c = _controller(history: history);
    addTearDown(c.dispose);

    c.text.text = 'Teks baru';
    await _idle();
    expect(c.saveStatus, SaveStatus.failed);
    expect(c.hasUnsavedChanges, isTrue);
    expect(await c.flush(), isFalse);

    history.failing = false;
    expect(await c.retrySave(), isTrue);
    expect(c.saveStatus, SaveStatus.saved);
    expect((await history.findById('rec-1'))?.editedText, 'Teks baru');
  });

  test('catatan yang belum tersimpan dicoba disimpan saat dibuka', () async {
    final history = InMemoryHistoryRepository();
    final c = _controller(persisted: false, history: history);
    addTearDown(c.dispose);
    await _idle();
    final saved = await history.findById('rec-1');
    expect(saved, isNotNull);
    expect(saved?.editedText, isNull, reason: 'teks belum diubah');
    expect(c.saveStatus, SaveStatus.saved);
  });

  test('tanpa confidence → flagging mati, flagged_count 0', () async {
    final history = InMemoryHistoryRepository();
    final c = _controller(
      record: sampleRecord(withConfidence: false),
      history: history,
    );
    addTearDown(c.dispose);
    expect(c.flaggingEnabled, isFalse);
    expect(c.remainingFlags, 0);
    c.text.text = '${c.text.text}!';
    await _idle();
    expect((await history.findById('rec-1'))?.flaggedLineCount, 0);
  });

  test('catatan kosong → state kosong sampai "Ketik sendiri"', () {
    final c = _controller(record: sampleRecord(fullTextOverride: ''));
    addTearDown(c.dispose);
    expect(c.showEmptyState, isTrue);
    c.startTyping();
    expect(c.showEmptyState, isFalse);
  });

  group('ekspor memakai teks editan terbaru', () {
    test('Salin', () async {
      final exporter = FakeTextExporter();
      final c = _controller(exporter: exporter);
      addTearDown(c.dispose);
      c.text.text = 'Sudah dikoreksi: CO₂';
      await c.copy();
      expect(exporter.clipboard, 'Sudah dikoreksi: CO₂');
    });

    test('Simpan .txt: UTF-8, nama dari baris pertama', () async {
      final exporter = FakeTextExporter();
      final c = _controller(exporter: exporter);
      addTearDown(c.dispose);
      c.text.text = 'Réaksi terang\nKadar CO₂';

      final location = await c.saveTxt();

      final file = exporter.saved.single;
      expect(utf8.decode(file.bytes), 'Réaksi terang\nKadar CO₂\n');
      expect(file.fileName, 'ScanScript_R-aksi-terang_20261123-1500.txt');
      expect(location, 'Download/ScanScript/${file.fileName}');
    });

    test('Simpan .txt gagal → ExportException diteruskan', () async {
      final exporter = FakeTextExporter()
        ..saveFailures.add(
          const ExportException(ExportFailureKind.storageFull),
        );
      final c = _controller(exporter: exporter);
      addTearDown(c.dispose);
      await expectLater(
        c.saveTxt(),
        throwsA(
          isA<ExportException>()
              .having((e) => e.kind, 'kind', ExportFailureKind.storageFull),
        ),
      );
    });
  });
}
