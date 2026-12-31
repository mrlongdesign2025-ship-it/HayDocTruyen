import '../models.dart';

class ReadingStats {
  final int streak;
  final int todayMinutes;
  final int weekMinutes;
  final int weekChapters;

  /// Thứ Hai → Chủ Nhật của tuần này: ngày nào đã đọc.
  final List<bool> week;
  final int todayIndex;

  const ReadingStats(this.streak, this.todayMinutes, this.weekMinutes, this.weekChapters, this.week, this.todayIndex);

  factory ReadingStats.from(List<DayLog> log, [DateTime? now]) {
    final n = now ?? DateTime.now();
    DateTime at(int back) => DateTime(n.year, n.month, n.day - back);
    final by = {for (final l in log) l.day: l};
    bool read(DateTime d) => (by[d]?.seconds ?? 0) >= 60 || (by[d]?.chapters ?? 0) > 0;
    var i = read(at(0)) ? 0 : 1; // hôm nay chưa đọc thì chuỗi vẫn còn đến hết ngày
    var streak = 0;
    while (read(at(i))) {
      streak++;
      i++;
    }
    final w = n.weekday - 1;
    var sec = 0, ch = 0;
    for (var d = 0; d <= w; d++) {
      sec += by[at(d)]?.seconds ?? 0;
      ch += by[at(d)]?.chapters ?? 0;
    }
    return ReadingStats(
      streak,
      (by[at(0)]?.seconds ?? 0) ~/ 60,
      sec ~/ 60,
      ch,
      [for (var d = 0; d < 7; d++) d <= w && read(at(w - d))],
      w,
    );
  }
}
