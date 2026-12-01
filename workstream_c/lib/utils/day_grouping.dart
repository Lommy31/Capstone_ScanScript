import 'package:flutter/foundation.dart';

import '../models/scan_record.dart';
import 'time_label.dart';

/// Satu grup tanggal di Riwayat ("Hari ini", "Kemarin", "18 Nov").
@immutable
class HistoryGroup {
  const HistoryGroup({required this.label, required this.records});
  final String label;
  final List<ScanRecord> records;
}

/// Mengelompokkan catatan per hari kalender, terbaru di atas.
///
/// Hari ditentukan dari waktu **lokal** (zona waktu HP). [utcOffset] bisa
/// diisi untuk memaksa zona tertentu (dipakai test, mis. WIB = +7 jam),
/// sehingga hasil tidak bergantung pada zona waktu mesin yang menjalankan
/// test.
class DayGrouping {
  const DayGrouping({required this.now, this.utcOffset});

  final DateTime now;
  final Duration? utcOffset;

  /// Waktu "dinding" di zona yang dipakai.
  DateTime wallClock(DateTime t) {
    final offset = utcOffset;
    if (offset == null) return t.toLocal();
    final shifted = t.toUtc().add(offset);
    // Disimpan sebagai DateTime UTC agar komponen jam/tanggalnya tidak
    // diubah lagi oleh zona waktu mesin.
    return DateTime.utc(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
    );
  }

  DateTime _day(DateTime t) {
    final w = wallClock(t);
    return DateTime.utc(w.year, w.month, w.day);
  }

  String labelFor(DateTime t) {
    final today = _day(now);
    final day = _day(t);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Hari ini';
    if (diff == 1) return 'Kemarin';
    return TimeLabel.date(day, today);
  }

  /// Jam untuk item di dalam grup, mis. "14.05".
  String clockFor(DateTime t) => TimeLabel.clock(wallClock(t));

  List<HistoryGroup> group(Iterable<ScanRecord> records) {
    final sorted = records.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final groups = <HistoryGroup>[];
    DateTime? currentDay;
    List<ScanRecord>? bucket;
    for (final r in sorted) {
      final day = _day(r.createdAt);
      if (day != currentDay || bucket == null) {
        bucket = <ScanRecord>[];
        groups.add(HistoryGroup(label: labelFor(r.createdAt), records: bucket));
        currentDay = day;
      }
      bucket.add(r);
    }
    return groups;
  }
}
