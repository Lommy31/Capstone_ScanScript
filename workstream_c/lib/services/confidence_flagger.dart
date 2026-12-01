import '../config/app_config.dart';
import '../models/ocr_result.dart';

/// Menentukan baris mana yang perlu dicek pengguna.
///
/// Aturan:
/// * Threshold diambil dari [AppConfig.lowConfidenceThreshold] — tidak ada
///   angka threshold di kode UI.
/// * Baris dengan `confidence == null` tidak pernah ditandai.
/// * Bila **tidak ada satu pun** baris yang punya confidence (engine tidak
///   memberi confidence), penandaan dimatikan: [isEnabledFor] = `false`.
/// * Hasil berstatus selain `ok` tidak ditandai (UI menampilkan fallback).
/// * Baris kosong (whitespace) tidak ditandai.
class ConfidenceFlagger {
  const ConfidenceFlagger(this.config);

  final AppConfig config;

  double get threshold => config.lowConfidenceThreshold;

  bool isEnabledFor(OcrResult result) =>
      result.isOk && result.lines.any((l) => l.confidence != null);

  bool isLineFlagged(OcrLine line) {
    final confidence = line.confidence;
    if (confidence == null) return false;
    if (line.text.trim().isEmpty) return false;
    return confidence < threshold;
  }

  /// Indeks baris yang ditandai, urut naik.
  List<int> flaggedLineIndexes(OcrResult result) {
    if (!isEnabledFor(result)) return const [];
    return [
      for (var i = 0; i < result.lines.length; i++)
        if (isLineFlagged(result.lines[i])) i,
    ];
  }

  int countFlagged(OcrResult result) => flaggedLineIndexes(result).length;
}
