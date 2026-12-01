import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../services/camera_service.dart';
import '../../services/image_input_service.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';

/// Teks UI layar kamera.
abstract final class CameraStrings {
  static const gallery = 'Galeri';
  static const shutter = 'Ambil foto';
  static const close = 'Tutup kamera';
  static const unavailable =
      'Kamera tidak bisa dibuka. Kamu tetap bisa pilih foto dari galeri.';
  static const captureFailed = 'Foto belum berhasil diambil. Coba lagi.';
}

enum _CameraState { starting, ready, unavailable, capturing }

/// Layar kamera di dalam app, mirip kamera HP: pratinjau layar penuh, bar
/// hitam di bawah dengan tombol Galeri di kiri dan tombol jepret di tengah.
///
/// Mengembalikan [ImagePickResult] lewat `Navigator.pop`:
/// * [ImagePicked] – foto dari kamera atau galeri.
/// * [ImagePickPermissionDenied] – izin kamera ditolak (shell menampilkan
///   sheet "Kamera belum diizinkan").
/// * hasil galeri lain (gagal dibuka, dsb.) diteruskan apa adanya.
/// * `null` – ditutup pengguna.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  /// Untuk test & otomasi.
  static const Key shutterKey = ValueKey('camera-shutter');

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraSession? _session;
  _CameraState _state = _CameraState.starting;
  bool _pickingGallery = false;
  bool _closed = false;
  bool _started = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _openCamera();
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _session?.dispose();
    _session = null;
    super.dispose();
  }

  /// Kamera dilepas saat app ke latar (mis. galeri terbuka) dan dibuka lagi
  /// saat kembali, supaya tidak menahan kamera untuk app lain.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      final session = _session;
      _session = null;
      session?.dispose();
      if (mounted && _state != _CameraState.unavailable) {
        setState(() => _state = _CameraState.starting);
      }
    } else if (state == AppLifecycleState.resumed &&
        _session == null &&
        _state != _CameraState.unavailable &&
        !_pickingGallery) {
      _openCamera();
    }
  }

  Future<void> _openCamera() async {
    final session = AppScope.of(context).camera.open();
    _session = session;
    // Pemanggilan pertama terjadi di didChangeDependencies: state awal sudah
    // `starting`, jadi tidak perlu setState di fase build.
    if (_state != _CameraState.starting) {
      setState(() => _state = _CameraState.starting);
    }
    try {
      await session.initialize();
    } on CameraPermissionDenied {
      await session.dispose();
      if (!mounted || _closed) return;
      _session = null;
      _finish(const ImagePickPermissionDenied(ImageSourceKind.camera));
      return;
    } catch (e) {
      debugPrint('Kamera gagal dibuka: $e');
      await session.dispose();
      if (!mounted || _closed) return;
      _session = null;
      setState(() => _state = _CameraState.unavailable);
      return;
    }
    if (!mounted || _closed || !identical(_session, session)) {
      await session.dispose();
      return;
    }
    setState(() => _state = _CameraState.ready);
  }

  Future<void> _capture() async {
    final session = _session;
    if (session == null || _state != _CameraState.ready) return;
    setState(() {
      _state = _CameraState.capturing;
      _error = null;
    });
    try {
      final path = await session.takePicture();
      if (!mounted) return;
      _finish(ImagePicked(path));
    } catch (e) {
      debugPrint('Gagal memotret: $e');
      if (!mounted) return;
      setState(() {
        _state = _CameraState.ready;
        _error = CameraStrings.captureFailed;
      });
    }
  }

  Future<void> _pickGallery() async {
    if (_pickingGallery || _state == _CameraState.capturing) return;
    final input = AppScope.of(context).imageInput;
    setState(() => _pickingGallery = true);
    final result = await input.pick(ImageSourceKind.gallery);
    if (!mounted) return;
    setState(() => _pickingGallery = false);
    if (result is ImagePickCancelled) {
      // Kembali ke kamera; buka lagi bila sempat dilepas.
      if (_session == null && _state != _CameraState.unavailable) {
        _openCamera();
      }
      return;
    }
    _finish(result);
  }

  void _finish(ImagePickResult result) {
    if (_closed) return;
    _closed = true;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final message =
        _error ??
        (_state == _CameraState.unavailable ? CameraStrings.unavailable : null);
    // Tampilan seperti kamera HP: pratinjau penuh tanpa bingkai, bar hitam
    // di bawah berisi Galeri (kiri) dan tombol jepret (tengah).
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Viewfinder(session: _session, state: _state),
                if (message != null)
                  Positioned(
                    left: AppSpacing.page,
                    right: AppSpacing.page,
                    bottom: AppSpacing.md,
                    child: Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Text(
                          message,
                          textAlign: TextAlign.center,
                          style: AppTextStyles.body.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  bottom: false,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      child: IconButton(
                        tooltip: CameraStrings.close,
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: 0.35),
                          minimumSize: const Size.square(AppSpacing.minTap),
                        ),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ColoredBox(
            color: Colors.black,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Row(
                  children: [
                    Expanded(
                      child: Center(
                        child: _GalleryButton(
                          busy: _pickingGallery,
                          onPressed: _state == _CameraState.capturing
                              ? null
                              : _pickGallery,
                        ),
                      ),
                    ),
                    _ShutterButton(
                      key: CameraScreen.shutterKey,
                      busy: _state == _CameraState.capturing,
                      onPressed:
                          _state == _CameraState.ready && !_pickingGallery
                          ? _capture
                          : null,
                    ),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

abstract final class _CameraColors {
  static const hint = Color(0xFFD9D9D9);
  static const buttonFace = Color(0xFF2A2A2A);
}

/// Pratinjau kamera memenuhi area (BoxFit.cover), tanpa bingkai.
class _Viewfinder extends StatelessWidget {
  const _Viewfinder({required this.session, required this.state});

  final CameraSession? session;
  final _CameraState state;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final live = state == _CameraState.ready || state == _CameraState.capturing;
    if (s != null && live) {
      return Semantics(
        label: 'Pratinjau kamera',
        child: ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: 300,
              height: 300 / s.previewAspectRatio,
              child: s.buildPreview(),
            ),
          ),
        ),
      );
    }
    if (state == _CameraState.unavailable) {
      return const Center(
        child: Icon(
          Icons.no_photography_outlined,
          color: _CameraColors.hint,
          size: 48,
        ),
      );
    }
    return const Center(child: CircularProgressIndicator(color: Colors.white));
  }
}

class _GalleryButton extends StatelessWidget {
  const _GalleryButton({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      enabled: onPressed != null,
      label: CameraStrings.gallery,
      hint: 'Pilih foto catatan dari galeri',
      onTap: onPressed,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: _CameraColors.buttonFace,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: busy
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      Icons.photo_library_outlined,
                      color: Colors.white,
                      size: 24,
                    ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              CameraStrings.gallery,
              style: AppTextStyles.navLabel.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  const _ShutterButton({
    super.key,
    required this.busy,
    required this.onPressed,
  });

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: CameraStrings.shutter,
      onTap: onPressed,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 72,
          height: 72,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: enabled || busy
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.35),
            ),
            child: busy
                ? const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Colors.black,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
