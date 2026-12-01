import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/models/scan_record.dart';

ScanRecord _record({String text = 'A', String? edited, String? processed}) =>
    ScanRecord(
      id: 'r1',
      createdAt: DateTime(2026, 11, 23, 14, 5),
      updatedAt: DateTime(2026, 11, 23, 14, 6),
      originalImagePath: '/o.jpg',
      processedImagePath: processed,
      editedText: edited,
      flaggedLineCount: 2,
      ocrResult: OcrResult(
        imageId: 'r1',
        engine: 'mock',
        fullText: text,
        lines: [
          OcrLine(text: text, confidence: null, bbox: BoundingBox.zero),
        ],
        processingMs: 1,
        status: OcrStatus.ok,
      ),
    );

void main() {
  test('firstLine melewati baris kosong; null bila tidak ada teks', () {
    expect(_record(text: '\n  \nJudul\nIsi').firstLine, 'Judul');
    expect(_record(text: '   ').firstLine, isNull);
  });

  test('editedText kosong (pengguna menghapus semua) → tanpa judul', () {
    final r = _record(text: 'Teks OCR', edited: '   ');
    expect(r.firstLine, isNull);
    expect(r.text, '   ');
  });

  test('firstLine memangkas spasi & melewati baris kosong di editan', () {
    expect(_record(text: 'OCR', edited: '\n\n  Judul baru  \nisi').firstLine,
        'Judul baru');
  });

  test('editedText menggantikan teks OCR', () {
    final r = _record(text: 'OCR', edited: 'Hasil edit');
    expect(r.text, 'Hasil edit');
    expect(r.firstLine, 'Hasil edit');
  });

  test('thumbnailPath memakai foto hasil preprocessing bila ada', () {
    expect(_record().thumbnailPath, '/o.jpg');
    expect(_record(processed: '/p.png').thumbnailPath, '/p.png');
  });

  test('toRow → fromRow round-trip', () {
    final r = _record(text: 'Satu\nDua', edited: 'Satu!', processed: '/p.png');
    final back = ScanRecord.fromRow(r.toRow());
    expect(back.id, r.id);
    expect(back.createdAt, r.createdAt);
    expect(back.updatedAt, r.updatedAt);
    expect(back.editedText, 'Satu!');
    expect(back.processedImagePath, '/p.png');
    expect(back.flaggedLineCount, 2);
    expect(back.ocrResult.toJson(), r.ocrResult.toJson());
  });

  test('baris rusak → FormatException', () {
    expect(() => ScanRecord.fromRow({'id': 1}), throwsFormatException);
    expect(
      () => ScanRecord.fromRow({'id': 'x', 'created_at': 0, 'ocr_json': '[]'}),
      throwsFormatException,
    );
  });
}
