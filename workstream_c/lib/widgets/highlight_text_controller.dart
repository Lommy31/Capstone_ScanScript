import 'package:flutter/material.dart';

import '../services/flag_tracker.dart';
import '../theme/app_colors.dart';

/// `TextEditingController` yang menyorot baris bertanda (latar kuning +
/// garis bawah titik-titik) langsung di dalam `TextField`.
class HighlightTextController extends TextEditingController {
  HighlightTextController({super.text, required this.tracker});

  final FlagTracker tracker;

  static const TextStyle flagStyle = TextStyle(
    backgroundColor: AppColors.highlight,
    decoration: TextDecoration.underline,
    decorationStyle: TextDecorationStyle.dotted,
    decorationColor: AppColors.highlightUnderline,
    decorationThickness: 2,
  );

  /// Baris bertanda tempat kursor berada (sedang "diketuk").
  static const TextStyle activeFlagStyle = TextStyle(
    backgroundColor: AppColors.accentYellow,
    decoration: TextDecoration.underline,
    decorationStyle: TextDecorationStyle.solid,
    decorationColor: AppColors.warningText,
    decorationThickness: 2,
  );

  String? _memoText;
  List<FlaggedSpan> _memo = const [];

  /// Baris bertanda yang masih ada di teks saat ini.
  List<FlaggedSpan> get flaggedSpans {
    final current = text;
    if (_memoText != current) {
      _memo = tracker.spansIn(current);
      _memoText = current;
    }
    return _memo;
  }

  /// Baris bertanda yang memuat kursor, bila ada.
  FlaggedSpan? get activeSpan {
    final sel = selection;
    if (!sel.isValid) return null;
    for (final span in flaggedSpans) {
      if (span.contains(sel.baseOffset)) return span;
    }
    return null;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final spans = flaggedSpans;
    // Saat keyboard sedang "menyusun" kata (IME composing), pakai tampilan
    // bawaan agar garis bawah composing tidak bentrok dengan sorotan.
    if (spans.isEmpty || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final active = activeSpan;
    final current = text;
    final children = <TextSpan>[];
    var cursor = 0;
    for (final span in spans) {
      if (span.start < cursor || span.end > current.length) continue;
      if (span.start > cursor) {
        children.add(TextSpan(text: current.substring(cursor, span.start)));
      }
      children.add(
        TextSpan(
          text: current.substring(span.start, span.end),
          style: span == active ? activeFlagStyle : flagStyle,
        ),
      );
      cursor = span.end;
    }
    if (cursor < current.length) {
      children.add(TextSpan(text: current.substring(cursor)));
    }
    return TextSpan(style: style, children: children);
  }
}
