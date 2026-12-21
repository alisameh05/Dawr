/// Pure-Dart `Africa/Cairo` calendar date, hour, and DST helper (AD-06, DR-18).
///
/// Implements Egyptian DST (Law No. 24 of 2023):
/// - EEST (UTC+3) starts on the last Friday of April at 00:00 EET (Thu 22:00 UTC).
/// - EET (UTC+2) resumes on the last Thursday of October at 24:00 EEST (Thu 21:00 UTC).
abstract final class CairoTime {
  static final _datePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Ordered zero-padded Cairo hour keys `"00"` through `"23"`.
  static final List<String> allHourKeys = List.unmodifiable([
    for (var hour = 0; hour < 24; hour++) hour.toString().padLeft(2, '0'),
  ]);

  /// Returns `"YYYY-MM-DD"` in `Africa/Cairo` for [instant].
  static String dateString(DateTime instant) {
    final wall = toWallClock(instant);
    return _formatDate(wall.year, wall.month, wall.day);
  }

  /// Returns zero-padded hour `"00"`–`"23"` in `Africa/Cairo` for [instant].
  static String hourKey(DateTime instant) =>
      hourOfDay(instant).toString().padLeft(2, '0');

  /// Returns hour `0`–`23` in `Africa/Cairo` for [instant].
  static int hourOfDay(DateTime instant) => toWallClock(instant).hour;

  /// Converts [instant] into a wall-clock [DateTime] holding Cairo Y/M/D/H/M/S
  /// fields for display formatting (never treat its UTC offset as real UTC).
  static DateTime toWallClock(DateTime instant) {
    final utc = instant.toUtc();
    final offsetHours = _offsetHoursUtc(utc);
    final shifted = utc.add(Duration(hours: offsetHours));
    return DateTime(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
      shifted.millisecond,
      shifted.microsecond,
    );
  }

  /// Parses `"YYYY-MM-DD"` strictly, returning midnight UTC or `null` if invalid.
  static DateTime? tryParseDate(String dateCairo) {
    final match = _datePattern.firstMatch(dateCairo);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final check = DateTime.utc(year, month, day);
    if (check.year != year || check.month != month || check.day != day) {
      return null;
    }
    return check;
  }

  /// Converts a validated `"YYYY-MM-DD"` Cairo date into a local wall-clock
  /// [DateTime] for locale month-day formatting.
  static DateTime toDateWallClock(String dateCairo) {
    final parsed = _requireDate(dateCairo);
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// Steps a validated `"YYYY-MM-DD"` Cairo calendar date by [days].
  static String addDays(String dateCairo, int days) {
    final parsed = _requireDate(dateCairo);
    final next = DateTime.utc(parsed.year, parsed.month, parsed.day + days);
    return _formatDate(next.year, next.month, next.day);
  }

  /// Returns the exact UTC instant when [dateCairo] ends and the next Cairo
  /// calendar day begins (DST-aware, DR-18).
  static DateTime staffReadableUntil(String dateCairo) {
    final parsed = _requireDate(dateCairo);
    final nextDayUtc = DateTime.utc(parsed.year, parsed.month, parsed.day + 1);
    final nextDateCairo = _formatDate(
      nextDayUtc.year,
      nextDayUtc.month,
      nextDayUtc.day,
    );

    var lo =
        nextDayUtc.millisecondsSinceEpoch -
        const Duration(hours: 6).inMilliseconds;
    var hi =
        nextDayUtc.millisecondsSinceEpoch +
        const Duration(hours: 6).inMilliseconds;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      final midDate = dateString(
        DateTime.fromMillisecondsSinceEpoch(mid, isUtc: true),
      );
      if (midDate.compareTo(nextDateCairo) >= 0) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return DateTime.fromMillisecondsSinceEpoch(hi, isUtc: true);
  }

  static DateTime _requireDate(String dateCairo) =>
      tryParseDate(dateCairo) ??
      (throw ArgumentError.value(
        dateCairo,
        'dateCairo',
        'Expected YYYY-MM-DD',
      ));

  static String _formatDate(int year, int month, int day) =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  static int _offsetHoursUtc(DateTime utc) {
    final year = utc.year;
    final dstStartUtc = _lastWeekdayOfMonthUtc(
      year,
      4,
      DateTime.friday,
    ).subtract(const Duration(hours: 2));
    // DST ends at 24:00 EEST on the last Thursday of October = 21:00 UTC.
    final dstEndUtc = _lastWeekdayOfMonthUtc(
      year,
      10,
      DateTime.thursday,
    ).add(const Duration(hours: 21));
    final inDst = !utc.isBefore(dstStartUtc) && utc.isBefore(dstEndUtc);
    return inDst ? 3 : 2;
  }

  static DateTime _lastWeekdayOfMonthUtc(int year, int month, int weekday) {
    final lastDay = DateTime.utc(year, month + 1, 0);
    final diff = (lastDay.weekday - weekday + 7) % 7;
    return DateTime.utc(year, month, lastDay.day - diff);
  }
}
