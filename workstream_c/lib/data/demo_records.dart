import '../models/bounding_box.dart';
import '../models/ocr_result.dart';
import '../models/scan_record.dart';

/// Catatan contoh dari desain, untuk mode demo
/// (`--dart-define=SCANSCRIPT_DEMO=true`) dan widget test.
List<ScanRecord> demoRecords(DateTime now) {
  ScanRecord make(String id, String text, DateTime at, {int flagged = 0}) {
    final lines = text.split('\n');
    return ScanRecord(
      id: id,
      createdAt: at,
      updatedAt: at,
      originalImagePath: '',
      flaggedLineCount: flagged,
      ocrResult: OcrResult(
        imageId: id,
        engine: 'demo',
        fullText: text,
        lines: [
          for (final l in lines)
            OcrLine(text: l, confidence: 0.9, bbox: BoundingBox.zero),
        ],
        avgConfidence: 0.9,
        processingMs: 0,
        status: OcrStatus.ok,
      ),
    );
  }

  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  return [
    make(
      'demo-fotosintesis',
      'Fotosintesis adalah proses ketika tumbuhan hijau mengubah energi '
          'cahaya menjadi energi kimia.',
      today.add(const Duration(hours: 14, minutes: 5)),
      flagged: 2,
    ),
    make(
      'demo-integral',
      'Rumus dasar integral parsial: ∫u dv = uv − ∫v du',
      today.add(const Duration(hours: 9, minutes: 40)),
    ),
    make(
      'demo-graf',
      'Graf terdiri atas simpul dan sisi yang menghubungkannya.',
      yesterday.add(const Duration(hours: 16, minutes: 20)),
    ),
    make(
      'demo-ohm',
      'Hukum Ohm: tegangan sebanding dengan arus dikali hambatan.',
      yesterday.add(const Duration(hours: 10, minutes: 15)),
    ),
  ];
}
