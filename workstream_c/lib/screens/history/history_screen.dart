import 'package:flutter/material.dart';

import '../../models/scan_record.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/mascot.dart';
import '../../widgets/note_list.dart';
import '../../widgets/skeleton_list.dart';
import '../../widgets/status_sheet.dart';
import 'history_controller.dart';

/// Teks UI layar Riwayat.
abstract final class HistoryStrings {
  static const title = 'Riwayat';
  static const emptyTitle = 'Riwayat masih kosong';
  static const emptyBody = 'Setiap halaman yang kamu pindai tersimpan di sini.';
  static const failedTitle = 'Riwayat belum bisa dibuka';
  static const failedBody =
      'Ada kendala saat memuat riwayat. Catatanmu tidak hilang.';
  static const retry = 'Coba lagi';
  static const confirmTitle = 'Hapus catatan ini?';
  static const confirmBody =
      'Teks dan fotonya akan dihapus permanen dari HP ini.';
  static const delete = 'Hapus';
  static const cancel = 'Batal';
  static const deleted = 'Catatan dihapus';
  static const deleteFailed = 'Catatan belum bisa dihapus. Coba lagi.';
}

/// Tab Riwayat: semua catatan per tanggal, geser untuk hapus.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    super.key,
    required this.controller,
    required this.onOpenRecord,
  });

  final HistoryController controller;
  final ValueChanged<ScanRecord> onOpenRecord;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.lg,
              AppSpacing.page,
              AppSpacing.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(
                HistoryStrings.title,
                style: AppTextStyles.screenTitle.copyWith(fontSize: 24),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => switch (controller.status) {
                HistoryStatus.loading => ListView(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.page,
                      AppSpacing.xs,
                      AppSpacing.page,
                      _bottomPadding(context),
                    ),
                    children: const [SkeletonNoteList(count: 5)],
                  ),
                HistoryStatus.failed => _CenteredMessage(
                    mood: MascotMood.dizzy,
                    title: HistoryStrings.failedTitle,
                    body: HistoryStrings.failedBody,
                    action: AppButton(
                      label: HistoryStrings.retry,
                      icon: Icons.refresh_rounded,
                      onPressed: controller.load,
                    ),
                  ),
                HistoryStatus.ready when controller.isEmpty =>
                  const _CenteredMessage(
                    mood: MascotMood.waiting,
                    title: HistoryStrings.emptyTitle,
                    body: HistoryStrings.emptyBody,
                  ),
                HistoryStatus.ready => _HistoryList(
                    controller: controller,
                    onOpenRecord: onOpenRecord,
                  ),
              },
            ),
          ),
        ],
      ),
    );
  }
}

double _bottomPadding(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + AppSpacing.lg;

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({
    required this.mood,
    required this.title,
    required this.body,
    this.action,
  });

  final MascotMood mood;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final button = action;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          _bottomPadding(context),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - _bottomPadding(context))
                .clamp(0, double.infinity),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Mascot(mood: mood, size: 170),
              const SizedBox(height: AppSpacing.md),
              Semantics(
                liveRegion: true,
                child: Text(
                  title,
                  style: AppTextStyles.emptyTitle,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(body, style: AppTextStyles.body, textAlign: TextAlign.center),
              if (button != null) ...[
                const SizedBox(height: AppSpacing.lg),
                button,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryList extends StatelessWidget {
  const _HistoryList({required this.controller, required this.onOpenRecord});

  final HistoryController controller;
  final ValueChanged<ScanRecord> onOpenRecord;

  Future<bool> _confirmDelete(BuildContext context) async {
    final ok = await showStatusSheet<bool>(
      context: context,
      mood: MascotMood.confused,
      title: HistoryStrings.confirmTitle,
      message: HistoryStrings.confirmBody,
      actions: const [
        StatusSheetAction(
          label: HistoryStrings.delete,
          value: true,
          icon: Icons.delete_outline_rounded,
          variant: AppButtonVariant.danger,
        ),
        StatusSheetAction(
          label: HistoryStrings.cancel,
          value: false,
          variant: AppButtonVariant.secondary,
        ),
      ],
    );
    return ok ?? false;
  }

  Future<void> _delete(BuildContext context, ScanRecord record) async {
    // Simpan messenger sebelum await: item yang dihapus sudah tidak ada di
    // tree saat hasilnya datang.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await controller.delete(record);
    if (messenger == null) return;
    showToastOn(
      messenger,
      ok ? HistoryStrings.deleted : HistoryStrings.deleteFailed,
      tone: ok ? ToastTone.success : ToastTone.info,
    );
  }

  /// Hapus lewat aksi pembaca layar (tanpa gestur geser).
  Future<void> _deleteWithConfirm(BuildContext context, ScanRecord r) async {
    if (!await _confirmDelete(context)) return;
    if (!context.mounted) return;
    await _delete(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final entries = controller.entries;
    return Scrollbar(
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          _bottomPadding(context),
        ),
        itemCount: entries.length,
        itemBuilder: (_, index) => switch (entries[index]) {
          HistoryHeader(:final label) => Padding(
              padding: EdgeInsets.only(
                top: index == 0 ? AppSpacing.xs : AppSpacing.lg,
                bottom: AppSpacing.xs,
                left: AppSpacing.xxs,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  label,
                  style: AppTextStyles.meta.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          final HistoryItem item => _GroupedTile(
              key: ValueKey('history-tile-${item.record.id}'),
              item: item,
              photoMissing: controller.isPhotoMissing(item.record.id),
              onOpen: () => onOpenRecord(item.record),
              confirmDelete: () => _confirmDelete(context),
              onDeleted: () => _delete(context, item.record),
              onDeleteAction: () => _deleteWithConfirm(context, item.record),
            ),
        },
      ),
    );
  }
}

/// Satu baris di dalam kartu grup, bisa digeser ke kiri untuk hapus.
class _GroupedTile extends StatelessWidget {
  const _GroupedTile({
    super.key,
    required this.item,
    required this.photoMissing,
    required this.onOpen,
    required this.confirmDelete,
    required this.onDeleted,
    required this.onDeleteAction,
  });

  final HistoryItem item;
  final bool photoMissing;
  final VoidCallback onOpen;
  final Future<bool> Function() confirmDelete;
  final VoidCallback onDeleted;
  final VoidCallback onDeleteAction;

  @override
  Widget build(BuildContext context) {
    const r = Radius.circular(AppRadius.lg);
    final radius = BorderRadius.vertical(
      top: item.isFirst ? r : Radius.zero,
      bottom: item.isLast ? r : Radius.zero,
    );
    final record = item.record;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: item.isLast
            ? const [BoxShadow(color: AppColors.border, offset: Offset(0, 3))]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: AppColors.surface,
          child: Column(
            children: [
              if (!item.isFirst)
                const Divider(indent: AppSpacing.md, endIndent: AppSpacing.md),
              Dismissible(
                key: ValueKey('history-dismiss-${record.id}'),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => confirmDelete(),
                onDismissed: (_) => onDeleted(),
                background: const _DeleteBackground(),
                child: Material(
                  color: AppColors.surface,
                  child: NoteListItem.forRecord(
                    record,
                    key: ValueKey('history-${record.id}'),
                    timeLabel: item.time,
                    photoMissing: photoMissing,
                    onTap: onOpen,
                    onDelete: onDeleteAction,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.danger,
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.delete_outline_rounded, color: Colors.white),
              const SizedBox(width: AppSpacing.xs),
              Text(
                HistoryStrings.delete,
                style: AppTextStyles.buttonSmall.copyWith(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
