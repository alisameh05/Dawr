import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';
import 'support/screen_checks.dart';

/// Every state of Settings, in both languages and themes and at 1× and 2× text.
void main() {
  eachScreenVariant('Signed-out Settings', (tester, look) async {
    await look.pump(tester, authRepository: look.repository(signedIn: false));
    await look.tap(tester, look.pick(en: 'Settings', ar: 'الإعدادات'));
    await look.expectSound(tester, shows: look.deviceChoices);
    expect(find.text(look.saveName), findsNothing);
    expect(find.text(look.signOut), findsNothing);
  });

  eachScreenVariant('Display name', (tester, look) async {
    final auth = look.repository();
    await look.pump(tester, authRepository: auth);
    await look.openAccountTab(tester);
    await look.expectSound(
      tester,
      shows: [
        ...look.deviceChoices,
        look.nameLabel,
        look.pick(
          en: 'Use 2 to 50 characters.',
          ar: 'استخدم من ٢ إلى ٥٠ حرفًا.',
        ),
        look.saveName,
        look.pick(en: 'Privacy policy', ar: 'سياسة الخصوصية'),
        look.signOut,
      ],
    );

    await look.enterName(tester, 'N');
    await look.tap(tester, look.saveName, settles: true);
    final invalid = look.pick(
      en: 'Enter a name of 2 to 50 characters.',
      ar: 'أدخل اسمًا من ٢ إلى ٥٠ حرفًا.',
    );
    await look.expectSound(tester, shows: [invalid], announces: invalid);

    auth
      ..updateGate = Completer<void>()
      ..updateErrors.add(_unavailable);
    await look.enterName(tester, 'Mona Ali');
    await look.tap(tester, look.saveName, settles: true);
    final saving = look.pick(en: 'Saving name…', ar: 'جارٍ حفظ الاسم…');
    await look.expectSound(tester, shows: [saving], announces: saving);

    auth.updateGate!.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [look.unavailable, look.saveName],
      announces: look.unavailable,
    );

    await look.tap(tester, look.saveName, settles: true);
    final saved = look.pick(en: 'Name saved', ar: 'حُفظ الاسم');
    await look.expectSound(tester, shows: [saved], announces: saved);
  });

  eachScreenVariant('Account language', (tester, look) async {
    // The device language differs, so signing in saves it.
    final auth =
        look.repository(
            language: look.pick(en: 'ar', ar: 'en'),
          )
          ..updateGate = Completer<void>()
          ..updateErrors.add(_unavailable);
    await look.pump(tester, authRepository: auth);
    await look.openAccountTab(tester);
    final saving = look.pick(en: 'Saving language…', ar: 'جارٍ حفظ اللغة…');
    await look.expectSound(tester, shows: [saving], announces: saving);

    auth.updateGate!.complete();
    await tester.pumpAndSettle();
    final retry = look.pick(en: 'Retry saving', ar: 'إعادة الحفظ');
    await look.expectSound(
      tester,
      shows: [look.languageUnsaved, retry],
      announces: look.languageUnsaved,
    );

    await look.tap(tester, retry, settles: true);
    final saved = look.pick(en: 'Saved to your account', ar: 'محفوظة في حسابك');
    await look.expectSound(tester, shows: [saved], announces: saved);
  });

  eachScreenVariant('Settings offline', (tester, look) async {
    look.connectivity.online = false;
    await look.pump(
      tester,
      authRepository: look.repository(
        language: look.pick(en: 'ar', ar: 'en'),
      ),
    );
    await look.openAccountTab(tester);
    // The banner is live too, so the statuses are compared here instead.
    await look.expectSound(
      tester,
      shows: [
        look.pick(
          en: 'You’re offline. Connect to the internet to save your name.',
          ar: 'أنت غير متصل. اتصل بالإنترنت لحفظ اسمك.',
        ),
        look.languageUnsaved,
        look.pick(en: 'Retry saving', ar: 'إعادة الحفظ'),
      ],
      announces: null,
    );
    final banner = tester.getSemantics(find.byKey(const Key('offline_banner')));
    expect([
      for (final node
          in find.semantics
              .byPredicate((node) => node.flagsCollection.isLiveRegion)
              .evaluate())
        node.label,
    ], unorderedEquals([banner.label, look.languageUnsaved]));
  });

  eachScreenVariant('Settings of a Service Provider', (tester, look) async {
    final auth = look.repository(role: AccountRole.serviceProvider)
      ..signOutErrors.add(_unavailable);
    await look.pump(tester, authRepository: auth);
    await look.tap(tester, look.pick(en: 'Settings', ar: 'الإعدادات'));
    await look.expectSound(
      tester,
      shows: [...look.deviceChoices, look.nameLabel, look.signOut],
    );
    await look.tap(tester, look.signOut, settles: true);
    expect(find.text(look.unavailable), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

const _unavailable = ApiFailure(errorCode: 'service_unavailable');

extension on ScreenLook {
  String get nameLabel => pick(en: 'Name', ar: 'الاسم');
  String get saveName => pick(en: 'Save name', ar: 'حفظ الاسم');
  String get signOut => pick(en: 'Sign out', ar: 'تسجيل الخروج');
  String get languageUnsaved => pick(
    en: 'Couldn’t save language to your account. Active here for now.',
    ar: 'تعذّر حفظ اللغة في حسابك. مفعّلة هنا مؤقتًا.',
  );
  String get unavailable => pick(
    en:
        'The service is temporarily unavailable. Check your connection and '
        'try again shortly.',
    ar: 'الخدمة غير متاحة مؤقتًا. تحقّق من اتصالك وحاول مرة أخرى بعد قليل.',
  );

  List<String> get deviceChoices => [
    ...pick(
      en: ['Settings', 'Language', 'Appearance', 'System', 'Light', 'Dark'],
      ar: ['الإعدادات', 'اللغة', 'المظهر', 'النظام', 'فاتح', 'داكن'],
    ),
    'العربية',
    'English',
  ];

  FlakyAuthRepository repository({
    bool signedIn = true,
    AccountRole role = AccountRole.customer,
    String? language,
  }) {
    final now = DateTime.utc(2026, 12, 20, 12);
    final inner = FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: signedIn ? AuthUser(uid: 'u1', lastAuthAt: now) : null,
      initialProfile: signedIn
          ? UserAccount(
              uid: 'u1',
              role: role,
              displayName: 'Nour Hassan',
              language: language ?? this.language,
              orgId: null,
              memberRole: null,
              assignedQueueIds: const [],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            )
          : null,
    );
    addTearDown(inner.dispose);
    return FlakyAuthRepository(inner);
  }

  Future<void> openAccountTab(WidgetTester tester) =>
      tap(tester, pick(en: 'Account', ar: 'حسابي'));

  Future<void> enterName(WidgetTester tester, String name) async {
    await tester.ensureVisible(findField(nameLabel));
    await tester.enterText(findField(nameLabel), name);
    await tester.pumpAndSettle();
  }
}
