import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(initializeDateFormatting);

  test('Arabic counts and dates use Arabic-Indic digits and Arabic months', () {
    const format = PaperPassFormat('ar');
    expect(format.count(4019), '٤٬٠١٩');
    expect(format.monthDay(DateTime(2026, 12, 18)), '١٨ ديسمبر');
    expect(format.monthDayYear(DateTime(2026, 12, 18)), '١٨ ديسمبر ٢٠٢٦');
  });

  test('English keeps Latin counts and its month-day order', () {
    const format = PaperPassFormat('en');
    expect(format.count(4019), '4,019');
    expect(format.monthDay(DateTime(2026, 12, 18)), 'December 18');
    expect(format.monthDayYear(DateTime(2026, 12, 18)), 'December 18, 2026');
  });

  test(
    'wait durations and both parts of star counts use the locale digits',
    () {
      const arabic = PaperPassFormat('ar-EG');
      const english = PaperPassFormat('en');
      expect(arabic.durationMinutes(0), '٠ دقيقة');
      expect(arabic.durationMinutes(1), 'دقيقة واحدة');
      expect(arabic.durationMinutes(2), 'دقيقتان');
      expect(arabic.durationMinutes(9), '٩ دقائق');
      expect(arabic.durationMinutes(11), '١١ دقيقة');
      expect(arabic.starCount(4), '٤/٥');
      expect(english.durationMinutes(0), '0 minutes');
      expect(english.durationMinutes(1), '1 minute');
      expect(english.durationMinutes(2), '2 minutes');
      expect(english.durationMinutes(9), '9 minutes');
      expect(english.starCount(4), '4/5');
    },
  );

  test(
    'regional and cased Arabic tags keep Arabic number and date formats',
    () {
      for (final tag in ['ar_EG', 'ar-EG', 'AR']) {
        final format = PaperPassFormat(tag);
        expect(format.count(4019), '٤٬٠١٩', reason: tag);
        expect(
          format.monthDay(DateTime(2026, 12, 18)),
          '١٨ ديسمبر',
          reason: tag,
        );
      }
    },
  );

  test('identifiers, codes and timers use Latin digits in an LTR isolate', () {
    for (final language in ['en', 'ar']) {
      final format = PaperPassFormat(language);
      expect(format.identifier('A-٠١٤'), '\u2066A-014\u2069');
      expect(format.identifier('Q1Z8T3'), '\u2066Q1Z8T3\u2069');
      expect(format.identifier('۰۱:۳۰'), '\u206601:30\u2069');
    }
  });

  test('Cairo hours and percentages use locale digits', () {
    const arabic = PaperPassFormat('ar');
    const english = PaperPassFormat('en');

    expect(english.cairoHour(9), '09:00');
    expect(arabic.cairoHour(9), '٠٩:٠٠');
    expect(english.cairoHourShort(0), '00');
    expect(arabic.cairoHourShort(0), '٠٠');
    expect(english.cairoHourShort(23), '23');
    expect(arabic.cairoHourShort(23), '٢٣');

    expect(english.percent(96), '96%');
    expect(arabic.percent(96), '٩٦٪');
    expect(english.percent(95.2), '95.2%');
    expect(arabic.percent(95.2), '٩٥٫٢٪');
  });

  test('an average service time keeps at most one decimal', () {
    const arabic = PaperPassFormat('ar');
    const english = PaperPassFormat('en');
    expect(english.averageMinutes(3.4), '3.4 minutes');
    expect(arabic.averageMinutes(3.4), '٣٫٤ دقيقة');
    expect(english.averageMinutes(2.26), '2.3 minutes');
    // Whole values read as durations, with their plural forms.
    expect(english.averageMinutes(1), '1 minute');
    expect(english.averageMinutes(4.96), '5 minutes');
    expect(arabic.averageMinutes(1), 'دقيقة واحدة');
    expect(arabic.averageMinutes(2), 'دقيقتان');
    expect(arabic.averageMinutes(5), '٥ دقائق');
    expect(arabic.averageMinutes(12), '١٢ دقيقة');
  });

  test('countdowns read MM:SS in Latin digits and never show 00:00 early', () {
    for (final language in ['en', 'ar']) {
      final format = PaperPassFormat(language);
      expect(format.countdown(const Duration(seconds: 240)), '04:00');
      expect(format.countdown(const Duration(seconds: 90)), '01:30');
      expect(format.countdown(const Duration(milliseconds: 59001)), '01:00');
      expect(format.countdown(const Duration(milliseconds: 1)), '00:01');
      expect(format.countdown(Duration.zero), '00:00');
      expect(format.countdown(const Duration(seconds: -3)), '00:00');
    }
  });

  test('a countdown set into a sentence is isolated from its direction', () {
    for (final language in ['en', 'ar']) {
      expect(
        PaperPassFormat(language)
            .isolatedCountdown(const Duration(seconds: 90)),
        '\u206601:30\u2069',
      );
    }
  });

  test('elapsed timers use floor seconds and Latin digits with H:MM:SS past an hour', () {
    for (final language in ['en', 'ar']) {
      final format = PaperPassFormat(language);
      expect(format.elapsedTimer(const Duration(seconds: -5)), '00:00');
      expect(format.elapsedTimer(Duration.zero), '00:00');
      expect(format.elapsedTimer(const Duration(milliseconds: 999)), '00:00');
      expect(format.elapsedTimer(const Duration(seconds: 1)), '00:01');
      expect(
        format.elapsedTimer(const Duration(minutes: 29, seconds: 59)),
        '29:59',
      );
      expect(format.elapsedTimer(const Duration(minutes: 30)), '30:00');
      expect(
        format.elapsedTimer(const Duration(minutes: 59, seconds: 59)),
        '59:59',
      );
      expect(
        format.elapsedTimer(const Duration(hours: 1, minutes: 2, seconds: 5)),
        '1:02:05',
      );
      expect(
        format.isolatedElapsedTimer(const Duration(minutes: 4, seconds: 12)),
        '\u206604:12\u2069',
      );
    }
  });
}
