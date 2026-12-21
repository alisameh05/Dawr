import 'package:dawr/core/domain/cairo_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CairoTime winter (EET UTC+2)', () {
    test('formats date and hour before and after Cairo midnight', () {
      final beforeMidnight = DateTime.utc(2026, 12, 20, 21, 30);
      expect(CairoTime.dateString(beforeMidnight), '2026-12-20');
      expect(CairoTime.hourKey(beforeMidnight), '23');
      expect(CairoTime.hourOfDay(beforeMidnight), 23);

      final afterMidnight = DateTime.utc(2026, 12, 20, 22, 15);
      expect(CairoTime.dateString(afterMidnight), '2026-12-21');
      expect(CairoTime.hourKey(afterMidnight), '00');
      expect(CairoTime.hourOfDay(afterMidnight), 0);
    });

    test('computes staffReadableUntil as next Cairo midnight in UTC', () {
      expect(
        CairoTime.staffReadableUntil('2026-12-17'),
        DateTime.utc(2026, 12, 17, 22),
      );
    });
  });

  group('CairoTime Egyptian DST (Law No. 24 of 2023)', () {
    test('spring-forward on last Friday of April skips 00:00', () {
      // 2026-04-24 is the last Friday of April.
      final before = DateTime.utc(2026, 4, 23, 21, 59, 59);
      expect(CairoTime.dateString(before), '2026-04-23');
      expect(CairoTime.hourKey(before), '23');

      final after = DateTime.utc(2026, 4, 23, 22, 0, 0);
      expect(CairoTime.dateString(after), '2026-04-24');
      expect(CairoTime.hourKey(after), '01');
    });

    test(
      'summer (EEST UTC+3) uses UTC+3 for midnight and staffReadableUntil',
      () {
        final summerAfterMidnight = DateTime.utc(2026, 7, 15, 21, 15);
        expect(CairoTime.dateString(summerAfterMidnight), '2026-07-16');
        expect(CairoTime.hourKey(summerAfterMidnight), '00');
        expect(
          CairoTime.staffReadableUntil('2026-07-15'),
          DateTime.utc(2026, 7, 15, 21),
        );
      },
    );

    test('fall-back on last Thursday of October repeats hour 23', () {
      // 2026-10-29 is the last Thursday of October.
      final beforeFallback = DateTime.utc(2026, 10, 29, 20, 59, 59);
      expect(CairoTime.dateString(beforeFallback), '2026-10-29');
      expect(CairoTime.hourKey(beforeFallback), '23');

      final atFallback = DateTime.utc(2026, 10, 29, 21, 0, 0);
      expect(CairoTime.dateString(atFallback), '2026-10-29');
      expect(CairoTime.hourKey(atFallback), '23');

      final afterMidnight = DateTime.utc(2026, 10, 29, 22, 0, 0);
      expect(CairoTime.dateString(afterMidnight), '2026-10-30');
      expect(CairoTime.hourKey(afterMidnight), '00');
    });
  });

  group('CairoTime parsing and calendar arithmetic', () {
    test('tryParseDate rejects invalid calendar dates and bad formats', () {
      expect(CairoTime.tryParseDate('2026-02-30'), isNull);
      expect(CairoTime.tryParseDate('2026-13-01'), isNull);
      expect(CairoTime.tryParseDate('2026-1-01'), isNull);
      expect(CairoTime.tryParseDate('17-12-2026'), isNull);
      expect(CairoTime.tryParseDate(''), isNull);
      expect(CairoTime.tryParseDate('2026-12-17'), DateTime.utc(2026, 12, 17));
    });

    test('addDays steps Cairo calendar dates across month/year boundaries', () {
      expect(CairoTime.addDays('2026-12-20', -6), '2026-12-14');
      expect(CairoTime.addDays('2026-12-31', 1), '2027-01-01');
      expect(CairoTime.addDays('2026-03-01', -1), '2026-02-28');
    });

    test('toWallClock converts UTC instant or Cairo date for display', () {
      expect(
        CairoTime.toWallClock(DateTime.utc(2026, 12, 20, 22, 30)),
        DateTime(2026, 12, 21, 0, 30),
      );
      expect(CairoTime.toDateWallClock('2026-12-18'), DateTime(2026, 12, 18));
    });

    test('allHourKeys contains 00 through 23 in order', () {
      expect(CairoTime.allHourKeys.length, 24);
      expect(CairoTime.allHourKeys.first, '00');
      expect(CairoTime.allHourKeys.last, '23');
    });
  });
}
