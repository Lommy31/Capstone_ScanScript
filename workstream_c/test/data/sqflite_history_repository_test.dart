import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/data/sqflite_history_repository.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/models/scan_record.dart';

ScanRecord _rec(String id, DateTime at, {String text = 'teks', int flagged = 0}) =>
    ScanRecord(
      id: id,
      createdAt: at,
      updatedAt: at,
      originalImagePath: '/img/$id.jpg',
      flaggedLineCount: flagged,
      ocrResult: OcrResult(
        imageId: id,
        engine: 'mock',
        fullText: text,
        lines: [OcrLine(text: text, confidence: 0.5, bbox: BoundingBox.zero)],
        processingMs: 1,
        status: OcrStatus.ok,
      ),
    );

/// Kontrak yang harus dipenuhi semua implementasi [HistoryRepository].
void _contract(String name, Future<HistoryRepository> Function() create) {
  group(name, () {
    late HistoryRepository repo;
    setUp(() async => repo = await create());

    test('kosong di awal', () async {
      expect(await repo.recent(), isEmpty);
      expect(await repo.all(), isEmpty);
    });

    test('recent() urut terbaru dulu & dibatasi limit', () async {
      final base = DateTime(2026, 11, 20);
      for (var i = 0; i < 5; i++) {
        await repo.save(_rec('r$i', base.add(Duration(hours: i))));
      }
      final recent = await repo.recent(limit: 3);
      expect(recent.map((r) => r.id), ['r4', 'r3', 'r2']);
      expect((await repo.all()).length, 5);
    });

    test('save() dengan id sama = update (edit tersimpan)', () async {
      final r = _rec('a', DateTime(2026, 11, 23), flagged: 2);
      await repo.save(r);
      await repo.save(r.copyWith(editedText: 'sudah dikoreksi', flaggedLineCount: 0));

      final back = await repo.findById('a');
      expect(back?.editedText, 'sudah dikoreksi');
      expect(back?.flaggedLineCount, 0);
      expect((await repo.all()).length, 1);
    });

    test('delete() menghapus; findById id tak dikenal → null', () async {
      await repo.save(_rec('a', DateTime(2026, 11, 23)));
      await repo.delete('a');
      expect(await repo.findById('a'), isNull);
      await repo.delete('tidak-ada'); // tidak melempar
    });
  });
}

void main() {
  sqfliteFfiInit();

  final opened = <SqfliteHistoryRepository>[];
  tearDown(() async {
    for (final r in opened) {
      await r.close();
    }
    opened.clear();
  });

  _contract('SqfliteHistoryRepository', () async {
    final repo = SqfliteHistoryRepository(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    opened.add(repo);
    return repo;
  });

  _contract('InMemoryHistoryRepository', () async => InMemoryHistoryRepository());

  test('Sqflite: baris rusak dilewati, bukan menggagalkan daftar', () async {
    final repo = SqfliteHistoryRepository(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    opened.add(repo);
    await repo.save(_rec('ok', DateTime(2026, 11, 23)));

    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.insert(SqfliteHistoryRepository.table, {
      'id': 'rusak',
      'created_at': DateTime(2026, 11, 24).millisecondsSinceEpoch,
      'updated_at': 0,
      'ocr_json': 'bukan json',
      'original_image_path': '',
      'flagged_count': 0,
    });

    final all = await repo.all();
    expect(all.map((r) => r.id), ['ok']);
  });
}
