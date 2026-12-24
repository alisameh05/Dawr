import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';

/// Every state of the sign-in, registration, password reset and email
/// verification screens, in both languages and themes and at 1× and 2× text.
///
/// The default test font is kept on purpose: its solid glyphs give the contrast
/// check true colors, and its wide ones make the overflow check stricter.
void main() {
  _eachVariant('Session restore', (tester, look) async {
    final auth = look.repository(signedIn: true)
      ..profileGate = Completer<void>()
      ..profileErrors.add(_unavailable);
    await look.pump(tester, auth);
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

  _eachVariant('Session error offline', (tester, look) async {
    look.connectivity.online = false;
    await look.pump(
      tester,
      look.repository(signedIn: true)..profileErrors.add(_unavailable),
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

  _eachVariant('Welcome and role choice', (tester, look) async {
    await look.pump(tester, look.repository());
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

  _eachVariant('Registration', (tester, look) async {
    final auth = look.repository()..signUpGate = Completer<void>();
    await look.pump(tester, auth);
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
        en: ['Sign in instead', 'Forgot password?'],
        ar: ['تسجيل الدخول بدلًا من ذلك', 'نسيت كلمة المرور؟'],
      ),
      announces: look.pick(
        en:
            'We couldn’t create an account with this email. '
            'Try signing in or resetting your password.',
        ar:
            'تعذّر إنشاء حساب بهذا البريد الإلكتروني. '
            'جرّب تسجيل الدخول أو إعادة تعيين كلمة المرور.',
      ),
    );
  });

  _eachVariant('Sign-in', (tester, look) async {
    final auth = look.repository()..signInGate = Completer<void>();
    await look.pump(tester, auth);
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

  _eachVariant('Finishing registration', (tester, look) async {
    final auth = look.repository(signedIn: true)
      ..registerGate = Completer<void>()
      ..registerErrors.add(_unavailable);
    await look.pump(tester, auth);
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

  _eachVariant('Password reset', (tester, look) async {
    final auth = look.repository()..resetGate = Completer<void>();
    await look.pump(tester, auth);
    await look.tap(tester, look.messages.signInAction);
    final forgot = look.pick(en: 'Forgot password?', ar: 'نسيت كلمة المرور؟');
    await look.expectSound(tester, shows: [forgot]);

    await look.tap(tester, forgot);
    final send = look.pick(
      en: 'Send reset link',
      ar: 'إرسال رابط إعادة التعيين',
    );
    final back = look.pick(
      en: 'Back to sign in',
      ar: 'العودة إلى تسجيل الدخول',
    );
    final form = look.pick(
      en: [
        'Reset your password',
        'Enter your email to request a reset link. No sign-in is needed.',
      ],
      ar: [
        'إعادة تعيين كلمة المرور',
        'أدخل بريدك الإلكتروني لطلب رابط إعادة التعيين. '
            'لا يلزم تسجيل الدخول.',
      ],
    );
    await look.expectSound(
      tester,
      shows: [
        ...form,
        send,
        back,
        look.pick(
          en: 'We’ll send instructions if an account matches this address.',
          ar: 'سنرسل التعليمات إذا كان هناك حساب مرتبط بهذا العنوان.',
        ),
      ],
    );

    await look.tap(tester, send);
    final invalid = look.pick(
      en: 'Enter a valid email address.',
      ar: 'أدخل بريدًا إلكترونيًا صحيحًا.',
    );
    await look.expectSound(tester, shows: [invalid], announces: invalid);

    await look.fill(tester, name: null, password: null);
    await look.tap(tester, send, settles: true);
    final pending = look.pick(en: 'Sending…', ar: 'جارٍ الإرسال…');
    await look.expectSound(tester, shows: [...form, back], announces: pending);

    auth.resetErrors.add(_unavailable);
    auth.resetGate!.complete();
    await tester.pumpAndSettle();
    final failed = look.pick(
      en: 'We couldn’t send your reset request right now. Please try again.',
      ar: 'تعذّر إرسال طلب إعادة التعيين الآن. يرجى المحاولة مرة أخرى.',
    );
    final retry = look.pick(en: 'Retry', ar: 'إعادة المحاولة');
    await look.expectSound(tester, shows: [retry], announces: failed);

    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: look.pick(
        en: [
          'You’re offline. Connect to the internet to request a link. '
              'Nothing is sent automatically.',
        ],
        ar: [
          'أنت غير متصل. اتصل بالإنترنت لطلب الرابط. '
              'لن يُرسل أي شيء تلقائيًا.',
        ],
      ),
      announces: null,
    );
    look.connectivity.online = true;
    await tester.pumpAndSettle();

    await look.tap(tester, retry, settles: true);
    final accepted = look.pick(
      en:
          'If an account matches that email, you’ll receive a reset link. '
          'Check your inbox and spam folder.',
      ar:
          'إذا كان هناك حساب مرتبط بهذا البريد الإلكتروني، فسيصلك رابط '
          'إعادة التعيين. راجع صندوق الوارد والرسائل غير المرغوب فيها.',
    );
    await look.expectSound(
      tester,
      shows: [
        look.pick(en: 'Check your email', ar: 'راجع بريدك الإلكتروني'),
        accepted,
        back,
      ],
      announces: accepted,
    );
  });

  _eachVariant('Email verification', (tester, look) async {
    final auth = look.repository()..verificationGate = Completer<void>();
    await look.pump(tester, auth);
    await look.openRegister(tester);
    await look.fill(tester);
    await look.tap(tester, look.messages.registerProviderAction);
    final check = look.pick(en: 'Check again', ar: 'إعادة التحقق');
    final resend = look.pick(
      en: 'Resend verification link',
      ar: 'إعادة إرسال رابط التأكيد',
    );
    const email = '\u2066nour@example.com\u2069';
    final notice = [
      ...look.pick(
        en: [
          'Verify your email',
          'Check your inbox at $email and open the verification link before '
              'creating or joining an organization.',
          'Management tools unlock after verification.',
          'Service Provider',
          'Sign out',
        ],
        ar: [
          'أكّد بريدك الإلكتروني',
          'راجع صندوق الوارد على $email وافتح رابط التأكيد قبل إنشاء منشأة '
              'أو الانضمام إليها.',
          'تُتاح أدوات الإدارة بعد تأكيد البريد الإلكتروني.',
          'مقدّم خدمة',
          'تسجيل الخروج',
        ],
      ),
      check,
      resend,
    ];
    final sending = look.pick(
      en: 'Sending verification link…',
      ar: 'جارٍ إرسال رابط التأكيد…',
    );
    await look.expectSound(tester, shows: notice, announces: sending);

    auth.verificationGate!.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: notice,
      announces: look.pick(
        en: 'Verification link sent. Check your inbox and spam folder.',
        ar: 'أُرسل رابط التأكيد. راجع صندوق الوارد والرسائل غير المرغوب فيها.',
      ),
    );

    // Acts in a window too tall to scroll: a shorter note would otherwise clamp
    // the page and fade the app bar back, hiding what the screen itself does.
    Future<void> act(String label) async {
      final phone = tester.view.physicalSize;
      tester.view.physicalSize = Size(phone.width, 4000);
      await tester.pumpAndSettle();
      await look.tap(tester, label, settles: true);
      tester.view.physicalSize = phone;
      await tester.pumpAndSettle();
    }

    auth.refreshGate = Completer<void>();
    await act(check);
    await look.expectSound(
      tester,
      shows: notice,
      announces: look.pick(
        en: 'Checking verification…',
        ar: 'جارٍ التحقق من التأكيد…',
      ),
    );

    auth.refreshGate!.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: notice,
      announces: look.pick(
        en:
            'Your email isn’t verified yet. Open the link in the email, then '
            'check again.',
        ar:
            'لم يُؤكَّد بريدك الإلكتروني بعد. افتح الرابط في الرسالة، ثم أعد '
            'التحقق.',
      ),
    );

    auth.refreshErrors.add(_unavailable);
    await act(check);
    await look.expectSound(
      tester,
      shows: notice,
      announces: look.messages.errorServiceUnavailable,
    );

    auth.verificationErrors.add(_unavailable);
    await act(resend);
    await look.expectSound(
      tester,
      shows: notice,
      announces: look.pick(
        en: 'We couldn’t send the verification link. Resend it to try again.',
        ar: 'تعذّر إرسال رابط التأكيد. أعد إرساله للمحاولة مرة أخرى.',
      ),
    );

    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: look.pick(
        en: [
          'You’re offline. Connect to the internet to verify your email. '
              'Nothing is sent automatically.',
        ],
        ar: [
          'أنت غير متصل. اتصل بالإنترنت لتأكيد بريدك الإلكتروني. '
              'لن يُرسل أي شيء تلقائيًا.',
        ],
      ),
      announces: null,
    );
  });

  for (final (screen, open) in [
    ('Welcome', (_Look look, WidgetTester tester) async {}),
    (
      'Register',
      (_Look look, WidgetTester tester) => look.openRegister(tester),
    ),
    (
      'Sign-in',
      (_Look look, WidgetTester tester) =>
          look.tap(tester, look.messages.signInAction),
    ),
  ]) {
    _eachVariant('Google on $screen', (tester, look) async {
      final auth = look.repository();
      await look.pump(tester, auth);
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

  _eachVariant('Google name step', (tester, look) async {
    final auth = look.repository()
      ..inner.googleSharesName = false
      ..registerGate = Completer<void>();
    await look.pump(tester, auth);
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

void _eachVariant(
  String description,
  Future<void> Function(WidgetTester tester, _Look look) body,
) {
  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$description (${brightness.name} $language ${scale}x)', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          final look = _Look(language, brightness, scale);
          addTearDown(look.connectivity.close);
          await body(tester, look);
          semantics.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }
}

final class _Look {
  _Look(this.language, this.brightness, this.textScale);

  final String language;
  final Brightness brightness;
  final double textScale;
  final connectivity = SwitchableConnectivity();

  late final messages = lookupAppLocalizations(Locale(language));

  String get nameError => pick(
    en: 'Enter a name of 2 to 50 characters.',
    ar: 'أدخل اسمًا من ٢ إلى ٥٠ حرفًا.',
  );

  T pick<T>({required T en, required T ar}) => language == 'ar' ? ar : en;

  FlakyAuthRepository repository({bool signedIn = false}) {
    final now = DateTime.utc(2026, 12, 20, 12);
    final inner = FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: signedIn ? AuthUser(uid: 'u1', lastAuthAt: now) : null,
    );
    addTearDown(inner.dispose);
    return FlakyAuthRepository(inner);
  }

  Future<void> pump(WidgetTester tester, AuthRepository auth) => pumpDawrApp(
    tester,
    authRepository: auth,
    connectivity: connectivity,
    locales: [Locale(language)],
    brightness: brightness,
    textScale: textScale,
  );

  Future<void> openRegister(WidgetTester tester) async {
    await tap(tester, messages.getStartedAction);
    await tap(tester, messages.roleProviderLabel);
    await tap(tester, messages.continueAction);
  }

  Future<void> fill(
    WidgetTester tester, {
    String? name = 'Nour',
    String? password = 'password123',
  }) async {
    for (final (label, text) in [
      if (name != null) (messages.nameLabel, name),
      (messages.emailLabel, 'nour@example.com'),
      if (password != null) (messages.passwordLabel, password),
    ]) {
      await tester.enterText(findField(label), text);
    }
    await tester.pumpAndSettle();
  }

  /// Taps [label]. With [settles], the result must be still within a few
  /// frames, as reduced motion asks.
  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settles = false,
  }) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    if (settles) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
    }
    await tester.pumpAndSettle();
  }

  /// Checks everything on the current page, visible or not.
  ///
  /// [announces] is the only live text allowed; an empty string means none and
  /// null skips the check where two changes were announced in turn.
  Future<void> expectSound(
    WidgetTester tester, {
    required List<String> shows,
    String? announces = '',
  }) async {
    expect(tester.takeException(), isNull);
    for (final text in shows) {
      expect(find.text(text), findsWidgets, reason: text);
      expect(
        Directionality.of(tester.element(find.text(text).first)),
        pick(en: TextDirection.ltr, ar: TextDirection.rtl),
      );
      expect(
        Theme.of(tester.element(find.text(text).first)).brightness,
        brightness,
      );
    }
    if (announces != null) {
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        [if (announces.isNotEmpty) announces],
      );
    }
    // A tall window shows the whole page at once. Scrolled to an edge instead,
    // a control cut in half would count as a small target.
    final phone = tester.view.physicalSize;
    tester.view.physicalSize = Size(phone.width, 4000);
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    tester.view.physicalSize = phone;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }
}
