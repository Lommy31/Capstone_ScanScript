import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

enum AppButtonVariant { primary, secondary, danger }

enum AppButtonSize { regular, small }

/// Tombol "3D" bergaya desain: muka berwarna dengan bibir bawah yang turun
/// saat ditekan.
class AppButton extends StatefulWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon,
    this.variant = AppButtonVariant.primary,
    this.size = AppButtonSize.regular,
    this.expand = true,
  });

  final String label;
  final IconData? icon;

  /// Ikon setelah label (mis. panah di tombol "Proses").
  final IconData? trailingIcon;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final AppButtonSize size;

  /// `true` = selebar parent.
  final bool expand;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  ({Color face, Color lip, Color fg, Color? border}) get _palette {
    if (!_enabled) {
      return (
        face: AppColors.border,
        lip: AppColors.borderLip,
        fg: AppColors.iconMuted,
        border: null,
      );
    }
    return switch (widget.variant) {
      AppButtonVariant.primary => (
          face: AppColors.primary,
          lip: AppColors.primaryLip,
          fg: AppColors.onPrimary,
          border: null,
        ),
      AppButtonVariant.secondary => (
          face: AppColors.surface,
          lip: AppColors.borderLip,
          fg: AppColors.textPrimary,
          border: AppColors.border,
        ),
      AppButtonVariant.danger => (
          face: AppColors.danger,
          lip: AppColors.dangerLip,
          fg: Colors.white,
          border: null,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final small = widget.size == AppButtonSize.small;
    final palette = _palette;
    final height = small ? 44.0 : AppSpacing.buttonHeight;
    final lip = small ? 3.0 : AppSpacing.buttonLip;
    final textStyle = (small ? AppTextStyles.buttonSmall : AppTextStyles.button)
        .copyWith(color: palette.fg);
    final offset = _pressed ? lip : 0.0;
    final borderColor = palette.border;

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: small ? 20 : 24, color: palette.fg),
          SizedBox(width: small ? 6 : 10),
        ],
        Flexible(
          child: Text(
            widget.label,
            style: textStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (widget.trailingIcon != null) ...[
          SizedBox(width: small ? 6 : 8),
          Icon(widget.trailingIcon, size: small ? 20 : 24, color: palette.fg),
        ],
      ],
    );

    final button = AnimatedContainer(
      duration: const Duration(milliseconds: 70),
      height: height,
      transform: Matrix4.translationValues(0, offset, 0),
      padding: EdgeInsets.symmetric(horizontal: small ? 16 : AppSpacing.lg),
      decoration: BoxDecoration(
        color: palette.face,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: borderColor == null
            ? null
            : Border.all(color: borderColor, width: 2),
        boxShadow: [
          BoxShadow(color: palette.lip, offset: Offset(0, lip - offset)),
        ],
      ),
      child: content,
    );

    return Semantics(
      container: true,
      button: true,
      enabled: _enabled,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTap),
        child: Padding(
          padding: EdgeInsets.only(bottom: lip),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            onTapDown: _enabled ? (_) => _setPressed(true) : null,
            onTapUp: _enabled ? (_) => _setPressed(false) : null,
            onTapCancel: _enabled ? () => _setPressed(false) : null,
            child: button,
          ),
        ),
      ),
    );
  }
}
