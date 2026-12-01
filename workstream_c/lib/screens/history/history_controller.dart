import 'package:flutter/foundation.dart';

import '../../data/history_repository.dart';
import '../../models/scan_record.dart';
import '../../services/photo_store.dart';
import '../../utils/day_grouping.dart';

enum HistoryStatus { loading, ready, failed }

/// Isi daftar Riwayat yang sudah "diratakan" untuk `ListView.builder`.
sealed class HistoryEntry {
  const HistoryEntry();
}

class HistoryHeader extends HistoryEntry {
  const HistoryHeader(this.label);
  final String label;
}

class HistoryItem extends HistoryEntry {
  const HistoryItem({
    required this.record,
    required this.time,
    required this.isFirst,
    required this.isLast,
  });
  final ScanRecord record;
  final String time;

  /// Posisi dalam kartu grup (untuk sudut membulat & pemisah).
  final bool isFirst;
  final bool isLast;
}

/// State layar Riwayat: memuat, mengelompokkan, cek foto hilang, hapus.
class HistoryController extends ChangeNotifier {
  HistoryController({
    required HistoryRepository history,
    required PhotoStore photoStore,
    required DateTime Function() clock,
    this.utcOffset,
  })  : _history = history,
        _photoStore = photoStore,
        _clock = clock;

  final HistoryRepository _history;
  final PhotoStore _photoStore;
  final DateTime Function() _clock;

  /// Lihat [DayGrouping.utcOffset]; `null` = zona waktu HP.
  final Duration? utcOffset;

  HistoryStatus _status = HistoryStatus.loading;
  List<ScanRecord> _records = const [];
  List<HistoryEntry> _entries = const [];
  Set<String> _missingPhotos = const {};
  int _loadToken = 0;
  bool _loadedOnce = false;
  bool _disposed = false;

  HistoryStatus get status => _status;
  List<ScanRecord> get records => _records;
  List<HistoryEntry> get entries => _entries;
  bool get isEmpty => _status == HistoryStatus.ready && _records.isEmpty;
  bool get loadedOnce => _loadedOnce;

  /// Catatan yang file fotonya sudah tidak ada.
  bool isPhotoMissing(String recordId) => _missingPhotos.contains(recordId);

  Future<void> load() async {
    final token = ++_loadToken;
    // Muat ulang tanpa berkedip ke skeleton bila data lama sudah ada.
    if (_records.isEmpty) {
      _status = HistoryStatus.loading;
      _notify();
    }
    final List<ScanRecord> result;
    try {
      result = await _history.all();
    } catch (e) {
      if (_disposed || token != _loadToken) return;
      debugPrint('Gagal memuat riwayat: $e');
      _status = HistoryStatus.failed;
      _notify();
      return;
    }
    if (_disposed || token != _loadToken) return;
    _loadedOnce = true;
    _setRecords(result);
    _status = HistoryStatus.ready;
    _notify();
    await _checkPhotos(token);
  }

  /// Cek foto hilang di latar; daftar sudah tampil lebih dulu.
  Future<void> _checkPhotos(int token) async {
    final missing = <String>{};
    for (final r in _records) {
      final path = r.thumbnailPath;
      if (path.isEmpty) continue;
      if (!await _photoStore.exists(path)) missing.add(r.id);
    }
    if (_disposed || token != _loadToken) return;
    if (!setEquals(missing, _missingPhotos)) {
      _missingPhotos = missing;
      _notify();
    }
  }

  /// Hapus catatan **dan** semua fotonya. Item langsung hilang dari daftar
  /// (dibutuhkan `Dismissible`); bila hapus di database gagal, item
  /// dikembalikan dan hasilnya `false`.
  Future<bool> delete(ScanRecord record) async {
    final before = _records;
    _setRecords(_records.where((r) => r.id != record.id).toList());
    _notify();
    try {
      await _history.delete(record.id);
    } catch (e) {
      debugPrint('Gagal menghapus catatan: $e');
      if (!_disposed) {
        _setRecords(before);
        _notify();
      }
      return false;
    }
    // Record sudah hilang → foto (asli + hasil perapian) ikut dihapus agar
    // tidak ada file yatim. Best-effort: kegagalan tidak membatalkan hapus.
    await _photoStore.deleteScan(record.id);
    return true;
  }

  void _setRecords(List<ScanRecord> records) {
    _records = List.unmodifiable(records);
    final grouping = DayGrouping(now: _clock(), utcOffset: utcOffset);
    final entries = <HistoryEntry>[];
    for (final group in grouping.group(_records)) {
      entries.add(HistoryHeader(group.label));
      for (var i = 0; i < group.records.length; i++) {
        final r = group.records[i];
        entries.add(
          HistoryItem(
            record: r,
            time: grouping.clockFor(r.createdAt),
            isFirst: i == 0,
            isLast: i == group.records.length - 1,
          ),
        );
      }
    }
    _entries = List.unmodifiable(entries);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
