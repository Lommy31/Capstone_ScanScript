import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'ocr_result.dart';
import '../config/app_config.dart';

class OcrSendResult {
  final bool success;
  final int? statusCode;
  final String message;

  const OcrSendResult({
    required this.success,
    required this.message,
    this.statusCode,
  });
}

class OcrResultSender {
  static const String defaultBaseUrl = AppConfig.resultReceiverBaseUrl;
  static const Duration requestTimeout = Duration(seconds: 8);

  final String baseUrl;
  final http.Client _client;

  OcrResultSender({this.baseUrl = defaultBaseUrl, http.Client? client})
    : _client = client ?? http.Client();

  Future<OcrSendResult> send(OcrResult result) async {
    try {
      final uri = Uri.parse(
        '${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/upload-json',
      );

      final response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(result.toJson()),
          )
          .timeout(requestTimeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return OcrSendResult(
          success: true,
          statusCode: response.statusCode,
          message: 'Hasil OCR berhasil dikirim.',
        );
      }

      return OcrSendResult(
        success: false,
        statusCode: response.statusCode,
        message:
            'Pengiriman gagal. Server mengembalikan HTTP ${response.statusCode}.',
      );
    } on TimeoutException {
      return const OcrSendResult(
        success: false,
        message: 'Pengiriman gagal karena waktu permintaan habis.',
      );
    } on SocketException {
      return const OcrSendResult(
        success: false,
        message: 'Server tidak dapat dijangkau. Periksa koneksi jaringan.',
      );
    } on http.ClientException catch (e) {
      return OcrSendResult(
        success: false,
        message: 'Kesalahan koneksi: ${e.message}',
      );
    } catch (e) {
      return OcrSendResult(
        success: false,
        message: 'Terjadi kesalahan saat mengirim hasil OCR: $e',
      );
    }
  }

  void close() {
    _client.close();
  }
}
