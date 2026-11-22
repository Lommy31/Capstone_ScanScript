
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
}

class OcrResult {
  final String imageId;
  final String engine;
  final String fullText;
  final List<OcrLine> lines;
  final int processingMs;
  final String status;
  final double? avgConfidence;

  const OcrResult({
    required this.imageId,
    required this.engine,
    required this.fullText,
    required this.lines,
    required this.processingMs,
    required this.status,
    this.avgConfidence,
  });

  Map<String, dynamic> toJson() => {
        'image_id': imageId,
        'engine': engine,
        'full_text': fullText,
        'lines': lines.map((line) => line.toJson()).toList(),
        'processing_ms': processingMs,
        'status': status,
        'avg_confidence': avgConfidence,
      };
}
