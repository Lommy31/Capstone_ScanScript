import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/bounding_box.dart';
import 'scan_pipeline.dart';

/// Metadata dari header HTTP server preprocessing (Workstream A).
///
/// Server A **tidak** mengembalikan JSON kontrak; ia mengirim byte PNG dengan
/// header `X-Image-Id`, `X-Preprocessing-Ms`, `X-Crop-Box` (string
/// `"x,y,w,h"`), `X-Skew-Angle-Deg`, `X-Timestamp`, dst.
class PreprocessHeaders {
  const PreprocessHeaders({
    required this.imageId,
    required this.preprocessingMs,
    required this.cropBox,
    required this.skewAngleDeg,
    required this.timestamp,
    this.method,
    this.originalWidth,
    this.originalHeight,
  });

  final String? imageId;
  final int preprocessingMs;
  final BoundingBox cropBox;
  final double skewAngleDeg;
  final DateTime? timestamp;
  final String? method;
  final int? originalWidth;
  final int? originalHeight;

  /// [headers] dari package `http` sudah ber-key huruf kecil; tetap
  /// dinormalisasi agar aman dipakai dengan sumber lain.
  factory PreprocessHeaders.parse(Map<String, String> headers) {
    final h = {
      for (final e in headers.entries) e.key.toLowerCase(): e.value.trim(),
    };
    final width = int.tryParse(h['x-original-width'] ?? '');
    final height = int.tryParse(h['x-original-height'] ?? '');
    final crop = BoundingBox.tryParseCsv(h['x-crop-box']) ??
        (width != null && height != null
            ? BoundingBox(x: 0, y: 0, width: width, height: height)
            : BoundingBox.zero);
    final id = h['x-image-id'];
    return PreprocessHeaders(
      imageId: (id == null || id.isEmpty) ? null : id,
      preprocessingMs: int.tryParse(h['x-preprocessing-ms'] ?? '') ?? 0,
      cropBox: crop,
      skewAngleDeg: double.tryParse(h['x-skew-angle-deg'] ?? '') ?? 0,
      timestamp: DateTime.tryParse(h['x-timestamp'] ?? ''),
      method: h['x-method'],
      originalWidth: width,
      originalHeight: height,
    );
  }
}

class PreprocessResponse {
  const PreprocessResponse({required this.imageBytes, required this.headers});
  final Uint8List imageBytes;
  final PreprocessHeaders headers;
}

/// Klien HTTP untuk `POST /preprocess/auto` server A.
///
/// Ditulis di C (bukan memakai `PreprocessingClient` milik B) karena klien B
/// memakai alamat hardcode, tidak meneruskan `image_id`, dan membuang
/// header `X-Timestamp`.
class PreprocessingApi {
  PreprocessingApi({
    required this.baseUrl,
    required this.timeout,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final Duration timeout;
  final http.Client _client;

  Future<PreprocessResponse> preprocessAuto({
    required Uint8List imageBytes,
    required String imageId,
  }) async {
    final uri = Uri.parse('$baseUrl/preprocess/auto')
        .replace(queryParameters: {'image_id': imageId});
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/octet-stream'},
            body: imageBytes,
          )
          .timeout(timeout);
    } on TimeoutException catch (e) {
      throw ScanPipelineException(
        'Server preprocessing tidak menjawab',
        kind: ScanFailureKind.timeout,
        cause: e,
      );
    } on SocketException catch (e) {
      throw ScanPipelineException(
        'Server preprocessing tidak terjangkau',
        kind: ScanFailureKind.unreachable,
        cause: e,
      );
    } on http.ClientException catch (e) {
      throw ScanPipelineException(
        'Server preprocessing tidak terjangkau',
        kind: ScanFailureKind.unreachable,
        cause: e,
      );
    }

    final status = response.statusCode;
    if (status >= 400 && status < 500) {
      // 400 invalid_image / incomplete_body, 413 terlalu besar, 415 tipe.
      throw ScanPipelineException(
        'Foto ditolak server preprocessing ($status)',
        kind: ScanFailureKind.rejected,
        cause: response.body,
      );
    }
    if (status != 200 || response.bodyBytes.isEmpty) {
      throw ScanPipelineException(
        'Server preprocessing bermasalah ($status)',
        kind: ScanFailureKind.unavailable,
        cause: response.body,
      );
    }
    return PreprocessResponse(
      imageBytes: response.bodyBytes,
      headers: PreprocessHeaders.parse(response.headers),
    );
  }

  void close() => _client.close();
}
