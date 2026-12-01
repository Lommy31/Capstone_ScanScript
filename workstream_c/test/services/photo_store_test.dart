import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:workstream_c/services/photo_store.dart';
import 'package:workstream_c/utils/image_id.dart';

void main() {
  late Directory temp;
  late LocalPhotoStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_store_');
    store = LocalPhotoStore(() async => Directory(p.join(temp.path, 'scans')));
  });
  tearDown(() async => temp.delete(recursive: true));

  File source(String name, List<int> bytes) =>
      File(p.join(temp.path, name))..writeAsBytesSync(bytes);

  test('menyalin foto ke folder app; tetap ada walau file asal dihapus',
      () async {
    final src = source('IMG_0001.JPG', [1, 2, 3, 4]);

    final copied = await store.importOriginal(src.path, 'scan-1');
    src.deleteSync();

    expect(copied, p.join(temp.path, 'scans', 'scan-1', 'original.jpg'));
    expect(File(copied).readAsBytesSync(), [1, 2, 3, 4]);
  });

  test('ekstensi tak dikenal disimpan sebagai .jpg', () async {
    final src = source('foto.tmp', [7]);
    final copied = await store.importOriginal(src.path, 'scan-2');
    expect(p.basename(copied), 'original.jpg');
  });

  test('file asal tidak ada → PhotoStoreException', () async {
    await expectLater(
      store.importOriginal(p.join(temp.path, 'hilang.jpg'), 'scan-3'),
      throwsA(isA<PhotoStoreException>()),
    );
  });

  test('image_id berbahaya ditolak (tidak keluar dari folder scans)', () async {
    final src = source('a.png', [1]);
    await expectLater(
      store.importOriginal(src.path, '../luar'),
      throwsA(isA<PhotoStoreException>()),
    );
  });

  test('saveProcessed menulis PNG; deleteScan menghapus semua foto scan',
      () async {
    final src = source('a.png', [1]);
    await store.importOriginal(src.path, 'scan-4');
    final processed = await store.saveProcessed('scan-4', [9, 8, 7]);

    expect(File(processed).readAsBytesSync(), [9, 8, 7]);

    await store.deleteScan('scan-4');
    expect(Directory(p.join(temp.path, 'scans', 'scan-4')).existsSync(), isFalse);
    await store.deleteScan('tidak-ada'); // tidak melempar
  });

  test('newImageId menghasilkan UUID v4 unik', () {
    final uuidV4 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final ids = List.generate(50, (_) => newImageId());
    expect(ids.every(uuidV4.hasMatch), isTrue);
    expect(ids.toSet(), hasLength(50));
  });
}
