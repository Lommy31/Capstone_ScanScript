import 'package:flutter/material.dart';

import '../../app_routes.dart';
import '../../app_scope.dart';
import '../../models/ocr_result.dart';
import '../../models/scan_record.dart';
import '../../services/scan_pipeline.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../../utils/image_id.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/mascot.dart';
import '../../widgets/preview_image_card.dart';
import '../../widgets/processing_panel.dart';
import '../../widgets/status_sheet.dart';
import '../../widgets/tip_banner.dart';
import '../../widgets/view_toggle.dart';
import 'preview_controller.dart';
import 'scan_flow_result.dart';

/// Teks UI Preview & Processing.
abstract final class PreviewStrings {
  static const title = 'Preview';
  static const hasil = 'Hasil';
  static const asli = 'Asli';
  static const retake = 'Ulangi';
  static const process = 'Proses';
  static const tidying = 'Merapikan foto…';
  static const reading = 'Membaca tulisan…';
  static const unavailable =
      'Perapian foto sedang tidak tersedia. Foto asli tetap bisa diproses.';
  static const rejectedTitle = 'Foto tidak bisa dirapikan';
  static const rejectedBody = 'Coba cek apakah foto buram, terpotong, atau '
      'terlalu gelap, lalu foto ulang.';
  static const importFailedTitle = 'Foto tidak bisa dibuka';
  static const importFailedBody = 'Coba ambil atau pilih foto lain.';

  static const timeoutTitle = 'Pemrosesan terlalu lama';
  static const timeoutBody = 'Tulisan belum selesai terbaca dalam batas '
      'waktu. Coba lagi, atau ketik sendiri teksnya.';
  static const errorTitle = 'Gambar tidak bisa dibaca';
  static const errorBody = 'Gagal membaca tulisan. Coba foto ulang dengan '
      'cahaya cukup, atau ketik sendiri teksnya.';
  static const unreachableTitle = 'Server tidak terjangkau';
  static const unreachableBody = 'Pastikan HP dan server OCR ada di Wi-Fi '
      'yang sama, lalu coba lagi. Kamu juga bisa ketik sendiri teksnya.';

  static const retry = 'Coba lagi';
  static const changeImage = 'Ganti gambar';
  static const typeManually = 'Ketik sendiri';
  static const notSaved = 'Catatan belum tersimpan ke Riwayat.';
}

enum _FailureAction { retry, changeImage, typeManually }

/// Layar Preview: tampilkan foto (hasil perapian / asli), lalu "Proses"
/// menjalankan OCR dengan panel Processing di layar yang sama.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key, required this.imagePath, this.imageId});

  /// Foto dari kamera/galeri.
  final String imagePath;

  /// Untuk test; default UUID v4 baru.
  final String? imageId;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  PreviewController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final deps = AppScope.of(context);
    final controller = PreviewController(
      imageId: widget.imageId ?? newImageId(),
      sourcePath: widget.imagePath,
      pipeline: deps.pipeline,
      photoStore: deps.photoStore,
      history: deps.history,
      flagger: deps.flagger,
      clock: deps.clock,
    );
    _controller = controller;
    controller.start();
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      controller.discardIfUnsaved();
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _process(PreviewController c) async {
    final outcome = await c.process();
    if (!mounted) return;
    switch (outcome) {
      case ProcessSucceeded(:final record, :final saved):
        await _openResult(record, saved: saved);
      case ProcessTimedOut():
        await _onFailure(c, timedOut: true, kind: ScanFailureKind.timeout);
      case ProcessFailed(:final kind):
        await _onFailure(c, timedOut: false, kind: kind);
      case ProcessCancelled():
        break;
    }
  }

  Future<void> _openResult(
    ScanRecord record, {
    required bool saved,
    bool startTyping = false,
  }) async {
    _controller?.keepPhotos();
    if (!saved) {
      showAppToast(context, PreviewStrings.notSaved, tone: ToastTone.info);
    }
    await AppRoutes.replaceWithNewResult(
      context,
      record,
      result: ScanFlowDone(saved ? record.id : null),
      persisted: saved,
      startTyping: startTyping,
    );
  }

  Future<void> _onFailure(
    PreviewController c, {
    required bool timedOut,
    required ScanFailureKind kind,
  }) async {
    final unreachable = kind == ScanFailureKind.unreachable;
    final action = await showStatusSheet<_FailureAction>(
      context: context,
      mood: timedOut ? MascotMood.sleepy : MascotMood.dizzy,
      title: timedOut
          ? PreviewStrings.timeoutTitle
          : unreachable
              ? PreviewStrings.unreachableTitle
              : PreviewStrings.errorTitle,
      message: timedOut
          ? PreviewStrings.timeoutBody
          : unreachable
              ? PreviewStrings.unreachableBody
              : PreviewStrings.errorBody,
      actions: [
        const StatusSheetAction(
          label: PreviewStrings.retry,
          value: _FailureAction.retry,
          icon: Icons.refresh_rounded,
        ),
        if (!unreachable)
          const StatusSheetAction(
            label: PreviewStrings.changeImage,
            value: _FailureAction.changeImage,
            icon: Icons.photo_library_outlined,
            variant: AppButtonVariant.secondary,
          ),
        const StatusSheetAction(
          label: PreviewStrings.typeManually,
          value: _FailureAction.typeManually,
          icon: Icons.keyboard_alt_outlined,
          variant: AppButtonVariant.secondary,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _FailureAction.retry:
        await _process(c);
      case _FailureAction.changeImage:
        Navigator.of(context).pop(const ScanFlowChangeImage());
      case _FailureAction.typeManually:
        final manual = await c.createManualRecord(
          timedOut ? OcrStatus.timeout : OcrStatus.error,
        );
        if (!mounted) return;
        await _openResult(
          manual.record,
          saved: manual.saved,
          startTyping: true,
        );
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => PopScope(
        canPop: !c.isProcessing,
        onPopInvokedWithResult: (didPop, _) {
          // Tombol kembali saat memproses = batal dulu.
          if (!didPop) c.cancelProcessing();
        },
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: AppColors.background,
            surfaceTintColor: Colors.transparent,
            titleSpacing: 0,
            title: const Text(
              PreviewStrings.title,
              style: AppTextStyles.screenTitle,
            ),
          ),
          body: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.xs,
                AppSpacing.page,
                AppSpacing.md,
              ),
              child: _PreviewBody(
                controller: c,
                onProcess: () => _process(c),
                onRetake: () =>
                    Navigator.of(context).pop(const ScanFlowRetake()),
                onZoom: () => AppRoutes.openPhoto(context, c.displayedPath),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewBody extends StatelessWidget {
  const _PreviewBody({
    required this.controller,
    required this.onProcess,
    required this.onRetake,
    required this.onZoom,
  });

  final PreviewController controller;
  final VoidCallback onProcess;
  final VoidCallback onRetake;
  final VoidCallback onZoom;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final state = c.preprocessState;
    final blocked = state == PreprocessState.rejected ||
        state == PreprocessState.importFailed;
    final pending = state == PreprocessState.pending;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: PreviewImageCard(
            imagePath: c.displayedPath,
            scanning: c.isProcessing &&
                c.processingStep == ProcessingStep.recognizing,
            busyLabel: pending && !c.isProcessing ? PreviewStrings.tidying : null,
            onZoom: state == PreprocessState.importFailed ? null : onZoom,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (state == PreprocessState.unavailable) ...[
          const TipBanner(
            icon: Icons.hide_image_outlined,
            message: PreviewStrings.unavailable,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (blocked) ...[
          _BlockedNotice(
            title: state == PreprocessState.rejected
                ? PreviewStrings.rejectedTitle
                : PreviewStrings.importFailedTitle,
            body: state == PreprocessState.rejected
                ? PreviewStrings.rejectedBody
                : PreviewStrings.importFailedBody,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (c.isProcessing)
          ProcessingPanel(
            label: c.processingStep == ProcessingStep.recognizing
                ? PreviewStrings.reading
                : PreviewStrings.tidying,
            maxWait: AppScope.of(context).config.ocrTimeout,
            onCancel: c.cancelProcessing,
          )
        else if (!blocked)
          Center(
            child: ViewToggle<PreviewView>(
              options: const {
                PreviewView.hasil: PreviewStrings.hasil,
                PreviewView.asli: PreviewStrings.asli,
              },
              selected: c.view,
              onChanged: c.canToggle ? c.selectView : null,
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: PreviewStrings.retake,
                icon: Icons.refresh_rounded,
                variant: blocked
                    ? AppButtonVariant.primary
                    : AppButtonVariant.secondary,
                onPressed: c.isProcessing ? null : onRetake,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppButton(
                label: PreviewStrings.process,
                trailingIcon: Icons.arrow_forward_rounded,
                onPressed: c.canProcess ? onProcess : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BlockedNotice extends StatelessWidget {
  const _BlockedNotice({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: const [
            BoxShadow(color: AppColors.border, offset: Offset(0, 3)),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: Icon(
                Icons.error_outline_rounded,
                color: AppColors.alertRed,
                size: 26,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTextStyles.itemTitle),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(body, style: AppTextStyles.body.copyWith(fontSize: 14)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
