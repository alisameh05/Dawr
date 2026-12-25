import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/presentation/join_rate_limits.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_card.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_customer_ticket_repository.dart';
import 'support/join_harness.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';

/// What happens after a join was sent, when the app is not told everything.
typedef Lagging = ({
  FakeBackend backend,
  SnapshotRepository lists,
  FlakyCustomerTicketRepository repository,
  FixedClock clock,
  TestConnectivity connectivity,
  Ticket expected,
});

/// An app whose active list never names the Ticket it is about to be issued.
/// Ends on the preview of the primary Queue.
Future<Lagging> pumpLagging(WidgetTester tester) async {
  final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
  final (:backend, :repository) = customerFakes(clock: clock);
  // The same Ticket, issued by a twin, to read its Queue from.
  final expected = customerFakes(clock: clock).backend
      .joinQueue(demoCustomer, 'Nour', FakeBackend.primaryCode);
  final lists = SnapshotRepository(
    repository,
    tickets: emptyList(),
    projection: LiveSnapshot.server(projectionFor(expected)),
  );
  final flaky = FlakyCustomerTicketRepository(lists);
  final connectivity = TestConnectivity();
  addTearDown(lists.close);
  addTearDown(connectivity.close);
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
  await pumpRepository(tester, flaky, clock: clock, connectivity: connectivity);
  await previewCode(tester);
  return (
    backend: backend,
    lists: lists,
    repository: flaky,
    clock: clock,
    connectivity: connectivity,
    expected: expected,
  );
}

/// A new server answer each time, as each is news.
LiveSnapshot<List<Ticket>> emptyList() =>
    // A const would not be a new answer.
    // ignore: prefer_const_constructors
    LiveSnapshot<List<Ticket>>.server(<Ticket>[]);

/// Home must not report a doubt about a Ticket it was just told of.
void expectNoDoubt() {
  expect(find.textContaining('We couldn’t confirm how ticket'), findsNothing);
  expect(find.byType(TicketRetry), findsNothing);
}

Future<void> back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

/// Gives the demo Customer more finalized Tickets than one History page holds.
void fillHistory(FakeBackend backend, FixedClock clock) {
  for (var visit = 0; visit < 21; visit++) {
    // Past the rejoin cooldown and the join rate limit.
    clock.time = clock.time.add(const Duration(minutes: 6));
    final ticket = backend.joinQueue(
      demoCustomer,
      'Nour',
      FakeBackend.longNameCode,
    );
    backend.cancelTicket(demoCustomer, ticket.ticketId);
  }
}

/// Sends a join that is refused as `queue_closed`, its Queue last cached as
/// Open. Ends while the app reads which of Closed and Draining it is.
Future<
  ({JoinApp app, StreamController<LiveSnapshot<PublicQueueProjection>> queue})
>
refuseByDraining(WidgetTester tester) async {
  late Ticket guest;
  final app = await pumpJoin(
    tester,
    arrange: (backend, _) =>
        guest = backend.joinQueue('guest', 'Guest', FakeBackend.primaryCode),
  );
  // A cancel future from this zone: see FlakyCustomerTicketRepository.
  final queue = StreamController<LiveSnapshot<PublicQueueProjection>>(
    onCancel: () => Future<void>.value(),
  )..add(_cached(projectionFor(guest)));
  addTearDown(() => unawaited(queue.close()));
  app.repository.queueReads = queue.stream;
  await previewCode(tester);
  app.backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.draining);
  await tester.ensureVisible(find.text('Join queue'));
  await tester.tap(find.text('Join queue'));
  await tester.pump();
  return (app: app, queue: queue);
}

LiveSnapshot<PublicQueueProjection> _cached(PublicQueueProjection queue) =>
    LiveSnapshot(queue, isFromCache: true, serverAttempted: false);

void main() {
  group('a joined Ticket the active list never named', () {
    testWidgets('that was missed during an outage says so everywhere', (
      tester,
    ) async {
      final app = await pumpLagging(tester);
      await tapText(tester, 'Join queue');
      expect(find.text('Waiting'), findsOneWidget);

      app.connectivity.online = false;
      await tester.pumpAndSettle();
      app.backend.callNext(FakeBackend.primaryQueueId);
      app.clock.time = app.clock.time.add(const Duration(minutes: 3));
      app.backend.tick();
      app.lists.tickets.set(emptyList());
      app.connectivity.online = true;
      await tester.pumpAndSettle();

      expect(find.text('Missed'), findsOneWidget);
      expect(find.text('Waiting'), findsNothing);
      expect(find.textContaining('You missed your turn'), findsOneWidget);
      await back(tester);
      expect(outcomeCard(app.expected), findsOneWidget);
      expectNoDoubt();
    });

    testWidgets('that had ended before the reply came shows its ending', (
      tester,
    ) async {
      final app = await pumpLagging(tester);
      final reply = Completer<void>();
      app.repository.replyGate = reply.future;
      await tester.tap(find.text('Join queue'));
      await tester.pump();
      app.backend.callNext(FakeBackend.primaryQueueId);
      app.backend.startServing(FakeBackend.primaryQueueId);
      app.backend.complete(FakeBackend.primaryQueueId);
      // No list arrives from here on.
      reply.complete();
      await tester.pumpAndSettle();

      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Waiting'), findsNothing);
    });

    testWidgets('and has not ended stays Waiting until History says more', (
      tester,
    ) async {
      final app = await pumpLagging(tester);
      await tapText(tester, 'Join queue');
      app.lists.tickets.set(emptyList());
      await tester.pumpAndSettle();
      expect(find.text('Waiting'), findsOneWidget);

      // A failed read is asked again with the next list, quietly.
      app.backend.callNext(FakeBackend.primaryQueueId);
      app.backend.startServing(FakeBackend.primaryQueueId);
      app.backend.complete(FakeBackend.primaryQueueId);
      app.lists.historyFailure = const ApiFailure(
        errorCode: 'service_unavailable',
      );
      app.lists.tickets.set(emptyList());
      await tester.pumpAndSettle();
      expect(find.text('Waiting'), findsOneWidget);
      await back(tester);
      expectNoDoubt();

      app.lists.historyFailure = null;
      app.lists.tickets.set(emptyList());
      await tester.pumpAndSettle();
      expect(outcomeCard(app.expected), findsOneWidget);
      expectNoDoubt();
    });
  });

  group('a joined Ticket the active list has yet to name', () {
    testWidgets('has its card on Home', (tester) async {
      await pumpLagging(tester);
      await tapText(tester, 'Join queue');
      await back(tester);
      expect(find.byType(TicketCard), findsOneWidget);
      expect(find.byType(EmptyTickets), findsNothing);
      expectNoDoubt();
    });

    testWidgets('counts toward the three-Ticket limit', (tester) async {
      final app = await pumpLagging(tester);
      app.lists.tickets.set(
        LiveSnapshot.server([
          for (final code in [
            FakeBackend.longNameCode,
            FakeBackend.arabicOnlyCode,
          ])
            app.backend.joinQueue(demoCustomer, 'Nour', code),
        ]),
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'Join queue');
      await back(tester);
      expect(find.byType(TicketCard), findsNWidgets(3));
      expect(
        find.text(
          'You have 3 active tickets, the most you can hold. Leave or finish '
          'one to join another queue.',
        ),
        findsOneWidget,
      );
      expect(find.text('Enter code'), findsNothing);
    });

    testWidgets('has its number on its Queue’s preview', (tester) async {
      await pumpLagging(tester);
      await tapText(tester, 'Join queue');
      await back(tester);
      await previewCode(tester);
      expect(
        find.text('You already have a ticket in this queue. Open your ticket.'),
        findsOneWidget,
      );
      expect(find.text('A-001'), findsOneWidget);
    });

    testWidgets('reads only the newest History page', (tester) async {
      final app = await pumpLagging(tester);
      fillHistory(app.backend, app.clock);
      await tapText(tester, 'Join queue');
      expect(find.text('Waiting'), findsOneWidget);
      expect(app.lists.historyReads, 1);
    });

    testWidgets('can be left, which Home has nothing to say about', (
      tester,
    ) async {
      final app = await pumpLagging(tester);
      await tapText(tester, 'Join queue');
      await tapText(tester, 'Leave queue');
      await tester.tap(
        find.widgetWithText(DawrDestructiveButton, 'Leave queue'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('leave_receipt')), findsOneWidget);

      app.lists.tickets.set(emptyList());
      await tapText(tester, 'Home');
      expect(find.text('No active tickets'), findsOneWidget);
      expect(find.byType(TicketCard), findsNothing);
      expect(outcomeCard(app.expected), findsNothing);
      expectNoDoubt();
    });
  });

  testWidgets('a superseded History read stops after the page in flight', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
    final (:backend, :repository) = customerFakes(clock: clock);
    fillHistory(backend, clock);
    final ticket = joinBehind(backend, 0);
    LiveSnapshot<List<Ticket>> held() => LiveSnapshot.server([ticket]);
    final lists = SnapshotRepository(
      repository,
      tickets: held(),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(lists.close);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await pumpRepository(tester, lists, clock: clock);

    // It leaves the list, and is named again before History has answered.
    final page = Completer<void>();
    lists.historyGate = page.future;
    lists.tickets.set(emptyList());
    await tester.pump();
    expect(lists.historyReads, 1);
    lists.tickets.set(held());
    await tester.pump();
    page.complete();
    await tester.pumpAndSettle();
    expect(lists.historyReads, 1);
  });

  group('a join refused as closed, from a cached Open Queue', () {
    testWidgets('says Draining once the server does', (tester) async {
      final (:app, :queue) = await refuseByDraining(tester);
      // Not `.first`, whose cancel never completes under the test's fake async.
      final server = app.backend
          .watchPublicQueueProjection(FakeBackend.primaryQueueId)
          .listen((now) => queue.add(LiveSnapshot.server(now)));
      addTearDown(server.cancel);
      await tester.pumpAndSettle();
      expect(find.text('Draining'), findsOneWidget);
    });

    testWidgets('says Closed after 3 seconds without the server', (
      tester,
    ) async {
      final (app: _, :queue) = await refuseByDraining(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Closed'), findsNothing);
      // Another cached answer does not start the wait again.
      final ticket = customerFakes().backend.joinQueue(
        'guest',
        'Guest',
        FakeBackend.primaryCode,
      );
      queue.add(_cached(projectionFor(ticket)));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Closed'), findsOneWidget);
      expect(queue.hasListener, isFalse);
    });
  });

  group('a rate limit that ran out unseen', () {
    const over = 'You can try again now.';
    const limited = ApiFailure(
      errorCode: 'rate_limited',
      params: {'retryAfterSeconds': 60},
    );

    testWidgets('on a join says nothing on a later preview', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await pumpJoin(tester);
      app.repository.rejections.add(limited);
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      await back(tester);
      await back(tester);
      await passTime(tester, app.clock, const Duration(minutes: 2));
      await previewCode(tester);
      expect(find.text(over), findsNothing);
      expect(liveLabels(), ['This is a preview. You don’t have a ticket yet.']);
      semantics.dispose();
    });

    testWidgets('on a join still holds a later preview until then', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      app.repository.rejections.add(limited);
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      await back(tester);
      await back(tester);
      await previewCode(tester);
      expect(find.text('Too many attempts'), findsOneWidget);
      expect(isEnabled(tester, 'Join queue'), isFalse);
    });

    testWidgets('on a lookup says nothing on a later code entry', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      app.repository.lookupFailures.add(limited);
      await previewCode(tester);
      await back(tester);
      await back(tester);
      await passTime(tester, app.clock, const Duration(minutes: 2));
      await typeCode(tester, FakeBackend.primaryCode);
      expect(find.text(over), findsNothing);
      expect(find.text('Too many attempts'), findsNothing);
      expect(isEnabled(tester, 'Preview queue'), isTrue);
    });
  });

  group('the rate limits of a Customer who signed out', () {
    testWidgets('are dropped, and signing in again starts unlimited', (
      tester,
    ) async {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
      // The account Google signs in, so that it can be signed back in.
      final auth = customerAuth(clock, email: 'google.user@example.com');
      addTearDown(auth.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      await pumpDawrApp(tester, clock: clock, authRepository: auth);
      final container = appContainer(tester);
      final backend = container.read(fakeBackendProvider);
      for (var attempt = 0; attempt < 5; attempt++) {
        expect(
          () => backend.joinQueue(demoCustomer, 'Nour', 'AAAAAA'),
          throwsA(isA<ApiFailure>()),
        );
      }
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      expect(find.text('Too many attempts'), findsOneWidget);
      final repository = container.read(customerTicketRepositoryProvider)!;
      final limits = joinRateLimitsProvider(repository);
      await back(tester);
      await back(tester);
      // Rebuilding the session keeps them.
      container.invalidate(ticketSessionProvider(repository));
      await tester.pumpAndSettle();
      expect(container.read(limits.exists), isTrue);
      expect(container.read(limits).join, isNotNull);

      await auth.signOut();
      await tester.pumpAndSettle();
      expect(container.read(limits.exists), isFalse);

      await auth.signInWithGoogle();
      await tester.pumpAndSettle();
      await previewCode(tester);
      expect(find.text('Too many attempts'), findsNothing);
      expect(isEnabled(tester, 'Join queue'), isTrue);
    });

    testWidgets('are not touched by a join answered afterwards', (
      tester,
    ) async {
      final (:backend, :repository) = customerFakes();
      final flaky = FlakyCustomerTicketRepository(repository);
      final auth = customerAuth(FixedClock(DateTime.utc(2026)));
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        customerRepositoryFor: (ref) =>
            ref.watch(sessionStateProvider) is SessionCustomer ? flaky : null,
      );
      await previewCode(tester);
      final reply = Completer<void>();
      flaky.commandGate = reply.future;
      flaky.rejections.add(
        const ApiFailure(
          errorCode: 'rate_limited',
          params: {'retryAfterSeconds': 60},
        ),
      );
      await tester.tap(find.text('Join queue'));
      await tester.pump();
      await auth.signOut();
      await tester.pumpAndSettle();
      reply.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('Recheck after an unconfirmed join', () {
    Future<JoinApp> unconfirmed(WidgetTester tester) async {
      // Far enough back that no turn alert speaks over the screen.
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) {
          for (var guest = 0; guest < 5; guest++) {
            backend.joinQueue('g$guest', 'Guest', FakeBackend.primaryCode);
          }
        },
      );
      app.repository.lostResponses.add(
        const ApiFailure(errorCode: 'internal_error'),
      );
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      return app;
    }

    /// Still unconfirmed, with checking the Tickets still the first thing.
    void expectWarning(WidgetTester tester) {
      expect(find.text('We couldn’t confirm your ticket'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('View active tickets')).dy,
        lessThan(tester.getTopLeft(find.text('Recheck availability')).dy),
      );
      expect(find.text('Join queue'), findsNothing);
    }

    testWidgets('keeps the warning while the lookup runs', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await unconfirmed(tester);
      final reply = Completer<void>();
      app.repository.lookupGate = reply.future;
      await tester.ensureVisible(find.text('Recheck availability'));
      await tester.tap(find.text('Recheck availability'));
      await tester.pump();
      expect(find.text('We couldn’t confirm your ticket'), findsOneWidget);
      expect(find.text('View active tickets'), findsOneWidget);
      expect(liveLabels(), ['Checking queue and estimate…']);
      reply.complete();
      await tester.pumpAndSettle();
      expect(find.text('We couldn’t confirm your ticket'), findsNothing);
      semantics.dispose();
    });

    testWidgets('keeps the warning when the lookup fails', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await unconfirmed(tester);
      app.repository.lookupFailures.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapText(tester, 'Recheck availability');
      expectWarning(tester);
      expect(find.text('Can’t load queue'), findsOneWidget);
      expect(liveLabels(), ['Can’t load queue']);

      await tapText(tester, 'Recheck availability');
      expect(find.text('Open your ticket'), findsOneWidget);
      expect(app.repository.joins, hasLength(1));
      semantics.dispose();
    });

    testWidgets('keeps the warning and counts down a rate limit', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final app = await unconfirmed(tester);
      app.repository.lookupFailures.add(
        const ApiFailure(
          errorCode: 'rate_limited',
          params: {'retryAfterSeconds': 60},
        ),
      );
      await tapText(tester, 'Recheck availability');
      expectWarning(tester);
      expect(find.text('Try again in \u206601:00\u2069.'), findsOneWidget);
      expect(liveLabels(), ['Too many attempts']);
      expect(isEnabled(tester, 'Recheck availability'), isFalse);

      await passTime(tester, app.clock, const Duration(minutes: 1));
      expect(liveLabels(), ['You can try again now.']);
      expect(isEnabled(tester, 'Recheck availability'), isTrue);
      expect(app.repository.lookups, hasLength(2));
      await tapText(tester, 'Recheck availability');
      expect(find.text('Open your ticket'), findsOneWidget);
      expect(app.repository.joins, hasLength(1));
      semantics.dispose();
    });
  });

  group('the end of a rate limit is announced once', () {
    const over = 'You can try again now.';
    const limited = ApiFailure(
      errorCode: 'rate_limited',
      params: {'retryAfterSeconds': 60},
    );

    /// Runs out the minute, then checks that later ticks say nothing new.
    Future<void> runOut(WidgetTester tester, JoinApp app) async {
      expect(liveLabels(), ['Too many attempts']);
      await passTime(tester, app.clock, const Duration(seconds: 30));
      expect(liveLabels(), ['Too many attempts']);
      await passTime(tester, app.clock, const Duration(seconds: 30));
      expect(liveLabels(), [over]);
      await passTime(tester, app.clock, const Duration(seconds: 5));
      expect(liveLabels(), [over]);
    }

    testWidgets('on a limited lookup', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await pumpJoin(tester);
      app.repository.lookupFailures.add(limited);
      await previewCode(tester);
      await runOut(tester, app);
      expect(isEnabled(tester, 'Try again'), isTrue);
      expect(app.repository.lookups, hasLength(1));
      semantics.dispose();
    });

    testWidgets('on code entry, until the next lookup is sent', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await pumpJoin(tester);
      app.repository.lookupFailures.add(limited);
      await previewCode(tester);
      await back(tester);
      await runOut(tester, app);
      expect(isEnabled(tester, 'Preview queue'), isTrue);
      expect(app.repository.lookups, hasLength(1));

      await tapText(tester, 'Preview queue');
      await back(tester);
      expect(find.text(over), findsNothing);
      expect(find.text('Too many attempts'), findsNothing);
      semantics.dispose();
    });

    testWidgets('on a limited join, until the next join is sent', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final app = await pumpJoin(tester);
      app.repository.rejections.add(limited);
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      await runOut(tester, app);
      expect(isEnabled(tester, 'Join queue'), isTrue);
      expect(app.repository.joins, hasLength(1));

      app.repository.rejections.add(
        const ApiFailure(errorCode: 'conflict_retry'),
      );
      await tapText(tester, 'Join queue');
      expect(find.text(over), findsNothing);
      semantics.dispose();
    });
  });

  testWidgets('a rate limit without a time is told as a failed lookup', (
    tester,
  ) async {
    final app = await pumpJoin(tester);
    app.repository.lookupFailures.add(
      const ApiFailure(errorCode: 'rate_limited'),
    );
    await previewCode(tester);
    expect(find.text('Can’t load queue'), findsOneWidget);
    expect(
      find.text('Too many attempts. Wait a moment and try again.'),
      findsOneWidget,
    );
    expect(find.text('You can try again now.'), findsNothing);
    await tapText(tester, 'Try again');
    expect(isEnabled(tester, 'Join queue'), isTrue);
  });

  testWidgets('Tickets still being read do not read as a failed check', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final (:backend, :repository) = customerFakes();
    final silent = SnapshotRepository(
      repository,
      tickets: emptyList(),
      projection: LiveSnapshot.server(
        projectionFor(
          backend.joinQueue('guest', 'Guest', FakeBackend.primaryCode),
        ),
      ),
      silentTickets: true,
    );
    addTearDown(silent.close);
    await pumpRepository(tester, silent);
    await previewCode(tester);
    expect(find.text('Checking your tickets…'), findsOneWidget);
    expect(find.textContaining('couldn’t be checked'), findsNothing);
    expect(find.text('View active tickets'), findsNothing);
    expect(isEnabled(tester, 'Join queue'), isFalse);
    expect(liveLabels(), ['This is a preview. You don’t have a ticket yet.']);
    semantics.dispose();
  });

  group('a join answered after its preview was left', () {
    const joined =
        'You joined the queue. Your ticket number is \u2066A-001\u2069.';
    const unsure =
        'We couldn’t confirm your ticket. Check your active tickets before '
        'trying again so you don’t join twice.';

    /// Sends the join and returns what releases its reply.
    Future<Completer<void>> send(WidgetTester tester, JoinApp app) async {
      await previewCode(tester);
      final reply = Completer<void>();
      app.repository.commandGate = reply.future;
      await tester.tap(find.text('Join queue'));
      await tester.pump();
      return reply;
    }

    Future<void> answer(WidgetTester tester, Completer<void> reply) async {
      reply.complete();
      await tester.pumpAndSettle();
    }

    void expectTold(String copy) {
      expect(
        find.descendant(of: find.byType(SnackBar), matching: find.text(copy)),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.byKey(const Key('live_ticket_screen')), findsNothing);
    }

    testWidgets('says that it joined, with the number', (tester) async {
      final app = await pumpJoin(tester);
      final reply = await send(tester, app);
      await back(tester);
      expect(find.byType(SnackBar), findsNothing);
      await answer(tester, reply);
      expectTold(joined);
      expect(find.byKey(const Key('join_code_screen')), findsOneWidget);
    });

    testWidgets('is told even while the preview is still sliding away', (
      tester,
    ) async {
      final app = await pumpJoin(tester, reduceMotion: false);
      final reply = await send(tester, app);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await answer(tester, reply);
      expectTold(joined);
    });

    testWidgets('says that it could not be confirmed', (tester) async {
      final app = await pumpJoin(tester);
      app.repository.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      final reply = await send(tester, app);
      await back(tester);
      await back(tester);
      await answer(tester, reply);
      expectTold(unsure);
      expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    });

    testWidgets('names no internal ID when it had joined elsewhere', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      final reply = await send(tester, app);
      joinBehind(app.backend, 0);
      await back(tester);
      await answer(tester, reply);
      expectTold('You already have a ticket in this queue. Open your ticket.');
    });

    testWidgets('says why it was refused', (tester) async {
      final app = await pumpJoin(tester);
      app.repository.rejections.add(
        const ApiFailure(errorCode: 'queue_paused'),
      );
      final reply = await send(tester, app);
      await back(tester);
      await answer(tester, reply);
      expectTold(
        'This queue is temporarily paused and not accepting new tickets. '
        'No ticket was issued.',
      );
    });

    testWidgets('says nothing to one who came back to the preview', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      app.repository.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      final reply = await send(tester, app);
      await back(tester);
      await tapText(tester, 'Preview queue');
      await answer(tester, reply);
      expect(find.text('We couldn’t confirm your ticket'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('says nothing once signed out', (tester) async {
      final app = await pumpJoin(tester);
      final reply = await send(tester, app);
      await back(tester);
      await appContainer(tester).read(authRepositoryProvider).signOut();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
      await answer(tester, reply);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
