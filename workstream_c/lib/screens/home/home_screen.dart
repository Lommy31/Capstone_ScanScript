import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../models/scan_record.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../../utils/time_label.dart';
import '../../widgets/app_button.dart';
import '../../widgets/mascot.dart';
import '../../widgets/note_list.dart';
import '../../widgets/skeleton_list.dart';
import '../../widgets/tip_banner.dart';
import 'home_controller.dart';

/// Teks UI Beranda (satu tempat, memudahkan revisi copy).
abstract final class HomeStrings {
  static const brand = 'ScanScript';
  static const tip =
      'Arahkan ke satu halaman catatan. Pastikan cahayanya cukup.';
  static const recent = 'Terbaru';
  static const emptyTitle = 'Belum ada catatan';
  static const emptyBody =
      'Foto satu halaman tulisan tangan. Teksnya muncul di sini dan bisa '
      'kamu sunting.';
  static const loadFailed =
      'Catatan terbaru belum bisa dimuat. Kamu tetap bisa memindai.';
  static const retry = 'Coba lagi';
  static const newBadge = NoteStrings.newBadge;
  static const noText = NoteStrings.noText;
  static String flagged(int n) => NoteStrings.flagged(n);
}

/// Tab Beranda. Memindai dimulai dari tombol Pindai di navigasi bawah;
/// pilihan galeri ada di layar kamera.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.onOpenRecord,
  });

  final HomeController controller;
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
              AppSpacing.md,
            ),
            child: Semantics(
              header: true,
              child: const Text(HomeStrings.brand, style: AppTextStyles.brand),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => controller.isEmpty
                  ? const _EmptyHome()
                  : _RecentHome(
                      controller: controller,
                      onOpenRecord: onOpenRecord,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

double _bottomPadding(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + AppSpacing.lg;

class _EmptyHome extends StatelessWidget {
  const _EmptyHome();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        _bottomPadding(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Mascot(mood: MascotMood.ready, size: 200),
                      SizedBox(height: AppSpacing.lg),
                      Text(
                        HomeStrings.emptyTitle,
                        style: AppTextStyles.emptyTitle,
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: AppSpacing.xs),
                      Text(
                        HomeStrings.emptyBody,
                        style: AppTextStyles.body,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentHome extends StatelessWidget {
  const _RecentHome({
    required this.controller,
    required this.onOpenRecord,
  });

  final HomeController controller;
  final ValueChanged<ScanRecord> onOpenRecord;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        _bottomPadding(context),
      ),
      children: [
        const TipBanner(message: HomeStrings.tip),
        const SizedBox(height: AppSpacing.lg),
        Semantics(
          header: true,
          child: const Text(HomeStrings.recent, style: AppTextStyles.section),
        ),
        const SizedBox(height: AppSpacing.sm),
        switch (controller.status) {
          RecentStatus.loading => const SkeletonNoteList(),
          RecentStatus.failed => _LoadFailedCard(onRetry: controller.load),
          RecentStatus.ready => _RecentList(
              records: controller.records,
              justScannedId: controller.justScannedId,
              onOpenRecord: onOpenRecord,
            ),
        },
      ],
    );
  }
}

class _RecentList extends StatelessWidget {
  const _RecentList({
    required this.records,
    required this.justScannedId,
    required this.onOpenRecord,
  });

  final List<ScanRecord> records;
  final String? justScannedId;
  final ValueChanged<ScanRecord> onOpenRecord;

  @override
  Widget build(BuildContext context) {
    final now = AppScope.of(context).clock();
    return NoteListCard(
      children: [
        for (final record in records)
          _buildItem(record, now),
      ],
    );
  }

  Widget _buildItem(ScanRecord record, DateTime now) => NoteListItem.forRecord(
        record,
        key: ValueKey('recent-${record.id}'),
        timeLabel: TimeLabel.relative(record.createdAt, now),
        isNew: record.id == justScannedId,
        onTap: () => onOpenRecord(record),
      );
}

class _LoadFailedCard extends StatelessWidget {
  const _LoadFailedCard({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md + 2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: const [
          BoxShadow(color: AppColors.border, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: const Text(
              HomeStrings.loadFailed,
              style: AppTextStyles.bodyStrong,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: HomeStrings.retry,
            icon: Icons.refresh_rounded,
            variant: AppButtonVariant.secondary,
            size: AppButtonSize.small,
            expand: false,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
