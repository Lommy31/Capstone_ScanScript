import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/config/app_config.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/services/confidence_flagger.dart';
import 'package:workstream_c/services/mock_scan_pipeline.dart';

AppConfig _config(double threshold) => AppConfig(
      lowConfidenceThreshold: threshold,
      ocrTimeoutMs: 4000,
      maxSkewCorrectionDeg: 15,
    );

OcrResult _result(
  List<double?> confidences, {
  OcrStatus status = OcrStatus.ok,
  List<bool>? engineFlags,
}) =>
    OcrResult(
      imageId: 'x',
      engine: 'test',
      fullText: '',
      lines: [
        for (var i = 0; i < confidences.length; i++)
          OcrLine(
            text: 'baris $i',
            confidence: confidences[i],
            bbox: BoundingBox.zero,
            lowConfidence: engineFlags?[i] ?? false,
          ),
      ],
      processingMs: 0,
      status: status,
    );

void main() {
  test('menandai baris di bawah threshold dari config', () {
    final flagger = ConfidenceFlagger(_config(0.65));
    final r = _result([0.9, 0.64, 0.65, 0.2]);
    expect(flagger.flaggedLineIndexes(r), [1, 3]);
    expect(flagger.countFlagged(r), 2);
  });

  test('threshold berbeda → hasil berbeda (tidak hardcode)', () {
    final r = _result([0.9, 0.64, 0.65, 0.2]);
    expect(ConfidenceFlagger(_config(0.95)).countFlagged(r), 4);
    expect(ConfidenceFlagger(_config(0.1)).countFlagged(r), 0);
  });

  test('tidak memakai flag low_confidence dari engine', () {
    final r = _result([0.9, 0.9], engineFlags: [true, true]);
    expect(ConfidenceFlagger(_config(0.65)).countFlagged(r), 0);
  });

  test('semua confidence null → flagging mati, tidak menandai apa pun', () {
    final flagger = ConfidenceFlagger(_config(0.65));
    final r = _result([null, null, null]);
    expect(flagger.isEnabledFor(r), isFalse);
    expect(flagger.flaggedLineIndexes(r), isEmpty);
  });

  test('sebagian null → hanya baris ber-confidence yang dinilai', () {
    final flagger = ConfidenceFlagger(_config(0.65));
    final r = _result([null, 0.3, null]);
    expect(flagger.isEnabledFor(r), isTrue);
    expect(flagger.flaggedLineIndexes(r), [1]);
  });

  test('status timeout/error → tidak ada penandaan', () {
    final flagger = ConfidenceFlagger(_config(0.65));
    expect(
      flagger.countFlagged(_result([0.1], status: OcrStatus.timeout)),
      0,
    );
    expect(flagger.countFlagged(_result([0.1], status: OcrStatus.error)), 0);
  });

  test('baris kosong tidak ditandai', () {
    final flagger = ConfidenceFlagger(_config(0.65));
    const line = OcrLine(text: '  ', confidence: 0.1, bbox: BoundingBox.zero);
    expect(flagger.isLineFlagged(line), isFalse);
  });

  test('mock pipeline: skenario lowConfidence → 2 baris, noConfidence → 0',
      () async {
    final flagger = ConfidenceFlagger(_config(0.65));
    final mock = MockScanPipeline(delay: Duration.zero);
    final low = await mock.recognize(imageId: 'a', imagePath: 'p');
    expect(flagger.countFlagged(low), 2);

    mock.scenario = MockScenario.noConfidence;
    final none = await mock.recognize(imageId: 'a', imagePath: 'p');
    expect(none.avgConfidence, isNull);
    expect(flagger.isEnabledFor(none), isFalse);

    mock.scenario = MockScenario.allClear;
    expect(
      flagger.countFlagged(await mock.recognize(imageId: 'a', imagePath: 'p')),
      0,
    );
  });
}
