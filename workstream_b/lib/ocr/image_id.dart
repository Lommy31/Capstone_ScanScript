import 'dart:math';

final Random _random = Random.secure();

/// Membuat UUID versi 4 untuk `image_id` (kontrak 5.1 dan 5.2).
///
/// UUID yang sama dikirim ke server A agar `image_id` hasil
/// preprocessing dan hasil OCR selalu cocok.
String newImageId() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));

  bytes[6] = (bytes[6] & 0x0f) | 0x40; // versi 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // varian RFC 4122

  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}
