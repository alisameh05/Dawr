import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

/// What the approved Stitch screens show, asserted on the running app.
void main() {
  _eachVariant('Welcome explains how Dawr works', (tester, look) async {
    await look.pump(tester);
    for (final text in look.pick(
      en: ['Wait without the line', 'How Dawr works', 'Scan', 'Get called'],
      ar: [
        'انتظر دورك بلا طابور',
        'كيف يعمل دور',
        'امسح الرمز',
        'استعد للنداء',
      ],
    )) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  _eachVariant('The Settings label is never clipped', (tester, look) async {
    await look.pump(tester);
    final label = tester.renderObject<RenderBox>(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(look.pick(en: 'Settings', ar: 'الإعدادات')),
      ),
    );
    expect(
      label.size.height,
      greaterThanOrEqualTo(label.getMaxIntrinsicHeight(label.size.width)),
    );
  });

  _eachVariant('Account types say what each one is for', (tester, look) async {
    await look.pump(tester, user: 'new');
    final customer = look.pick(
      en: 'Customer\nJoin queues and track your turn',
      ar: 'عميل\nانضم إلى الطوابير وتابع دورك',
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(customer)),
      isSemantics(
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: false,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(
      find.text(
        look.pick(
          en: 'Manage queues or serve visitors',
          ar: 'أدر الطوابير أو اخدم الزوار',
        ),
      ),
      findsOneWidget,
    );
  });

  _eachVariant('Providers see what creating and joining mean', (
    tester,
    look,
  ) async {
    await look.pump(tester, user: 'provider');
    for (final text in look.pick(
      en: [
        'Set up your venue, create queues, and manage your team as an admin.',
        'Use an invite from your admin to work on assigned queues.',
      ],
      ar: [
        'جهّز مكانك وأنشئ الطوابير وأدر فريقك كمسؤول.',
        'استخدم دعوة من المسؤول للعمل على الطوابير المخصّصة لك.',
      ],
    )) {
      expect(find.text(text), findsOneWidget);
    }
  });

  _eachVariant('Home without Tickets says what to do next', (
    tester,
    look,
  ) async {
    await look.pump(tester, user: 'customer');
    expect(
      find.text(look.pick(en: 'No active tickets', ar: 'لا توجد تذاكر نشطة')),
      findsOneWidget,
    );
    expect(find.byType(QueueCodeField), findsOneWidget);
  });

  _eachVariant('The Paper Pass leads with people ahead in words', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'customer');
    for (var guest = 0; guest < 3; guest++) {
      backend.joinQueue('guest_$guest', 'Guest', FakeBackend.primaryCode);
    }
    backend.joinQueue(_customer, 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    expect(
      find.text(look.pick(en: '3 people ahead', ar: 'أمامك ٣ أشخاص')),
      findsOneWidget,
    );

    backend
      ..callNext(FakeBackend.primaryQueueId)
      ..skip(FakeBackend.primaryQueueId)
      ..callNext(FakeBackend.primaryQueueId)
      ..skip(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(
      find.text(look.pick(en: '1 person ahead', ar: 'أمامك شخص واحد')),
      findsOneWidget,
    );

    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.paused);
    await tester.pumpAndSettle();
    expect(
      find.text(look.pick(en: 'Your place is saved', ar: 'مكانك محفوظ')),
      findsOneWidget,
    );
  });

  _eachVariant('Leaving asks first and favors staying', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    backend.joinQueue(_customer, 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    final leave = find.text(look.pick(en: 'Leave queue', ar: 'مغادرة الطابور'));
    await tester.ensureVisible(leave);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    expect(
      find.text(look.pick(en: 'Leave this queue?', ar: 'مغادرة هذا الطابور؟')),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(
        DawrPrimaryButton,
        look.pick(en: 'Keep my place', ar: 'الاحتفاظ بمكاني'),
      ),
      findsOneWidget,
    );
  });

  _eachVariant('A missed Ticket keeps its venue and the way back', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'customer');
    backend.joinQueue(_customer, 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend.skip(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    final missed = find.byKey(const Key('missed_ticket'));
    for (final text in look.pick(
      en: [
        'Engineering Student Affairs Office',
        'Certificates Window',
        'A-001',
        'Missed',
        'Your turn was missed. Only staff can recall this ticket.',
      ],
      ar: [
        'شؤون الطلاب - كلية الهندسة',
        'شباك الشهادات',
        'A-001',
        'فاتك الدور',
        'فاتك دورك. يمكن للموظف فقط إعادة النداء على التذكرة.',
      ],
    )) {
      expect(
        find.descendant(of: missed, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
  });

  _eachVariant('The desk names its venue, its Queue and who is next', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'staff');
    final switcher = find.byKey(const Key('staff_queue_switcher'));
    expect(
      find.descendant(
        of: switcher,
        matching: find.text(
          look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
        ),
      ),
      findsOneWidget,
    );
    expect(find.textContaining(FakeBackend.primaryQueueId), findsNothing);
    expect(
      find.text(
        look.pick(
          en: 'Engineering Student Affairs Office',
          ar: 'شؤون الطلاب - كلية الهندسة',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        look.pick(
          en: 'Ready when the next visitor arrives',
          ar: 'جاهز عند وصول الزائر التالي',
        ),
      ),
      findsOneWidget,
    );

    expect(
      tester.getSemantics(find.byKey(const Key('staff_no_active'))),
      isSemantics(isHeader: true),
    );

    backend
      ..joinQueue('guest_1', 'Mona', FakeBackend.primaryCode)
      ..joinQueue('guest_2', 'Karim', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    expect(
      find.text(
        look.pick(
          en: 'Next in line: \u2066A-001\u2069 · Mona',
          ar: 'التالي في الدور: \u2066A-001\u2069 · Mona',
        ),
      ),
      findsOneWidget,
    );
    final secondRow = find.text(look.pick(en: '#2', ar: '#٢'));
    await tester.scrollUntilVisible(
      secondRow,
      100,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('staff_desk_list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(secondRow, findsOneWidget);
  });

  _eachVariant('Marking absent is destructive and easy to back out of', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'staff');
    backend.joinQueue('guest_1', 'Mona', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(
        find.descendant(
          of: find.byKey(const Key('staff_active_ticket')),
          matching: find.textContaining('A-001'),
        ),
      ),
      isSemantics(isHeader: true),
    );
    final absent = find.byKey(const Key('staff_action_absent'));
    await tester.ensureVisible(absent);
    await tester.tap(absent);
    await tester.pumpAndSettle();
    expect(
      tester.widget(find.byKey(const Key('staff_sheet_confirm'))),
      isA<DawrDestructiveButton>(),
    );
    final keep = find.text(
      look.pick(en: 'Keep waiting', ar: 'متابعة الانتظار'),
    );
    await tester.ensureVisible(keep);
    await tester.tap(keep);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);
  });

  _eachVariant('Adding a walk-in says what the visitor will get', (
    tester,
    look,
  ) async {
    await look.pump(tester, user: 'staff');
    final add = find.byKey(const Key('staff_action_walkin'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      find.text(
        look.pick(
          en: 'Walk-ins get the next number in the same line. They don’t receive app alerts.',
          ar: 'يحصل الزائر المباشر على الرقم التالي في الطابور نفسه، ولا تصله تنبيهات التطبيق.',
        ),
      ),
      findsOneWidget,
    );
  });

  _eachVariant('The review form says who can read it', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    backend.joinQueue(_customer, 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend
      ..startServing(FakeBackend.primaryQueueId)
      ..complete(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(
      find.text(
        look.pick(
          en: 'Only venue admins can read this review. It is final once sent.',
          ar: 'لا يطّلع على هذا التقييم سوى مسؤولي المكان، ويصبح نهائيًا بمجرد إرساله.',
        ),
      ),
      findsOneWidget,
    );
  });

  _eachVariant('Reports lead with the people served', (tester, look) async {
    await look.pump(tester, user: 'admin');
    await tester.tap(find.byKey(const Key('dawr_nav_tab_2')));
    await tester.pumpAndSettle();
    final hero = find.byKey(const Key('analytics_hero'));
    for (final text in look.pick(
      en: ['6', 'Served', 'Avg wait', 'Completion rate', 'Missed'],
      ar: ['٦', 'تمت خدمتهم', 'متوسط الانتظار', 'نسبة الإتمام', 'فائتة'],
    )) {
      expect(
        find.descendant(of: hero, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
  });
}

const _customer = 'design_customer';

typedef _Body = Future<void> Function(WidgetTester tester, _Look look);

/// Runs [body] in both languages, both themes and at 1× and 2× text.
void _eachVariant(String description, _Body body) {
  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$description (${brightness.name} $language ${scale}x)', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          await body(tester, _Look(language, brightness, scale));
          expect(tester.takeException(), isNull);
          semantics.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }
}

final class _Look {
  const _Look(this.language, this.brightness, this.textScale);

  final String language;
  final Brightness brightness;
  final double textScale;

  T pick<T>({required T en, required T ar}) => language == 'ar' ? ar : en;

  /// Pumps the app signed in as [user], or signed out when it is null.
  Future<FakeBackend> pump(WidgetTester tester, {String? user}) async {
    final now = DateTime.utc(2026, 12, 20, 12);
    final clock = FixedClock(now);
    final isMember = user == 'staff' || user == 'admin';
    final uid = user == 'admin' ? FakeBackend.primaryAdminUid : 'design_$user';
    final auth = FakeAuthRepository(
      clock: clock,
      initialUser: user == null ? null : AuthUser(uid: uid, lastAuthAt: now),
      initialProfile: user == null || user == 'new'
          ? null
          : UserAccount(
              uid: uid,
              role: user == 'customer'
                  ? AccountRole.customer
                  : AccountRole.serviceProvider,
              displayName: 'Nour',
              language: language,
              orgId: isMember ? FakeBackend.primaryOrgId : null,
              memberRole: switch (user) {
                'staff' => MemberRole.staff,
                'admin' => MemberRole.admin,
                _ => null,
              },
              assignedQueueIds: [
                if (user == 'staff') FakeBackend.primaryQueueId,
              ],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            ),
    );
    addTearDown(auth.dispose);
    await pumpDawrApp(
      tester,
      clock: clock,
      authRepository: auth,
      locales: [Locale(language)],
      brightness: brightness,
      textScale: textScale,
    );
    return ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(fakeBackendProvider);
  }
}
