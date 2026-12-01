import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

enum ExportFailureKind {
  /// Izin penyimpanan ditolak (Android 9 ke bawah).
  permissionDenied,

  /// Ruang penyimpanan HP penuh.
  storageFull,

  /// Kegagalan lain (I/O, platform tidak mendukung, dsb.).
  failed,
}

class ExportException implements Exception {
  const ExportException(this.kind, [this.message = '', this.cause]);

  final ExportFailureKind kind;
  final String message;
  final Object? cause;

  @override
  String toString() => 'ExportException(${kind.name}): $message';
}

/// Penyusun isi & nama file `.txt` (murni Dart, mudah dites).
abstract final class TxtExport {
  /// UTF-8 **tanpa BOM**, akhir baris `\n`, diakhiri satu baris baru.
  /// Tanpa BOM agar tidak muncul karakter aneh di awal file pada aplikasi
  /// Android/Linux; Notepad Windows 10+ membaca UTF-8 tanpa BOM dengan benar.
  static Uint8List encode(String text) {
    var normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (normalized.isNotEmpty && !normalized.endsWith('\n')) {
      normalized = '$normalized\n';
    }
    return Uint8List.fromList(utf8.encode(normalized));
  }

  /// Mis. `ScanScript_Fotosintesis-adalah-proses_20261123-1405.txt`.
  /// Hanya huruf/angka ASCII + `-`/`_` agar aman di semua sistem file.
  static String fileName(String text, DateTime at) {
    final firstLine = text
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    final words = firstLine
        .replaceAll(RegExp(r'[^A-Za-z0-9 ]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(3)
        .join('-');
    final slug = words.length > 40 ? words.substring(0, 40) : words;
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${at.year}${two(at.month)}${two(at.day)}-'
        '${two(at.hour)}${two(at.minute)}';
    return slug.isEmpty
        ? 'ScanScript_$stamp.txt'
        : 'ScanScript_${slug}_$stamp.txt';
  }
}

/// Ekspor teks: salin ke clipboard & simpan `.txt` ke folder Download.
abstract interface class TextExportService {
  Future<void> copyToClipboard(String text);

  /// Menyimpan [bytes] sebagai file teks; mengembalikan lokasi yang
  /// ditampilkan ke pengguna, mis. `Download/ScanScript/nama.txt`.
  /// Melempar [ExportException] bila gagal.
  Future<String> saveTxt({required String fileName, required Uint8List bytes});
}

/// Implementasi Android: clipboard bawaan Flutter + MethodChannel
/// `scanscript/export` di `MainActivity.kt` (MediaStore Downloads di
/// Android 10+, folder Download publik di Android 9 ke bawah).
class PlatformTextExportService implements TextExportService {
  const PlatformTextExportService();

  static const MethodChannel _channel = MethodChannel('scanscript/export');

  @override
  Future<void> copyToClipboard(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (e) {
      throw ExportException(ExportFailureKind.failed, 'Gagal menyalin', e);
    }
  }

  @override
  Future<String> saveTxt({
    required String fileName,
    required Uint8List bytes,
  }) async {
    try {
      final location = await _channel.invokeMethod<String>('saveTxt', {
        'fileName': fileName,
        'bytes': bytes,
      });
      if (location == null || location.isEmpty) {
        throw const ExportException(
          ExportFailureKind.failed,
          'Lokasi file kosong',
        );
      }
      return location;
    } on PlatformException catch (e) {
      throw ExportException(mapPlatformCode(e.code), e.message ?? '', e);
    } on MissingPluginException catch (e) {
      throw ExportException(
        ExportFailureKind.failed,
        'Simpan file tidak didukung di platform ini',
        e,
      );
    }
  }

  static ExportFailureKind mapPlatformCode(String code) => switch (code) {
        'permission_denied' => ExportFailureKind.permissionDenied,
        'storage_full' => ExportFailureKind.storageFull,
        _ => ExportFailureKind.failed,
      };
}
