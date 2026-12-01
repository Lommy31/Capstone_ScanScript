import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/data/demo_records.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/screens/history/history_screen.dart';
import 'package:workstream_c/screens/result/result_screen.dart';
import 'package:workstream_c/widgets/note_list.dart';
import 'package:workstream_c/widgets/ocr_photo_preview.dart';
import 'package:workstream_c/widgets/skeleton_list.dart';

import '../helpers.dart';

Finder _inHistory(Finder f) =>
    find.descendant(of: find.byType(HistoryScreen), matching: f);

Future<void> _openHistoryTab(WidgetTester tester) async {
  await tester.tap(find.text('Riwayat'));
  await settle(tester);
}

ScanRecord _withPhoto(ScanRecord r, String path) => ScanRecord(
      id: r.id,
      createdAt: r.createdAt,
      updatedAt: r.updatedAt,
      ocrResult: r.ocrResult,
      originalImagePath: path,
      editedText: r.editedText,
      flaggedLineCount: r.flaggedLineCount,
    );

void main() {
  testWidgets('berisi: grup per tanggal, badge, jam, terbaru di atas',
      (tester) async {
    usePhoneSize(tester);
    await pumpApp(
      tester,
      buildDeps(history: InMemoryHistoryRepository(demoRecords(fixedNow))),
    );
    await _openHistoryTab(tester);

    expect(_inHistory(find.text(HistoryStrings.title)), findsOneWidget);
    expect(_inHistory(find.text('Hari ini')), findsOneWidget);
    expect(_inHistory(find.text('Kemarin')), findsOneWidget);
    expect(_inHistory(find.byType(NoteListItem)), findsNWidgets(4));
    expect(_inHistory(find.text('2 baris perlu dicek')), findsOneWidget);
    expect(_inHistory(find.text('14.05')), findsOneWidget);
    expect(_inHistory(find.text('16.20')), findsOneWidget);

    final hariIni = tester.getTopLeft(_inHistory(find.text('Hari ini'))).dy;
    final kemarin = tester.getTopLeft(_inHistory(find.text('Kemarin'))).dy;
    final foto = tester.getTopLeft(_inHistory(find.textContaining('Fotosintesis'))).dy;
    final ohm = tester.getTopLeft(_inHistory(find.textContaining('Hukum Ohm'))).dy;
    expect(hariIni < foto && foto < kemarin && kemarin < ohm, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kosong → "Riwayat masih kosong"', (tester) async {
    usePhoneSize(tester);
    await pumpApp(tester, buildDeps());
    await _openHistoryTab(tester);

    expect(find.text(HistoryStrings.emptyTitle), findsOneWidget);
    expect(find.text(HistoryStrings.emptyBody), findsOneWidget);
    expect(_inHistory(find.byType(NoteListItem)), findsNothing);
  });

  testWidgets('memuat → skeleton', (tester) async {
    usePhoneSize(tester);
    final repo = ControllableHistoryRepository(demoRecords(fixedNow));
    await pumpApp(tester, buildDeps(history: repo));
    repo.gate = Completer<void>();

    await tester.tap(find.text('Riwayat'));
    await tester.pump();
    expect(_inHistory(find.byType(SkeletonNoteList)), findsOneWidget);

    repo.gate?.complete();
    repo.gate = null;
    await settle(tester);
    expect(_inHistory(find.byType(NoteListItem)), findsNWidgets(4));
  });

  testWidgets('database gagal dibaca → pesan + Coba lagi, tidak crash',
      (tester) async {
    usePhoneSize(tester);
    final repo = ControllableHistoryRepository(demoRecords(fixedNow))
      ..allFailuresLeft = 1;
    await pumpApp(tester, buildDeps(history: repo));
    await _openHistoryTab(tester);

    expect(find.text(HistoryStrings.failedTitle), findsOneWidget);
    expect(find.text(HistoryStrings.failedBody), findsOneWidget);

    await tester.tap(_inHistory(find.text(HistoryStrings.retry)));
    await settle(tester);
    expect(_inHistory(find.byType(NoteListItem)), findsNWidgets(4));
  });

  testWidgets('foto hilang → thumbnail ikon; Hasil tetap bisa dibuka & ekspor',
      (tester) async {
    usePhoneSize(tester);
    final records = demoRecords(fixedNow);
    final lost = _withPhoto(records.first, '/scans/hilang/original.jpg');
    final photos = FakePhotoStore()..missingPaths.add(lost.thumbnailPath);
    final exporter = FakeTextExporter();
    await pumpApp(
      tester,
      buildDeps(
        history: InMemoryHistoryRepository([lost, ...records.skip(1)]),
        photoStore: photos,
        exporter: exporter,
      ),
    );
    await _openHistoryTab(tester);

    final item = tester.widget<NoteListItem>(
      find.byKey(ValueKey('history-${lost.id}')),
    );
    expect(item.photoMissing, isTrue);
    expect(_inHistory(find.byIcon(Icons.broken_image_outlined)), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('history-${lost.id}')));
    await settle(tester);

    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.text(OcrPhotoPreview.missingText), findsOneWidget);
    expect(find.byIcon(Icons.open_in_full_rounded), findsNothing);

    await tester.tap(find.text(ResultStrings.copy));
    await settle(tester);
    expect(exporter.clipboard, startsWith('Fotosintesis'));
  });

  group('geser untuk hapus', () {
    Future<void> swipe(WidgetTester tester, String id) async {
      await tester.drag(
        find.byKey(ValueKey('history-dismiss-$id')),
        const Offset(-600, 0),
      );
      await settle(tester);
    }

    testWidgets('Batal → catatan tetap ada', (tester) async {
      usePhoneSize(tester);
      final repo = InMemoryHistoryRepository(demoRecords(fixedNow));
      final photos = FakePhotoStore();
      await pumpApp(tester, buildDeps(history: repo, photoStore: photos));
      await _openHistoryTab(tester);

      await swipe(tester, 'demo-graf');
      expect(find.text(HistoryStrings.confirmTitle), findsOneWidget);
      expect(find.text(HistoryStrings.confirmBody), findsOneWidget);

      await tester.tap(inSheet(find.text(HistoryStrings.cancel)));
      await settle(tester);

      expect(find.byKey(const ValueKey('history-demo-graf')), findsOneWidget);
      expect(await repo.findById('demo-graf'), isNotNull);
      expect(photos.deleted, isEmpty);
    });

    testWidgets('Hapus → record & foto terhapus, toast muncul',
        (tester) async {
      usePhoneSize(tester);
      final repo = InMemoryHistoryRepository(demoRecords(fixedNow));
      final photos = FakePhotoStore();
      await pumpApp(tester, buildDeps(history: repo, photoStore: photos));
      await _openHistoryTab(tester);

      await swipe(tester, 'demo-graf');
      await tester.tap(inSheet(find.text(HistoryStrings.delete)));
      await settle(tester);

      expect(find.byKey(const ValueKey('history-demo-graf')), findsNothing);
      expect(await repo.findById('demo-graf'), isNull);
      expect(photos.deleted, ['demo-graf']);
      expect(find.text(HistoryStrings.deleted), findsOneWidget);
      expect(_inHistory(find.byType(NoteListItem)), findsNWidgets(3));

      // Beranda ikut ter-update saat dibuka lagi.
      await tester.tap(find.text('Beranda'));
      await settle(tester);
      expect(find.textContaining('Graf terdiri'), findsNothing);
    });

    testWidgets('item punya aksi hapus untuk pembaca layar', (tester) async {
      usePhoneSize(tester);
      await pumpApp(
        tester,
        buildDeps(history: InMemoryHistoryRepository(demoRecords(fixedNow))),
      );
      await _openHistoryTab(tester);
      final item = tester.widget<NoteListItem>(
        find.byKey(const ValueKey('history-demo-graf')),
      );
      expect(item.onDelete, isNotNull);
    });
  });

  testWidgets('tap item → Hasil → edit → kembali: judul & badge ter-update',
      (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryHistoryRepository(demoRecords(fixedNow));
    await pumpApp(tester, buildDeps(history: repo));
    await _openHistoryTab(tester);
    expect(_inHistory(find.text('2 baris perlu dicek')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('history-demo-fotosintesis')));
    await settle(tester);
    expect(find.byType(ResultScreen), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Judul hasil editan\nisi');
    await tester.pump();
    await tester.pageBack();
    await settle(tester);

    expect(find.byType(ResultScreen), findsNothing);
    expect(_inHistory(find.text('Judul hasil editan')), findsOneWidget);
    expect(_inHistory(find.text('2 baris perlu dicek')), findsNothing);
    expect(
      (await repo.findById('demo-fotosintesis'))?.editedText,
      'Judul hasil editan\nisi',
    );
  });

  testWidgets('daftar panjang (200) → dibangun malas & bisa digulir',
      (tester) async {
    usePhoneSize(tester);
    final base = demoRecords(fixedNow).first;
    final many = [
      for (var i = 0; i < 200; i++)
        ScanRecord(
          id: 'r$i',
          createdAt: fixedNow.subtract(Duration(hours: i * 5)),
          updatedAt: fixedNow,
          ocrResult: base.ocrResult,
          originalImagePath: '',
          editedText: 'Catatan nomor $i',
        ),
    ];
    await pumpApp(
      tester,
      buildDeps(history: InMemoryHistoryRepository(many)),
    );
    await _openHistoryTab(tester);

    final built = _inHistory(find.byType(NoteListItem)).evaluate().length;
    expect(built, lessThan(40), reason: 'ListView.builder: hanya yang terlihat');

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('history-r199')),
      600,
      scrollable: _inHistory(find.byType(Scrollable)).first,
      maxScrolls: 400,
    );
    expect(find.text('Catatan nomor 199'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
