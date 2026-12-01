import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Ekspresi maskot "kertas catatan" di desain.
enum MascotMood {
  /// Senyum + bingkai scan + centang (Beranda kosong).
  ready,

  /// Mata tertutup + jam + zz (izin kamera, timeout).
  sleepy,

  /// Mata X + tanda seru merah (error, gambar gagal dibuka).
  dizzy,

  /// Mata menyipit + tanda tanya (konfirmasi, teks kosong).
  confused,

  /// Mata terbuka + jam + tanda tanya (riwayat kosong).
  waiting,
}

/// Ilustrasi dekoratif, digambar dengan [CustomPainter] supaya tidak perlu
/// aset gambar. Disembunyikan dari pembaca layar.
class Mascot extends StatelessWidget {
  const Mascot({super.key, required this.mood, this.size = 160});

  final MascotMood mood;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _MascotPainter(mood)),
      ),
    );
  }
}

class _MascotPainter extends CustomPainter {
  _MascotPainter(this.mood);

  final MascotMood mood;

  static const _ink = Color(0xFF2B2B2B);
  static const _paperEdge = Color(0xFFE6E6E6);
  static const _dots = Color(0xFFD5D5D5);
  static const _ground = Color(0xFFEAEAEA);

  @override
  void paint(Canvas canvas, Size size) {
    // Semua koordinat dalam kanvas 160×160 lalu diskalakan.
    final s = size.width / 160;
    canvas.save();
    canvas.scale(s);

    _paintGround(canvas);
    if (mood == MascotMood.ready) _paintScanFrame(canvas);

    canvas.save();
    canvas.translate(82, 80);
    canvas.rotate(-6 * math.pi / 180);
    canvas.translate(-82, -80);
    _paintPaper(canvas);
    _paintFace(canvas);
    _paintScribbles(canvas);
    canvas.restore();

    _paintBadges(canvas);
    canvas.restore();
  }

  void _paintGround(Canvas canvas) {
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(82, 148), width: 96, height: 10),
      Paint()..color = _ground,
    );
  }

  void _paintScanFrame(Canvas canvas) {
    final p = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    const l = 18.0;
    const left = 22.0, top = 14.0, right = 142.0, bottom = 138.0;
    void corner(Offset o, double dx, double dy) {
      canvas.drawLine(o, o.translate(dx, 0), p);
      canvas.drawLine(o, o.translate(0, dy), p);
    }

    corner(const Offset(left, top), l, l);
    corner(const Offset(right, top), -l, l);
    corner(const Offset(left, bottom), l, -l);
    corner(const Offset(right, bottom), -l, -l);
  }

  void _paintPaper(Canvas canvas) {
    final rect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(42, 24, 82, 112),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      rect.shift(const Offset(3, 5)),
      Paint()..color = const Color(0x14000000),
    );
    canvas.drawRRect(rect, Paint()..color = Colors.white);
    canvas.drawRRect(
      rect,
      Paint()
        ..color = _paperEdge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final dot = Paint()..color = _dots;
    for (var y = 40.0; y <= 124; y += 14) {
      canvas.drawCircle(Offset(52, y), 2.6, dot);
    }
  }

  Paint get _stroke => Paint()
    ..color = _ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.4
    ..strokeCap = StrokeCap.round;

  void _paintFace(Canvas canvas) {
    const le = Offset(72, 62);
    const re = Offset(98, 60);
    final fill = Paint()..color = _ink;
    final blush = Paint()..color = AppColors.blush;

    if (mood != MascotMood.dizzy) {
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(64, 74), width: 10, height: 6),
        blush,
      );
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(108, 72), width: 10, height: 6),
        blush,
      );
    }

    switch (mood) {
      case MascotMood.ready:
      case MascotMood.waiting:
        for (final e in [le, re]) {
          canvas.drawCircle(e, 5.5, fill);
          canvas.drawCircle(e.translate(1.6, -1.8), 1.8, Paint()..color = Colors.white);
        }
        if (mood == MascotMood.ready) {
          canvas.drawArc(
            Rect.fromCenter(center: const Offset(85, 70), width: 20, height: 14),
            0.2,
            math.pi - 0.4,
            false,
            _stroke,
          );
        } else {
          canvas.drawLine(const Offset(66, 51), const Offset(76, 49), _stroke);
          canvas.drawLine(const Offset(93, 47), const Offset(103, 50), _stroke);
          canvas.drawCircle(const Offset(86, 76), 3.5, fill);
        }
      case MascotMood.sleepy:
        for (final e in [le, re]) {
          canvas.drawArc(
            Rect.fromCenter(center: e, width: 12, height: 8),
            0.15,
            math.pi - 0.3,
            false,
            _stroke,
          );
        }
        canvas.drawCircle(const Offset(86, 74), 3, fill);
      case MascotMood.dizzy:
        for (final e in [le, re]) {
          canvas.drawLine(e.translate(-5, -5), e.translate(5, 5), _stroke);
          canvas.drawLine(e.translate(5, -5), e.translate(-5, 5), _stroke);
        }
        _wave(canvas, const Offset(74, 76), 22, 2.5, 2);
      case MascotMood.confused:
        canvas.drawLine(le.translate(-6, -3), le.translate(6, 1), _stroke);
        canvas.drawLine(le.translate(-5, 4), le.translate(5, 4), _stroke);
        canvas.drawLine(re.translate(-6, 1), re.translate(6, -3), _stroke);
        canvas.drawLine(re.translate(-5, 4), re.translate(5, 4), _stroke);
        _wave(canvas, const Offset(76, 78), 18, 2, 2);
    }
  }

  void _wave(Canvas canvas, Offset start, double width, double amp, int waves) {
    final path = Path()..moveTo(start.dx, start.dy);
    const steps = 24;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      path.lineTo(
        start.dx + width * t,
        start.dy + math.sin(t * waves * 2 * math.pi) * amp,
      );
    }
    canvas.drawPath(path, _stroke..strokeWidth = 2.8);
  }

  void _paintScribbles(Canvas canvas) {
    if (mood == MascotMood.waiting) {
      final dot = Paint()..color = _dots;
      for (var row = 0; row < 3; row++) {
        for (var i = 0; i < 6; i++) {
          canvas.drawCircle(Offset(64 + i * 8.0, 96 + row * 12.0), 1.8, dot);
        }
      }
      return;
    }
    _wave(canvas, const Offset(62, 96), 40, 2.6, 3);
    _wave(canvas, const Offset(62, 108), 34, 2.6, 3);
    if (mood == MascotMood.ready) {
      _wave(canvas, const Offset(62, 120), 26, 2.6, 2);
      canvas.drawLine(
        const Offset(60, 128),
        const Offset(104, 124),
        Paint()
          ..color = AppColors.primary
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _paintBadges(Canvas canvas) {
    switch (mood) {
      case MascotMood.ready:
        _sparkle(canvas, const Offset(18, 76), 9, AppColors.accentYellow);
        _sparkle(canvas, const Offset(148, 100), 7, AppColors.primary);
        _circleBadge(canvas, const Offset(120, 22), 14, AppColors.primary);
        canvas.drawPath(
          Path()
            ..moveTo(113, 22)
            ..lineTo(118, 27)
            ..lineTo(127, 16),
          _stroke
            ..strokeWidth = 3.6
            ..color = _ink,
        );
      case MascotMood.sleepy:
        _clock(canvas, const Offset(116, 26));
        _glyph(canvas, 'z', const Offset(134, 40), 11);
        _glyph(canvas, 'z', const Offset(128, 50), 9);
      case MascotMood.dizzy:
        _sparkle(canvas, const Offset(28, 46), 8, AppColors.accentYellow);
        _circleBadge(canvas, const Offset(122, 28), 13, AppColors.alertRed);
        _glyph(canvas, '!', const Offset(122, 28), 18, color: Colors.white);
      case MascotMood.confused:
        _circleBadge(canvas, const Offset(118, 26), 11, AppColors.accentYellow);
        _glyph(canvas, '?', const Offset(118, 26), 15);
      case MascotMood.waiting:
        _clock(canvas, const Offset(120, 24));
        _glyph(canvas, '?', const Offset(26, 50), 22, color: AppColors.primary);
        _sparkle(canvas, const Offset(146, 92), 7, AppColors.primary);
    }
  }

  void _circleBadge(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawCircle(c, r + 2.5, Paint()..color = Colors.white);
    canvas.drawCircle(c, r, Paint()..color = color);
  }

  void _clock(Canvas canvas, Offset c) {
    _circleBadge(canvas, c, 13, AppColors.accentYellow);
    final p = _stroke..strokeWidth = 2.4;
    canvas.drawCircle(c, 7.5, p);
    canvas.drawLine(c, c.translate(0, -4.5), p);
    canvas.drawLine(c, c.translate(3.5, 1.5), p);
  }

  void _sparkle(Canvas canvas, Offset c, double r, Color color) {
    final inner = r * 0.28;
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + inner, c.dy - inner)
      ..lineTo(c.dx + r, c.dy)
      ..lineTo(c.dx + inner, c.dy + inner)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - inner, c.dy + inner)
      ..lineTo(c.dx - r, c.dy)
      ..lineTo(c.dx - inner, c.dy - inner)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _glyph(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize, {
    Color color = _ink,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          color: color,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_MascotPainter oldDelegate) => oldDelegate.mood != mood;
}
