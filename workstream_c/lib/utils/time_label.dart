/// Label waktu bergaya desain: "Baru saja", "14.05", "Kemarin · 16.20",
/// "18 Nov · 19.02". Tanpa package `intl` agar dependency tetap minim.
class TimeLabel {
  const TimeLabel._();

  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// Jam gaya Indonesia: "14.05".
  static String clock(DateTime t) => '${_two(t.hour)}.${_two(t.minute)}';

  /// "18 Nov" (tahun ditambahkan bila berbeda dengan [now]).
  static String date(DateTime t, DateTime now) {
    final base = '${t.day} ${_months[t.month - 1]}';
    return t.year == now.year ? base : '$base ${t.year}';
  }

  static DateTime _day(DateTime t) => DateTime.utc(t.year, t.month, t.day);

  static String relative(DateTime t, DateTime now) {
    final local = t.toLocal();
    final nowLocal = now.toLocal();
    final diff = nowLocal.difference(local);
    if (!diff.isNegative && diff < const Duration(minutes: 1)) {
      return 'Baru saja';
    }
    final dayDiff = _day(nowLocal).difference(_day(local)).inDays;
    if (dayDiff == 0) return clock(local);
    if (dayDiff == 1) return 'Kemarin · ${clock(local)}';
    return '${date(local, nowLocal)} · ${clock(local)}';
  }
}
