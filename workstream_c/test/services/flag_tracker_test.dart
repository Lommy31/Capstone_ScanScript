import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/config/app_config.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/services/confidence_flagger.dart';
import 'package:workstream_c/services/flag_tracker.dart';

import '../helpers.dart';

OcrResult _ocr(List<(String, double?)> lines, {OcrStatus status = OcrStatus.ok}) =>
    OcrResult(
      imageId: 'x',
      engine: 'test',
      fullText: lines.map((l) => l.$1).join('\n'),
      lines: [
        for (var i = 0; i < lines.length; i++)
          OcrLine(
            text: lines[i].$1,
            confidence: lines[i].$2,
            bbox: BoundingBox(x: 0, y: i * 50, width: 400, height: 40),
          ),
      ],
      processingMs: 0,
      status: status,
    );

FlagTracker _tracker(OcrResult ocr, {AppConfig config = testConfig}) =>
    FlagTracker(flagger: ConfidenceFlagger(config), ocr: ocr);

void main() {
  final ocr = _ocr([
    ('Fotosintesis itu proses', 0.92),
    ('Reaksi terang di tilakaid', 0.41),
    ('Siklus Calvin di strama', 0.50),
    ('Laju dipengaruhi cahaya', 0.90),
  ]);

  test('teks belum diedit → baris di bawah threshold config ditandai', () {
    final t = _tracker(ocr);
    final text = ocr.fullText;
    final spans = t.spansIn(text);

    expect(t.enabled, isTrue);
    expect(t.initialCount, 2);
    expect(spans.map((s) => s.ocrLineIndex), [1, 2]);
    expect(
      text.substring(spans[0].start, spans[0].end),
      'Reaksi terang di tilakaid',
    );
    expect(t.bboxOf(1), const BoundingBox(x: 0, y: 50, width: 400, height: 40));
  });

  test('baris bertanda yang diedit → penandanya hilang', () {
    final t = _tracker(ocr);
    final edited = ocr.fullText.replaceFirst('tilakaid', 'tilakoid');
    expect(t.spansIn(edited).map((s) => s.ocrLineIndex), [2]);
    expect(t.countIn(edited), 1);
  });

  test('editan dikembalikan → penanda muncul lagi', () {
    final t = _tracker(ocr);
    final edited = ocr.fullText.replaceFirst('tilakaid', 'tilakoid');
    final reverted = edited.replaceFirst('tilakoid', 'tilakaid');
    expect(t.countIn(reverted), 2);
  });

  test('mengedit baris lain / menambah baris tidak memengaruhi penanda', () {
    final t = _tracker(ocr);
    final edited = 'Judul baru\n${ocr.fullText.replaceFirst('Fotosintesis itu', 'Fotosintesis adalah')}';
    final spans = t.spansIn(edited);
    expect(spans.map((s) => s.ocrLineIndex), [1, 2]);
    expect(
      edited.substring(spans.first.start, spans.first.end),
      'Reaksi terang di tilakaid',
    );
  });

  test('spasi di awal baris tidak menggeser sorotan', () {
    final t = _tracker(ocr);
    const text = '   Reaksi terang di tilakaid  ';
    final span = t.spansIn(text).single;
    expect(text.substring(span.start, span.end), 'Reaksi terang di tilakaid');
  });

  test('baris kembar: satu penanda hanya menandai satu baris', () {
    final dup = _ocr([('sama', 0.3), ('beda', 0.9), ('sama', 0.95)]);
    final t = _tracker(dup);
    expect(t.countIn(dup.fullText), 1);
    expect(t.countIn('sama\nsama\nsama'), 1);
  });

  test('threshold diambil dari config (tidak hardcode)', () {
    const strict = AppConfig(
      lowConfidenceThreshold: 0.95,
      ocrTimeoutMs: 4000,
      maxSkewCorrectionDeg: 15,
    );
    expect(_tracker(ocr, config: strict).countIn(ocr.fullText), 4);
  });

  test('confidence null tidak ditandai; semua null → flagging mati', () {
    final partial = _ocr([('a', null), ('b', 0.2)]);
    expect(_tracker(partial).spansIn(partial.fullText).single.ocrLineIndex, 1);

    final none = _ocr([('a', null), ('b', null)]);
    final t = _tracker(none);
    expect(t.enabled, isFalse);
    expect(t.spansIn(none.fullText), isEmpty);
  });

  test('flag low_confidence backend diabaikan', () {
    const result = OcrResult(
      imageId: 'x',
      engine: 'test',
      fullText: 'a',
      lines: [
        OcrLine(
          text: 'a',
          confidence: 0.99,
          bbox: BoundingBox.zero,
          lowConfidence: true,
        ),
      ],
      processingMs: 0,
      status: OcrStatus.ok,
    );
    expect(_tracker(result).countIn('a'), 0);
  });

  test('catatan manual (status error) → tanpa penanda', () {
    final manual = OcrResult.failed(imageId: 'x', status: OcrStatus.error);
    final t = _tracker(manual);
    expect(t.enabled, isFalse);
    expect(t.countIn('teks ketikan sendiri'), 0);
  });
}
