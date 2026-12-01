import 'package:flutter/foundation.dart';

/// Saluran kecil agar layar di luar `AppShell` (mis. Hasil → "Scan ulang")
/// bisa meminta shell membuka kamera, tanpa layar itu tahu soal shell.
class ScanRequests extends ChangeNotifier {
  int _cameraRequests = 0;

  /// Bertambah setiap ada permintaan; shell membandingkan dengan nilai
  /// terakhir yang sudah dilayani.
  int get cameraRequests => _cameraRequests;

  void requestCamera() {
    _cameraRequests++;
    notifyListeners();
  }
}
