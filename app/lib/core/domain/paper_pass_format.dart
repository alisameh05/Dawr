import 'package:dawr/core/domain/dawr_language.dart';
import 'package:intl/intl.dart';

/// Formats display values in the two Dawr locales (DESIGN.md §11).
final class PaperPassFormat {
  const PaperPassFormat(this.languageCode);

  final String languageCode;

  static const _latin = '0123456789';
  static const _arabicIndic = '٠١٢٣٤٥٦٧٨٩';
  static const _easternArabicIndic = '۰۱۲۳۴۵۶۷۸۹';
  static final _localizedDigits = RegExp('[٠-٩۰-۹]');
  static final _latinDigits = RegExp('[0-9]');
  bool get _isArabic =>
      DawrLanguage.fromTag(languageCode) == DawrLanguage.arabic;

  String get _locale => _isArabic ? 'ar_EG' : 'en';

  String count(int count) =>
      _localDigits(NumberFormat.decimalPattern(_locale).format(count));

  /// Displays a whole-minute estimate. The caller determines rounding.
  String durationMinutes(int minutes) {
    if (_isArabic) {
      return Intl.plural(
        minutes,
        one: 'دقيقة واحدة',
        two: 'دقيقتان',
        few: '${count(minutes)} دقائق',
        other: '${count(minutes)} دقيقة',
        locale: 'ar',
      );
    }
    return Intl.plural(
      minutes,
      one: '${count(minutes)} minute',
      other: '${count(minutes)} minutes',
      locale: 'en',
    );
  }

  /// An average service time, kept to one decimal so that the estimate built
  /// from it can be checked.
  String averageMinutes(double minutes) {
    final tenths = (minutes * 10).round();
    if (tenths % 10 == 0) return durationMinutes(tenths ~/ 10);
    final value = _localDigits(
      NumberFormat('0.0', _locale).format(tenths / 10),
    );
    return _isArabic ? '$value دقيقة' : '$value minutes';
  }

  /// A timer as `MM:SS` in Latin digits. Seconds round up, so it reads 00:00
  /// only once the time has run out.
  String countdown(Duration remaining) {
    final microseconds = remaining.isNegative ? 0 : remaining.inMicroseconds;
    final seconds = (microseconds / Duration.microsecondsPerSecond).ceil();
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    return '$minutes:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  /// [countdown] set into a sentence, keeping its own direction.
  String isolatedCountdown(Duration remaining) =>
      identifier(countdown(remaining));

  /// An elapsed service timer in Latin digits using floor seconds (`MM:SS`
  /// under one hour, `H:MM:SS` from one hour onward).
  String elapsedTimer(Duration elapsed) {
    final totalSeconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  /// [elapsedTimer] set into a sentence, keeping its own direction.
  String isolatedElapsedTimer(Duration elapsed) =>
      identifier(elapsedTimer(elapsed));

  String starCount(int stars) => '${count(stars)}/${count(5)}';

  /// Formats a Cairo hour label such as `09:00` (EN) or `٠٩:٠٠` (AR).
  String cairoHour(int hour) =>
      _localDigits('${hour.toString().padLeft(2, '0')}:00');

  /// Formats a compact two-digit Cairo hour axis label such as `00` or `٠٠`.
  String cairoHourShort(int hour) =>
      _localDigits(hour.toString().padLeft(2, '0'));

  /// Formats a percentage value (0–100) using locale digits and separator.
  String percent(double percentage) {
    final number = NumberFormat('0.#', _locale).format(percentage);
    final suffix = _isArabic ? '٪' : '%';
    return _localDigits('$number$suffix');
  }

  /// Uses the locale date data initialized by Flutter's localization delegate.
  String monthDay(DateTime date) =>
      _localDigits(DateFormat.MMMMd(_locale).format(date));

  /// Full calendar date including year, e.g. `December 18, 2026` or `١٨ ديسمبر ٢٠٢٦`.
  String monthDayYear(DateTime date) =>
      _localDigits(DateFormat.yMMMMd(_locale).format(date));

  String wallTime(DateTime time, {required bool use24HourFormat}) =>
      _localDigits(
        (use24HourFormat ? DateFormat.Hm(_locale) : DateFormat.jm(_locale))
            .format(time),
      );

  /// Keeps identifiers, codes and timers left-to-right in mixed-script text.
  String identifier(String identifier) {
    final latin = identifier.replaceAllMapped(_localizedDigits, (match) {
      final digit = match[0]!;
      final arabicIndex = _arabicIndic.indexOf(digit);
      return _latin[arabicIndex >= 0
          ? arabicIndex
          : _easternArabicIndic.indexOf(digit)];
    });
    return '\u2066$latin\u2069';
  }

  String _localDigits(String value) => _isArabic
      ? value.replaceAllMapped(_latinDigits, (match) {
          return _arabicIndic[_latin.indexOf(match[0]!)];
        })
      : value;
}
