import '../models/scan_record.dart';

/// Gagal membaca/menulis riwayat lokal.
class HistoryException implements Exception {
  const HistoryException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() =>
      'HistoryException: $message${cause == null ? '' : ' ($cause)'}';
}

/// Abstraksi penyimpanan riwayat scan. UI hanya bergantung pada interface
/// ini, jadi implementasi (sqflite, in-memory, Drift, dst.) mudah diganti.
abstract interface class HistoryRepository {
  /// Catatan terbaru, urut dari yang paling baru dibuat.
  Future<List<ScanRecord>> recent({int limit = 3});

  /// Semua catatan, urut dari yang paling baru dibuat.
  Future<List<ScanRecord>> all();

  Future<ScanRecord?> findById(String id);

  /// Insert atau replace berdasarkan `id`.
  Future<void> save(ScanRecord record);

  Future<void> delete(String id);
}

/// Implementasi di memori: untuk test dan mode demo.
class InMemoryHistoryRepository implements HistoryRepository {
  InMemoryHistoryRepository([Iterable<ScanRecord> seed = const []]) {
    for (final r in seed) {
      _records[r.id] = r;
    }
  }

  final Map<String, ScanRecord> _records = {};

  List<ScanRecord> _sorted() => _records.values.toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<List<ScanRecord>> recent({int limit = 3}) async =>
      _sorted().take(limit).toList();

  @override
  Future<List<ScanRecord>> all() async => _sorted();

  @override
  Future<ScanRecord?> findById(String id) async => _records[id];

  @override
  Future<void> save(ScanRecord record) async {
    _records[record.id] = record;
  }

  @override
  Future<void> delete(String id) async {
    _records.remove(id);
  }
}
