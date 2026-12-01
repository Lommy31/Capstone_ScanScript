import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workstream_c/config/app_config.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/services/preprocessing_api.dart';
import 'package:workstream_c/services/scan_pipeline.dart';

final _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

/// Header persis seperti `_send_image_response` di preprocessing_server.py.
const _serverHeaders = {
  'content-type': 'image/png',
  'x-image-id': '5f1c2a10-0000-4000-8000-000000000001',
  'x-preprocessing-ms': '812',
  'x-method': 'deskew_contrast_binarization',
  'x-original-width': '1200',
  'x-original-height': '1600',
  'x-crop-box': '0,0,1200,1600',
  'x-skew-angle-deg': '-3.25',
  'x-timestamp': '2026-11-23T08:00:00+07:00',
  'x-selection-score': '0.87',
  'x-candidate-count': '6',
};

PreprocessingApi _api(MockClient client, {Duration? timeout}) =>
    PreprocessingApi(
      baseUrl: 'http://server-a:8000',
      timeout: timeout ?? AppConfig.preprocessTimeout,
      client: client,
    );

Matcher _kind(ScanFailureKind kind) => isA<ScanPipelineException>()
    .having((e) => e.kind, 'kind', kind);

void main() {
  group('PreprocessHeaders.parse', () {
    test('membaca semua header server A, X-Crop-Box berupa string', () {
      final h = PreprocessHeaders.parse(_serverHeaders);
      expect(h.imageId, '5f1c2a10-0000-4000-8000-000000000001');
      expect(h.preprocessingMs, 812);
      expect(h.cropBox, const BoundingBox(x: 0, y: 0, width: 1200, height: 1600));
      expect(h.skewAngleDeg, -3.25);
      expect(h.method, 'deskew_contrast_binarization');
      expect(h.timestamp, DateTime.utc(2026, 11, 23, 1));
    });

    test('nama header tidak peka huruf besar/kecil', () {
      final h = PreprocessHeaders.parse({
        'X-Crop-Box': '10, 20, 30, 40',
        'X-Skew-Angle-Deg': '2',
      });
      expect(h.cropBox, const BoundingBox(x: 10, y: 20, width: 30, height: 40));
      expect(h.skewAngleDeg, 2);
    });

    test('X-Crop-Box rusak → pakai ukuran asli; semua hilang → nilai aman', () {
      final fallback = PreprocessHeaders.parse({
        'x-crop-box': 'rusak',
        'x-original-width': '800',
        'x-original-height': '600',
      });
      expect(
        fallback.cropBox,
        const BoundingBox(x: 0, y: 0, width: 800, height: 600),
      );

      final empty = PreprocessHeaders.parse(const {});
      expect(empty.imageId, isNull);
      expect(empty.cropBox, BoundingBox.zero);
      expect(empty.preprocessingMs, 0);
      expect(empty.skewAngleDeg, 0);
      expect(empty.timestamp, isNull);
    });
  });

  group('PreprocessingApi.preprocessAuto', () {
    test('mengirim byte mentah + image_id, membaca byte PNG & header',
        () async {
      late http.Request sent;
      final api = _api(MockClient((request) async {
        sent = request;
        return http.Response.bytes(_png, 200, headers: _serverHeaders);
      }));

      final res = await api.preprocessAuto(
        imageBytes: Uint8List.fromList([1, 2, 3]),
        imageId: 'abc',
      );

      expect(sent.method, 'POST');
      expect(sent.url.path, '/preprocess/auto');
      expect(sent.url.queryParameters['image_id'], 'abc');
      expect(sent.headers['Content-Type'], startsWith('application/octet-stream'));
      expect(sent.bodyBytes, [1, 2, 3]);
      expect(res.imageBytes, _png);
      expect(res.headers.skewAngleDeg, -3.25);
    });

    test('4xx (mis. invalid_image) → rejected', () async {
      final api = _api(MockClient((_) async =>
          http.Response('{"error":"invalid_image"}', 400)));
      await expectLater(
        api.preprocessAuto(imageBytes: _png, imageId: 'a'),
        throwsA(_kind(ScanFailureKind.rejected)),
      );
    });

    test('5xx → unavailable (foto asli tetap boleh diproses)', () async {
      final api = _api(MockClient((_) async =>
          http.Response('{"error":"processing_failed"}', 500)));
      await expectLater(
        api.preprocessAuto(imageBytes: _png, imageId: 'a'),
        throwsA(_kind(ScanFailureKind.unavailable)),
      );
    });

    test('200 tanpa isi → unavailable', () async {
      final api = _api(MockClient((_) async => http.Response('', 200)));
      await expectLater(
        api.preprocessAuto(imageBytes: _png, imageId: 'a'),
        throwsA(_kind(ScanFailureKind.unavailable)),
      );
    });

    test('server mati (ClientException) → unreachable', () async {
      final api = _api(MockClient((_) async =>
          throw http.ClientException('Connection refused')));
      await expectLater(
        api.preprocessAuto(imageBytes: _png, imageId: 'a'),
        throwsA(_kind(ScanFailureKind.unreachable)),
      );
    });

    test('tidak ada jawaban → timeout setelah batas (waktu palsu)', () {
      fakeAsync((async) {
        final api = _api(
          MockClient((_) => Completer<http.Response>().future),
        );
        Object? error;
        api
            .preprocessAuto(imageBytes: _png, imageId: 'a')
            .catchError((Object e) {
          error = e;
          return PreprocessResponse(
            imageBytes: Uint8List(0),
            headers: PreprocessHeaders.parse(const {}),
          );
        });

        async.elapse(AppConfig.preprocessTimeout - const Duration(seconds: 1));
        expect(error, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(error, _kind(ScanFailureKind.timeout));
      });
    });
  });
}
