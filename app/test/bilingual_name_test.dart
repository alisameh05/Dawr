import 'dart:ui';

import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'bilingual names fall back to the other name or localized placeholder',
    () {
      final ar = lookupAppLocalizations(const Locale('ar'));
      final en = lookupAppLocalizations(const Locale('en'));
      const name = BilingualName(arabic: 'عيادة النيل', english: 'Nile Clinic');

      expect(
        name.resolve('ar-EG', unnamed: ar.unnamedPlaceholder),
        'عيادة النيل',
      );
      expect(name.resolveLocalized(en), 'Nile Clinic');
      expect(
        const BilingualName(english: '  Nile Clinic  ').resolveLocalized(ar),
        'Nile Clinic',
      );
      expect(
        const BilingualName(
          arabic: 'عيادة النيل',
          english: '  ',
        ).resolveLocalized(en),
        'عيادة النيل',
      );
      expect(const BilingualName().resolveLocalized(en), en.unnamedPlaceholder);
      expect(
        const BilingualName(arabic: ' \t').resolveLocalized(ar),
        ar.unnamedPlaceholder,
      );
    },
  );
}
