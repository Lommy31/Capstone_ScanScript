import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/screens/history/history_controller.dart';
import 'package:workstream_c/services/photo_store.dart';

import '../helpers.dart';
import 'result_fixtures.dart';

ScanRecord _rec(
  String id,
  DateTime at, {
  String original = '',
  String? processed,
  String? edited,
}) {
  final base = sampleRecord(id: id);
  return ScanRecord(
    id: id,
    createdAt: at,
    updatedAt: at,
    ocrResult: base.ocrResult,
    originalImagePath: original,
    processedImagePath: processed,
    editedText: edited,
  );
}

class _FailingDelete extends InMemoryHistoryRepository {
  _FailingDelete(super.seed);

  @override
  Future<void> delete(String id) async =>
      throw const HistoryException('database terkunci');
}

HistoryController _controller(HistoryRepository repo, PhotoStore photos) =>
    HistoryController(
      history: repo,
      photoStore: photos,
      // Zona waktu mesin (pengelompokan dengan zona tetap diuji di
      // day_grouping_test.dart).
      clock: () => fixedNow,
    );

void main() {
  test('memuat semua catatan, dikelompokkan & urut terbaru', () async {
    final repo = InMemoryHistoryRepository([
      _rec('a', DateTime(2026, 11, 23, 9, 40)),
      _rec('b', DateTime(2026, 11, 23, 14, 5)),
      _rec('c', DateTime(2026, 11, 22, 16, 20)),
    ]);
    final c = _controller(repo, FakePhotoStore());
    addTearDown(c.dispose);

    expect(c.status, HistoryStatus.loading);
    await c.load();

    expect(c.status, HistoryStatus.ready);
    final headers = c.entries.whereType<HistoryHeader>().map((h) => h.label);
    expect(headers, hasLength(2));
    final items = c.entries.whereType<HistoryItem>().toList();
    expect(items.map((i) => i.record.id), ['b', 'a', 'c']);
    expect(items.first.isFirst, isTrue);
    expect(items[1].isLast, isTrue);
    expect(items.last.isFirst && items.last.isLast, isTrue);
  });

  test('database gagal dibaca → status failed, tidak melempar', () async {
    final repo = ControllableHistoryRepository()..allFailuresLeft = 1;
    final c = _controller(repo, FakePhotoStore());
    addTearDown(c.dispose);

    await c.load();
    expect(c.status, HistoryStatus.failed);

    await c.load();
    expect(c.status, HistoryStatus.ready);
    expect(c.isEmpty, isTrue);
  });

  test('foto yang dihapus dari luar app ditandai hilang', () async {
    final photos = FakePhotoStore()..missingPaths.add('/scans/b/original.jpg');
    final repo = InMemoryHistoryRepository([
      _rec('a', fixedNow, original: '/scans/a/original.jpg'),
      _rec('b', fixedNow, original: '/scans/b/original.jpg'),
      _rec('c', fixedNow),
    ]);
    final c = _controller(repo, photos);
    addTearDown(c.dispose);

    await c.load();

    expect(c.isPhotoMissing('a'), isFalse);
    expect(c.isPhotoMissing('b'), isTrue);
    expect(c.isPhotoMissing('c'), isFalse, reason: 'tanpa foto ≠ foto hilang');
  });

  test('hapus → record hilang dari repository DAN foto dihapus', () async {
    final photos = FakePhotoStore();
    final repo = InMemoryHistoryRepository([
      _rec('a', fixedNow),
      _rec('b', fixedNow),
    ]);
    final c = _controller(repo, photos);
    addTearDown(c.dispose);
    await c.load();

    final target = c.records.firstWhere((r) => r.id == 'a');
    expect(await c.delete(target), isTrue);

    expect(await repo.findById('a'), isNull);
    expect(c.records.map((r) => r.id), ['b']);
    expect(photos.deleted, ['a']);
  });

  test('hapus gagal di database → item kembali, foto TIDAK dihapus', () async {
    final photos = FakePhotoStore();
    final repo = _FailingDelete([_rec('a', fixedNow)]);
    final c = _controller(repo, photos);
    addTearDown(c.dispose);
    await c.load();

    expect(await c.delete(c.records.single), isFalse);
    expect(c.records.single.id, 'a');
    expect(photos.deleted, isEmpty);
  });

  test('hapus dengan LocalPhotoStore: foto asli & hasil perapian ikut hilang',
      () async {
    final temp = await Directory.systemTemp.createTemp('history_delete_');
    addTearDown(() => temp.delete(recursive: true));
    final store =
        LocalPhotoStore(() async => Directory(p.join(temp.path, 'scans')));
    final src = File(p.join(temp.path, 'kamera.jpg'))..writeAsBytesSync([1, 2]);
    final original = await store.importOriginal(src.path, 'scan-1');
    final processed = await store.saveProcessed('scan-1', [3, 4]);
    final other = await store.importOriginal(src.path, 'scan-2');

    final repo = InMemoryHistoryRepository([
      _rec('scan-1', fixedNow, original: original, processed: processed),
      _rec('scan-2', fixedNow, original: other),
    ]);
    final c = _controller(repo, store);
    addTearDown(c.dispose);
    await c.load();

    await c.delete(c.records.firstWhere((r) => r.id == 'scan-1'));

    expect(File(original).existsSync(), isFalse);
    expect(File(processed).existsSync(), isFalse);
    expect(Directory(p.join(temp.path, 'scans', 'scan-1')).existsSync(), isFalse,
        reason: 'tidak ada folder/file yatim');
    expect(File(other).existsSync(), isTrue, reason: 'catatan lain aman');
  });
}
