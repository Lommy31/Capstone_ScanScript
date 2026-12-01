import 'package:flutter/foundation.dart';

import 'bounding_box.dart';

/// Output Workstream A (preprocessing) sesuai kontrak:
///
/// ```json
/// { "image_id": uuid, "processed_image_path": str, "original_image_path": str,
///   "crop_box": {x,y,width,height}, "skew_angle_deg": double,
///   "preprocessing_ms": int, "timestamp": ISO8601 }
/// ```
///
/// Catatan: server A di repo mengembalikan *byte gambar + header HTTP*,
/// bukan JSON ini. Adapter (lihat `ScanPipeline`) bertugas menulis byte ke
/// file lalu mengisi model ini.
@immutable
class PreprocessResult {
  const PreprocessResult({
    required this.imageId,
    required this.processedImagePath,
    required this.originalImagePath,
    required this.cropBox,
    required this.skewAngleDeg,
    required this.preprocessingMs,
    required this.timestamp,
  });

  final String imageId;
  final String processedImagePath;
  final String originalImagePath;
  final BoundingBox cropBox;
  final double skewAngleDeg;
  final int preprocessingMs;
  final DateTime timestamp;

  factory PreprocessResult.fromJson(Map<String, dynamic> json) {
    final imageId = json['image_id'];
    final processed = json['processed_image_path'];
    final original = json['original_image_path'];
    if (imageId is! String || processed is! String || original is! String) {
      throw const FormatException(
        'PreprocessResult: image_id / *_image_path wajib berupa string',
      );
    }
    final skew = json['skew_angle_deg'];
    final ms = json['preprocessing_ms'];
    final ts = json['timestamp'];
    return PreprocessResult(
      imageId: imageId,
      processedImagePath: processed,
      originalImagePath: original,
      cropBox: BoundingBox.fromJson(json['crop_box']),
      skewAngleDeg: skew is num ? skew.toDouble() : 0,
      preprocessingMs: ms is num ? ms.toInt() : 0,
      timestamp: (ts is String ? DateTime.tryParse(ts) : null) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  Map<String, dynamic> toJson() => {
        'image_id': imageId,
        'processed_image_path': processedImagePath,
        'original_image_path': originalImagePath,
        'crop_box': cropBox.toJson(),
        'skew_angle_deg': skewAngleDeg,
        'preprocessing_ms': preprocessingMs,
        'timestamp': timestamp.toUtc().toIso8601String(),
      };
}
