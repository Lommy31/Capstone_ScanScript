import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Bingkai foto di Preview/Processing, dengan tombol perbesar, indikator
/// "Merapikan foto…" dan garis pindai saat memproses.
class PreviewImageCard extends StatelessWidget {
  const PreviewImageCard({
    super.key,
    required this.imagePath,
    this.onZoom,
    this.scanning = false,
    this.busyLabel,
  });

  final String imagePath;
  final VoidCallback? onZoom;

  /// Tampilkan animasi garis pindai (sedang OCR).
  final bool scanning;

  /// Label kecil di atas foto, mis. "Merapikan foto…".
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final zoom = onZoom;
    final label = busyLabel;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.border,
        borderRadius: BorderRadius.circular(AppRadius.lg + 4),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ColoredBox(
          color: AppColors.surface,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                image: true,
                label: 'Foto catatan',
                child: Image.file(
                  File(imagePath),
                  key: ValueKey(imagePath),
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  errorBuilder: (context, error, stackTrace) => const Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      size: 48,
                      color: AppColors.iconMuted,
                    ),
                  ),
                ),
              ),
              if (scanning) const _ScanLine(),
              if (label != null)
                Positioned(
                  top: AppSpacing.sm,
                  left: 0,
                  right: 0,
                  child: Center(child: _BusyPill(label: label)),
                ),
              if (zoom != null)
                Positioned(
                  right: AppSpacing.xxs,
                  bottom: AppSpacing.xxs,
                  child: _ZoomButton(onPressed: zoom),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BusyPill extends StatelessWidget {
  const _BusyPill({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.toast.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                label,
                style: AppTextStyles.toast.copyWith(fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoomButton extends StatelessWidget {
  const _ZoomButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: 'Perbesar foto',
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: AppSpacing.minTap,
        child: Center(
          child: Material(
            color: const Color(0xCC3A3A3A),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.zoom_in_rounded, color: Colors.white, size: 22),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Garis hijau yang naik-turun di atas foto selama OCR berjalan.
/// Diam (di tengah) bila pengguna mematikan animasi di pengaturan HP.
class _ScanLine extends StatefulWidget {
  const _ScanLine();

  @override
  State<_ScanLine> createState() => _ScanLineState();
}

class _ScanLineState extends State<_ScanLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) => AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final top = (constraints.maxHeight - 4) * _controller.value;
            return Stack(
              children: [
                Positioned(
                  top: top,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.45),
                          blurRadius: 12,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
