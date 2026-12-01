import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

enum ToastTone { success, info }

/// Toast gelap di bawah layar ("Teks disalin", "Catatan dihapus", ...).
void showAppToast(
  BuildContext context,
  String message, {
  ToastTone tone = ToastTone.success,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  showToastOn(messenger, message, tone: tone);
}

/// Seperti [showAppToast], untuk dipakai setelah `await` ketika widget
/// pemanggil mungkin sudah tidak ada (mis. item yang baru dihapus).
void showToastOn(
  ScaffoldMessengerState messenger,
  String message, {
  ToastTone tone = ToastTone.success,
}) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.md,
        ),
        content: Row(
          children: [
            Icon(
              tone == ToastTone.success
                  ? Icons.check_circle_rounded
                  : Icons.info_outline_rounded,
              color: tone == ToastTone.success
                  ? AppColors.primary
                  : AppColors.accentYellow,
              size: 22,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(message, style: AppTextStyles.toast)),
          ],
        ),
      ),
    );
}
