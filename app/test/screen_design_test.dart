import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/ticket_harness.dart';
import 'support/variants.dart';

/// What the approved Stitch screens show, asserted on the running app.
void main() {
  eachVariant('Welcome explains how Dawr works', (tester, look) async {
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

  eachVariant('The Settings label is never clipped', (tester, look) async {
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

  eachVariant('Account types say what each one is for', (tester, look) async {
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

  eachVariant('Providers see what creating and joining mean', (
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

  eachVariant('Home without Tickets says what to do next', (
    tester,
    look,
  ) async {
    await look.pump(tester, user: 'customer');
    expect(
      find.text(look.pick(en: 'No active tickets', ar: 'لا توجد تذاكر نشطة')),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(
        DawrPrimaryButton,
        look.pick(en: 'Scan QR', ar: 'مسح رمز QR'),
      ),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(
        DawrSecondaryButton,
        look.pick(en: 'Enter code', ar: 'أدخل الرمز'),
      ),
      findsOneWidget,
    );
  });

  eachVariant('The Paper Pass leads with people ahead in words', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'customer');
    for (var guest = 0; guest < 3; guest++) {
      backend.joinQueue('guest_$guest', 'Guest', FakeBackend.primaryCode);
    }
    backend.joinQueue(variantCustomer, 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    final threeAhead = find.text(
      look.pick(en: '3 people ahead', ar: 'أمامك ٣ أشخاص'),
    );
    // The Home card says it, and so does the pass it opens.
    expect(threeAhead, findsOneWidget);
    await scrollAndTap(tester, find.byType(TicketNumber));
    expect(threeAhead, findsOneWidget);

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

  eachVariant('Leaving asks first and favors staying', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    backend.joinQueue(variantCustomer, 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.byType(TicketNumber));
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

  eachVariant('A missed Ticket keeps its venue and the way back', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'customer');
    final ticket = backend.joinQueue(
      variantCustomer,
      'Nour',
      FakeBackend.primaryCode,
    );
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend.skip(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    final card = outcomeCard(ticket);
    final texts = look.pick(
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
    );
    for (final text in texts) {
      expect(
        find.descendant(of: card, matching: find.text(text)),
        findsOneWidget,
        reason: 'card: $text',
      );
    }

    await scrollAndTap(tester, card);
    final missed = find.byKey(const Key('missed_ticket'));
    for (final text in texts) {
      expect(
        find.descendant(of: missed, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
  });

  eachVariant('The desk names its venue, its Queue and who is next', (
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
    if (find
        .text(
          look.pick(
            en: 'Ready when the next visitor arrives',
            ar: 'جاهز عند وصول الزائر التالي',
          ),
        )
        .evaluate()
        .isEmpty) {
      await tester.scrollUntilVisible(
        find.text(
          look.pick(
            en: 'Ready when the next visitor arrives',
            ar: 'جاهز عند وصول الزائر التالي',
          ),
        ),
        100,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
    }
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

  eachVariant('Marking absent is destructive and easy to back out of', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'staff');
    backend.joinQueue('guest_1', 'Mona', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    final activeTicket = find.byKey(const Key('staff_active_ticket'));
    if (activeTicket.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        activeTicket,
        100,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
    }
    expect(
      tester.getSemantics(
        find.descendant(
          of: activeTicket,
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

  eachVariant('Adding a walk-in says what the visitor will get', (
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

  eachVariant('The review form says who can read it', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    final ticket = backend.joinQueue(
      variantCustomer,
      'Nour',
      FakeBackend.primaryCode,
    );
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend
      ..startServing(FakeBackend.primaryQueueId)
      ..complete(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, outcomeCard(ticket));
    await scrollAndTap(
      tester,
      find.byKey(const Key('leave_private_review_button')),
    );
    expect(
      find.textContaining(
        look.pick(
          en: 'Only venue admins can read this review. It is final once sent and open until',
          ar: 'لا يطّلع على هذا التقييم سوى مسؤولي المكان، ويصبح نهائيًا بمجرد إرساله ومتاحًا حتى',
        ),
      ),
      findsOneWidget,
    );
  });

  eachVariant('Reports lead with the people served', (tester, look) async {
    await look.pump(tester, user: 'admin');
    await tester.tap(find.byKey(const Key('dawr_nav_tab_2')));
    await tester.pumpAndSettle();
    final hero = find.byKey(const Key('analytics_hero'));
    for (final text in look.pick(
      en: ['8', 'Served', 'Avg wait', 'Completion rate', 'Missed'],
      ar: ['٨', 'تمت خدمتهم', 'متوسط الانتظار', 'نسبة الإتمام', 'فائتة'],
    )) {
      expect(
        find.descendant(of: hero, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
    final originalSize = tester.view.physicalSize;
    tester.view.physicalSize = Size(originalSize.width, 4000);
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    tester.view.physicalSize = originalSize;
    await tester.pumpAndSettle();
  });
}
