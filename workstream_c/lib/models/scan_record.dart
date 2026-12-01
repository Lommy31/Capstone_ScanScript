import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'ocr_result.dart';

/// Satu catatan di Riwayat: hasil OCR + teks yang sudah dikoreksi pengguna.
@immutable
class ScanRecord {
  const ScanRecord({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    required this.ocrResult,
    required this.originalImagePath,
    this.processedImagePath,
    this.editedText,
    this.flaggedLineCount = 0,
  });

  /// Sama dengan `image_id` dari pipeline.
  final String id;
  final DateTime createdAt;
  final DateTime updatedAt;
  final OcrResult ocrResult;
  final String originalImagePath;
  final String? processedImagePath;

  /// `null` = pengguna belum mengedit; pakai `ocrResult.fullText`.
  final String? editedText;

  /// Jumlah baris yang masih perlu dicek (ditentukan saat disimpan oleh
  /// layar Hasil memakai `ConfidenceFlagger`).
  final int flaggedLineCount;

  String get text => editedText ?? ocrResult.fullText;

  /// Baris pertama yang tidak kosong; `null` bila tidak ada teks.
  String? get firstLine {
    for (final line in const LineSplitter().convert(text)) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  /// Foto yang ditampilkan sebagai thumbnail (hasil preprocessing bila ada).
  String get thumbnailPath => processedImagePath ?? originalImagePath;

  ScanRecord copyWith({
    DateTime? updatedAt,
    String? editedText,
    int? flaggedLineCount,
  }) =>
      ScanRecord(
        id: id,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        ocrResult: ocrResult,
        originalImagePath: originalImagePath,
        processedImagePath: processedImagePath,
        editedText: editedText ?? this.editedText,
        flaggedLineCount: flaggedLineCount ?? this.flaggedLineCount,
      );

  // ---- Mapping ke baris database (dipakai repository sqflite) ----

  Map<String, Object?> toRow() => {
        'id': id,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'ocr_json': jsonEncode(ocrResult.toJson()),
        'original_image_path': originalImagePath,
        'processed_image_path': processedImagePath,
        'edited_text': editedText,
        'flagged_count': flaggedLineCount,
      };

  factory ScanRecord.fromRow(Map<String, Object?> row) {
    final id = row['id'];
    final created = row['created_at'];
    final updated = row['updated_at'];
    final ocrJson = row['ocr_json'];
    final original = row['original_image_path'];
    if (id is! String || created is! int || ocrJson is! String) {
      throw const FormatException('Baris riwayat rusak');
    }
    final decoded = jsonDecode(ocrJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('ocr_json rusak');
    }
    final processed = row['processed_image_path'];
    final edited = row['edited_text'];
    final flagged = row['flagged_count'];
    return ScanRecord(
      id: id,
      createdAt: DateTime.fromMillisecondsSinceEpoch(created),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        updated is int ? updated : created,
      ),
      ocrResult: OcrResult.fromJson(decoded),
      originalImagePath: original is String ? original : '',
      processedImagePath: processed is String ? processed : null,
      editedText: edited is String ? edited : null,
      flaggedLineCount: flagged is int ? flagged : 0,
    );
  }
}
