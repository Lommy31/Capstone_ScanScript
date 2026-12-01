import 'package:flutter/foundation.dart';

import 'bounding_box.dart';

/// Status hasil OCR sesuai kontrak `ok|timeout|error`.
enum OcrStatus {
  ok,
  timeout,
  error;

  /// Nilai tak dikenal dianggap `error` agar UI selalu punya jalur fallback.
  /// `success` diterima sebagai `ok` (sama seperti parser Workstream B).
  static OcrStatus parse(Object? raw) => switch (raw) {
        'ok' || 'success' => OcrStatus.ok,
        'timeout' => OcrStatus.timeout,
        _ => OcrStatus.error,
      };

  String get wireName => name;
}

/// Satu baris hasil OCR (Workstream B).
@immutable
class OcrLine {
  const OcrLine({
    required this.text,
    required this.bbox,
    this.confidence,
    this.lowConfidence = false,
  });

  final String text;

  /// Nullable: tidak semua engine memberi confidence.
  final double? confidence;
  final BoundingBox bbox;

  /// Nilai `low_confidence` dari engine. UI **tidak** memakainya untuk
  /// menandai baris — penandaan dihitung ulang oleh `ConfidenceFlagger`
  /// dengan threshold dari config bersama. Field tetap disimpan agar
  /// round-trip JSON tidak kehilangan data.
  final bool lowConfidence;

  factory OcrLine.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('OcrLine harus berupa objek JSON');
    }
    final text = json['text'];
    final confidence = json['confidence'];
    final low = json['low_confidence'];
    return OcrLine(
      text: text is String ? text : (text?.toString() ?? ''),
      confidence: confidence is num ? confidence.toDouble() : null,
      bbox: BoundingBox.fromJson(json['bbox']),
      lowConfidence: low is bool && low,
    );
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'confidence': confidence,
        'bbox': bbox.toJson(),
        'low_confidence': lowConfidence,
      };
}

/// Output Workstream B (OCR) sesuai kontrak.
@immutable
class OcrResult {
  const OcrResult({
    required this.imageId,
    required this.engine,
    required this.fullText,
    required this.lines,
    required this.processingMs,
    required this.status,
    this.avgConfidence,
  });

  final String imageId;

  /// Kontrak brief: `mlkit|tesseract`. Repo memakai
  /// `PaddleOCR-PP-OCRv5_mobile`, jadi disimpan sebagai string bebas.
  final String engine;
  final String fullText;
  final List<OcrLine> lines;
  final double? avgConfidence;
  final int processingMs;
  final OcrStatus status;

  bool get isOk => status == OcrStatus.ok;

  /// Hasil OK tapi tidak ada teks sama sekali ("Tidak ada teks terdeteksi").
  bool get hasNoText => fullText.trim().isEmpty &&
      lines.every((l) => l.text.trim().isEmpty);

  factory OcrResult.fromJson(Map<String, dynamic> json) {
    final rawLines = json['lines'];
    final avg = json['avg_confidence'];
    final ms = json['processing_ms'];
    final lines = rawLines is List
        ? List<OcrLine>.unmodifiable(rawLines.map(OcrLine.fromJson))
        : const <OcrLine>[];
    final fullText = json['full_text'];
    return OcrResult(
      imageId: json['image_id']?.toString() ?? '',
      engine: json['engine']?.toString() ?? 'unknown',
      fullText: fullText is String
          ? fullText
          : lines.map((l) => l.text).join('\n'),
      lines: lines,
      avgConfidence: avg is num ? avg.toDouble() : null,
      processingMs: ms is num ? ms.toInt() : 0,
      status: OcrStatus.parse(json['status']),
    );
  }

  /// Dipakai saat OCR gagal di sisi app (mis. timeout lokal / exception),
  /// supaya UI tetap menerima objek dengan status yang jelas.
  factory OcrResult.failed({
    required String imageId,
    required OcrStatus status,
    String engine = 'unknown',
    int processingMs = 0,
  }) =>
      OcrResult(
        imageId: imageId,
        engine: engine,
        fullText: '',
        lines: const [],
        processingMs: processingMs,
        status: status,
      );

  Map<String, dynamic> toJson() => {
        'image_id': imageId,
        'engine': engine,
        'full_text': fullText,
        'lines': lines.map((l) => l.toJson()).toList(),
        'avg_confidence': avgConfidence,
        'processing_ms': processingMs,
        'status': status.wireName,
      };
}
