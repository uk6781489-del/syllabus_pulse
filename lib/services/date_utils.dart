/// Pure Dart calendar-day normalization and epoch-day conversion utilities.
class DateUtils {
  static const int _msPerDay = 86400000;

  static DateTime today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  static DateTime tomorrow() {
    return today().add(const Duration(days: 1));
  }

  static DateTime normalize(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Converts a local calendar date to days since Unix epoch using UTC midnight
  /// so DST transitions never shift a date by 1 day.
  static int toEpochDay(DateTime d) {
    final utcMidnight = DateTime.utc(d.year, d.month, d.day);
    return utcMidnight.millisecondsSinceEpoch ~/ _msPerDay;
  }

  static DateTime fromEpochDay(int days) {
    final utc = DateTime.fromMillisecondsSinceEpoch(days * _msPerDay, isUtc: true);
    return DateTime(utc.year, utc.month, utc.day);
  }
}
