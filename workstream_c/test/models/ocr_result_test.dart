import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/ocr_result.dart';

void main() {
  group('OcrResult.fromJson', () {
    test('membaca output B lengkap sesuai kontrak', () {
      final json = jsonDecode('''
      {
        "image_id": "0b9c6f3e-1111-4222-8333-944455556666",
        "engine": "PaddleOCR-PP-OCRv5_mobile",
        "full_text": "Baris satu\\nBaris dua",
        "lines": [
          {"text": "Baris satu", "confidence": 0.91,
           "bbox": {"x": 10, "y": 20, "width": 300, "height": 40},
           "low_confidence": false},
          {"text": "Baris dua", "confidence": 0.42,
           "bbox": {"x": 10.6, "y": 70, "width": 280, "height": 38},
           "low_confidence": true}
        ],
        "avg_confidence": 0.665,
        "processing_ms": 1234,
        "status": "ok"
      }
      ''') as Map<String, dynamic>;

      final r = OcrResult.fromJson(json);

      expect(r.imageId, '0b9c6f3e-1111-4222-8333-944455556666');
      expect(r.engine, 'PaddleOCR-PP-OCRv5_mobile');
      expect(r.fullText, 'Baris satu\nBaris dua');
      expect(r.lines, hasLength(2));
      expect(r.lines[1].confidence, 0.42);
      expect(r.lines[1].lowConfidence, isTrue);
      expect(r.lines[1].bbox, const BoundingBox(x: 11, y: 70, width: 280, height: 38));
      expect(r.avgConfidence, 0.665);
      expect(r.processingMs, 1234);
      expect(r.status, OcrStatus.ok);
      expect(r.isOk, isTrue);
    });

    test('confidence & avg_confidence null tidak membuat crash', () {
      final r = OcrResult.fromJson({
        'image_id': 'a',
        'engine': 'mlkit',
        'full_text': 'Halo',
        'lines': [
          {
            'text': 'Halo',
            'confidence': null,
            'bbox': {'x': 0, 'y': 0, 'width': 1, 'height': 1},
            'low_confidence': false,
          },
        ],
        'avg_confidence': null,
        'processing_ms': 5,
        'status': 'ok',
      });

      expect(r.avgConfidence, isNull);
      expect(r.lines.single.confidence, isNull);
    });

    test('field opsional hilang → nilai aman', () {
      final r = OcrResult.fromJson({
        'image_id': 'a',
        'lines': [
          {'text': 'x'},
        ],
      });
      expect(r.engine, 'unknown');
      expect(r.lines.single.bbox, BoundingBox.zero);
      expect(r.lines.single.lowConfidence, isFalse);
      expect(r.fullText, 'x', reason: 'full_text dibangun dari lines');
      expect(r.processingMs, 0);
      expect(r.status, OcrStatus.error, reason: 'status hilang = error');
    });

    test('status timeout/error/success/tak dikenal', () {
      expect(OcrStatus.parse('timeout'), OcrStatus.timeout);
      expect(OcrStatus.parse('error'), OcrStatus.error);
      expect(OcrStatus.parse('success'), OcrStatus.ok);
      expect(OcrStatus.parse('weird'), OcrStatus.error);
      expect(OcrStatus.parse(null), OcrStatus.error);
    });

    test('hasNoText untuk hasil kosong', () {
      final r = OcrResult.fromJson({
        'image_id': 'a',
        'full_text': '   ',
        'lines': <Object>[],
        'status': 'ok',
      });
      expect(r.hasNoText, isTrue);
    });

    test('baris yang bukan objek → FormatException', () {
      expect(
        () => OcrResult.fromJson({
          'image_id': 'a',
          'lines': ['bukan objek'],
        }),
        throwsFormatException,
      );
    });
  });

  test('toJson → fromJson round-trip mempertahankan data (termasuk null)', () {
    const original = OcrResult(
      imageId: 'id-1',
      engine: 'tesseract',
      fullText: 'A\nB',
      lines: [
        OcrLine(
          text: 'A',
          confidence: 0.8,
          bbox: BoundingBox(x: 1, y: 2, width: 3, height: 4),
        ),
        OcrLine(text: 'B', bbox: BoundingBox.zero, lowConfidence: true),
      ],
      processingMs: 10,
      status: OcrStatus.timeout,
    );

    final encoded = jsonEncode(original.toJson());
    final decoded =
        OcrResult.fromJson(jsonDecode(encoded) as Map<String, dynamic>);

    expect(decoded.toJson(), original.toJson());
    expect(decoded.toJson()['avg_confidence'], isNull);
    expect(decoded.toJson()['status'], 'timeout');
    expect(decoded.lines[1].confidence, isNull);
  });

  test('OcrResult.failed membawa status yang benar dan tanpa teks', () {
    final r = OcrResult.failed(imageId: 'x', status: OcrStatus.timeout);
    expect(r.status, OcrStatus.timeout);
    expect(r.lines, isEmpty);
    expect(r.avgConfidence, isNull);
  });
}
