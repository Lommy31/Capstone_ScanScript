import 'package:flutter/material.dart';

/// Palet dari PNG desain (nilai diukur dari mockup, dibulatkan).
abstract final class AppColors {
  // Brand
  static const Color primary = Color(0xFF58CC02);
  static const Color primaryLip = Color(0xFF46A302); // "bibir" bawah tombol 3D
  static const Color brandText = Color(0xFF3B8A00); // judul "ScanScript"
  static const Color primarySoft = Color(0xFFE3F6D2); // pill nav terpilih
  static const Color primaryTint = Color(0xFFEFFAE5); // baris "Baru"
  static const Color onPrimary = Color(0xFF1B3A00); // teks di atas hijau

  // Netral
  static const Color background = Color(0xFFF7F7F7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5E5E5);
  static const Color borderLip = Color(0xFFDADADA);
  static const Color divider = Color(0xFFEDEDED);
  static const Color skeleton = Color(0xFFEFEFEF);
  static const Color textPrimary = Color(0xFF1F1F1F);
  static const Color textSecondary = Color(0xFF5C5C5C);
  static const Color textMuted = Color(0xFF6E6E6E); // kontras ≥4.5 di putih
  static const Color iconMuted = Color(0xFF777777);

  // Peringatan / confidence rendah
  static const Color warningSurface = Color(0xFFFFF3CC);
  static const Color warningText = Color(0xFF5A4300);
  static const Color warningBadge = Color(0xFFFFE8A3);
  static const Color highlight = Color(0xFFFFE9A0);
  static const Color highlightUnderline = Color(0xFFE0A800);

  // Aksen
  static const Color accentYellow = Color(0xFFFFC800);
  static const Color danger = Color(0xFFD13438);
  static const Color dangerLip = Color(0xFFA8262A);
  static const Color alertRed = Color(0xFFE53935);
  static const Color toast = Color(0xFF1F1F1F);
  static const Color scrim = Color(0x80000000);
  static const Color blush = Color(0xFFFFC9C2);
}
