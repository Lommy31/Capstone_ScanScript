import 'package:flutter/foundation.dart';

import '../models/bounding_box.dart';
import '../models/ocr_result.dart';
import 'confidence_flagger.dart';

/// Satu baris bertanda di teks yang sedang diedit.
@immutable
class FlaggedSpan {
  const FlaggedSpan({
    required this.start,
    required this.end,
    required this.ocrLineIndex,
  });

  /// Offset karakter (inklusif) di teks editor.
  final int start;

  /// Offset karakter (eksklusif) di teks editor.
  final int end;

  /// Indeks baris di `OcrResult.lines` (untuk bbox di foto).
  final int ocrLineIndex;

  bool contains(int offset) => offset >= start && offset <= end;

  @override
  bool operator ==(Object other) =>
      other is FlaggedSpan &&
      other.start == start &&
      other.end == end &&
      other.ocrLineIndex == ocrLineIndex;

  @override
  int get hashCode => Object.hash(start, end, ocrLineIndex);

  @override
  String toString() => 'FlaggedSpan($start-$end, line $ocrLineIndex)';
}

/// Menentukan baris mana di teks **yang sedang diedit** yang masih perlu
/// dicek.
///
/// Keputusan perilaku saat pengguna mengedit:
/// * Penanda melekat pada **isi baris**, bukan posisi. Baris editor yang
///   isinya (setelah trim) sama persis dengan baris OCR bertanda tetap
///   disorot, di mana pun letaknya sekarang.
/// * Begitu baris bertanda diubah (sekecil apa pun), penanda hilang: baris
///   itu dianggap sudah diperiksa pengguna. Bila editan dikembalikan ke teks
///   semula, penanda muncul lagi (konsisten dan bisa diprediksi).
/// * Baris yang isinya kembar dicocokkan berurutan; satu baris OCR bertanda
///   hanya menandai satu baris editor.
/// * Penentuan baris bertanda tetap lewat [ConfidenceFlagger] (threshold dari
///   config, confidence null tidak ditandai, semua null → mati).
class FlagTracker {
  FlagTracker({required ConfidenceFlagger flagger, required OcrResult ocr})
      : enabled = flagger.isEnabledFor(ocr),
        _lines = ocr.lines,
        _flagged = flagger.flaggedLineIndexes(ocr);

  /// `false` bila engine tidak memberi confidence / hasil bukan `ok`.
  final bool enabled;
  final List<OcrLine> _lines;
  final List<int> _flagged;

  /// Jumlah baris bertanda di hasil OCR asli.
  int get initialCount => _flagged.length;

  BoundingBox? bboxOf(int ocrLineIndex) =>
      (ocrLineIndex >= 0 && ocrLineIndex < _lines.length)
          ? _lines[ocrLineIndex].bbox
          : null;

  /// Baris bertanda yang masih ada di [text], urut menurut posisi.
  List<FlaggedSpan> spansIn(String text) {
    if (!enabled || _flagged.isEmpty || text.isEmpty) return const [];

    // Antrean indeks baris OCR bertanda per isi baris (untuk baris kembar).
    final pending = <String, List<int>>{};
    for (final i in _flagged) {
      final key = _lines[i].text.trim();
      if (key.isEmpty) continue;
      (pending[key] ??= <int>[]).add(i);
    }

    final spans = <FlaggedSpan>[];
    var offset = 0;
    for (final line in text.split('\n')) {
      final key = line.trim();
      final queue = pending[key];
      if (key.isNotEmpty && queue != null && queue.isNotEmpty) {
        final lead = line.length - line.trimLeft().length;
        final start = offset + lead;
        spans.add(
          FlaggedSpan(
            start: start,
            end: start + key.length,
            ocrLineIndex: queue.removeAt(0),
          ),
        );
      }
      offset += line.length + 1; // + '\n'
    }
    return spans;
  }

  int countIn(String text) => spansIn(text).length;
}
