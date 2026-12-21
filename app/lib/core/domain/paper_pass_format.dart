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

  String starCount(int stars) => '${count(stars)}/${count(5)}';

  /// Uses the locale date data initialized by Flutter's localization delegate.
  String monthDay(DateTime date) =>
      _localDigits(DateFormat.MMMMd(_locale).format(date));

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
