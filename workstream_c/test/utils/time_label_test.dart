import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/utils/time_label.dart';

void main() {
  final now = DateTime(2026, 11, 23, 15, 0);

  test('kurang dari 1 menit → "Baru saja"', () {
    expect(TimeLabel.relative(now.subtract(const Duration(seconds: 20)), now),
        'Baru saja');
  });

  test('hari ini → jam "14.05"', () {
    expect(TimeLabel.relative(DateTime(2026, 11, 23, 14, 5), now), '14.05');
    expect(TimeLabel.relative(DateTime(2026, 11, 23, 9, 40), now), '09.40');
  });

  test('kemarin → "Kemarin · 16.20"', () {
    expect(
      TimeLabel.relative(DateTime(2026, 11, 22, 16, 20), now),
      'Kemarin · 16.20',
    );
  });

  test('lebih lama → "18 Nov · 19.02"; beda tahun menyertakan tahun', () {
    expect(
      TimeLabel.relative(DateTime(2026, 11, 18, 19, 2), now),
      '18 Nov · 19.02',
    );
    expect(
      TimeLabel.relative(DateTime(2025, 8, 1, 7, 0), now),
      '1 Agu 2025 · 07.00',
    );
  });
}
