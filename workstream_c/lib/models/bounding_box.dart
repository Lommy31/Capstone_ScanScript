import 'package:flutter/foundation.dart';

/// `{x, y, width, height}` dalam piksel gambar. Dipakai `crop_box` (A) dan
/// `bbox` baris OCR (B).
@immutable
class BoundingBox {
  const BoundingBox({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  static const BoundingBox zero = BoundingBox(x: 0, y: 0, width: 0, height: 0);

  final int x;
  final int y;
  final int width;
  final int height;

  /// Toleran terhadap angka desimal dan field yang hilang (dianggap 0),
  /// karena backend kadang mengirim float.
  factory BoundingBox.fromJson(Object? json) {
    if (json is! Map) return zero;
    int read(String key) {
      final value = json[key];
      return value is num ? value.round() : 0;
    }

    return BoundingBox(
      x: read('x'),
      y: read('y'),
      width: read('width'),
      height: read('height'),
    );
  }

  /// Format header `X-Crop-Box` dari server Workstream A, mis. `"10,20,300,400"`.
  /// Mengembalikan `null` bila tidak bisa dibaca.
  static BoundingBox? tryParseCsv(String? raw) {
    if (raw == null) return null;
    final parts = raw
        .replaceAll(RegExp(r'[\[\]\(\)\s]'), '')
        .split(',')
        .where((p) => p.isNotEmpty)
        .map(num.tryParse)
        .toList();
    if (parts.length != 4 || parts.any((p) => p == null)) return null;
    final values = parts.whereType<num>().map((n) => n.round()).toList();
    return BoundingBox(
      x: values[0],
      y: values[1],
      width: values[2],
      height: values[3],
    );
  }

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'width': width,
        'height': height,
      };

  @override
  bool operator ==(Object other) =>
      other is BoundingBox &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);
}
