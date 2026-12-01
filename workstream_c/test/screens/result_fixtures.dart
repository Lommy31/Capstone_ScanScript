import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/services/mock_scan_pipeline.dart';

/// Baris contoh desain; baris 1 & 2 confidence 0.48 (< 0.65) bila [flagged].
ScanRecord sampleRecord({
  bool flagged = true,
  bool withConfidence = true,
  String? editedText,
  String? fullTextOverride,
  OcrStatus status = OcrStatus.ok,
  String id = 'rec-1',
}) {
  const lines = MockScanPipeline.sampleLines;
  double? conf(int i) {
    if (!withConfidence) return null;
    if (flagged && (i == 1 || i == 2)) return 0.48;
    return 0.93;
  }

  final createdAt = DateTime(2026, 11, 23, 14, 5);
  return ScanRecord(
    id: id,
    createdAt: createdAt,
    updatedAt: createdAt,
    originalImagePath: '',
    editedText: editedText,
    ocrResult: OcrResult(
      imageId: id,
      engine: 'test',
      fullText: fullTextOverride ?? lines.join('\n'),
      lines: fullTextOverride != null
          ? const []
          : [
              for (var i = 0; i < lines.length; i++)
                OcrLine(
                  text: lines[i],
                  confidence: conf(i),
                  bbox: BoundingBox(x: 40, y: 60 + i * 80, width: 900, height: 64),
                ),
            ],
      processingMs: 0,
      status: status,
    ),
  );
}

/// Repository yang selalu gagal menyimpan (membaca tetap jalan).
class FailingSaveHistory extends InMemoryHistoryRepository {
  FailingSaveHistory([super.seed]);

  bool failing = true;
  int attempts = 0;

  @override
  Future<void> save(ScanRecord record) async {
    attempts++;
    if (failing) throw const HistoryException('disk penuh');
    return super.save(record);
  }
}
