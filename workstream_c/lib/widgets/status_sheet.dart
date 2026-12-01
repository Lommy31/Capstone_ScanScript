import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'app_button.dart';
import 'mascot.dart';

/// Satu tombol aksi di [StatusSheet]. [value] dikembalikan oleh
/// [showStatusSheet] saat tombol ditekan.
class StatusSheetAction<T> {
  const StatusSheetAction({
    required this.label,
    required this.value,
    this.icon,
    this.variant = AppButtonVariant.primary,
  });

  final String label;
  final T value;
  final IconData? icon;
  final AppButtonVariant variant;
}

/// Bottom sheet berilustrasi untuk error/izin/konfirmasi (pola yang sama di
/// Beranda, Preview, Hasil, Riwayat).
class StatusSheet<T> extends StatelessWidget {
  const StatusSheet({
    super.key,
    required this.mood,
    required this.title,
    required this.message,
    required this.actions,
  });

  final MascotMood mood;
  final String title;
  final String message;
  final List<StatusSheetAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.sm,
          AppSpacing.page,
          AppSpacing.md + (bottomInset == 0 ? AppSpacing.xs : 0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.topCenter,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Mascot(mood: mood, size: 140),
                  ],
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 4,
                  child: _CloseButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              header: true,
              child: Text(
                title,
                style: AppTextStyles.emptyTitle,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              message,
              style: AppTextStyles.body,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            for (final (i, action) in actions.indexed) ...[
              if (i > 0) const SizedBox(height: AppSpacing.xs),
              AppButton(
                label: action.label,
                icon: action.icon,
                variant: action.variant,
                onPressed: () => Navigator.of(context).pop(action.value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: 'Tutup',
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: AppSpacing.minTap,
        child: Material(
          color: AppColors.background,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: const Icon(
              Icons.close_rounded,
              color: AppColors.textPrimary,
              size: 24,
            ),
          ),
        ),
      ),
    );
  }
}

/// Menampilkan [StatusSheet]. Mengembalikan `value` aksi yang dipilih, atau
/// `null` bila ditutup (tombol X / geser / ketuk di luar).
Future<T?> showStatusSheet<T>({
  required BuildContext context,
  required MascotMood mood,
  required String title,
  required String message,
  required List<StatusSheetAction<T>> actions,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => StatusSheet<T>(
      mood: mood,
      title: title,
      message: message,
      actions: actions,
    ),
  );
}
