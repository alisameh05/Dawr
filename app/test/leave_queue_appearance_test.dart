import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart' show closeApp;
import 'support/app_harness.dart';
import 'support/flaky_customer_ticket_repository.dart';
import 'support/screen_checks.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';

void main() {
  eachScreenVariant('the confirmation, then service that started first', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final app = await _open(tester, look);
    await look.tap(tester, m.ticketLeave, settles: true);
    await look.expectSound(
      tester,
      shows: [
        m.ticketLeaveTitle,
        look.pick(
          en:
              'Ticket \u2066B-001\u2069 in Enrollment, Course Registration '
              'and Student Records',
          ar:
              'التذكرة \u2066B-001\u2069 في شباك القيد وتسجيل المقررات وإصدار '
              'الإفادات للطلاب',
        ),
        m.ticketLeaveWarning(look.pick(en: '5 minutes', ar: '٥ دقائق')),
        m.ticketStay,
        m.ticketLeave,
      ],
    );
    // Set apart, so that the thumb on one does not reach the other.
    final stay = find.widgetWithText(DawrPrimaryButton, m.ticketStay);
    final leave = find.widgetWithText(DawrDestructiveButton, m.ticketLeave);
    expect(
      tester.getRect(leave).top - tester.getRect(stay).bottom,
      greaterThanOrEqualTo(48),
    );

    await _startServing(tester, app);
    await look.expectSound(
      tester,
      shows: [
        m.ticketLeaveServingTitle,
        m.ticketLeaveServingBody,
        m.ticketLeaveReturn,
      ],
      announces: m.ticketLeaveServingTitle,
    );
    await closeApp(tester);
  });

  eachScreenVariant('leaving, then service that started first', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final app = await _open(tester, look);
    app.repository.commandGate = Completer<void>().future;
    await _leave(tester, look);
    await look.expectSound(
      tester,
      shows: [..._names(look), 'B-001', m.ticketLeaveWait, m.ticketLeaving],
      announces: m.ticketLeaving,
    );

    await _startServing(tester, app);
    await look.expectSound(
      tester,
      shows: [
        m.ticketLeave,
        m.ticketLeaveServingTitle,
        m.ticketLeaveServingBody,
        m.ticketLeaveReturn,
      ],
      announces: m.ticketLeaveServingTitle,
    );
    await closeApp(tester);
  });

  eachScreenVariant('an unconfirmed cancellation and its check', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final app = await _open(tester, look, holdsList: true);
    app.repository.lostResponses.add(_unavailable);
    await _leave(tester, look);
    await look.expectSound(
      tester,
      shows: [
        ..._names(look),
        'B-001',
        m.ticketLeaveUnconfirmedTitle,
        m.ticketLeaveUnconfirmedBody,
        m.ticketLeaveCheck,
      ],
      announces: m.ticketLeaveUnconfirmedTitle,
    );

    final answer = Completer<void>();
    app.live!
      ..tickets.seed(const LiveSnapshot.server([]))
      ..historyGate = answer.future
      ..historyFailure = _unavailable;
    await look.tap(tester, m.ticketLeaveCheck, settles: true);
    await look.expectSound(
      tester,
      shows: [m.ticketLeaveUnconfirmedTitle, m.ticketLeaveChecking],
      announces: m.ticketLeaveChecking,
    );

    answer.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [
        m.ticketLeaveUnconfirmedTitle,
        m.errorServiceUnavailable,
        m.ticketLeaveCheck,
      ],
      announces: m.errorServiceUnavailable,
    );
    await closeApp(tester);
  });

  eachScreenVariant('the receipt, until rejoining is possible', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final app = await _open(tester, look);
    await _leave(tester, look);
    await look.expectSound(
      tester,
      shows: [
        m.ticketLeaveReceiptTitle,
        ..._names(look),
        m.ticketStatusCanceled,
        m.ticketLeaveReleased,
        m.ticketLeaveUntilRejoin,
        m.navCustomerHome,
        m.navCustomerHistory,
      ],
      announces: m.ticketStatusCanceled,
    );
    // Timers keep Latin digits and their own direction, and can be asked for.
    final timer = find.text('05:00');
    expect(tester.widget<Text>(timer).textDirection, TextDirection.ltr);
    final spoken = tester.getSemantics(timer);
    expect(spoken.label, m.ticketLeaveUntilRejoin);
    expect(spoken.value, '05:00');

    app.clock.time = app.clock.time.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(m.ticketLeaveUntilRejoin), findsNothing);
    await look.expectSound(
      tester,
      shows: [
        m.ticketStatusCanceled,
        m.ticketLeaveReleased,
        m.ticketLeaveRejoinNow,
        m.navCustomerHome,
        m.navCustomerHistory,
      ],
      announces: m.ticketLeaveRejoinNow,
    );
    await closeApp(tester);
  });

  eachScreenVariant('a leave confirmed after the Ticket was left', (
    tester,
    look,
  ) async {
    final app = await _open(tester, look, holdsList: true);
    app.repository.lostResponses.add(_unavailable);
    await _leave(tester, look);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    app.live!.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    final told = look.pick(
      en:
          'Ticket \u2066B-001\u2069 has left the queue. You can rejoin '
          '5 minutes after leaving.',
      ar:
          'غادرت التذكرة \u2066B-001\u2069 الطابور. يمكنك الانضمام إليه '
          'مجددًا بعد ٥ دقائق من المغادرة.',
    );
    await look.expectSound(tester, shows: [told], announces: told);
    await closeApp(tester);
  });

  eachScreenVariant('why the Ticket was kept', (tester, look) async {
    final m = look.messages;
    final app = await _open(tester, look);
    app.repository.rejections.addAll([
      _unavailable,
      const ApiFailure(errorCode: 'conflict_retry'),
      const ApiFailure(errorCode: 'conflict_retry'),
    ]);
    await _leave(tester, look);
    await look.tap(tester, m.ticketLeaveCheck);
    _expectOnScreen(tester, m.ticketLeaveStillInQueue);
    await look.expectSound(
      tester,
      shows: [m.ticketLeaveStillInQueue, m.ticketLeave],
      announces: m.ticketLeaveStillInQueue,
    );
    await look.tap(tester, m.ticketLeave);
    await look.tap(tester, m.ticketLeave);
    expect(find.text(m.ticketLeaveStillInQueue), findsNothing);
    _expectOnScreen(tester, m.errorConflictRetry);
    await look.expectSound(
      tester,
      shows: [m.errorConflictRetry, m.ticketLeave],
      announces: m.errorConflictRetry,
    );
    // Again without scrolling, to see that it settles.
    await _leave(tester, look);
    expect(find.text(m.errorConflictRetry), findsOneWidget);
    await closeApp(tester);
  });
}

const _queue = 'que_registrar';
const _unavailable = ApiFailure(errorCode: 'service_unavailable');

/// The longest names the fake has.
List<String> _names(ScreenLook look) => look.pick(
  en: [
    'Central Office for Student Affairs, International Programs and Institutes',
    'Enrollment, Course Registration and Student Records',
  ],
  ar: [
    'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
    'شباك القيد وتسجيل المقررات وإصدار الإفادات للطلاب',
  ],
);

typedef _App = ({
  FakeBackend backend,
  FlakyCustomerTicketRepository repository,
  SnapshotRepository? live,
  FixedClock clock,
});

/// Opens the Live Ticket. With [holdsList], the live list only changes when the
/// test sets it.
Future<_App> _open(
  WidgetTester tester,
  ScreenLook look, {
  bool holdsList = false,
}) async {
  final clock = FixedClock(DateTime.utc(2026));
  final (:backend, repository: fake) = customerFakes(clock: clock);
  final ticket = backend.joinQueue(
    demoCustomer,
    'Nour',
    FakeBackend.longNameCode,
  );
  final live = holdsList
      ? SnapshotRepository(
          fake,
          tickets: LiveSnapshot.server([ticket]),
          projection: LiveSnapshot.server(projectionFor(ticket)),
        )
      : null;
  if (live != null) addTearDown(live.close);
  final repository = FlakyCustomerTicketRepository(live ?? fake);
  final auth = customerAuth(clock);
  addTearDown(auth.dispose);
  await look.pump(
    tester,
    clock: clock,
    authRepository: auth,
    customerRepository: repository,
  );
  await scrollAndTap(tester, find.byType(TicketNumber));
  await _outlastAlerts(tester);
  return (backend: backend, repository: repository, live: live, clock: clock);
}

Future<void> _leave(WidgetTester tester, ScreenLook look) async {
  await look.tap(tester, look.messages.ticketLeave);
  // Tall enough not to scroll: the app bar times its own change of color when
  // the page returns to the top, though it never shows it fading.
  final phone = tester.view.physicalSize;
  tester.view.physicalSize = Size(phone.width, 4000);
  await tester.pumpAndSettle();
  await look.tap(tester, look.messages.ticketLeave, settles: true);
  tester.view.physicalSize = phone;
  await tester.pumpAndSettle();
}

/// Shown without scrolling, as it answers what the Customer just did.
void _expectOnScreen(WidgetTester tester, String text) {
  final screen = Offset.zero & tester.view.physicalSize;
  final rect = tester.getRect(find.text(text));
  expect(rect.top, greaterThanOrEqualTo(screen.top));
  expect(rect.bottom, lessThanOrEqualTo(screen.bottom));
}

Future<void> _startServing(WidgetTester tester, _App app) async {
  app.backend
    ..callNext(_queue)
    ..startServing(_queue);
  await tester.pumpAndSettle();
  await _outlastAlerts(tester);
}

/// Alerts have live regions of their own.
Future<void> _outlastAlerts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}
