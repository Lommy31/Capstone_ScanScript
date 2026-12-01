import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Panel status saat OCR berjalan: label langkah, bilah kemajuan
/// (perkiraan berbasis waktu), catatan "bisa sampai N menit", dan "Batal".
class ProcessingPanel extends StatefulWidget {
  const ProcessingPanel({
    super.key,
    required this.label,
    required this.maxWait,
    required this.onCancel,
    this.longWaitAfter = const Duration(seconds: 5),
  });

  final String label;

  /// Batas tunggu maksimum (untuk teks "Bisa sampai 2 menit").
  final Duration maxWait;
  final VoidCallback onCancel;

  /// Kapan catatan "bisa lama" mulai ditampilkan.
  final Duration longWaitAfter;

  static String longWaitText(Duration maxWait) {
    final minutes = maxWait.inMinutes;
    final span = minutes >= 1 ? '$minutes menit' : '${maxWait.inSeconds} detik';
    return 'Tulisan yang panjang bisa butuh sampai $span. '
        'Kamu boleh menunggu atau batal.';
  }

  @override
  State<ProcessingPanel> createState() => _ProcessingPanelState();
}

class _ProcessingPanelState extends State<ProcessingPanel> {
  late final Timer _ticker;
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _elapsed += const Duration(seconds: 1));
      }
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  /// Kemajuan perkiraan: cepat di awal, melambat, tidak pernah 100%.
  double get _progress {
    final t = _elapsed.inMilliseconds / 1000;
    final tau = math.max(widget.maxWait.inSeconds / 5, 1);
    return (0.06 + 0.86 * (1 - math.exp(-t / tau))).clamp(0.0, 0.92);
  }

  @override
  Widget build(BuildContext context) {
    final showLongWait = _elapsed >= widget.longWaitAfter;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            widget.label,
            style: AppTextStyles.bodyStrong.copyWith(fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: LinearProgressIndicator(
            value: _progress,
            minHeight: 8,
            color: AppColors.primary,
            backgroundColor: AppColors.border,
            semanticsLabel: widget.label,
          ),
        ),
        if (showLongWait) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            ProcessingPanel.longWaitText(widget.maxWait),
            style: AppTextStyles.meta,
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: AppSpacing.xxs),
        TextButton(
          onPressed: widget.onCancel,
          style: TextButton.styleFrom(
            minimumSize: const Size(88, AppSpacing.minTap),
            foregroundColor: AppColors.textSecondary,
          ),
          child: Text(
            'Batal',
            style: AppTextStyles.buttonSmall.copyWith(
              color: AppColors.textSecondary,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ],
    );
  }
}
