import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'note_list.dart';

/// Placeholder daftar saat memuat. Statis (tanpa animasi berulang) agar
/// ringan dan tidak mengganggu pengguna dengan sensitivitas gerak.
class SkeletonNoteList extends StatelessWidget {
  const SkeletonNoteList({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Memuat catatan',
      liveRegion: true,
      excludeSemantics: true,
      child: NoteListCard(
        children: List.generate(count, (_) => const _SkeletonRow()),
      ),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  Widget _bar(double widthFactor, double height) => FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: AppColors.skeleton,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: NoteThumbnail.width,
            height: NoteThumbnail.height,
            decoration: BoxDecoration(
              color: AppColors.skeleton,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _bar(0.9, 14),
                const SizedBox(height: AppSpacing.xs),
                _bar(0.4, 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
