import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_customer_ticket_repository.dart';
import 'support/join_harness.dart';
import 'support/screen_checks.dart';
import 'support/variants.dart';

/// The app's fake and the repository over it that can hold and fail calls.
typedef Screens = ({FakeBackend backend, FlakyCustomerTicketRepository repo});

Future<Screens> pumpScreens(WidgetTester tester, ScreenLook look) async {
  final backend = FakeBackend(
    clock: FixedClock(DateTime.utc(2026, 12, 20, 12)),
  );
  addTearDown(backend.close);
  final repo = FlakyCustomerTicketRepository(
    FakeCustomerTicketRepository(
      backend: backend,
      customerUid: variantCustomer,
      displayLabel: () => 'Nour',
    ),
  );
  await Look(look.language, look.brightness, look.textScale).pump(
    tester,
    user: 'customer',
    connectivity: look.connectivity,
    customerRepository: repo,
  );
  return (backend: backend, repo: repo);
}

Future<void> go(WidgetTester tester, String location) async {
  appContainer(tester).read(appRouterProvider).go(location);
  await tester.pumpAndSettle();
}

Future<void> preview(WidgetTester tester, String code) =>
    go(tester, AppRoutes.customerJoinPreview(code));

/// The state is sound and nothing on it moves.
Future<void> expectState(
  WidgetTester tester,
  ScreenLook look, {
  required List<String> shows,
  String? announces = '',
}) async {
  await tester.pumpAndSettle();
  expect(tester.binding.transientCallbackCount, 0);
  await look.expectSound(tester, shows: shows, announces: announces);
}

/// NFR-07 for the screens of a join: both languages and themes, 1× and 2× text,
/// labeled 48 dp targets, readable colors, one announcement and no motion.
void main() {
  eachScreenVariant('code entry and an open preview', (tester, look) async {
    final m = look.messages;
    await pumpScreens(tester, look);
    await look.tap(tester, m.enterCodeAction, settles: true);
    await expectState(tester, look, shows: [m.joinCodeHelp]);

    await tester.enterText(codeField, 'k0');
    await expectState(
      tester,
      look,
      shows: [m.joinCodeDisallowed('\u20660\u2069')],
      announces: null,
    );
    await tester.enterText(codeField, 'k7');
    await look.tap(tester, m.joinPreviewAction);
    await expectState(tester, look, shows: [m.ticketInvalid], announces: null);

    await tester.enterText(codeField, 'aaaaaa');
    await look.tap(tester, m.joinPreviewAction, settles: true);
    await expectState(
      tester,
      look,
      shows: [m.errorQueueCodeInvalid, m.joinEditCode],
      announces: m.joinCodeInvalidTitle,
    );

    // Long names in both languages wrap.
    await preview(tester, FakeBackend.longNameCode);
    await expectState(
      tester,
      look,
      shows: [
        look.pick(
          en: 'Enrollment, Course Registration and Student Records',
          ar: 'شباك القيد وتسجيل المقررات وإصدار الإفادات للطلاب',
        ),
        m.joinNextUp,
        m.joinPreviewNote,
        m.ticketJoin,
      ],
      announces: m.joinPreviewNote,
    );
  });

  eachScreenVariant('previews that cannot be joined', (tester, look) async {
    final m = look.messages;
    final screens = await pumpScreens(tester, look);
    final backend = screens.backend;
    backend.setQueueStatus('que_clinic', QueueStatus.paused);
    backend.joinQueue('guest', 'Guest', FakeBackend.primaryCode);
    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.draining);
    // Far enough back that no turn alert speaks over the preview.
    for (var guest = 0; guest < 5; guest++) {
      backend.joinQueue('g$guest', 'Guest', FakeBackend.englishOnlyCode);
    }
    backend.joinQueue(variantCustomer, 'Nour', FakeBackend.englishOnlyCode);

    // Names that exist in one language only.
    await preview(tester, FakeBackend.arabicOnlyCode);
    await expectState(
      tester,
      look,
      shows: ['شباك الاستقبال', m.errorQueuePaused, m.joinRecheck],
      announces: m.errorQueuePaused,
    );
    await preview(tester, FakeBackend.primaryCode);
    final draining = '${m.errorQueueClosed}\n${m.joinDraining}';
    await expectState(
      tester,
      look,
      shows: [draining, m.queueStatusDraining],
      announces: draining,
    );
    await preview(tester, FakeBackend.englishOnlyCode);
    await expectState(
      tester,
      look,
      shows: [
        'Customer Service Desk',
        m.errorAlreadyInQueue,
        m.joinExistingTicket,
        m.joinOpenTicket,
      ],
      announces: m.errorAlreadyInQueue,
    );
    screens.repo.lookupFailures.add(
      const ApiFailure(errorCode: 'service_unavailable'),
    );
    await preview(tester, FakeBackend.longNameCode);
    await expectState(
      tester,
      look,
      shows: [m.joinLoadFailedTitle, m.ticketRetry],
      announces: m.joinLoadFailedTitle,
    );
    screens.repo.lookupFailures.add(
      const ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': 60},
      ),
    );
    await look.tap(tester, m.ticketRetry);
    await expectState(
      tester,
      look,
      shows: [m.joinRateLimitTitle, m.ticketRetry],
      announces: m.joinRateLimitTitle,
    );
  });

  eachScreenVariant('joins that are refused or unconfirmed', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final screens = await pumpScreens(tester, look);
    final rejections = screens.repo.rejections;

    Future<void> join(String code, [ApiFailure? failure]) async {
      await go(tester, AppRoutes.customerHome);
      if (failure != null) rejections.add(failure);
      await preview(tester, code);
      await look.tap(tester, m.ticketJoin, settles: true);
    }

    await join(
      FakeBackend.primaryCode,
      const ApiFailure(
        errorCode: 'rejoin_cooldown_active',
        params: {'retryAfterSeconds': 240},
      ),
    );
    await expectState(
      tester,
      look,
      shows: ['04:00', m.joinCooldownNoAuto, m.joinBack],
      announces: m.joinCooldownTitle,
    );
    await join(
      FakeBackend.primaryCode,
      const ApiFailure(errorCode: 'active_ticket_limit_reached'),
    );
    await expectState(
      tester,
      look,
      shows: [m.errorActiveTicketLimitReached, m.joinViewTickets],
      announces: m.errorActiveTicketLimitReached,
    );
    await join(
      FakeBackend.primaryCode,
      const ApiFailure(errorCode: 'internal_error'),
    );
    await expectState(
      tester,
      look,
      shows: [m.joinUnconfirmedTitle, m.joinViewTickets, m.joinRecheck],
      announces: m.joinUnconfirmedTitle,
    );
    await join(
      FakeBackend.primaryCode,
      const ApiFailure(errorCode: 'conflict_retry'),
    );
    await expectState(
      tester,
      look,
      shows: [m.errorConflictRetry, m.ticketJoin],
      announces: m.errorConflictRetry,
    );
    await join(
      FakeBackend.primaryCode,
      const ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': 60},
      ),
    );
    await expectState(
      tester,
      look,
      shows: [m.joinRateLimitTitle, m.ticketJoin],
      announces: m.joinRateLimitTitle,
    );
  });

  eachScreenVariant('offline preview and the Home limit', (tester, look) async {
    final m = look.messages;
    final screens = await pumpScreens(tester, look);
    for (final code in [
      FakeBackend.primaryCode,
      FakeBackend.longNameCode,
      FakeBackend.arabicOnlyCode,
    ]) {
      // Far enough back that no turn alert speaks over the screens.
      for (var guest = 0; guest < 5; guest++) {
        screens.backend.joinQueue('g$guest', 'Guest', code);
      }
      screens.backend.joinQueue(variantCustomer, 'Nour', code);
    }
    await tester.pumpAndSettle();
    await expectState(
      tester,
      look,
      shows: [m.homeTicketLimit],
      announces: null,
    );
    expect(find.text(m.enterCodeAction), findsNothing);

    await preview(tester, FakeBackend.englishOnlyCode);
    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await expectState(
      tester,
      look,
      shows: [m.joinOffline, m.ticketJoin],
      announces: null,
    );
    // Only the offline banner speaks.
    expect(liveLabels(), hasLength(1));

    await preview(tester, FakeBackend.primaryCode);
    await expectState(
      tester,
      look,
      shows: [m.joinOfflineTitle, m.joinOfflineBody, m.joinCheckConnection],
      announces: null,
    );
    expect(liveLabels(), hasLength(1));
    await go(tester, AppRoutes.customerJoin);
    await expectState(
      tester,
      look,
      shows: [m.joinCodeOffline],
      announces: null,
    );
  });

  eachScreenVariant('pending, late and ended states of a preview', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final (:backend, :repo) = await pumpScreens(tester, look);
    final clock = appContainer(tester).read(clockProvider) as FixedClock;

    final lookup = Completer<void>();
    repo.lookupGate = lookup.future;
    await preview(tester, FakeBackend.longNameCode);
    await expectState(
      tester,
      look,
      shows: [m.joinLoading],
      announces: m.joinLoading,
    );
    repo.lookupGate = null;
    lookup.complete();
    await tester.pumpAndSettle();

    final reply = Completer<void>();
    repo.commandGate = reply.future;
    repo.rejections.add(const ApiFailure(errorCode: 'conflict_retry'));
    await look.tap(tester, m.ticketJoin, settles: true);
    await expectState(tester, look, shows: [m.joinInProgress], announces: null);
    // The button announces itself through the node it is merged into.
    expect(liveLabels(), [m.joinInProgress]);
    repo.commandGate = null;
    reply.complete();
    await tester.pumpAndSettle();

    Future<void> join([ApiFailure? failure]) async {
      await go(tester, AppRoutes.customerHome);
      await preview(tester, FakeBackend.primaryCode);
      if (failure != null) repo.rejections.add(failure);
      await look.tap(tester, m.ticketJoin, settles: true);
    }

    /// Lets a countdown of a second run out.
    Future<void> runOut() async {
      clock.time = clock.time.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }

    await join(
      const ApiFailure(
        errorCode: 'rejoin_cooldown_active',
        params: {'retryAfterSeconds': 1},
      ),
    );
    await runOut();
    await expectState(
      tester,
      look,
      shows: [m.joinCooldownOverTitle, m.joinRecheck, m.joinBack],
      announces: m.joinCooldownOverTitle,
    );

    await join(
      const ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': 1},
      ),
    );
    await runOut();
    await expectState(
      tester,
      look,
      shows: [m.joinRetryNow, m.ticketJoin],
      announces: m.joinRetryNow,
    );

    await join(const ApiFailure(errorCode: 'queue_code_invalid'));
    await expectState(
      tester,
      look,
      shows: [m.errorQueueCodeInvalid, m.joinNoTicketIssued, m.joinEditCode],
      announces: m.joinCodeInvalidTitle,
    );

    await join(const ApiFailure(errorCode: 'internal_error'));
    repo.lookupFailures.add(const ApiFailure(errorCode: 'service_unavailable'));
    await look.tap(tester, m.joinRecheck);
    await expectState(
      tester,
      look,
      shows: [m.joinUnconfirmedTitle, m.joinViewTickets, m.joinLoadFailedTitle],
      announces: m.joinLoadFailedTitle,
    );

    await go(tester, AppRoutes.customerHome);
    await preview(tester, FakeBackend.primaryCode);
    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.paused);
    await look.tap(tester, m.ticketJoin, settles: true);
    final changed = '${m.joinChanged}\n${m.errorQueuePaused}';
    await expectState(tester, look, shows: [changed], announces: changed);

    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
    await go(tester, AppRoutes.customerHome);
    await preview(tester, FakeBackend.primaryCode);
    await expectState(
      tester,
      look,
      shows: [m.errorQueueClosed, m.queueStatusClosed, m.joinRecheck],
      announces: m.errorQueueClosed,
    );

    for (var guest = 0; guest < 10; guest++) {
      backend.joinQueue('g$guest', 'Guest', FakeBackend.arabicOnlyCode);
    }
    await preview(tester, FakeBackend.arabicOnlyCode);
    await expectState(
      tester,
      look,
      shows: [m.errorQueueCapacityReached, m.joinRecheck],
      announces: m.errorQueueCapacityReached,
    );

    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await preview(tester, FakeBackend.longNameCode);
    look.connectivity.online = true;
    await expectState(
      tester,
      look,
      shows: [m.joinUncheckedTitle, m.joinCheckAvailability],
      announces: m.joinUncheckedTitle,
    );
  });
}
