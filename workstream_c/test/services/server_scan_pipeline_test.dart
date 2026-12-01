import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:workstream_b/ocr/ocr_engine.dart' as b;
import 'package:workstream_b/ocr/ocr_result.dart' as b;
import 'package:workstream_b/ocr/paddle_ocr_engine.dart' as b;
import 'package:workstream_c/config/app_config.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/ocr_result.dart';
import 'package:workstream_c/services/photo_store.dart';
import 'package:workstream_c/services/preprocessing_api.dart';
import 'package:workstream_c/services/scan_pipeline.dart';
import 'package:workstream_c/services/server_scan_pipeline.dart';

class _FakeEngine implements b.OcrEngine {
  _FakeEngine(this.handler);

  final Future<b.OcrResult> Function() handler;
  final List<String> calls = [];

  @override
  Future<b.OcrResult> recognize({
    required String imagePath,
    required String imageId,
  }) {
    calls.add('$imageId@$imagePath');
    return handler();
  }

  @override
  Future<void> close() async {}
}

/// Hasil B persis seperti yang dibentuk `PaddleOcrEngine._parseResult`.
const _paddleResult = b.OcrResult(
  imageId: 'img-1',
  engine: 'PaddleOCR-PP-OCRv5_mobile',
  fullText: 'Baris satu\nBaris dua',
  lines: [
    b.OcrLine(
      text: 'Baris satu',
      bbox: {'x': 10, 'y': 20, 'width': 300, 'height': 40},
      confidence: 0.93,
    ),
    b.OcrLine(
      text: 'Baris dua',
      bbox: {'x': 10, 'y': 70},
      lowConfidence: true,
    ),
  ],
  processingMs: 2100,
  status: 'ok',
);

MockClient _health(int status) =>
    MockClient((_) async => http.Response('{"status":"ok"}', status));

/// Sama dengan `ocr_timeout_ms` config bersama (60000).
const _ocrLimit = Duration(seconds: 60);

ServerScanPipeline _pipeline({
  required b.OcrEngine engine,
  http.Client? health,
  MockClient? preprocess,
  PhotoStore? photos,
}) =>
    ServerScanPipeline(
      preprocessingApi: PreprocessingApi(
        baseUrl: 'http://server-a:8000',
        timeout: AppConfig.preprocessTimeout,
        client: preprocess ?? MockClient((_) async => http.Response('', 500)),
      ),
      ocrEngine: engine,
      ocrBaseUrl: 'http://server-b:8002',
      ocrEngineMaxWait: _ocrLimit,
      photoStore: photos ?? LocalPhotoStore(() async => Directory.systemTemp),
      healthClient: health ?? _health(200),
    );

Matcher _kind(ScanFailureKind kind) => isA<ScanPipelineException>()
    .having((e) => e.kind, 'kind', kind);

void main() {
  group('mapPaddleResult (model B → model C)', () {
    test('bbox Map<String,int> → BoundingBox; null & field hilang aman', () {
      final r = mapPaddleResult(_paddleResult);
      expect(r.engine, 'PaddleOCR-PP-OCRv5_mobile', reason: 'engine string bebas');
      expect(r.status, OcrStatus.ok);
      expect(r.lines, hasLength(2));
      expect(
        r.lines[0].bbox,
        const BoundingBox(x: 10, y: 20, width: 300, height: 40),
      );
      expect(r.lines[0].confidence, 0.93);
      expect(r.lines[1].bbox, const BoundingBox(x: 10, y: 70, width: 0, height: 0));
      expect(r.lines[1].confidence, isNull);
      expect(r.lines[1].lowConfidence, isTrue);
      expect(r.avgConfidence, isNull);
      expect(r.processingMs, 2100);
    });

    test('status B "timeout"/"error"/lainnya dipetakan', () {
      b.OcrResult withStatus(String s) => b.OcrResult(
            imageId: 'x',
            engine: 'PaddleOCR',
            fullText: '',
            lines: const [],
            processingMs: 0,
            status: s,
          );
      expect(mapPaddleResult(withStatus('timeout')).status, OcrStatus.timeout);
      expect(mapPaddleResult(withStatus('error')).status, OcrStatus.error);
      expect(mapPaddleResult(withStatus('aneh')).status, OcrStatus.error);
    });
  });

  group('ServerScanPipeline.preprocess (server A)', () {
    late Directory temp;
    setUp(() async => temp = await Directory.systemTemp.createTemp('ws_c_'));
    tearDown(() async => temp.delete(recursive: true));

    test('byte PNG ditulis ke folder app, header jadi PreprocessResult',
        () async {
      final original = File(p.join(temp.path, 'src.jpg'))
        ..writeAsBytesSync([9, 9, 9]);
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final pipeline = _pipeline(
        engine: _FakeEngine(() async => _paddleResult),
        photos: LocalPhotoStore(() async => Directory(p.join(temp.path, 'scans'))),
        preprocess: MockClient(
          (_) async => http.Response.bytes(png, 200, headers: const {
            'x-image-id': 'id-dari-server',
            'x-preprocessing-ms': '640',
            'x-crop-box': '0,0,1200,1600',
            'x-skew-angle-deg': '1.5',
            'x-timestamp': '2026-11-23T08:00:00+07:00',
          }),
        ),
      );

      final r = await pipeline.preprocess(
        imageId: 'img-1',
        originalImagePath: original.path,
      );

      expect(r.imageId, 'img-1');
      expect(r.originalImagePath, original.path);
      expect(r.processedImagePath, p.join(temp.path, 'scans', 'img-1', 'processed.png'));
      expect(File(r.processedImagePath).readAsBytesSync(), png);
      expect(r.cropBox, const BoundingBox(x: 0, y: 0, width: 1200, height: 1600));
      expect(r.skewAngleDeg, 1.5);
      expect(r.preprocessingMs, 640);
      expect(r.timestamp, DateTime.utc(2026, 11, 23, 1));
      expect(r.toJson()['crop_box'], {'x': 0, 'y': 0, 'width': 1200, 'height': 1600});
    });

    test('foto asli hilang → rejected', () async {
      final pipeline = _pipeline(engine: _FakeEngine(() async => _paddleResult));
      await expectLater(
        pipeline.preprocess(
          imageId: 'img-1',
          originalImagePath: p.join(temp.path, 'tidak-ada.jpg'),
        ),
        throwsA(_kind(ScanFailureKind.rejected)),
      );
    });
  });

  group('ServerScanPipeline.recognize (engine B)', () {
    test('sukses → hasil B dipetakan, image_id & path diteruskan', () async {
      final engine = _FakeEngine(() async => _paddleResult);
      final r = await _pipeline(engine: engine)
          .recognize(imageId: 'img-1', imagePath: '/scans/p.png');
      expect(r.fullText, 'Baris satu\nBaris dua');
      expect(engine.calls, ['img-1@/scans/p.png']);
    });

    test('/health gagal → unreachable, gambar tidak dikirim ke B', () async {
      final engine = _FakeEngine(() async => _paddleResult);
      final pipeline = _pipeline(
        engine: engine,
        health: MockClient((_) async => throw http.ClientException('refused')),
      );
      await expectLater(
        pipeline.recognize(imageId: 'a', imagePath: '/p.png'),
        throwsA(_kind(ScanFailureKind.unreachable)),
      );
      expect(engine.calls, isEmpty);
    });

    test('/health bukan 200 → unreachable', () async {
      await expectLater(
        _pipeline(engine: _FakeEngine(() async => _paddleResult), health: _health(503))
            .recognize(imageId: 'a', imagePath: '/p.png'),
        throwsA(_kind(ScanFailureKind.unreachable)),
      );
    });

    test('(a) B mengembalikan status "timeout" → OcrStatus.timeout', () async {
      final engine = _FakeEngine(
        () async => const b.OcrResult(
          imageId: 'a',
          engine: 'PaddleOCR',
          fullText: '',
          lines: [],
          processingMs: 120000,
          status: 'timeout',
        ),
      );
      final r = await _pipeline(engine: engine)
          .recognize(imageId: 'a', imagePath: '/p.png');
      expect(r.status, OcrStatus.timeout);
    });

    test('(a) B melempar "Waktu tunggu OCR habis" → timeout',
        () async {
      final engine = _FakeEngine(
        () async => throw const b.PaddleOcrException(
          'Waktu tunggu OCR habis. Silakan coba kembali.',
        ),
      );
      final r = await _pipeline(engine: engine)
          .recognize(imageId: 'a', imagePath: '/p.png');
      expect(r.status, OcrStatus.timeout);
      expect(r.lines, isEmpty);
    });

    test('B: proses gagal / status "error" tak dikenal → OcrStatus.error',
        () async {
      for (final message in [
        'Proses PaddleOCR gagal: out of memory',
        'Status OCR tidak dikenal: error',
      ]) {
        final engine = _FakeEngine(() async => throw b.PaddleOcrException(message));
        final r = await _pipeline(engine: engine)
            .recognize(imageId: 'a', imagePath: '/p.png');
        expect(r.status, OcrStatus.error, reason: message);
      }
    });

    test('B: koneksi terputus saat polling → unreachable', () async {
      final engine = _FakeEngine(
        () async => throw const b.PaddleOcrException(
          'Koneksi ke backend terputus saat OCR berjalan.',
        ),
      );
      await expectLater(
        _pipeline(engine: engine).recognize(imageId: 'a', imagePath: '/p.png'),
        throwsA(_kind(ScanFailureKind.unreachable)),
      );
    });

    test('(b) B tidak menjawab sama sekali → safety timeout C (waktu palsu)',
        () {
      fakeAsync((async) {
        final never = Completer<b.OcrResult>();
        final pipeline = _pipeline(engine: _FakeEngine(() => never.future));
        Object? error;
        var done = false;
        pipeline.recognize(imageId: 'a', imagePath: '/p.png').then(
          (_) {
            done = true;
          },
          onError: (Object e) {
            error = e;
          },
        );

        // Lewat batas B (60 dtk) tapi belum lewat pengaman C (75 dtk).
        async.elapse(const Duration(seconds: 74));
        expect(error, isNull);
        expect(done, isFalse);

        async.elapse(const Duration(seconds: 2));
        expect(error, _kind(ScanFailureKind.timeout));
        expect(done, isFalse);
      });
    });
  });

  group('(c) batas waktu dari config bersama', () {
    test('B: default PaddleOcrEngine 60 detik & menerima nilai dari C', () {
      expect(b.PaddleOcrEngine().maxProcessingDuration, _ocrLimit);
      expect(
        b.PaddleOcrEngine(maxProcessingDuration: const Duration(seconds: 90))
            .maxProcessingDuration,
        const Duration(seconds: 90),
      );
    });

    test('C: pengaman klien = batas OCR + 15 detik', () {
      const config = AppConfig(
        lowConfidenceThreshold: 0.65,
        ocrTimeoutMs: 60000,
        maxSkewCorrectionDeg: 15,
      );
      expect(config.ocrTimeout, _ocrLimit);
      expect(config.ocrClientSafetyTimeout, const Duration(seconds: 75));
      expect(config.ocrClientSafetyTimeout > config.ocrTimeout, isTrue);
    });

    test('ServerScanPipeline: pengaman default dihitung dari batas OCR', () {
      final pipeline = _pipeline(engine: _FakeEngine(() async => _paddleResult));
      expect(pipeline.ocrEngineMaxWait, _ocrLimit);
      expect(pipeline.ocrSafetyTimeout, const Duration(seconds: 75));
      expect(pipeline.healthTimeout, AppConfig.serverHealthTimeout);
    });

    test('ocr_timeout_ms di config C = 60000 (disamakan dengan workstream_b)',
        () {
      final shared = File('assets/config.json').readAsStringSync();
      expect(shared, contains('"ocr_timeout_ms": 60000'));
    });
  });
}
