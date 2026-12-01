import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/bounding_box.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Potongan foto di layar Hasil. Bila [highlight] diisi (baris bertanda
/// yang sedang diketuk), foto digeser agar baris itu terlihat dan diberi
/// kotak oranye sesuai `bbox` dari OCR.
class OcrPhotoPreview extends StatefulWidget {
  const OcrPhotoPreview({
    super.key,
    required this.imagePath,
    required this.height,
    this.highlight,
    this.onExpand,
    this.missing = false,
  });

  static const String missingText =
      'Foto catatan ini sudah tidak ada di HP. Teksnya tetap bisa disunting '
      'dan diekspor.';

  final String imagePath;
  final double height;
  final BoundingBox? highlight;
  final VoidCallback? onExpand;

  /// File foto sudah dipastikan tidak ada (dicek lewat `PhotoStore`).
  final bool missing;

  @override
  State<OcrPhotoPreview> createState() => _OcrPhotoPreviewState();
}

class _OcrPhotoPreviewState extends State<OcrPhotoPreview> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Size? _imageSize;

  /// Gagal memuat foto saat runtime (file dihapus/rusak).
  bool _loadFailed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(OcrPhotoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imagePath != widget.imagePath) {
      _imageSize = null;
      _loadFailed = false;
      _resolve();
    }
  }

  ImageProvider get _provider => FileImage(File(widget.imagePath));

  /// Ukuran asli foto diperlukan untuk memetakan bbox (piksel) ke layar.
  void _resolve() {
    if (widget.missing) return;
    final stream = _provider.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _detach();
    final listener = ImageStreamListener(
      (info, _) {
        if (!mounted) return;
        setState(() {
          _imageSize = Size(
            info.image.width.toDouble(),
            info.image.height.toDouble(),
          );
        });
      },
      onError: (error, stackTrace) {
        if (mounted && !_loadFailed) setState(() => _loadFailed = true);
      },
    );
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _detach() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.missing || _loadFailed) return const _MissingPhotoNotice();
    final expand = widget.onExpand;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: widget.height,
      padding: const EdgeInsets.all(AppSpacing.xs + 2),
      decoration: BoxDecoration(
        color: AppColors.border,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm + 2),
        child: ColoredBox(
          color: AppColors.surface,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LayoutBuilder(
                builder: (context, constraints) =>
                    _buildImage(constraints.biggest),
              ),
              if (expand != null)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Semantics(
                    container: true,
                    button: true,
                    label: 'Lihat foto layar penuh',
                    onTap: expand,
                    excludeSemantics: true,
                    child: SizedBox.square(
                      dimension: AppSpacing.minTap,
                      child: Center(
                        child: Material(
                          color: const Color(0xCC3A3A3A),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: expand,
                            child: const Padding(
                              padding: EdgeInsets.all(7),
                              child: Icon(
                                Icons.open_in_full_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImage(Size box) {
    final image = Image.file(
      File(widget.imagePath),
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      gaplessPlayback: true,
      semanticLabel: 'Foto catatan',
      errorBuilder: (context, error, stackTrace) => const Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: AppColors.iconMuted,
          size: 40,
        ),
      ),
    );
    final size = _imageSize;
    final hl = widget.highlight;
    if (size == null || hl == null || hl.width <= 0 || hl.height <= 0) {
      return image;
    }

    // BoxFit.cover dengan perataan vertikal yang memusatkan bbox.
    final scale = math.max(box.width / size.width, box.height / size.height);
    final drawnW = size.width * scale;
    final drawnH = size.height * scale;
    final centerY = (hl.y + hl.height / 2) * scale;
    final dy = (box.height / 2 - centerY).clamp(box.height - drawnH, 0.0);
    final dx = (box.width - drawnW) / 2;
    final rect = Rect.fromLTWH(
      dx + hl.x * scale,
      dy + hl.y * scale,
      hl.width * scale,
      hl.height * scale,
    ).inflate(3);
    final alignY = drawnH > box.height
        ? (dy / (box.height - drawnH)) * 2 - 1
        : 0.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(
          File(widget.imagePath),
          fit: BoxFit.cover,
          alignment: Alignment(0, alignY),
          gaplessPlayback: true,
          semanticLabel: 'Foto catatan',
          errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
        ),
        Positioned.fromRect(
          rect: rect,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.accentYellow, width: 3),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Pengganti foto yang hilang: ringkas, tidak menghalangi editor.
class _MissingPhotoNotice extends StatelessWidget {
  const _MissingPhotoNotice();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.border,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: const Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.broken_image_outlined,
                color: AppColors.textSecondary,
                size: 28,
              ),
            ),
            SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                OcrPhotoPreview.missingText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
