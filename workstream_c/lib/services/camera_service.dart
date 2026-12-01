import 'package:camera/camera.dart' as cam;
import 'package:flutter/widgets.dart';

/// Izin kamera ditolak pengguna.
class CameraPermissionDenied implements Exception {
  const CameraPermissionDenied();
}

/// Kamera tidak bisa dipakai (tidak ada kamera, sedang dipakai app lain,
/// plugin gagal, dsb.).
class CameraUnavailable implements Exception {
  const CameraUnavailable([this.cause]);
  final Object? cause;

  @override
  String toString() => 'CameraUnavailable: $cause';
}

/// Satu sesi kamera yang sedang terbuka di layar kamera.
abstract interface class CameraSession {
  /// Melempar [CameraPermissionDenied] atau [CameraUnavailable].
  Future<void> initialize();

  /// Rasio lebar/tinggi pratinjau dalam posisi tegak (mis. 3/4).
  double get previewAspectRatio;

  Widget buildPreview();

  /// Memotret; mengembalikan path file JPEG. Melempar [CameraUnavailable].
  Future<String> takePicture();

  Future<void> dispose();
}

/// Pembuat sesi kamera (diganti versi palsu di test).
abstract interface class CameraService {
  CameraSession open();
}

/// Implementasi nyata dengan package `camera` (CameraX di Android).
class PluginCameraService implements CameraService {
  const PluginCameraService();

  @override
  CameraSession open() => _PluginCameraSession();
}

class _PluginCameraSession implements CameraSession {
  cam.CameraController? _controller;

  @override
  Future<void> initialize() async {
    final List<cam.CameraDescription> cameras;
    try {
      cameras = await cam.availableCameras();
    } on cam.CameraException catch (e) {
      throw _map(e);
    } catch (e) {
      throw CameraUnavailable(e);
    }
    if (cameras.isEmpty) throw const CameraUnavailable('Tidak ada kamera');

    final back = cameras.firstWhere(
      (c) => c.lensDirection == cam.CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    final controller = cam.CameraController(
      back,
      cam.ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: cam.ImageFormatGroup.jpeg,
    );
    _controller = controller;
    try {
      await controller.initialize();
    } on cam.CameraException catch (e) {
      _controller = null;
      await controller.dispose();
      throw _map(e);
    } catch (e) {
      _controller = null;
      await controller.dispose();
      throw CameraUnavailable(e);
    }
  }

  static Exception _map(cam.CameraException e) {
    // CameraAccessDenied, CameraAccessDeniedWithoutPrompt,
    // CameraAccessRestricted (kode dari plugin camera).
    if (e.code.startsWith('CameraAccess')) return const CameraPermissionDenied();
    return CameraUnavailable(e);
  }

  @override
  double get previewAspectRatio {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return 3 / 4;
    // value.aspectRatio = lebar/tinggi dalam orientasi lanskap sensor.
    return 1 / c.value.aspectRatio;
  }

  @override
  Widget buildPreview() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    return cam.CameraPreview(c);
  }

  @override
  Future<String> takePicture() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      throw const CameraUnavailable('Kamera belum siap');
    }
    try {
      final file = await c.takePicture();
      return file.path;
    } catch (e) {
      throw CameraUnavailable(e);
    }
  }

  @override
  Future<void> dispose() async {
    final c = _controller;
    _controller = null;
    await c?.dispose();
  }
}
