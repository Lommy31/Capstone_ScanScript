import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/models/preprocess_result.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/screens/scan/preview_controller.dart';
import 'package:workstream_c/services/confidence_flagger.dart';
import 'package:workstream_c/services/mock_scan_pipeline.dart';
import 'package:workstream_c/services/scan_pipeline.dart';

import '../helpers.dart';

/// Pipeline yang melempar exception tak terduga (bukan ScanPipelineException).
class _CrashingPipeline extends MockScanPipeline {
  _CrashingPipeline() : super(delay: Duration.zero);

  @override
  Future<OcrResult> recognize({
    required String imageId,
    required String imagePath,
  }) async =>
      throw StateError('bug di engine');
}

class _FailingHistory extends InMemoryHistoryRepository {
  @override
  Future<void> save(ScanRecord record) async =>
      throw const HistoryException('disk penuh');
}

PreviewController _controller({
  ScanPipeline? pipeline,
  HistoryRepository? history,
  FakePhotoStore? photos,
}) =>
    PreviewController(
      imageId: 'img-1',
      sourcePath: '/cache/a.jpg',
      pipeline: pipeline ?? MockScanPipeline(delay: Duration.zero),
      photoStore: photos ?? FakePhotoStore(),
      history: history ?? InMemoryHistoryRepository(),
      flagger: const ConfidenceFlagger(testConfig),
      clock: () => fixedNow,
    );

void main() {
  test('sukses: catatan memakai salinan foto & jumlah baris dari flagger',
      () async {
    final history = InMemoryHistoryRepository();
    final c = _controller(history: history);
    await c.start();

    final outcome = await c.process();

    expect(outcome, isA<ProcessSucceeded>());
    final record = (outcome as ProcessSucceeded).record;
    expect(outcome.saved, isTrue);
    expect(record.id, 'img-1');
    expect(record.originalImagePath, '/app/scans/img-1/original.jpg');
    expect(record.flaggedLineCount, 2);
    expect(record.createdAt, fixedNow);
    expect(await history.findById('img-1'), isNotNull);
    expect(c.isProcessing, isFalse);
  });

  test('"Hasil" diproses dari foto hasil perapian, "Asli" dari foto asli',
      () async {
    final seen = <String>[];
    final pipeline = _RecordingPipeline(seen);
    final c = _controller(pipeline: pipeline);
    await c.start();

    await c.process();
    c.selectView(PreviewView.asli);
    await c.process();

    expect(seen, ['/app/scans/img-1/processed.png', '/app/scans/img-1/original.jpg']);
  });

  test('exception tak terduga → ProcessFailed, tidak crash', () async {
    final c = _controller(pipeline: _CrashingPipeline());
    final outcome = await c.process();
    expect(outcome, isA<ProcessFailed>());
    expect(c.isProcessing, isFalse);
  });

  test('gagal simpan riwayat → tetap sukses dengan saved=false', () async {
    final c = _controller(history: _FailingHistory());
    final outcome = await c.process();
    expect(outcome, isA<ProcessSucceeded>());
    expect((outcome as ProcessSucceeded).saved, isFalse);
  });

  test('salinan foto gagal → importFailed, Proses nonaktif', () async {
    final photos = FakePhotoStore()..failImport = true;
    final c = _controller(photos: photos);
    await c.start();
    expect(c.preprocessState, PreprocessState.importFailed);
    expect(c.canProcess, isFalse);
  });

  test('batal → hasil yang datang belakangan diabaikan', () async {
    final gate = Completer<void>();
    final c = _controller(pipeline: _GatedPipeline(gate.future));
    await c.start();

    final pending = c.process();
    await Future<void>.delayed(Duration.zero);
    expect(c.isProcessing, isTrue);
    c.cancelProcessing();
    expect(c.isProcessing, isFalse);

    gate.complete();
    expect(await pending, isA<ProcessCancelled>());
  });

  test('ditinggal tanpa catatan → foto dihapus; setelah tersimpan → tidak',
      () async {
    final photos = FakePhotoStore();
    final c1 = _controller(photos: photos);
    await c1.start();
    await c1.discardIfUnsaved();
    expect(photos.deleted, ['img-1']);

    final photos2 = FakePhotoStore();
    final c2 = _controller(photos: photos2);
    await c2.process();
    await c2.discardIfUnsaved();
    expect(photos2.deleted, isEmpty);
  });

  test('Ketik sendiri → catatan kosong dengan status kegagalan', () async {
    final c = _controller();
    final manual = await c.createManualRecord(OcrStatus.timeout);
    expect(manual.record.text, isEmpty);
    expect(manual.record.ocrResult.status, OcrStatus.timeout);
    expect(manual.record.flaggedLineCount, 0);
  });
}

class _RecordingPipeline extends MockScanPipeline {
  _RecordingPipeline(this.seen) : super(delay: Duration.zero);
  final List<String> seen;

  @override
  Future<PreprocessResult> preprocess({
    required String imageId,
    required String originalImagePath,
  }) async {
    final base = await super.preprocess(
      imageId: imageId,
      originalImagePath: originalImagePath,
    );
    return PreprocessResult(
      imageId: base.imageId,
      processedImagePath: '/app/scans/$imageId/processed.png',
      originalImagePath: base.originalImagePath,
      cropBox: base.cropBox,
      skewAngleDeg: base.skewAngleDeg,
      preprocessingMs: base.preprocessingMs,
      timestamp: base.timestamp,
    );
  }

  @override
  Future<OcrResult> recognize({
    required String imageId,
    required String imagePath,
  }) {
    seen.add(imagePath);
    return super.recognize(imageId: imageId, imagePath: imagePath);
  }
}

class _GatedPipeline extends MockScanPipeline {
  _GatedPipeline(this.gate) : super(delay: Duration.zero);
  final Future<void> gate;

  @override
  Future<OcrResult> recognize({
    required String imageId,
    required String imagePath,
  }) async {
    await gate;
    return super.recognize(imageId: imageId, imagePath: imagePath);
  }
}
