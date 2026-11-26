
class OcrLine {
  final String text;
  final Map<String, int> bbox;
  final double? confidence;
  final bool lowConfidence;

  const OcrLine({
    required this.text,
    required this.bbox,
    this.confidence,
    this.lowConfidence = false,
  });

  Map<String, dynamic> toJson() => {
        'text': text,
        'bbox': bbox,
        'confidence': confidence,
        'low_confidence': lowConfidence,
      };

  factory OcrLine.fromJson(Map<String, dynamic> json) {
    final rawBbox = json['bbox'];
    final bbox = <String, int>{};

    if (rawBbox is Map) {
      rawBbox.forEach((key, value) {
        if (value is num) {
          bbox[key.toString()] = value.toInt();
        }
      });
    }

    return OcrLine(
      text: json['text']?.toString() ?? '',
      bbox: bbox,
      confidence: (json['confidence'] as num?)?.toDouble(),
      lowConfidence: json['low_confidence'] as bool? ?? false,
    );
  }
}

class OcrResult {
  final String imageId;
  final String engine;
  final String fullText;
  final List<OcrLine> lines;
  final int processingMs;
  final String status;
  final double? avgConfidence;
  final String? errorReason;

  const OcrResult({
    required this.imageId,
    required this.engine,
    required this.fullText,
    required this.lines,
    required this.processingMs,
    required this.status,
    this.avgConfidence,
    this.errorReason,
  });

  Map<String, dynamic> toJson() => {
        'image_id': imageId,
        'engine': engine,
        'full_text': fullText,
        'lines': lines.map((line) => line.toJson()).toList(),
        'processing_ms': processingMs,
        'status': status,
        'avg_confidence': avgConfidence,
        'error_reason': errorReason,
      };

  factory OcrResult.fromJson(Map<String, dynamic> json) {
    final rawLines = json['lines'];

    return OcrResult(
      imageId: json['image_id']?.toString() ?? '',
      engine: json['engine']?.toString() ?? '',
      fullText: json['full_text']?.toString() ?? '',
      lines: rawLines is List
          ? rawLines
              .whereType<Map>()
              .map(
                (line) => OcrLine.fromJson(
                  Map<String, dynamic>.from(line),
                ),
              )
              .toList()
          : [],
      processingMs: (json['processing_ms'] as num?)?.toInt() ?? 0,
      status: json['status']?.toString() ?? 'error',
      avgConfidence: (json['avg_confidence'] as num?)?.toDouble(),
      errorReason: json['error_reason']?.toString(),
    );
  }
}
