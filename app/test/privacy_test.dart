import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;
import 'support/screen_checks.dart';

/// Records each launch and answers with [result], once [gate] completes.
final class _Launcher implements ExternalLinkLauncher {
  final launched = <String>[];
  bool result = true;
  Completer<void>? gate;

  @override
  Future<bool> openExternalHttps(Uri uri) async {
    launched.add(uri.toString());
    await gate?.future;
    return result;
  }
}

final _welcome = find.byKey(const Key('dawr_welcome_screen'));
final _privacy = find.byKey(const Key('dawr_privacy'));

const _failed = 'We couldn’t open the full policy. Try again.';
final _openButton = find.widgetWithText(OutlinedButton, 'Open full policy');

Future<void> _openFromWelcome(WidgetTester tester, _Launcher launcher) async {
  await pumpDawrApp(tester, linkLauncher: launcher);
  await _tap(tester, find.text('Privacy policy'));
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  eachScreenVariant('Privacy summary', (tester, look) async {
    final launcher = _Launcher()..result = false;
    await look.pump(tester, linkLauncher: launcher);
    await look.tap(
      tester,
      look.pick(en: 'Privacy policy', ar: 'سياسة الخصوصية'),
    );
    final points = look.pick(
      en: [
        (
          'Account email hidden from the desk',
          'Your sign-in email is never shown to service desk staff.',
        ),
        (
          'Ticket and display name only',
          'Staff only see your ticket number and display name to call your '
              'turn.',
        ),
        (
          'Erased within 24 hours of deletion',
          'Your live personal data is permanently removed within 24 hours of '
              'deleting your account.',
        ),
        (
          'Encrypted backups for up to 30 days',
          'Encrypted system backups expire automatically after 30 days.',
        ),
      ],
      ar: [
        (
          'بريد حسابك مخفي عن الشباك',
          'لا يظهر بريدك المستخدم لتسجيل الدخول لموظفي الشباك أبدًا.',
        ),
        (
          'رقم التذكرة واسم العرض فقط',
          'لا يرى الموظفون سوى رقم تذكرتك واسم العرض عند مناداة دورك.',
        ),
        (
          'المسح خلال ٢٤ ساعة من الحذف',
          'تُمسح بياناتك الشخصية المباشرة نهائيًا خلال ٢٤ ساعة من حذف حسابك.',
        ),
        (
          'نسخ احتياطية مشفّرة لمدة تصل إلى ٣٠ يومًا',
          'تنتهي صلاحية النسخ الاحتياطية المشفّرة للنظام تلقائيًا بعد ٣٠ يومًا.',
        ),
      ],
    );
    final title = look.pick(en: 'Privacy policy', ar: 'سياسة الخصوصية');
    final action = look.pick(en: 'Open full policy', ar: 'عرض السياسة الكاملة');
    final shows = [
      title,
      look.pick(
        en: 'A quick summary of how Dawr protects your account and queue data.',
        ar: 'ملخص سريع لطريقة حماية دور لحسابك وبيانات الطابور.',
      ),
      for (final (heading, body) in points) ...[heading, body],
      action,
    ];
    await look.expectSound(tester, shows: shows);
    expect(
      tester.getSemantics(find.text(title)).flagsCollection.isHeader,
      isTrue,
    );
    // Each point is read as one stop: its title, then its explanation.
    for (final (heading, body) in points) {
      expect(tester.getSemantics(find.text(heading)).label, '$heading\n$body');
    }

    await look.tap(tester, action);
    final failed = look.pick(
      en: 'We couldn’t open the full policy. Try again.',
      ar: 'تعذّر فتح السياسة الكاملة. حاول مرة أخرى.',
    );
    await look.expectSound(
      tester,
      shows: [...shows, failed],
      announces: failed,
    );
  });

  testWidgets('opens from Welcome while signed out and Back returns', (
    tester,
  ) async {
    await pumpDawrApp(tester);
    await _tap(tester, find.text('Privacy policy'));

    expect(_privacy, findsOneWidget);
    for (final text in [
      'Privacy policy',
      'A quick summary of how Dawr protects your account and queue data.',
      'Account email hidden from the desk',
      'Your sign-in email is never shown to service desk staff.',
      'Ticket and display name only',
      'Staff only see your ticket number and display name to call your turn.',
      'Erased within 24 hours of deletion',
      'Your live personal data is permanently removed within 24 hours of '
          'deleting your account.',
      'Encrypted backups for up to 30 days',
      'Encrypted system backups expire automatically after 30 days.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }

    await _tap(tester, find.byType(BackButton));
    expect(_welcome, findsOneWidget);
    expect(_privacy, findsNothing);
  });

  testWidgets('opens from Welcome while offline', (tester) async {
    final connectivity = SwitchableConnectivity()..online = false;
    addTearDown(connectivity.close);
    await pumpDawrApp(tester, connectivity: connectivity);
    await _tap(tester, find.text('Privacy policy'));
    expect(_privacy, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (start, language, link, action, url) in [
    (
      'en',
      null,
      'Privacy policy',
      'Open full policy',
      'https://dawr-prod.web.app/privacy#en',
    ),
    (
      'ar',
      null,
      'سياسة الخصوصية',
      'عرض السياسة الكاملة',
      'https://dawr-prod.web.app/privacy#ar',
    ),
    (
      'en',
      'العربية',
      'سياسة الخصوصية',
      'عرض السياسة الكاملة',
      'https://dawr-prod.web.app/privacy#ar',
    ),
    (
      'ar',
      'English',
      'Privacy policy',
      'Open full policy',
      'https://dawr-prod.web.app/privacy#en',
    ),
  ]) {
    testWidgets('opens the full policy in the app language '
        '($start${language == null ? '' : ', then $language'})', (
      tester,
    ) async {
      final launcher = _Launcher();
      await pumpDawrApp(
        tester,
        locales: [Locale(start)],
        linkLauncher: launcher,
      );
      if (language != null) await _tap(tester, find.text(language));
      await _tap(tester, find.text(link));
      await _tap(tester, find.text(action));

      expect(launcher.launched, [url]);
    });
  }

  testWidgets('a failed launch is announced until a later one opens', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final launcher = _Launcher()..result = false;
    await _openFromWelcome(tester, launcher);
    expect(find.text(_failed), findsNothing);

    await _tap(tester, _openButton);
    final status = tester.getSemantics(find.text(_failed));
    expect(status.flagsCollection.isLiveRegion, isTrue);
    expect(status.parent!.getSemanticsData().role, SemanticsRole.alert);

    launcher.result = true;
    await _tap(tester, _openButton);
    expect(find.text(_failed), findsNothing);
    expect(launcher.launched, hasLength(2));
    semantics.dispose();
  });

  testWidgets('waits for one launch before allowing another', (tester) async {
    final launcher = _Launcher()..result = false;
    await _openFromWelcome(tester, launcher);
    await _tap(tester, _openButton);
    expect(find.text(_failed), findsOneWidget);

    launcher.gate = Completer<void>();
    await _tap(tester, _openButton);
    expect(find.text(_failed), findsNothing);
    expect(tester.widget<OutlinedButton>(_openButton).onPressed, isNull);
    await tester.tap(_openButton, warnIfMissed: false);
    expect(launcher.launched, hasLength(2));

    launcher.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(_failed), findsOneWidget);
    expect(tester.widget<OutlinedButton>(_openButton).onPressed, isNotNull);
  });

  testWidgets('a launch that fails after leaving is dropped', (tester) async {
    final launcher = _Launcher()
      ..result = false
      ..gate = Completer<void>();
    await _openFromWelcome(tester, launcher);
    await _tap(tester, _openButton);
    await _tap(tester, find.byType(BackButton));

    launcher.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_welcome, findsOneWidget);
    expect(find.text(_failed), findsNothing);
  });

  testWidgets('a deep link while signed out goes Back to Welcome', (
    tester,
  ) async {
    await pumpDawrApp(tester, initialLocation: AppRoutes.privacy);
    expect(_privacy, findsOneWidget);

    await _tap(tester, find.byType(BackButton));
    expect(_welcome, findsOneWidget);
    expect(_privacy, findsNothing);
  });

  testWidgets('a deep link as a Customer goes Back to Customer home', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 20, 12);
    final auth = FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: AuthUser(uid: 'u1', lastAuthAt: now),
      initialProfile: UserAccount(
        uid: 'u1',
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'en',
        orgId: null,
        memberRole: null,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
    addTearDown(auth.dispose);
    await pumpDawrApp(
      tester,
      authRepository: auth,
      initialLocation: AppRoutes.privacy,
    );
    expect(_privacy, findsOneWidget);

    await _tap(tester, find.byType(BackButton));
    expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    expect(_privacy, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
