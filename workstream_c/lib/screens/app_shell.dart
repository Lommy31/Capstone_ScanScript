import 'package:flutter/material.dart';

import '../app_routes.dart';
import '../app_scope.dart';
import '../models/scan_record.dart';
import '../services/image_input_service.dart';
import '../services/scan_requests.dart';
import '../widgets/app_button.dart';
import '../widgets/app_toast.dart';
import '../widgets/mascot.dart';
import '../widgets/scan_bottom_nav.dart';
import '../widgets/status_sheet.dart';
import 'home/home_controller.dart';
import 'home/home_screen.dart';
import 'history/history_controller.dart';
import 'history/history_screen.dart';
import 'scan/scan_flow_result.dart';

/// Teks sheet & toast alur ambil gambar.
abstract final class CaptureStrings {
  static const cameraDeniedTitle = 'Kamera belum diizinkan';
  static const cameraDeniedBody =
      'Izinkan akses kamera di Pengaturan HP untuk memotret catatan.';
  static const openSettings = 'Buka Pengaturan';
  static const pickGallery = 'Pilih dari galeri';
  static const unreadableTitle = 'Gambar tidak bisa dibuka';
  static const unreadableBody = 'Coba pilih gambar lain.';
  static const pickAnother = 'Pilih gambar lain';
  static const galleryDenied = 'Akses galeri belum diizinkan.';
  static const cameraFailed =
      'Kamera tidak bisa dibuka. Coba pilih dari galeri.';
  static const settingsFailed = 'Pengaturan tidak bisa dibuka.';
}

enum _CameraDeniedAction { openSettings, gallery }

enum _UnreadableAction { pickAnother }

/// Kerangka utama: tab Beranda/Riwayat + tombol Pindai, dan pemilik alur
/// ambil gambar (kamera/galeri) beserta penanganan error-nya.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppTab _tab = AppTab.beranda;
  HomeController? _home;

  /// Dimuat saat tab Riwayat pertama kali dibuka.
  HistoryController? _history;
  bool _busy = false;

  ScanRequests? _scanRequests;
  int _servedCameraRequests = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_home == null) {
      final deps = AppScope.of(context);
      final controller = HomeController(history: deps.history);
      _home = controller;
      controller.load();
      _history = HistoryController(
        history: deps.history,
        photoStore: deps.photoStore,
        clock: deps.clock,
      );
      final requests = deps.scanRequests;
      _servedCameraRequests = requests.cameraRequests;
      requests.addListener(_onScanRequest);
      _scanRequests = requests;
    }
  }

  @override
  void dispose() {
    _scanRequests?.removeListener(_onScanRequest);
    _home?.dispose();
    _history?.dispose();
    super.dispose();
  }

  /// "Scan ulang" dari layar Hasil.
  void _onScanRequest() {
    final requests = _scanRequests;
    if (requests == null || requests.cameraRequests == _servedCameraRequests) {
      return;
    }
    _servedCameraRequests = requests.cameraRequests;
    if (!mounted) return;
    setState(() => _tab = AppTab.beranda);
    _home?.load();
    _startCapture(ImageSourceKind.camera);
  }

  // ---------------------------------------------------------------------------
  // Alur ambil gambar
  // ---------------------------------------------------------------------------

  Future<void> _startCapture(ImageSourceKind source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      ImageSourceKind? next = source;
      // Sheet error bisa meminta langkah lanjutan (mis. "Pilih dari galeri").
      while (next != null && mounted) {
        next = await _captureOnce(next);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Satu percobaan ambil gambar. Mengembalikan sumber berikutnya bila
  /// pengguna memilih aksi lanjutan di sheet, atau `null` bila selesai.
  Future<ImageSourceKind?> _captureOnce(ImageSourceKind source) async {
    // Kamera = layar kamera di dalam app (berisi tombol Galeri juga);
    // galeri langsung lewat image_picker (dari sheet error / "Ganti gambar").
    final ImagePickResult result;
    if (source == ImageSourceKind.camera) {
      result = await AppRoutes.openCamera(context) ?? const ImagePickCancelled();
    } else {
      result = await AppScope.of(context).imageInput.pick(source);
    }
    if (!mounted) return null;

    switch (result) {
      case ImagePicked(:final path):
        return _runScanFlow(path, source);
      case ImagePickCancelled():
        return null;
      case ImagePickPermissionDenied(source: ImageSourceKind.camera):
        return _showCameraDenied();
      case ImagePickPermissionDenied():
        showAppToast(
          context,
          CaptureStrings.galleryDenied,
          tone: ToastTone.info,
        );
        return null;
      case ImagePickUnreadable():
        return _showUnreadable();
      case ImagePickFailed():
        if (source == ImageSourceKind.camera) {
          showAppToast(
            context,
            CaptureStrings.cameraFailed,
            tone: ToastTone.info,
          );
          return null;
        }
        return _showUnreadable();
    }
  }

  /// Preview → Processing → Hasil. Mengembalikan sumber gambar berikutnya
  /// bila pengguna memilih "Ulangi" / "Ganti gambar".
  Future<ImageSourceKind?> _runScanFlow(
    String imagePath,
    ImageSourceKind source,
  ) async {
    final result = await AppRoutes.openScanFlow(context, imagePath);
    if (!mounted) return null;
    switch (result) {
      case ScanFlowDone(:final savedRecordId):
        setState(() => _tab = AppTab.beranda);
        _reloadHistoryIfLoaded();
        final home = _home;
        if (home == null) return null;
        if (savedRecordId != null) {
          await home.markJustScanned(savedRecordId);
        } else {
          await home.load();
        }
        return null;
      case ScanFlowRetake():
        return source;
      case ScanFlowChangeImage():
        return ImageSourceKind.gallery;
      case null:
        return null;
    }
  }

  Future<ImageSourceKind?> _showCameraDenied() async {
    final settings = AppScope.of(context).settingsLauncher;
    final action = await showStatusSheet<_CameraDeniedAction>(
      context: context,
      mood: MascotMood.sleepy,
      title: CaptureStrings.cameraDeniedTitle,
      message: CaptureStrings.cameraDeniedBody,
      actions: const [
        StatusSheetAction(
          label: CaptureStrings.openSettings,
          value: _CameraDeniedAction.openSettings,
        ),
        StatusSheetAction(
          label: CaptureStrings.pickGallery,
          value: _CameraDeniedAction.gallery,
          icon: Icons.photo_library_outlined,
          variant: AppButtonVariant.secondary,
        ),
      ],
    );
    switch (action) {
      case _CameraDeniedAction.openSettings:
        final opened = await settings.open();
        if (!mounted) return null;
        if (!opened) {
          showAppToast(
            context,
            CaptureStrings.settingsFailed,
            tone: ToastTone.info,
          );
        }
        return null;
      case _CameraDeniedAction.gallery:
        return ImageSourceKind.gallery;
      case null:
        return null;
    }
  }

  Future<ImageSourceKind?> _showUnreadable() async {
    final action = await showStatusSheet<_UnreadableAction>(
      context: context,
      mood: MascotMood.dizzy,
      title: CaptureStrings.unreadableTitle,
      message: CaptureStrings.unreadableBody,
      actions: const [
        StatusSheetAction(
          label: CaptureStrings.pickAnother,
          value: _UnreadableAction.pickAnother,
          icon: Icons.photo_library_outlined,
        ),
      ],
    );
    return action == _UnreadableAction.pickAnother
        ? ImageSourceKind.gallery
        : null;
  }

  // ---------------------------------------------------------------------------
  // Riwayat / navigasi
  // ---------------------------------------------------------------------------

  Future<void> _openRecord(ScanRecord record) async {
    final home = _home;
    if (home != null && home.justScannedId == record.id) {
      home.clearJustScanned();
    }
    await AppRoutes.openResult(context, record);
    if (!mounted) return;
    // Teks/badge bisa berubah di layar Hasil → Beranda & Riwayat dimuat ulang.
    _reloadHistoryIfLoaded();
    await home?.load();
  }

  void _reloadHistoryIfLoaded() {
    final history = _history;
    if (history != null && history.loadedOnce) history.load();
  }

  @override
  Widget build(BuildContext context) {
    final home = _home;
    final history = _history;
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _tab.index,
        children: [
          if (home == null)
            const SizedBox.shrink()
          else
            HomeScreen(controller: home, onOpenRecord: _openRecord),
          if (history == null)
            const SizedBox.shrink()
          else
            HistoryScreen(controller: history, onOpenRecord: _openRecord),
        ],
      ),
      bottomNavigationBar: ScanBottomNav(
        current: _tab,
        onTabSelected: (tab) {
          if (tab == _tab) return;
          setState(() => _tab = tab);
          if (tab == AppTab.beranda) home?.load();
          if (tab == AppTab.riwayat) history?.load();
        },
        // Tap ganda saat kamera/galeri masih terbuka diabaikan oleh `_busy`.
        onScan: () => _startCapture(ImageSourceKind.camera),
      ),
    );
  }
}
