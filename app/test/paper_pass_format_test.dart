import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(initializeDateFormatting);

  test('Arabic counts and dates use Arabic-Indic digits and Arabic months', () {
    const format = PaperPassFormat('ar');
    expect(format.count(4019), '٤٬٠١٩');
    expect(format.monthDay(DateTime(2026, 12, 18)), '١٨ ديسمبر');
  });

  test('English keeps Latin counts and its month-day order', () {
    const format = PaperPassFormat('en');
    expect(format.count(4019), '4,019');
    expect(format.monthDay(DateTime(2026, 12, 18)), 'December 18');
  });

  test('identifiers, codes and timers use Latin digits in an LTR isolate', () {
    for (final language in ['en', 'ar']) {
      final format = PaperPassFormat(language);
      expect(format.identifier('A-٠١٤'), '\u2066A-014\u2069');
      expect(format.identifier('Q1Z8T3'), '\u2066Q1Z8T3\u2069');
      expect(format.identifier('۰۱:۳۰'), '\u206601:30\u2069');
    }
  });
}
