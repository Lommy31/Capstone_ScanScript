import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../models/scan_record.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Teks bersama untuk item catatan (Beranda & Riwayat).
abstract final class NoteStrings {
  static const newBadge = 'Baru';
  static const noText = '(tidak ada teks)';
  static String flagged(int n) => '$n baris perlu dicek';
  static const delete = 'Hapus';
  static const photoMissing = 'foto tidak ditemukan';
}

/// Kartu putih membulat yang membungkus daftar catatan dengan pemisah.
class NoteListCard extends StatelessWidget {
  const NoteListCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: const [
          BoxShadow(color: AppColors.border, offset: Offset(0, 3)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0)
                const Divider(indent: AppSpacing.md, endIndent: AppSpacing.md),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

enum NoteBadgeTone { warning, fresh }

class NoteBadge extends StatelessWidget {
  const NoteBadge({super.key, required this.label, required this.tone});

  final String label;
  final NoteBadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final fresh = tone == NoteBadgeTone.fresh;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: fresh ? AppColors.primary : AppColors.warningBadge,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.badge.copyWith(
          color: fresh ? AppColors.onPrimary : AppColors.warningText,
        ),
      ),
    );
  }
}

/// Thumbnail catatan. Bila foto tidak ada/terhapus, tampil placeholder
/// kertas bergaris (atau ikon gambar rusak bila file hilang).
class NoteThumbnail extends StatelessWidget {
  const NoteThumbnail({super.key, this.imagePath, this.missing = false});

  final String? imagePath;

  /// File foto sudah dipastikan tidak ada → langsung ikon, tanpa mencoba
  /// membaca file.
  final bool missing;

  static const double width = 48;
  static const double height = 60;

  @override
  Widget build(BuildContext context) {
    final path = imagePath;
    final Widget child;
    if (missing) {
      child = const _MissingImage();
    } else if (path == null || path.isEmpty) {
      child = const _LinedPaper();
    } else {
      child = Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 144,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => const _MissingImage(),
      );
    }
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: AppColors.border, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class _LinedPaper extends StatelessWidget {
  const _LinedPaper();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: List.generate(
          6,
          (_) => const Divider(height: 1, color: AppColors.divider),
        ),
      ),
    );
  }
}

class _MissingImage extends StatelessWidget {
  const _MissingImage();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.background,
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          size: 22,
          color: AppColors.iconMuted,
        ),
      ),
    );
  }
}

/// Satu baris catatan: thumbnail, judul (baris pertama), badge, waktu.
class NoteListItem extends StatelessWidget {
  const NoteListItem({
    super.key,
    required this.title,
    required this.timeLabel,
    required this.onTap,
    this.imagePath,
    this.badge,
    this.highlighted = false,
    this.titleIsPlaceholder = false,
    this.photoMissing = false,
    this.onDelete,
  });

  /// Item untuk satu [ScanRecord] — dipakai Beranda **dan** Riwayat agar
  /// judul, badge, dan thumbnail selalu konsisten.
  ///
  /// * Judul = baris pertama teks editan (bila ada) atau teks OCR.
  /// * Badge "Baru" bila [isNew], selain itu "N baris perlu dicek" dari
  ///   `flagged_count`.
  factory NoteListItem.forRecord(
    ScanRecord record, {
    Key? key,
    required String timeLabel,
    required VoidCallback onTap,
    bool isNew = false,
    bool photoMissing = false,
    VoidCallback? onDelete,
  }) {
    final firstLine = record.firstLine;
    final NoteBadge? badge;
    if (isNew) {
      badge = const NoteBadge(
        label: NoteStrings.newBadge,
        tone: NoteBadgeTone.fresh,
      );
    } else if (record.flaggedLineCount > 0) {
      badge = NoteBadge(
        label: NoteStrings.flagged(record.flaggedLineCount),
        tone: NoteBadgeTone.warning,
      );
    } else {
      badge = null;
    }
    final thumb = record.thumbnailPath;
    return NoteListItem(
      key: key,
      title: firstLine ?? NoteStrings.noText,
      titleIsPlaceholder: firstLine == null,
      timeLabel: timeLabel,
      imagePath: thumb.isEmpty ? null : thumb,
      badge: badge,
      highlighted: isNew,
      photoMissing: photoMissing,
      onTap: onTap,
      onDelete: onDelete,
    );
  }

  final String title;
  final String timeLabel;
  final String? imagePath;
  final NoteBadge? badge;
  final bool highlighted;

  /// Judul berupa teks pengganti seperti "(tidak ada teks)" → miring.
  final bool titleIsPlaceholder;
  final VoidCallback onTap;

  /// Foto catatan sudah tidak ada di HP.
  final bool photoMissing;

  /// Aksi hapus untuk pembaca layar (alternatif gestur geser).
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final badgeWidget = badge;
    final semantic = [
      title,
      if (badgeWidget != null) badgeWidget.label,
      timeLabel,
      if (photoMissing) NoteStrings.photoMissing,
    ].join(', ');
    final delete = onDelete;

    return Semantics(
      container: true,
      button: true,
      label: semantic,
      onTap: onTap,
      hint: 'Buka hasil',
      customSemanticsActions: delete == null
          ? null
          : {CustomSemanticsAction(label: NoteStrings.delete): delete},
      excludeSemantics: true,
      child: Material(
        color: highlighted ? AppColors.primaryTint : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 84),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  NoteThumbnail(imagePath: imagePath, missing: photoMissing),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleIsPlaceholder
                              ? AppTextStyles.itemTitle.copyWith(
                                  fontStyle: FontStyle.italic,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                )
                              : AppTextStyles.itemTitle,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (badgeWidget != null) badgeWidget,
                            Text(timeLabel, style: AppTextStyles.meta),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.iconMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
