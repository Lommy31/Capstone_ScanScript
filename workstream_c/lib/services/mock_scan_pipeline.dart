import '../models/bounding_box.dart';
import '../models/ocr_result.dart';
import '../models/preprocess_result.dart';
import 'scan_pipeline.dart';

/// Skenario yang bisa disimulasikan mock (sesuai state di desain).
enum MockScenario {
  /// Teks normal, 2 baris confidence rendah.
  lowConfidence,

  /// Semua baris confidence tinggi ("Semua tulisan terbaca jelas").
  allClear,

  /// Engine tidak memberi confidence sama sekali (flagging mati).
  noConfidence,

  /// OK tapi tidak ada teks ("Tidak ada teks terdeteksi").
  empty,

  timeout,
  error,

  /// Preprocessing gagal ("Foto tidak bisa dirapikan").
  preprocessFailure,

  /// Server preprocessing tidak tersedia ("Perapian tidak tersedia");
  /// OCR tetap berjalan normal.
  preprocessUnavailable,

  /// Server OCR tidak terjangkau.
  unreachable,
}

/// Pipeline palsu dengan teks contoh dari desain (fotosintesis).
class MockScanPipeline implements ScanPipeline {
  MockScanPipeline({
    this.scenario = MockScenario.lowConfidence,
    this.delay = const Duration(milliseconds: 900),
  });

  MockScenario scenario;
  final Duration delay;

  static const List<String> sampleLines = [
    'Fotosintesis adalah proses ketika tumbuhan hijau mengubah energi '
        'cahaya menjadi energi kimia.',
    'Reaksi terang terjadi di membran tilakaid dan menghasilkan ATP serta '
        'NADPH.',
    'Siklus Calvin berlangsung di strama, enzimnya disebut RuBisCO.',
    'Laju fotosintesis dipengaruhi cahaya, kadar CO₂, suhu, dan air.',
  ];

  @override
  Future<PreprocessResult> preprocess({
    required String imageId,
    required String originalImagePath,
  }) async {
    await Future<void>.delayed(delay);
    if (scenario == MockScenario.preprocessFailure) {
      throw const ScanPipelineException(
        'Foto tidak bisa dirapikan',
        kind: ScanFailureKind.rejected,
      );
    }
    if (scenario == MockScenario.preprocessUnavailable) {
      throw const ScanPipelineException(
        'Server preprocessing tidak tersedia',
        kind: ScanFailureKind.unavailable,
      );
    }
    return PreprocessResult(
      imageId: imageId,
      processedImagePath: originalImagePath,
      originalImagePath: originalImagePath,
      cropBox: BoundingBox.zero,
      skewAngleDeg: 0,
      preprocessingMs: delay.inMilliseconds,
      timestamp: DateTime.now().toUtc(),
    );
  }

  @override
  Future<OcrResult> recognize({
    required String imageId,
    required String imagePath,
  }) async {
    await Future<void>.delayed(delay);
    switch (scenario) {
      case MockScenario.timeout:
        return OcrResult.failed(
          imageId: imageId,
          status: OcrStatus.timeout,
          engine: 'mock',
        );
      case MockScenario.error:
        return OcrResult.failed(
          imageId: imageId,
          status: OcrStatus.error,
          engine: 'mock',
        );
      case MockScenario.empty:
        return OcrResult(
          imageId: imageId,
          engine: 'mock',
          fullText: '',
          lines: const [],
          processingMs: delay.inMilliseconds,
          status: OcrStatus.ok,
        );
      case MockScenario.unreachable:
        throw const ScanPipelineException(
          'Server OCR tidak terjangkau',
          kind: ScanFailureKind.unreachable,
        );
      case MockScenario.lowConfidence:
      case MockScenario.allClear:
      case MockScenario.noConfidence:
      case MockScenario.preprocessFailure:
      case MockScenario.preprocessUnavailable:
        return _sample(imageId);
    }
  }

  OcrResult _sample(String imageId) {
    double? confidenceFor(int i) => switch (scenario) {
          MockScenario.noConfidence => null,
          MockScenario.allClear => 0.93,
          _ => (i == 1 || i == 2) ? 0.48 : 0.91,
        };

    final lines = [
      for (var i = 0; i < sampleLines.length; i++)
        OcrLine(
          text: sampleLines[i],
          confidence: confidenceFor(i),
          bbox: BoundingBox(x: 40, y: 60 + i * 80, width: 900, height: 64),
        ),
    ];
    final scores = lines.map((l) => l.confidence).whereType<double>().toList();
    return OcrResult(
      imageId: imageId,
      engine: 'mock',
      fullText: sampleLines.join('\n'),
      lines: lines,
      avgConfidence: scores.isEmpty
          ? null
          : scores.reduce((a, b) => a + b) / scores.length,
      processingMs: delay.inMilliseconds,
      status: OcrStatus.ok,
    );
  }
}
