import 'dart:io';

import 'package:path/path.dart' as p;

/// Gagal menyalin/menulis foto ke folder app.
class PhotoStoreException implements Exception {
  const PhotoStoreException(this.message, [this.cause]);
  final String message;
  final Object? cause;

  @override
  String toString() => 'PhotoStoreException: $message';
}

/// Menyimpan foto scan di folder milik app, supaya catatan di Riwayat tidak
/// kehilangan foto saat file asal (cache kamera / galeri) dihapus.
///
/// Struktur: `<root>/<imageId>/original.<ext>` dan `processed.png`.
abstract interface class PhotoStore {
  /// Menyalin foto asal; mengembalikan path salinan.
  Future<String> importOriginal(String sourcePath, String imageId);

  /// Menulis hasil preprocessing; mengembalikan path file.
  Future<String> saveProcessed(String imageId, List<int> bytes);

  /// Menghapus semua foto milik [imageId] (scan dibatalkan / catatan
  /// dihapus dari Riwayat).
  Future<void> deleteScan(String imageId);

  /// `true` bila file foto di [path] masih ada (bisa saja dihapus dari luar
  /// app). Tidak pernah melempar.
  Future<bool> exists(String path);
}

class LocalPhotoStore implements PhotoStore {
  /// [rootDir] dipanggil malas, mis.
  /// `() async => Directory(p.join((await getApplicationDocumentsDirectory()).path, 'scans'))`.
  LocalPhotoStore(this.rootDir);

  final Future<Directory> Function() rootDir;

  static const Set<String> _knownExtensions = {
    '.jpg', '.jpeg', '.png', '.webp', '.bmp', '.heic',
  };

  Future<Directory> _scanDir(String imageId) async {
    if (imageId.isEmpty || imageId.contains(RegExp(r'[\\/]|\.\.'))) {
      throw PhotoStoreException('image_id tidak valid: $imageId');
    }
    final dir = Directory(p.join((await rootDir()).path, imageId));
    await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<String> importOriginal(String sourcePath, String imageId) async {
    try {
      final source = File(sourcePath);
      if (!await source.exists()) {
        throw const PhotoStoreException('File foto asal tidak ditemukan');
      }
      final ext = p.extension(sourcePath).toLowerCase();
      final safeExt = _knownExtensions.contains(ext) ? ext : '.jpg';
      final dir = await _scanDir(imageId);
      final target = p.join(dir.path, 'original$safeExt');
      if (p.equals(source.absolute.path, target)) return target;
      await source.copy(target);
      return target;
    } on PhotoStoreException {
      rethrow;
    } catch (e) {
      throw PhotoStoreException('Gagal menyalin foto', e);
    }
  }

  @override
  Future<String> saveProcessed(String imageId, List<int> bytes) async {
    try {
      final dir = await _scanDir(imageId);
      final file = File(p.join(dir.path, 'processed.png'));
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } on PhotoStoreException {
      rethrow;
    } catch (e) {
      throw PhotoStoreException('Gagal menyimpan foto hasil perapian', e);
    }
  }

  @override
  Future<bool> exists(String path) async {
    if (path.isEmpty) return false;
    try {
      return await File(path).exists();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> deleteScan(String imageId) async {
    try {
      final dir = Directory(p.join((await rootDir()).path, imageId));
      if (imageId.isNotEmpty && await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Pembersihan bersifat best-effort; tidak boleh menggagalkan alur.
    }
  }
}
