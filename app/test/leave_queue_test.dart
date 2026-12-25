import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_customer_ticket_repository.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';

void main() {
  group('The confirmation', () {
    testWidgets('names the Ticket and what leaving costs', (tester) async {
      final app = await _open(tester);
      await _askToLeave(tester);
      expect(find.text('Leave this queue?'), findsOneWidget);
      expect(
        find.text('Ticket \u2066A-001\u2069 in Certificates Window'),
        findsOneWidget,
      );
      expect(
        find.text(
          'You will lose your place and need to wait 5 minutes before joining '
          'this queue again.',
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(DawrPrimaryButton, 'Keep my place'),
        findsOneWidget,
      );
      expect(_confirm, findsOneWidget);
      expect(app.repository.cancels, isEmpty);
      await _close(tester);
    });

    for (final (how, dismiss) in [
      (
        'Keep my place',
        (WidgetTester tester) => tester.tap(find.text('Keep my place')),
      ),
      (
        'the barrier',
        (WidgetTester tester) => tester.tapAt(const Offset(9, 300)),
      ),
      ('system back', (WidgetTester tester) => tester.binding.handlePopRoute()),
    ]) {
      testWidgets('dismissed by $how changes nothing', (tester) async {
        final app = await _open(tester);
        await _askToLeave(tester);
        await dismiss(tester);
        await tester.pumpAndSettle();
        expect(find.text('Leave this queue?'), findsNothing);
        expect(find.text('A-001'), findsOneWidget);
        expect(find.text('Waiting'), findsOneWidget);
        expect(app.repository.cancels, isEmpty);
        await _close(tester);
      });
    }

    testWidgets('sends one cancellation however often it is tapped', (
      tester,
    ) async {
      final app = await _open(tester);
      app.repository.commandGate = Completer<void>().future;
      await _askToLeave(tester);
      await tester.tap(_confirm);
      await tester.tap(_confirm, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(app.repository.cancels, [app.ticket.ticketId]);
      final locked = find.widgetWithText(DawrPrimaryButton, 'Leaving queue…');
      expect(tester.widget<DawrPrimaryButton>(locked).onPressed, isNull);
      await _close(tester);
    });
  });

  group('The receipt', () {
    testWidgets('counts down to the wait that joining again reports', (
      tester,
    ) async {
      final app = await _open(tester);
      await _leave(tester);
      expect(_receipt, findsOneWidget);
      expect(find.text('Cancellation receipt'), findsOneWidget);
      expect(find.text('Canceled'), findsOneWidget);
      expect(find.text('Place released'), findsOneWidget);
      expect(find.text('05:00'), findsOneWidget);

      await app.wait(tester, const Duration(seconds: 90));
      expect(find.text('03:30'), findsOneWidget);

      await scrollAndTap(tester, find.text('Home'));
      await _join(tester);
      expect(
        find.text(
          'You recently left this queue. Try joining again in 210 seconds.',
        ),
        findsOneWidget,
      );
      await _close(tester);
    });

    testWidgets(
      'says when rejoining is possible and leaves it to the Customer',
      (tester) async {
        final app = await _open(tester);
        await _leave(tester);
        await app.wait(tester, const Duration(minutes: 5));
        expect(find.text('You can rejoin this queue now.'), findsOneWidget);
        expect(find.text('00:00'), findsNothing);
        expect(app.repository.joins, isEmpty);

        await scrollAndTap(tester, find.text('Home'));
        expect(find.text('No active tickets'), findsOneWidget);
        await _join(tester);
        expect(find.text('A-002'), findsOneWidget);
        await _close(tester);
      },
    );

    testWidgets('leads to History', (tester) async {
      await _open(tester);
      await _leave(tester);
      await scrollAndTap(tester, find.text('History'));
      expect(_receipt, findsNothing);
      expect(find.byKey(const Key('live_ticket_screen')), findsNothing);
      await _close(tester);
    });
  });

  group('The canceled Ticket in the live list', () {
    Future<void> showsOnlyTheReceipt(WidgetTester tester, _App app) async {
      expect(_receipt, findsOneWidget);
      expect(find.byKey(const Key('ended_ticket')), findsNothing);
      expect(find.textContaining('closed and canceled'), findsNothing);

      await scrollAndTap(tester, find.text('Home'));
      expect(outcomeCard(app.ticket), findsNothing);
      expect(find.text('A-001'), findsNothing);
      expect(find.text('No active tickets'), findsOneWidget);
      expect(app.chime.kinds.toSet()..remove('approaching'), isEmpty);
      await _close(tester);
    }

    testWidgets('before the reply waits for the receipt', (tester) async {
      final app = await _open(tester);
      final reply = Completer<void>();
      app.repository.replyGate = reply.future;
      await _leave(tester);
      expect(find.text('Leaving queue…'), findsOneWidget);
      expect(find.byKey(const Key('ended_ticket')), findsNothing);

      app.clock.time = app.clock.time.add(const Duration(seconds: 2));
      reply.complete();
      await tester.pumpAndSettle();
      expect(find.text('04:58'), findsOneWidget);
      await showsOnlyTheReceipt(tester, app);
    });

    testWidgets('long after the reply changes nothing', (tester) async {
      final app = await _open(tester, holdsList: true);
      await _leave(tester);
      expect(_receipt, findsOneWidget);
      // The old list again, then one without the Ticket.
      app.live!.tickets.set(LiveSnapshot.server([app.ticket]));
      await tester.pumpAndSettle();
      expect(_receipt, findsOneWidget);
      app.live!.tickets.set(const LiveSnapshot.server([]));
      await tester.pumpAndSettle();
      await showsOnlyTheReceipt(tester, app);
    });

    testWidgets('never shows on Home while it is behind', (tester) async {
      final app = await _open(tester, holdsList: true);
      await _leave(tester);
      await showsOnlyTheReceipt(tester, app);
    });
  });

  group('Service that starts first', () {
    Future<void> returnsToTheTicket(WidgetTester tester, _App app) async {
      expect(find.text('Service already started'), findsOneWidget);
      expect(_confirm, findsNothing);
      await scrollAndTap(tester, find.text('Return to live ticket'));
      expect(find.text('Service already started'), findsNothing);
      expect(find.text('Live Ticket'), findsOneWidget);
      expect(find.text('Now at the desk'), findsOneWidget);
      expect(_receipt, findsNothing);
      expect(outcomeCard(app.ticket), findsNothing);
    }

    testWidgets('replaces the open choice', (tester) async {
      final app = await _open(tester);
      await _askToLeave(tester);
      app.backend.callNext(_queue);
      await tester.pumpAndSettle();
      expect(_confirm, findsOneWidget);

      app.backend.startServing(_queue);
      await tester.pumpAndSettle();
      expect(find.text('Keep my place'), findsNothing);
      await returnsToTheTicket(tester, app);
      expect(app.repository.cancels, isEmpty);

      app.backend.complete(_queue);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await _join(tester);
      expect(find.text('A-002'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('replaces the pending request before its reply', (
      tester,
    ) async {
      final app = await _open(tester);
      final command = Completer<void>();
      app.repository.commandGate = command.future;
      await _leave(tester);
      app.backend
        ..callNext(_queue)
        ..startServing(_queue);
      await tester.pumpAndSettle();
      expect(find.text('Service already started'), findsOneWidget);

      // The late refusal says nothing new.
      command.complete();
      await tester.pumpAndSettle();
      await returnsToTheTicket(tester, app);
      expect(app.repository.cancels, hasLength(1));

      // Its end is news like any other.
      app.backend.complete(_queue);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(outcomeCard(app.ticket), findsOneWidget);
      await _join(tester);
      expect(find.text('A-002'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('is told by the refusal while the live list is behind', (
      tester,
    ) async {
      final app = await _open(tester, holdsList: true);
      app.backend.callNext(_queue);
      final serving = app.backend.startServing(_queue);
      await _leave(tester);
      expect(find.text('Service already started'), findsOneWidget);
      app.live!.tickets.set(LiveSnapshot.server([serving]));
      await tester.pumpAndSettle();
      await returnsToTheTicket(tester, app);
      await _close(tester);
    });
  });

  testWidgets('A Ticket that ends under the open choice shows how', (
    tester,
  ) async {
    final app = await _open(tester);
    await _askToLeave(tester);
    app.backend
      ..callNext(_queue)
      ..skip(_queue);
    await tester.pumpAndSettle();
    expect(find.text('Leave this queue?'), findsNothing);
    expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
    expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
    expect(app.repository.cancels, isEmpty);
    await _close(tester);
  });

  group('A Ticket that ended first', () {
    for (final (how, end, outcome) in <(String, void Function(_App), String)>[
      (
        'missed',
        (app) => app.backend
          ..callNext(_queue)
          ..skip(_queue),
        'Your turn was missed. Only staff can recall this ticket.',
      ),
      (
        'closed by the venue',
        (app) => app.backend.setQueueStatus(_queue, QueueStatus.closed),
        'The venue canceled the remaining turns in this queue.',
      ),
      (
        'canceled elsewhere',
        (app) => app.backend.cancelTicket(demoCustomer, app.ticket.ticketId),
        'This ticket was canceled and no longer holds a place in the queue.',
      ),
    ]) {
      testWidgets('shows that it was $how', (tester) async {
        final app = await _open(tester, holdsList: true);
        end(app);
        app.live!.tickets.seed(const LiveSnapshot.server([]));
        await _leave(tester);
        expect(_receipt, findsNothing);
        expect(find.text(outcome), findsOneWidget);
        expect(app.repository.cancels, hasLength(1));

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(outcomeCard(app.ticket), findsOneWidget);
        await _close(tester);
      });
    }
  });

  testWidgets('An outage that hides how the Ticket ended leaves it to check', (
    tester,
  ) async {
    final app = await _open(tester, holdsList: true);
    app.backend
      ..callNext(_queue)
      ..skip(_queue);
    app.live!
      ..tickets.seed(const LiveSnapshot.server([]))
      ..historyGate = Completer<void>().future;
    await _leave(tester);
    expect(find.text('Leaving queue…'), findsOneWidget);

    app.connectivity.online = false;
    await tester.pumpAndSettle();
    app.live!
      ..historyGate = null
      ..tickets.seed(LiveSnapshot.server([app.ticket]));
    app.connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.text('Cancellation unconfirmed'), findsOneWidget);

    app.live!.tickets.seed(const LiveSnapshot.server([]));
    await scrollAndTap(tester, _check);
    expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
    expect(app.repository.cancels, hasLength(1));
    await _close(tester);
  });

  group('An unconfirmed cancellation', () {
    for (final failure in <Object>[
      const ApiFailure(errorCode: 'service_unavailable'),
      const ApiFailure(errorCode: 'internal_error'),
      StateError('broken channel'),
    ]) {
      final name = failure is ApiFailure ? failure.errorCode : 'an untyped one';
      testWidgets('after $name is only ever checked', (tester) async {
        final app = await _open(tester, holdsList: true);
        app.repository.lostResponses.add(failure);
        await _leave(tester);
        expect(find.text('Cancellation unconfirmed'), findsOneWidget);
        expect(
          find.text(
            'We couldn’t confirm your cancellation. Check your ticket status '
            'before trying again. We won’t retry automatically.',
          ),
          findsOneWidget,
        );

        app.connectivity.online = false;
        await tester.pumpAndSettle();
        expect(tester.widget<DawrPrimaryButton>(_check).onPressed, isNull);
        app.connectivity.online = true;
        await app.wait(tester, const Duration(seconds: 90));
        expect(find.text('Cancellation unconfirmed'), findsOneWidget);
        expect(app.repository.cancels, hasLength(1));

        app.live!.tickets.seed(const LiveSnapshot.server([]));
        await scrollAndTap(tester, _check);
        expect(_receipt, findsOneWidget);
        expect(find.text('03:30'), findsOneWidget);
        expect(app.repository.cancels, hasLength(1));
        await scrollAndTap(tester, find.text('Home'));
        expect(outcomeCard(app.ticket), findsNothing);
        await _close(tester);
      });
    }

    testWidgets('is still there after going Home', (tester) async {
      final app = await _open(tester, holdsList: true);
      app.repository.lostResponses.add(_unavailable);
      await _leave(tester);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.text('A-001'));
      expect(find.text('Cancellation unconfirmed'), findsOneWidget);
      expect(find.byType(DawrSecondaryButton), findsNothing);
      await _close(tester);
    });

    testWidgets('found still in the Queue can be tried again by hand', (
      tester,
    ) async {
      final app = await _open(tester);
      app.repository.rejections.add(_unavailable);
      await _leave(tester);
      await scrollAndTap(tester, _check);
      const kept = 'You’re still in the queue. You can try leaving again.';
      expect(find.text(kept), findsOneWidget);
      expect(find.text('Waiting'), findsOneWidget);
      expect(app.repository.cancels, hasLength(1));

      await _leave(tester);
      expect(_receipt, findsOneWidget);
      expect(find.text(kept), findsNothing);
      expect(app.repository.cancels, hasLength(2));
      await _close(tester);
    });

    testWidgets('that a second try finds already done is the receipt', (
      tester,
    ) async {
      final app = await _open(tester, holdsList: true);
      app.repository.lostResponses.add(_unavailable);
      await _leave(tester);
      // The check still reads the old list.
      await scrollAndTap(tester, _check);
      expect(find.textContaining('still in the queue'), findsOneWidget);

      app.live!.tickets.seed(const LiveSnapshot.server([]));
      await _leave(tester);
      expect(_receipt, findsOneWidget);
      await scrollAndTap(tester, find.text('Home'));
      expect(outcomeCard(app.ticket), findsNothing);
      await _close(tester);
    });

    testWidgets('found at the desk says that service started', (tester) async {
      final app = await _open(tester, holdsList: true);
      app.repository.rejections.add(_unavailable);
      await _leave(tester);
      app.backend.callNext(_queue);
      final serving = app.backend.startServing(_queue);
      app.live!.tickets.seed(LiveSnapshot.server([serving]));
      await scrollAndTap(tester, _check);
      expect(find.text('Service already started'), findsOneWidget);
      expect(app.repository.cancels, hasLength(1));
      await _close(tester);
    });

    testWidgets('found ended otherwise shows how, on Home too', (tester) async {
      final app = await _open(tester, holdsList: true);
      app.repository.rejections.add(_unavailable);
      await _leave(tester);
      app.backend
        ..callNext(_queue)
        ..skip(_queue);
      app.live!.tickets.seed(const LiveSnapshot.server([]));
      await scrollAndTap(tester, _check);
      expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
      expect(_receipt, findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(outcomeCard(app.ticket), findsOneWidget);
      expect(app.chime.kinds, contains('missed'));
      await _close(tester);
    });

    for (final (cause, breakRead, repair, message) in [
      (
        'fails',
        (SnapshotRepository live) => live.historyFailure = _unavailable,
        (SnapshotRepository live) => live.historyFailure = null,
        'The service is temporarily unavailable. Check your connection and try '
            'again shortly.',
      ),
      (
        'finds nothing',
        (SnapshotRepository live) => live.history = TicketHistoryPage(
          items: const [],
          hasMore: false,
          nextCursor: null,
        ),
        (SnapshotRepository live) => live.history = null,
        'We couldn’t find what you requested.',
      ),
      (
        'closes early',
        (SnapshotRepository live) => live.tickets.closeNextSubscription = true,
        (SnapshotRepository live) => live.tickets.closeNextSubscription = false,
        'The service is temporarily unavailable. Check your connection and try '
            'again shortly.',
      ),
    ]) {
      testWidgets('whose check $cause stays unconfirmed', (tester) async {
        final app = await _open(tester, holdsList: true);
        final live = app.live!;
        app.repository.lostResponses.add(_unavailable);
        await _leave(tester);
        live.tickets.seed(const LiveSnapshot.server([]));
        breakRead(live);
        await scrollAndTap(tester, _check);
        expect(find.text('Cancellation unconfirmed'), findsOneWidget);
        expect(find.text(message), findsOneWidget);

        repair(live);
        await scrollAndTap(tester, _check);
        expect(_receipt, findsOneWidget);
        expect(app.repository.cancels, hasLength(1));
        await _close(tester);
      });
    }

    testWidgets('whose check is refused asks to sign in', (tester) async {
      final app = await _open(tester, holdsList: true);
      app.repository.lostResponses.add(_unavailable);
      await _leave(tester);
      app.live!.tickets.subscriptionFailure = const ApiFailure(
        errorCode: 'unauthenticated',
      );
      await scrollAndTap(tester, _check);
      expect(find.text('Session expired'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('can be checked again when an outage took the answer', (
      tester,
    ) async {
      final app = await _open(tester, holdsList: true);
      app.repository.lostResponses.add(_unavailable);
      await _leave(tester);
      app.live!.tickets.seed(const LiveSnapshot.server([]));
      app.live!.historyGate = Completer<void>().future;
      await scrollAndTap(tester, _check);
      expect(find.text('Checking ticket status…'), findsOneWidget);

      app.connectivity.online = false;
      await tester.pumpAndSettle();
      // The live list comes back still behind.
      app.live!
        ..historyGate = null
        ..tickets.seed(LiveSnapshot.server([app.ticket]));
      app.connectivity.online = true;
      await tester.pumpAndSettle();
      expect(find.text('Checking ticket status…'), findsNothing);
      app.live!.tickets.seed(const LiveSnapshot.server([]));
      await scrollAndTap(tester, _check);
      expect(_receipt, findsOneWidget);
      await _close(tester);
    });

    for (final heardFirst in [true, false]) {
      testWidgets(
        'the live list confirms is the receipt, heard first: $heardFirst',
        (tester) async {
          final app = await _open(tester, holdsList: true);
          final reply = Completer<void>();
          app.repository
            ..replyGate = reply.future
            ..lostResponses.add(_unavailable);
          await _leave(tester);

          void hear() => app.live!.tickets.set(const LiveSnapshot.server([]));
          if (heardFirst) {
            hear();
            await tester.pumpAndSettle();
            expect(find.text('Leaving queue…'), findsOneWidget);
          }
          reply.complete();
          await tester.pumpAndSettle();
          if (!heardFirst) {
            expect(find.text('Cancellation unconfirmed'), findsOneWidget);
            hear();
            await tester.pumpAndSettle();
          }
          expect(_receipt, findsOneWidget);
          expect(find.text('05:00'), findsOneWidget);
          await scrollAndTap(tester, find.text('Home'));
          expect(outcomeCard(app.ticket), findsNothing);
          expect(app.repository.cancels, hasLength(1));
          await _close(tester);
        },
      );
    }
  });

  testWidgets('A refusal that says why is shown in place and can be retried', (
    tester,
  ) async {
    final app = await _open(tester);
    app.repository.rejections.add(
      const ApiFailure(errorCode: 'conflict_retry'),
    );
    await _leave(tester);
    final refusal = find.descendant(
      of: find.byType(InlineStatus),
      matching: find.textContaining('Try again in a moment'),
    );
    expect(refusal, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Waiting'), findsOneWidget);

    await _leave(tester);
    expect(_receipt, findsOneWidget);
    expect(app.repository.cancels, hasLength(2));
    await _close(tester);
  });

  testWidgets('An outage under the open choice locks leaving, and nothing is '
      'sent on reconnecting', (tester) async {
    final app = await _open(tester);
    await _askToLeave(tester);
    app.connectivity.online = false;
    await tester.pumpAndSettle();
    expect(tester.widget<DawrDestructiveButton>(_confirm).onPressed, isNull);
    await tester.ensureVisible(_confirm);
    await tester.tap(_confirm);
    app.connectivity.online = true;
    await tester.pumpAndSettle();
    expect(app.repository.cancels, isEmpty);
    expect(find.text('Leave this queue?'), findsOneWidget);
    expect(tester.widget<DawrDestructiveButton>(_confirm).onPressed, isNotNull);
    await _close(tester);
  });

  testWidgets('The way back is locked while leaving, but not by an outage', (
    tester,
  ) async {
    final app = await _open(tester);
    final reply = Completer<void>();
    app.repository.commandGate = reply.future;
    await _leave(tester);
    expect(find.byType(BackButton), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leaving queue…'), findsOneWidget);

    app.connectivity.online = false;
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live_ticket_screen')), findsNothing);

    // The answer still finds its Ticket.
    app.connectivity.online = true;
    reply.complete();
    await tester.pumpAndSettle();
    expect(find.text('No active tickets'), findsOneWidget);
    expect(outcomeCard(app.ticket), findsNothing);
    expect(app.repository.cancels, hasLength(1));
    await _close(tester);
  });

  testWidgets('The Customer behind moves up', (tester) async {
    final app = await _open(tester);
    final behind = app.backend.joinQueue(
      'c2',
      'Salma',
      FakeBackend.primaryCode,
    );
    Future<void> showsPosition(String position) async {
      await pumpRepository(
        tester,
        FakeCustomerTicketRepository(
          backend: app.backend,
          customerUid: 'c2',
          displayLabel: () => 'Salma',
        ),
      );
      await scrollAndTap(tester, find.text(behind.ticketNumber));
      expect(find.text(position), findsOneWidget);
      await _close(tester);
    }

    await _close(tester);
    await showsPosition('Position 2');

    await pumpRepository(tester, app.repository);
    await scrollAndTap(tester, find.text(app.ticket.ticketNumber));
    await _leave(tester);
    expect(_receipt, findsOneWidget);
    await _close(tester);
    await showsPosition('Position 1');
  });
}

const _queue = FakeBackend.primaryQueueId;
const _unavailable = ApiFailure(errorCode: 'service_unavailable');

typedef _App = ({
  FakeBackend backend,
  FlakyCustomerTicketRepository repository,
  SnapshotRepository? live,
  Ticket ticket,
  FixedClock clock,
  TestConnectivity connectivity,
  _CapturedChime chime,
});

extension on _App {
  /// Lets [time] pass for the server and the app alike.
  Future<void> wait(WidgetTester tester, Duration time) async {
    clock.time = clock.time.add(time);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }
}

/// Opens the Live Ticket of a Waiting Ticket. With [holdsList], the live list
/// only changes when the test sets it.
Future<_App> _open(
  WidgetTester tester, {
  int guests = 0,
  bool holdsList = false,
}) async {
  final clock = FixedClock(DateTime.utc(2026));
  final connectivity = TestConnectivity();
  addTearDown(connectivity.close);
  final chime = _CapturedChime();
  final (:backend, repository: fake) = customerFakes(clock: clock);
  final ticket = joinBehind(backend, guests);
  final live = holdsList
      ? SnapshotRepository(
          fake,
          tickets: LiveSnapshot.server([ticket]),
          projection: LiveSnapshot.server(projectionFor(ticket)),
        )
      : null;
  if (live != null) addTearDown(live.close);
  final repository = FlakyCustomerTicketRepository(live ?? fake);
  await pumpRepository(
    tester,
    repository,
    clock: clock,
    connectivity: connectivity,
    chime: chime,
  );
  await scrollAndTap(tester, find.text(ticket.ticketNumber));
  return (
    backend: backend,
    repository: repository,
    live: live,
    ticket: ticket,
    clock: clock,
    connectivity: connectivity,
    chime: chime,
  );
}

final _confirm = find.widgetWithText(DawrDestructiveButton, 'Leave queue');
final _check = find.widgetWithText(DawrPrimaryButton, 'Check ticket status');
final _receipt = find.byKey(const Key('leave_receipt'));

Future<void> _askToLeave(WidgetTester tester) => scrollAndTap(
  tester,
  find.widgetWithText(DawrSecondaryButton, 'Leave queue'),
);

Future<void> _leave(WidgetTester tester) async {
  await _askToLeave(tester);
  await scrollAndTap(tester, _confirm);
}

Future<void> _join(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), FakeBackend.primaryCode);
  await tester.pumpAndSettle();
  await scrollAndTap(
    tester,
    find.widgetWithText(DawrPrimaryButton, 'Join queue'),
  );
}

/// Ends the clock and alert timers the app still holds.
Future<void> _close(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

final class _CapturedChime implements ChimePlayer {
  final ids = <String>[];

  @override
  Future<void> play(String eventId) async => ids.add(eventId);

  Iterable<String> get kinds => ids.map((id) => id.split(':').first);
}
