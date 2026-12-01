import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

enum ImageSourceKind { camera, gallery }

/// Hasil memilih/memotret gambar. Layar bereaksi per jenis hasil.
sealed class ImagePickResult {
  const ImagePickResult();
}

class ImagePicked extends ImagePickResult {
  const ImagePicked(this.path);
  final String path;
}

/// Pengguna menutup kamera/galeri tanpa memilih.
class ImagePickCancelled extends ImagePickResult {
  const ImagePickCancelled();
}

/// Izin kamera/galeri ditolak.
class ImagePickPermissionDenied extends ImagePickResult {
  const ImagePickPermissionDenied(this.source);
  final ImageSourceKind source;
}

/// File terpilih bukan gambar yang bisa dibuka (rusak / format tak didukung).
class ImagePickUnreadable extends ImagePickResult {
  const ImagePickUnreadable();
}

/// Kegagalan lain dari plugin (mis. tidak ada aplikasi kamera).
class ImagePickFailed extends ImagePickResult {
  const ImagePickFailed(this.error);
  final Object error;
}

/// Abstraksi ambil gambar supaya layar bisa dites tanpa plugin.
abstract interface class ImageInputService {
  Future<ImagePickResult> pick(ImageSourceKind source);
}

/// Memeriksa apakah file benar-benar gambar yang bisa di-decode.
abstract interface class ImageValidator {
  Future<bool> isReadable(String path);
}

class DecodingImageValidator implements ImageValidator {
  const DecodingImageValidator();

  @override
  Future<bool> isReadable(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return false;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return false;
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      codec.dispose();
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Implementasi asli memakai `image_picker`.
class ImagePickerInputService implements ImageInputService {
  ImagePickerInputService({
    ImagePicker? picker,
    this.validator = const DecodingImageValidator(),
  }) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;
  final ImageValidator validator;

  @override
  Future<ImagePickResult> pick(ImageSourceKind source) async {
    final XFile? file;
    try {
      file = await _picker.pickImage(
        source: source == ImageSourceKind.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        // Cukup untuk OCR tulisan tangan, tetap ringan untuk diunggah.
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 92,
      );
    } on PlatformException catch (e) {
      if (e.code == 'camera_access_denied' ||
          e.code == 'photo_access_denied') {
        return ImagePickPermissionDenied(source);
      }
      if (e.code == 'invalid_image') return const ImagePickUnreadable();
      debugPrint('ImagePicker gagal: ${e.code} ${e.message}');
      return ImagePickFailed(e);
    } catch (e) {
      debugPrint('ImagePicker gagal: $e');
      return ImagePickFailed(e);
    }

    if (file == null) return const ImagePickCancelled();
    if (!await validator.isReadable(file.path)) {
      return const ImagePickUnreadable();
    }
    return ImagePicked(file.path);
  }
}

/// Membuka halaman pengaturan aplikasi (tombol "Buka Pengaturan").
abstract interface class AppSettingsLauncher {
  Future<bool> open();
}

/// Lewat MethodChannel kecil di `MainActivity.kt`, tanpa dependency tambahan.
class MethodChannelAppSettingsLauncher implements AppSettingsLauncher {
  const MethodChannelAppSettingsLauncher();

  static const MethodChannel _channel = MethodChannel('scanscript/app_settings');

  @override
  Future<bool> open() async {
    try {
      return await _channel.invokeMethod<bool>('open') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
