import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/models/scan_record.dart';
import 'package:workstream_c/utils/day_grouping.dart';

import '../screens/result_fixtures.dart';

ScanRecord _at(String id, DateTime createdAt) {
  final base = sampleRecord(id: id);
  return ScanRecord(
    id: id,
    createdAt: createdAt,
    updatedAt: createdAt,
    ocrResult: base.ocrResult,
    originalImagePath: '',
  );
}

void main() {
  const wib = Duration(hours: 7);

  group('DayGrouping (zona waktu dipaksa WIB, +7)', () {
    // "Sekarang" = Senin 23 Nov 2026 15.00 WIB = 08.00 UTC.
    final now = DateTime.utc(2026, 11, 23, 8);
    final grouping = DayGrouping(now: now, utcOffset: wib);

    test('label: Hari ini, Kemarin, tanggal', () {
      expect(grouping.labelFor(DateTime.utc(2026, 11, 23, 1)), 'Hari ini');
      expect(grouping.labelFor(DateTime.utc(2026, 11, 22, 9)), 'Kemarin');
      expect(grouping.labelFor(DateTime.utc(2026, 11, 18, 12)), '18 Nov');
      expect(grouping.labelFor(DateTime.utc(2025, 8, 1, 12)), '1 Agu 2025');
    });

    test('batas tengah malam WIB, bukan tengah malam UTC', () {
      // 22 Nov 16.59 UTC = 22 Nov 23.59 WIB → Kemarin
      expect(grouping.labelFor(DateTime.utc(2026, 11, 22, 16, 59)), 'Kemarin');
      // 22 Nov 17.00 UTC = 23 Nov 00.00 WIB → Hari ini (padahal UTC masih 22)
      expect(grouping.labelFor(DateTime.utc(2026, 11, 22, 17)), 'Hari ini');
      expect(grouping.clockFor(DateTime.utc(2026, 11, 22, 17)), '00.00');
      expect(grouping.clockFor(DateTime.utc(2026, 11, 22, 16, 59)), '23.59');
    });

    test('kelompok urut terbaru di atas, isi tiap grup juga urut', () {
      final records = [
        _at('lama', DateTime.utc(2026, 11, 18, 3)),
        _at('pagi', DateTime.utc(2026, 11, 23, 1)), // 08.00 WIB
        _at('kemarin', DateTime.utc(2026, 11, 22, 9)),
        _at('siang', DateTime.utc(2026, 11, 23, 7)), // 14.00 WIB
        _at('tengah-malam', DateTime.utc(2026, 11, 22, 17)), // 00.00 WIB
      ];

      final groups = grouping.group(records);

      expect(groups.map((g) => g.label), ['Hari ini', 'Kemarin', '18 Nov']);
      expect(
        groups.first.records.map((r) => r.id),
        ['siang', 'pagi', 'tengah-malam'],
      );
      expect(groups[1].records.single.id, 'kemarin');
    });

    test('daftar kosong → tanpa grup', () {
      expect(grouping.group(const []), isEmpty);
    });
  });

  test('tanpa utcOffset memakai zona waktu lokal mesin', () {
    final now = DateTime(2026, 11, 23, 15);
    final g = DayGrouping(now: now);
    expect(g.labelFor(DateTime(2026, 11, 23, 0, 0)), 'Hari ini');
    expect(g.labelFor(DateTime(2026, 11, 22, 23, 59)), 'Kemarin');
    expect(g.clockFor(DateTime(2026, 11, 22, 23, 59)), '23.59');
  });
}
