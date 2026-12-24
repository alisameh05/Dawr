import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';
import 'support/screen_checks.dart';

/// Every state of the sign-in and registration screens, in both languages and
/// themes and at 1× and 2× text.
void main() {
  eachScreenVariant('Session restore', (tester, look) async {
    final auth = look.repository(signedIn: true)
      ..profileGate = Completer<void>()
      ..profileErrors.add(_unavailable);
    await look.pump(tester, authRepository: auth);
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['Account check failed', 'Retry', 'Sign in'],
        ar: ['تعذّر التحقق من الحساب', 'إعادة المحاولة', 'تسجيل الدخول'],
      ),
      announces: look.messages.sessionErrorBody,
    );

    auth.signOutErrors.add(_unavailable);
    await look.tap(tester, look.messages.signInAction);
    await look.expectSound(
      tester,
      shows: [look.messages.sessionErrorTitle],
      announces: look.messages.errorServiceUnavailable,
    );

    await look.tap(tester, look.messages.retryAction);
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['Restoring your account…'],
        ar: ['جارٍ استعادة حسابك…'],
      ),
      announces: look.messages.sessionRestoring,
    );
  });

  eachScreenVariant('Session error offline', (tester, look) async {
    look.connectivity.online = false;
    await look.pump(
      tester,
      authRepository: look.repository(signedIn: true)
        ..profileErrors.add(_unavailable),
    );
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['You’re offline. Connect to the internet to sign in.'],
        ar: ['أنت غير متصل. اتصل بالإنترنت لتسجيل الدخول.'],
      ),
      // The screen and the app's banner each announce their own change.
      announces: null,
    );
  });

  eachScreenVariant('Welcome and role choice', (tester, look) async {
    await look.pump(tester, authRepository: look.repository());
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['Get started', 'Sign in', 'العربية', 'English'],
        ar: ['ابدأ الآن', 'تسجيل الدخول', 'العربية', 'English'],
      ),
    );

    await look.tap(tester, look.messages.getStartedAction);
    final permanent = look.pick(
      en:
          'Pick how you’ll use Dawr. '
          'Your account type can’t change after registration.',
      ar: 'حدّد كيف ستستخدم دور. لا يمكن تغيير نوع الحساب بعد التسجيل.',
    );
    await look.expectSound(
      tester,
      shows: [
        permanent,
        look.pick(en: 'Continue', ar: 'متابعة'),
      ],
    );
    final back = tester.getCenter(find.byIcon(Icons.arrow_back)).dx;
    expect(back, look.pick(en: lessThan(195), ar: greaterThan(195)));

    await look.tap(tester, look.messages.roleCustomerLabel);
    await look.expectSound(tester, shows: [permanent]);
  });

  eachScreenVariant('Registration', (tester, look) async {
    final auth = look.repository()..signUpGate = Completer<void>();
    await look.pump(tester, authRepository: auth);
    await look.openRegister(tester);
    final submit = look.pick(
      en: 'Create Service Provider account',
      ar: 'إنشاء حساب مقدّم خدمة',
    );
    await look.expectSound(
      tester,
      shows: [
        submit,
        ...look.pick(
          en: [
            'Create your account',
            'Permanent account type',
            'Use 2 to 50 characters.',
            'Use at least 8 characters.',
          ],
          ar: [
            'أنشئ حسابك',
            'نوع حساب دائم',
            'استخدم من ٢ إلى ٥٠ حرفًا.',
            'استخدم ٨ أحرف على الأقل.',
          ],
        ),
      ],
    );

    await look.tap(tester, submit);
    await look.expectSound(
      tester,
      shows: [
        look.nameError,
        ...look.pick(
          en: [
            'Enter a valid email address.',
            'Enter a password of at least 8 characters.',
          ],
          ar: [
            'أدخل بريدًا إلكترونيًا صحيحًا.',
            'أدخل كلمة مرور من ٨ أحرف على الأقل.',
          ],
        ),
      ],
      announces: look.nameError,
    );

    await look.fill(tester);
    final email = tester.widget<EditableText>(
      find.descendant(
        of: findField(look.messages.emailLabel),
        matching: find.byType(EditableText),
      ),
    );
    expect(email.textDirection, TextDirection.ltr);
    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['You’re offline. Connect to the internet to create your account.'],
        ar: ['أنت غير متصل. اتصل بالإنترنت لإنشاء حسابك.'],
      ),
      // Only the app's banner speaks; the reason under the form stays quiet.
      announces: tester
          .widget<StatusBanner>(find.byKey(const Key('offline_banner')))
          .message,
    );
    look.connectivity.online = true;
    await tester.pumpAndSettle();

    await look.tap(tester, submit, settles: true);
    final pending = look.pick(
      en: 'Creating account…',
      ar: 'جارٍ إنشاء الحساب…',
    );
    await look.expectSound(
      tester,
      shows: [look.messages.registerTitle],
      announces: pending,
    );

    auth.signUpErrors.add(
      const ApiFailure(errorCode: 'invalid_input', params: {'field': 'email'}),
    );
    auth.signUpGate!.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['Sign in instead'],
        ar: ['تسجيل الدخول بدلًا من ذلك'],
      ),
      announces: look.pick(
        en:
            'We couldn’t create an account with this email. '
            'Try signing in instead.',
        ar:
            'تعذّر إنشاء حساب بهذا البريد الإلكتروني. '
            'جرّب تسجيل الدخول بدلًا من ذلك.',
      ),
    );
  });

  eachScreenVariant('Sign-in', (tester, look) async {
    final auth = look.repository()..signInGate = Completer<void>();
    await look.pump(tester, authRepository: auth);
    await look.tap(tester, look.messages.signInAction);
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['Sign in to Dawr', 'Create account'],
        ar: ['تسجيل الدخول إلى دور', 'إنشاء حساب'],
      ),
    );

    await look.tap(tester, look.messages.signInAction);
    await look.expectSound(
      tester,
      shows: [look.messages.emailInvalid],
      announces: look.messages.emailInvalid,
    );

    await look.fill(tester, name: null);
    await look.tap(tester, look.messages.signInAction, settles: true);
    await look.expectSound(
      tester,
      shows: [look.messages.signInTitle],
      announces: look.pick(en: 'Signing in…', ar: 'جارٍ تسجيل الدخول…'),
    );

    auth.signInGate!.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [look.messages.signInTitle],
      announces: look.pick(
        en: 'Incorrect email or password. Check your details and try again.',
        ar:
            'البريد الإلكتروني أو كلمة المرور غير صحيحة. '
            'راجع بياناتك وحاول مرة أخرى.',
      ),
    );

    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [look.messages.signInOffline],
      announces: null,
    );
  });

  eachScreenVariant('Finishing registration', (tester, look) async {
    final auth = look.repository(signedIn: true)
      ..registerGate = Completer<void>()
      ..registerErrors.add(_unavailable);
    await look.pump(tester, authRepository: auth);
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['Finish setting up your account', 'Finish registration'],
        ar: ['أكمل إعداد حسابك', 'إكمال التسجيل'],
      ),
    );
    await look.tap(tester, look.messages.roleProviderLabel);
    await look.tap(tester, look.messages.resumeAction);
    await look.expectSound(
      tester,
      shows: [look.nameError],
      announces: look.nameError,
    );

    await tester.enterText(find.byType(TextField), 'Nour');
    await look.tap(tester, look.messages.resumeAction, settles: true);
    await look.expectSound(
      tester,
      shows: [look.messages.resumeTitle],
      announces: look.messages.registerPending,
    );
    auth.registerGate!.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [look.messages.resumeTitle],
      announces: look.messages.errorServiceUnavailable,
    );

    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: look.pick(
        en: ['You’re offline. Connect to the internet to finish registration.'],
        ar: ['أنت غير متصل. اتصل بالإنترنت لإكمال التسجيل.'],
      ),
      announces: null,
    );
  });

  for (final (screen, open) in [
    ('Welcome', (ScreenLook look, WidgetTester tester) async {}),
    (
      'Register',
      (ScreenLook look, WidgetTester tester) => look.openRegister(tester),
    ),
    (
      'Sign-in',
      (ScreenLook look, WidgetTester tester) =>
          look.tap(tester, look.messages.signInAction),
    ),
  ]) {
    eachScreenVariant('Google on $screen', (tester, look) async {
      final auth = look.repository();
      await look.pump(tester, authRepository: auth);
      await open(look, tester);
      final google = look.pick(
        en: 'Continue with $_provider',
        ar: 'المتابعة باستخدام $_provider',
      );
      await look.expectSound(tester, shows: [google]);

      for (final (outcome, note) in [
        (
          GoogleSignInOutcome.canceled,
          look.pick(
            en:
                '$_provider sign-in was canceled. You’re still signed out. '
                'Try $_provider again or use your email.',
            ar:
                'أُلغي تسجيل الدخول باستخدام $_provider. '
                'ما زلت غير مسجّل الدخول. '
                'جرّب $_provider مرة أخرى أو استخدم بريدك الإلكتروني.',
          ),
        ),
        (
          GoogleSignInOutcome.declined,
          look.pick(
            en:
                '$_provider permission wasn’t granted, so you’re still signed '
                'out. Use your email or try $_provider again.',
            ar:
                'لم يُمنح إذن $_provider، لذلك ما زلت غير مسجّل الدخول. '
                'استخدم بريدك الإلكتروني أو جرّب $_provider مرة أخرى.',
          ),
        ),
        (
          GoogleSignInOutcome.failed,
          look.pick(
            en:
                '$_provider sign-in failed. You’re still signed out. '
                'Try $_provider again or use your email.',
            ar:
                'تعذّر تسجيل الدخول باستخدام $_provider. '
                'ما زلت غير مسجّل الدخول. '
                'جرّب $_provider مرة أخرى أو استخدم بريدك الإلكتروني.',
          ),
        ),
      ]) {
        auth
          ..googleGate = Completer<void>()
          ..inner.nextGoogleOutcome = outcome;
        // Later attempts start under a taller note. Where the page scrolls,
        // its end then clamps and the app bar fades back from scrolled-under.
        await look.tap(
          tester,
          google,
          settles: outcome == GoogleSignInOutcome.canceled,
        );
        final pending = look.pick(
          en: 'Connecting to $_provider…',
          ar: 'جارٍ الاتصال بحساب $_provider…',
        );
        await look.expectSound(tester, shows: [pending], announces: pending);

        auth.googleGate!.complete();
        await tester.pumpAndSettle();
        await look.expectSound(
          tester,
          shows: [
            note,
            google,
            if (screen == 'Welcome')
              look.pick(
                en: 'Sign in with email',
                ar: 'تسجيل الدخول بالبريد الإلكتروني',
              ),
          ],
          announces: note,
        );
      }
    });
  }

  eachScreenVariant('Google name step', (tester, look) async {
    final auth = look.repository()
      ..inner.googleSharesName = false
      ..registerGate = Completer<void>();
    await look.pump(tester, authRepository: auth);
    await look.openRegister(tester);
    await look.tap(
      tester,
      look.pick(
        en: 'Continue with $_provider',
        ar: 'المتابعة باستخدام $_provider',
      ),
    );
    final shows = look.pick(
      en: [
        'Add your display name',
        '$_provider didn’t share a name we can use. '
            'Enter the name Dawr should show for you.',
        'Service Provider',
        'Finish registration',
        'Cancel',
      ],
      ar: [
        'أضف اسمك المعروض',
        'لم يشارك $_provider اسمًا يمكننا استخدامه. '
            'أدخل الاسم الذي تريد أن يظهر في دور.',
        'مقدّم خدمة',
        'إكمال التسجيل',
        'إلغاء',
      ],
    );
    await look.expectSound(tester, shows: shows);

    await look.tap(tester, look.messages.resumeAction);
    await look.expectSound(
      tester,
      shows: [look.nameError],
      announces: look.nameError,
    );

    await tester.enterText(find.byType(TextField), 'Nour');
    await tester.pumpAndSettle();
    await look.expectSound(tester, shows: shows);

    await look.tap(tester, look.messages.resumeAction, settles: true);
    await look.expectSound(
      tester,
      shows: [shows.first],
      announces: look.messages.registerPending,
    );
  });
}

const _provider = '\u2066Google\u2069';
const _unavailable = ApiFailure(errorCode: 'service_unavailable');

extension on ScreenLook {
  String get nameError => pick(
    en: 'Enter a name of 2 to 50 characters.',
    ar: 'أدخل اسمًا من ٢ إلى ٥٠ حرفًا.',
  );

  FlakyAuthRepository repository({bool signedIn = false}) {
    final now = DateTime.utc(2026, 12, 20, 12);
    final inner = FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: signedIn ? AuthUser(uid: 'u1', lastAuthAt: now) : null,
    );
    addTearDown(inner.dispose);
    return FlakyAuthRepository(inner);
  }

  Future<void> openRegister(WidgetTester tester) async {
    await tap(tester, messages.getStartedAction);
    await tap(tester, messages.roleProviderLabel);
    await tap(tester, messages.continueAction);
  }

  Future<void> fill(WidgetTester tester, {String? name = 'Nour'}) async {
    for (final (label, text) in [
      if (name != null) (messages.nameLabel, name),
      (messages.emailLabel, 'nour@example.com'),
      (messages.passwordLabel, 'password123'),
    ]) {
      await tester.enterText(findField(label), text);
    }
    await tester.pumpAndSettle();
  }
}
