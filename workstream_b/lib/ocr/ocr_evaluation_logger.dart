
import 'dart:convert';
import 'dart:io';

import 'ocr_result.dart';

class OcrEvaluationLogger {
  static Future<File> saveResult({
    required OcrResult result,
    required String directoryPath,
  }) async {
    final directory = Directory(directoryPath);

    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final file = File(
      '${directory.path}/${result.imageId}_${result.engine}.json',
    );

    const encoder = JsonEncoder.withIndent('  ');

    await file.writeAsString(
      encoder.convert(result.toJson()),
    );

    return file;
  }
}
