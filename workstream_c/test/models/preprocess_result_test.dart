import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/models/bounding_box.dart';
import 'package:workstream_c/models/preprocess_result.dart';

void main() {
  test('PreprocessResult membaca & menulis kontrak A', () {
    final json = <String, dynamic>{
      'image_id': '5f1c2a10-0000-4000-8000-000000000001',
      'processed_image_path': '/data/p.png',
      'original_image_path': '/data/o.jpg',
      'crop_box': {'x': 10, 'y': 20, 'width': 300, 'height': 400},
      'skew_angle_deg': -3.5,
      'preprocessing_ms': 812,
      'timestamp': '2026-11-23T07:00:00.000Z',
    };

    final r = PreprocessResult.fromJson(json);

    expect(r.cropBox, const BoundingBox(x: 10, y: 20, width: 300, height: 400));
    expect(r.skewAngleDeg, -3.5);
    expect(r.preprocessingMs, 812);
    expect(r.timestamp, DateTime.utc(2026, 11, 23, 7));
    expect(r.toJson(), json);
  });

  test('field wajib hilang → FormatException', () {
    expect(
      () => PreprocessResult.fromJson({'image_id': 'x'}),
      throwsFormatException,
    );
  });

  test('field opsional rusak → nilai aman', () {
    final r = PreprocessResult.fromJson({
      'image_id': 'x',
      'processed_image_path': 'p',
      'original_image_path': 'o',
      'crop_box': 'bukan objek',
      'timestamp': 'bukan tanggal',
    });
    expect(r.cropBox, BoundingBox.zero);
    expect(r.skewAngleDeg, 0);
    expect(r.preprocessingMs, 0);
  });

  group('BoundingBox.tryParseCsv (header X-Crop-Box server A)', () {
    test('format umum', () {
      expect(
        BoundingBox.tryParseCsv('10,20,300,400'),
        const BoundingBox(x: 10, y: 20, width: 300, height: 400),
      );
      expect(
        BoundingBox.tryParseCsv('[10, 20, 300.4, 400]'),
        const BoundingBox(x: 10, y: 20, width: 300, height: 400),
      );
    });

    test('tidak valid → null', () {
      expect(BoundingBox.tryParseCsv(null), isNull);
      expect(BoundingBox.tryParseCsv(''), isNull);
      expect(BoundingBox.tryParseCsv('1,2,3'), isNull);
      expect(BoundingBox.tryParseCsv('a,b,c,d'), isNull);
    });
  });
}
