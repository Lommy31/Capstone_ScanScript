import 'package:flutter/material.dart';

import '../../app_routes.dart';
import '../../app_scope.dart';
import '../../models/scan_record.dart';
import '../../services/text_export_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/mascot.dart';
import '../../widgets/ocr_photo_preview.dart';
import '../../widgets/status_sheet.dart';
import 'result_controller.dart';

/// Teks UI layar Hasil.
abstract final class ResultStrings {
  static const title = 'Hasil';
  static const close = 'Tutup';
  static const saved = 'Tersimpan otomatis di Riwayat';
  static const saving = 'Menyimpan ke Riwayat…';
  static const saveFailed = 'Belum tersimpan ke Riwayat';
  static const retry = 'Coba lagi';
  static const lastSavedVersion = 'Ini versi terakhir yang kamu simpan.';
  static String flagged(int n) => '$n baris bertanda kuning perlu dicek';
  static const allClear = 'Semua tulisan terbaca jelas';
  static const allChecked = 'Semua baris bertanda sudah dicek';
  static const editorHint = 'Ketik teks catatanmu di sini…';
  static const editorLabel = 'Teks hasil scan, bisa disunting';

  static const copy = 'Salin';
  static const saveTxt = 'Simpan .txt';
  static const copied = 'Teks disalin';
  static const copyFailed = 'Teks belum bisa disalin. Coba lagi.';
  static String savedAt(String location) => 'Tersimpan di $location';

  static const emptyTitle = 'Tidak ada teks terdeteksi';
  static const emptyBody = 'Foto ulang dengan tulisan yang lebih jelas, '
      'atau ketik sendiri teksnya.';
  static const typeManually = 'Ketik sendiri';
  static const rescan = 'Scan ulang';

  static const exportFailedTitle = 'File belum tersimpan';
  static const exportFailedBody =
      'Ada kendala saat menyimpan file. Coba lagi, atau salin teksnya saja.';
  static const exportDeniedBody = 'Izin penyimpanan belum diberikan. '
      'Izinkan saat diminta, lalu coba lagi. Atau salin teksnya saja.';
  static const exportFullBody = 'Penyimpanan HP penuh. Kosongkan ruang lalu '
      'coba lagi, atau salin teksnya saja.';
  static const copyOnly = 'Salin teksnya saja';

  static const unsavedTitle = 'Perubahan belum tersimpan';
  static const unsavedBody = 'Editanmu belum masuk ke Riwayat. Coba simpan '
      'lagi, atau keluar tanpa menyimpan.';
  static const leaveWithoutSaving = 'Keluar tanpa menyimpan';
}

enum _ExportFailAction { retry, copyOnly }

enum _UnsavedAction { retry, leave }

/// Layar Hasil: foto, penanda baris, editor teks, autosave, Salin & Simpan.
class ResultScreen extends StatefulWidget {
  const ResultScreen({
    super.key,
    required this.record,
    this.persisted = true,
    this.fromHistory = false,
    this.startTyping = false,
  });

  final ScanRecord record;

  /// `false` bila catatan belum berhasil masuk Riwayat (akan dicoba lagi).
  final bool persisted;

  /// Dibuka dari Beranda/Riwayat (bukan langsung setelah scan).
  final bool fromHistory;

  /// Langsung ke editor (dari "Ketik sendiri" di Processing).
  final bool startTyping;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  ResultController? _controller;
  final FocusNode _focus = FocusNode();
  bool _exporting = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final deps = AppScope.of(context);
    _controller = ResultController(
      record: widget.record,
      persisted: widget.persisted,
      history: deps.history,
      flagger: deps.flagger,
      exporter: deps.exporter,
      clock: deps.clock,
      photoStore: deps.photoStore,
      startTyping: widget.startTyping,
    );
    if (widget.startTyping) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Keluar layar: simpan dulu, tanya bila gagal.
  // ---------------------------------------------------------------------------

  Future<void> _leave({bool toHome = false}) async {
    final c = _controller;
    if (c == null || _leaving) return;
    _leaving = true;
    FocusScope.of(context).unfocus();
    try {
      var ok = await c.flush();
      while (!ok) {
        if (!mounted) return;
        final action = await showStatusSheet<_UnsavedAction>(
          context: context,
          mood: MascotMood.confused,
          title: ResultStrings.unsavedTitle,
          message: ResultStrings.unsavedBody,
          actions: const [
            StatusSheetAction(
              label: ResultStrings.retry,
              value: _UnsavedAction.retry,
              icon: Icons.refresh_rounded,
            ),
            StatusSheetAction(
              label: ResultStrings.leaveWithoutSaving,
              value: _UnsavedAction.leave,
              variant: AppButtonVariant.secondary,
            ),
          ],
        );
        if (action == null) return; // tetap di layar
        if (action == _UnsavedAction.leave) break;
        ok = await c.retrySave();
      }
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (toHome) {
        navigator.popUntil((route) => route.isFirst);
      } else {
        navigator.pop();
      }
    } finally {
      _leaving = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Ekspor
  // ---------------------------------------------------------------------------

  Future<void> _copy() async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.copy();
      if (mounted) showAppToast(context, ResultStrings.copied);
    } catch (_) {
      if (mounted) {
        showAppToast(context, ResultStrings.copyFailed, tone: ToastTone.info);
      }
    }
  }

  Future<void> _saveTxt() async {
    final c = _controller;
    if (c == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      while (true) {
        ExportFailureKind failure;
        try {
          final location = await c.saveTxt();
          if (mounted) showAppToast(context, ResultStrings.savedAt(location));
          return;
        } on ExportException catch (e) {
          failure = e.kind;
        } catch (_) {
          failure = ExportFailureKind.failed;
        }
        if (!mounted) return;
        final action = await _showExportFailed(failure);
        if (action == _ExportFailAction.retry) continue;
        if (action == _ExportFailAction.copyOnly) await _copy();
        return;
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<_ExportFailAction?> _showExportFailed(ExportFailureKind kind) {
    return showStatusSheet<_ExportFailAction>(
      context: context,
      mood: MascotMood.dizzy,
      title: ResultStrings.exportFailedTitle,
      message: switch (kind) {
        ExportFailureKind.permissionDenied => ResultStrings.exportDeniedBody,
        ExportFailureKind.storageFull => ResultStrings.exportFullBody,
        ExportFailureKind.failed => ResultStrings.exportFailedBody,
      },
      actions: const [
        StatusSheetAction(
          label: ResultStrings.retry,
          value: _ExportFailAction.retry,
          icon: Icons.refresh_rounded,
        ),
        StatusSheetAction(
          label: ResultStrings.copyOnly,
          value: _ExportFailAction.copyOnly,
          icon: Icons.copy_rounded,
          variant: AppButtonVariant.secondary,
        ),
      ],
    );
  }

  void _rescan() {
    final requests = AppScope.of(context).scanRequests;
    Navigator.of(context).popUntil((route) => route.isFirst);
    requests.requestCamera();
  }

  void _startTyping(ResultController c) {
    c.startTyping();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) return const SizedBox.shrink();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final editing = _focus.hasFocus;
          return Scaffold(
            appBar: AppBar(
              backgroundColor: AppColors.background,
              surfaceTintColor: Colors.transparent,
              titleSpacing: 0,
              title: const Text(
                ResultStrings.title,
                style: AppTextStyles.screenTitle,
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: IconButton(
                    tooltip: ResultStrings.close,
                    onPressed: () => _leave(toHome: true),
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.surface,
                      side: const BorderSide(color: AppColors.border),
                      minimumSize: const Size.square(AppSpacing.minTap),
                    ),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => FocusScope.of(context).unfocus(),
                      child: _ResultBody(
                        controller: c,
                        focusNode: _focus,
                        editing: editing,
                        fromHistory: widget.fromHistory,
                        onExpandPhoto: () => AppRoutes.openPhoto(
                          context,
                          c.record.thumbnailPath,
                        ),
                        onRetrySave: c.retrySave,
                      ),
                    ),
                  ),
                  if (!editing)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.page,
                        AppSpacing.xs,
                        AppSpacing.page,
                        AppSpacing.md,
                      ),
                      child: c.showEmptyState
                          ? _ActionRow(
                              left: AppButton(
                                label: ResultStrings.typeManually,
                                icon: Icons.keyboard_alt_outlined,
                                variant: AppButtonVariant.secondary,
                                onPressed: () => _startTyping(c),
                              ),
                              right: AppButton(
                                label: ResultStrings.rescan,
                                icon: Icons.photo_camera_outlined,
                                onPressed: _rescan,
                              ),
                            )
                          : _ActionRow(
                              left: AppButton(
                                label: ResultStrings.copy,
                                icon: Icons.copy_rounded,
                                onPressed: c.hasText ? _copy : null,
                              ),
                              right: AppButton(
                                label: ResultStrings.saveTxt,
                                icon: Icons.download_rounded,
                                variant: AppButtonVariant.secondary,
                                onPressed: c.hasText && !_exporting
                                    ? _saveTxt
                                    : null,
                              ),
                            ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.left, required this.right});
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: left),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: right),
      ],
    );
  }
}

class _ResultBody extends StatelessWidget {
  const _ResultBody({
    required this.controller,
    required this.focusNode,
    required this.editing,
    required this.fromHistory,
    required this.onExpandPhoto,
    required this.onRetrySave,
  });

  final ResultController controller;
  final FocusNode focusNode;
  final bool editing;
  final bool fromHistory;
  final VoidCallback onExpandPhoto;
  final Future<bool> Function() onRetrySave;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final photo = c.record.thumbnailPath;

    if (c.showEmptyState) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: [
          _SaveStatusRow(status: c.saveStatus, onRetry: onRetrySave),
          const SizedBox(height: AppSpacing.xxl),
          const Mascot(mood: MascotMood.confused, size: 150),
          const SizedBox(height: AppSpacing.md),
          const Text(
            ResultStrings.emptyTitle,
            style: AppTextStyles.emptyTitle,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            ResultStrings.emptyBody,
            style: AppTextStyles.body,
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    final notice = _notice(c);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        AppSpacing.lg,
      ),
      children: [
        _SaveStatusRow(status: c.saveStatus, onRetry: onRetrySave),
        const SizedBox(height: AppSpacing.sm),
        if (photo.isNotEmpty) ...[
          OcrPhotoPreview(
            imagePath: photo,
            height: editing ? 110 : 180,
            highlight: editing ? c.activeBox : null,
            onExpand: c.photoMissing ? null : onExpandPhoto,
            missing: c.photoMissing,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (fromHistory && c.record.editedText != null) ...[
          const _Pill(
            icon: Icons.history_rounded,
            text: ResultStrings.lastSavedVersion,
            background: AppColors.border,
            foreground: AppColors.textSecondary,
            expand: true,
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        if (notice != null) ...[notice, const SizedBox(height: AppSpacing.sm)],
        _EditorCard(controller: c, focusNode: focusNode),
      ],
    );
  }

  /// Banner kuning (masih ada penanda) / pill hijau (semua jelas). Tidak
  /// ada apa-apa bila engine tidak memberi confidence (flagging mati).
  Widget? _notice(ResultController c) {
    if (!c.flaggingEnabled) return null;
    final remaining = c.remainingFlags;
    if (remaining > 0) {
      return _Pill(
        icon: Icons.info_outline_rounded,
        text: ResultStrings.flagged(remaining),
        background: AppColors.warningSurface,
        foreground: AppColors.warningText,
        expand: true,
        liveRegion: true,
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: _Pill(
        icon: Icons.check_circle_rounded,
        text: c.initialFlags > 0
            ? ResultStrings.allChecked
            : ResultStrings.allClear,
        background: AppColors.primarySoft,
        foreground: AppColors.brandText,
        liveRegion: true,
      ),
    );
  }
}

class _EditorCard extends StatelessWidget {
  const _EditorCard({required this.controller, required this.focusNode});

  final ResultController controller;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: const [
          BoxShadow(color: AppColors.border, offset: Offset(0, 3)),
        ],
      ),
      child: Semantics(
        label: ResultStrings.editorLabel,
        child: TextField(
          controller: controller.text,
          focusNode: focusNode,
          maxLines: null,
          minLines: 6,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          style: AppTextStyles.bodyStrong.copyWith(fontSize: 16, height: 1.6),
          cursorColor: AppColors.brandText,
          decoration: const InputDecoration.collapsed(
            hintText: ResultStrings.editorHint,
            hintStyle: AppTextStyles.body,
          ),
        ),
      ),
    );
  }
}

class _SaveStatusRow extends StatelessWidget {
  const _SaveStatusRow({required this.status, required this.onRetry});

  final SaveStatus status;
  final Future<bool> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String label, Color color) = switch (status) {
      SaveStatus.saved => (
          Icons.check_circle_rounded,
          ResultStrings.saved,
          AppColors.brandText,
        ),
      SaveStatus.pending || SaveStatus.saving => (
          Icons.cloud_upload_outlined,
          ResultStrings.saving,
          AppColors.textMuted,
        ),
      SaveStatus.failed => (
          Icons.error_outline_rounded,
          ResultStrings.saveFailed,
          AppColors.danger,
        ),
    };
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.meta.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (status == SaveStatus.failed)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                minimumSize: const Size(64, AppSpacing.minTap),
                foregroundColor: AppColors.danger,
              ),
              child: const Text(ResultStrings.retry),
            )
          else
            const SizedBox(height: AppSpacing.minTap),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.text,
    required this.background,
    required this.foreground,
    this.expand = false,
    this.liveRegion = false,
  });

  final IconData icon;
  final String text;
  final Color background;
  final Color foreground;
  final bool expand;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: liveRegion,
      child: Container(
        width: expand ? double.infinity : null,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          children: [
            ExcludeSemantics(child: Icon(icon, size: 18, color: foreground)),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                text,
                style: AppTextStyles.banner.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
