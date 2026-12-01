
import 'package:sqflite/sqflite.dart';

import '../models/scan_record.dart';
import 'history_repository.dart';

/// Riwayat lokal berbasis sqflite. Satu tabel, tanpa code generation.
///
/// [factory] dan [path] di-inject supaya test bisa memakai
/// `databaseFactoryFfi` + `inMemoryDatabasePath`.
class SqfliteHistoryRepository implements HistoryRepository {
  SqfliteHistoryRepository({
    required DatabaseFactory factory,
    required String path,
  })  : _factory = factory,
        _path = path;

  static const String table = 'scans';
  static const int schemaVersion = 1;

  final DatabaseFactory _factory;
  final String _path;
  Future<Database>? _db;

  Future<Database> _open() => _db ??= _factory.openDatabase(
        _path,
        options: OpenDatabaseOptions(
          version: schemaVersion,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE $table (
                id TEXT PRIMARY KEY,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                ocr_json TEXT NOT NULL,
                original_image_path TEXT NOT NULL,
                processed_image_path TEXT,
                edited_text TEXT,
                flagged_count INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute(
              'CREATE INDEX idx_${table}_created_at ON $table (created_at DESC)',
            );
          },
        ),
      );

  Future<T> _guard<T>(
    String action,
    Future<T> Function(Database db) body,
  ) async {
    final Database db;
    try {
      db = await _open();
    } catch (e) {
      // Jangan cache koneksi yang gagal dibuka; "Coba lagi" membuka ulang.
      _db = null;
      throw HistoryException('Gagal membuka riwayat', e);
    }
    try {
      return await body(db);
    } catch (e) {
      throw HistoryException('Gagal $action riwayat', e);
    }
  }

  List<ScanRecord> _mapRows(List<Map<String, Object?>> rows) {
    final result = <ScanRecord>[];
    for (final row in rows) {
      try {
        result.add(ScanRecord.fromRow(row));
      } on FormatException {
        // Lewati baris rusak alih-alih menggagalkan seluruh daftar.
      }
    }
    return result;
  }

  @override
  Future<List<ScanRecord>> recent({int limit = 3}) => _guard(
        'memuat',
        (db) async => _mapRows(
          await db.query(table, orderBy: 'created_at DESC', limit: limit),
        ),
      );

  @override
  Future<List<ScanRecord>> all() => _guard(
        'memuat',
        (db) async => _mapRows(await db.query(table, orderBy: 'created_at DESC')),
      );

  @override
  Future<ScanRecord?> findById(String id) => _guard('membaca', (db) async {
        final rows = await db.query(
          table,
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final mapped = _mapRows(rows);
        return mapped.isEmpty ? null : mapped.first;
      });

  @override
  Future<void> save(ScanRecord record) => _guard('menyimpan', (db) async {
        await db.insert(
          table,
          record.toRow(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });

  @override
  Future<void> delete(String id) => _guard('menghapus', (db) async {
        await db.delete(table, where: 'id = ?', whereArgs: [id]);
      });

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null) await (await db).close();
  }
}
