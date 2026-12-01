import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

enum AppTab { beranda, riwayat }

/// Navigasi bawah: Beranda · [Pindai] · Riwayat, dengan tombol kamera
/// bulat yang menonjol di tengah.
class ScanBottomNav extends StatelessWidget {
  const ScanBottomNav({
    super.key,
    required this.current,
    required this.onTabSelected,
    required this.onScan,
  });

  final AppTab current;
  final ValueChanged<AppTab> onTabSelected;
  final VoidCallback? onScan;

  static const double barHeight = 76;
  static const double fabSize = 76;

  /// Seberapa jauh tombol kamera menonjol di atas bar.
  static const double fabOverhang = 30;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    // Tinggi total mencakup bagian tombol kamera yang menonjol, supaya
    // seluruh tombol bisa disentuh. Pakai `Scaffold(extendBody: true)` agar
    // area transparen di atas bar tetap memperlihatkan isi halaman.
    return SizedBox(
      height: barHeight + bottomInset + fabOverhang,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: barHeight + bottomInset,
            child: Container(
              padding: EdgeInsets.only(bottom: bottomInset),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.divider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _NavItem(
                      label: 'Beranda',
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home_rounded,
                      selected: current == AppTab.beranda,
                      onTap: () => onTabSelected(AppTab.beranda),
                    ),
                  ),
                  const Spacer(),
                  Expanded(
                    child: _NavItem(
                      label: 'Riwayat',
                      icon: Icons.history_rounded,
                      selectedIcon: Icons.history_rounded,
                      selected: current == AppTab.riwayat,
                      onTap: () => onTabSelected(AppTab.riwayat),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Center(child: _ScanFab(onPressed: onScan)),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.brandText : AppColors.iconMuted;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 40,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 60,
              height: 32,
              decoration: BoxDecoration(
                color: selected ? AppColors.primarySoft : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Icon(selected ? selectedIcon : icon, color: color, size: 24),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.navLabel.copyWith(
                color: color,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScanFab extends StatelessWidget {
  const _ScanFab({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      enabled: onPressed != null,
      label: 'Pindai',
      onTap: onPressed,
      hint: 'Buka kamera untuk memotret catatan',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: ScanBottomNav.fabSize,
              height: ScanBottomNav.fabSize,
              decoration: BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.surface, width: 4),
                boxShadow: const [
                  BoxShadow(color: AppColors.primaryLip, offset: Offset(0, 4)),
                ],
              ),
              child: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.onPrimary,
                size: 34,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Pindai',
              style: AppTextStyles.navLabel.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
