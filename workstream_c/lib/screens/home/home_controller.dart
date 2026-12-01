import 'package:flutter/foundation.dart';

import '../../data/history_repository.dart';
import '../../models/scan_record.dart';

enum RecentStatus { loading, ready, failed }

/// State Beranda: daftar "Terbaru" + penanda catatan yang baru selesai dipindai.
class HomeController extends ChangeNotifier {
  HomeController({required HistoryRepository history, this.limit = 3})
      : _history = history;

  final HistoryRepository _history;
  final int limit;

  RecentStatus _status = RecentStatus.loading;
  List<ScanRecord> _records = const [];
  String? _justScannedId;
  int _loadToken = 0;
  bool _disposed = false;

  RecentStatus get status => _status;
  List<ScanRecord> get records => _records;
  String? get justScannedId => _justScannedId;

  /// Belum pernah ada catatan → tampilan "Belum ada catatan".
  bool get isEmpty => _status == RecentStatus.ready && _records.isEmpty;

  Future<void> load() async {
    final token = ++_loadToken;
    // Saat memuat ulang, data lama tetap tampil (tidak berkedip ke skeleton).
    if (_records.isEmpty) _set(RecentStatus.loading);
    try {
      final result = await _history.recent(limit: limit);
      if (_disposed || token != _loadToken) return;
      _records = List.unmodifiable(result);
      _set(RecentStatus.ready);
    } catch (e) {
      if (_disposed || token != _loadToken) return;
      debugPrint('Gagal memuat catatan terbaru: $e');
      _set(RecentStatus.failed);
    }
  }

  /// Dipanggil setelah alur scan menyimpan catatan baru.
  Future<void> markJustScanned(String id) {
    _justScannedId = id;
    return load();
  }

  /// Penanda "Baru" hilang setelah catatan dibuka.
  void clearJustScanned() {
    if (_justScannedId == null) return;
    _justScannedId = null;
    if (!_disposed) notifyListeners();
  }

  void _set(RecentStatus status) {
    _status = status;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
