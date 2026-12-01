import 'package:flutter/widgets.dart';

abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  /// Padding horizontal halaman.
  static const double page = 22;

  /// Minimal tinggi area sentuh (pedoman aksesibilitas Material: 48dp).
  static const double minTap = 48;

  /// Tinggi tombol utama.
  static const double buttonHeight = 56;

  /// Tebal "bibir" bawah tombol 3D.
  static const double buttonLip = 4;

  static const EdgeInsets pagePadding = EdgeInsets.symmetric(horizontal: page);
}

abstract final class AppRadius {
  static const double sm = 10;
  static const double md = 16;
  static const double lg = 20;
  static const double sheet = 28;
  static const double pill = 999;
}
