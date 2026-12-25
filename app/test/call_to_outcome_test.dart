import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';
import 'support/variants.dart';

void main() {
  testWidgets('A recall after a miss reads Called again with a fresh timer', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final backend = await pumpCustomer(tester, clock: clock);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend.callNext(_queue);
    await tester.pumpAndSettle();
    expect(find.text('Called'), findsOneWidget);
    expect(find.text('Called again'), findsNothing);

    backend.skip(_queue);
    await tester.pumpAndSettle();
    clock.time = clock.time.add(const Duration(minutes: 10));
    backend.recall(ticket.ticketId);
    await tester.pumpAndSettle();
    expect(find.text('Called again'), findsOneWidget);
    expect(find.text('Called'), findsNothing);

    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    expect(find.text('Called again'), findsOneWidget);
    expect(find.text('03:00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A Ticket that ends leaves a card on Home until dismissed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend
      ..callNext(_queue)
      ..startServing(_queue)
      ..complete(_queue);
    await tester.pumpAndSettle();

    final card = tester.getSemantics(find.text('Certificates Window'));
    expect(card.label.split('\n'), [
      'Engineering Student Affairs Office',
      'Certificates Window',
      'A-001',
      'Completed',
      'Your visit is complete.',
    ]);
    expect(card, isSemantics(isButton: true, hasTapAction: true));
    expect(find.byKey(const Key('leave_private_review_button')), findsNothing);

    final dismiss = find.byTooltip(_dismissLabel(ticket));
    expect(tester.getSemantics(dismiss).id, isNot(card.id));
    expect(tester.getSize(dismiss).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    expect(find.text('A-001'), findsNothing);
    expect(find.text('No active tickets'), findsOneWidget);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (name, end, texts) in [
    (
      'completed',
      (FakeBackend backend, Ticket ticket) => backend
        ..startServing(ticket.queueId)
        ..complete(ticket.queueId),
      ['Completed', 'Service complete', 'Your visit is complete.'],
    ),
    (
      'missed',
      (FakeBackend backend, Ticket ticket) => backend.skip(ticket.queueId),
      [
        'Missed',
        'Turn missed',
        'Your turn was missed. Only staff can recall this ticket.',
      ],
    ),
    (
      'canceled by the venue',
      (FakeBackend backend, Ticket ticket) =>
          backend.setQueueStatus(ticket.queueId, QueueStatus.closed),
      [
        'Canceled',
        'Ticket canceled',
        'The venue canceled the remaining turns in this queue.',
      ],
    ),
  ]) {
    testWidgets('The number stays put from Waiting until $name', (
      tester,
    ) async {
      final backend = await pumpCustomer(tester);
      final ticket = joinBehind(backend, 0);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.text(ticket.ticketNumber));
      final number = find.text(ticket.ticketNumber);
      final waiting = await _restingPlace(tester, number);

      backend.callNext(_queue);
      expect(await _restingPlace(tester, number), waiting, reason: 'called');
      end(backend, ticket);
      expect(await _restingPlace(tester, number), waiting, reason: name);
      for (final text in texts) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Leave queue'), findsNothing);
      await scrollAndTap(
        tester,
        find.widgetWithText(OutlinedButton, 'History'),
      );
      expect(find.byKey(const Key('history_screen')), findsOneWidget);
      expect(
        find.byKey(ValueKey('history_visit_${ticket.ticketId}')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Serving removes the timer and locks leaving with a reason', (
    tester,
  ) async {
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    final number = find.text(ticket.ticketNumber);
    final waiting = await _restingPlace(tester, number);
    backend
      ..callNext(_queue)
      ..startServing(_queue);
    expect(await _restingPlace(tester, number), waiting);
    for (final text in [
      'Serving',
      'Now at the desk',
      'Your visit is underway.',
      'Locked while service is in progress.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Time to reach the desk'), findsNothing);
    final leave = find.widgetWithText(OutlinedButton, 'Leave queue');
    expect(tester.widget<OutlinedButton>(leave).onPressed, isNull);
    expect(
      tester.getTopLeft(find.text('Locked while service is in progress.')).dy,
      greaterThan(tester.getBottomLeft(leave).dy),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Opening late shows the time truly left', (tester) async {
    final held = await _pumpCalled(
      tester,
      elapsed: const Duration(minutes: 2, seconds: 36),
    );
    expect(find.text('00:24'), findsOneWidget);
    expect(find.text('It’s your turn. Go to the desk.'), findsOneWidget);
    expect(find.text(held.called.ticketNumber), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('At zero the status is checked and Missed waits for the server', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final held = await _pumpCalled(tester, elapsed: const Duration(minutes: 3));
    const checking = 'Time is up. Checking your ticket’s status…';
    expect(find.text('00:00'), findsOneWidget);
    expect(
      tester.getSemantics(find.text(checking)),
      isSemantics(label: checking, isLiveRegion: true),
    );
    expect(find.text('It’s your turn. Go to the desk.'), findsNothing);
    expect(find.text('Called'), findsOneWidget);
    expect(find.text('Refresh'), findsNothing);
    expect(find.text('Missed'), findsNothing);

    final node = tester.getSemantics(find.text(checking)).id;
    await held.wait(tester, const Duration(minutes: 1));
    expect(tester.getSemantics(find.text(checking)).id, node);
    expect(find.text('Missed'), findsNothing);

    held.hear(TicketStatus.missed);
    await tester.pumpAndSettle();
    expect(find.text('Turn missed'), findsOneWidget);
    expect(find.text(checking), findsNothing);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Serving started at the last second never reads Missed', (
    tester,
  ) async {
    final held = await _pumpCalled(
      tester,
      elapsed: const Duration(minutes: 2, seconds: 59),
    );
    expect(find.text('00:01'), findsOneWidget);
    await held.wait(tester, const Duration(seconds: 1));
    expect(find.text('00:00'), findsOneWidget);
    for (var second = 0; second < 5; second++) {
      expect(find.text('Missed'), findsNothing);
      await held.wait(tester, const Duration(seconds: 1));
    }

    held.hear(TicketStatus.serving);
    await tester.pump();
    expect(find.text('Missed'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Now at the desk'), findsOneWidget);
    expect(find.text('00:00'), findsNothing);
    expect(find.text('Missed'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Offline at zero offers Refresh, which only reads again', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final held = await _pumpCalled(
      tester,
      elapsed: const Duration(minutes: 2),
      connectivity: connectivity,
    );
    connectivity.online = false;
    await tester.pumpAndSettle();
    expect(find.text('Refresh'), findsNothing);
    await held.wait(tester, const Duration(minutes: 1));
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('Refresh to check your ticket’s status.'), findsOneWidget);
    final refresh = find.widgetWithText(OutlinedButton, 'Refresh');
    expect(tester.getSize(refresh).height, greaterThanOrEqualTo(48));

    final reads = held.snapshots.tickets.subscriptions;
    await scrollAndTap(tester, refresh);
    expect(held.snapshots.tickets.subscriptions, reads + 1);
    expect(held.snapshots.cancels, 0);
    expect(held.snapshots.joins, 0);
    // Still the last known Ticket, not an error in its place.
    expect(find.text(held.called.ticketNumber), findsOneWidget);
    expect(find.text('Missed'), findsNothing);

    held.hear(TicketStatus.missed);
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.text('Turn missed'), findsOneWidget);
    expect(find.text('Refresh'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The bell rings once for each call and recall', (tester) async {
    final clock = FixedClock(DateTime.utc(2026));
    final backend = await pumpCustomer(
      tester,
      clock: clock,
      reduceMotion: false,
    );
    final ticket = joinBehind(backend, 0);
    final other = backend.joinQueue(
      demoCustomer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await _restingPlace(tester, find.text(ticket.ticketNumber));

    backend.callNext(_queue);
    await _expectRinging(tester, ticket, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);

    // Neither a tick nor another screen rings it again.
    clock.time = clock.time.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await _expectRinging(tester, ticket, isFalse);
    await tester.tap(find.text(ticket.ticketNumber));
    await _expectRinging(tester, ticket, isFalse);
    await tester.pumpAndSettle();

    // Nor does a second call, whose own bell rings.
    backend.callNext(other.queueId);
    await _expectRinging(tester, ticket, isFalse, pumps: 2);
    await _expectRinging(tester, other, isTrue);
    await tester.pumpAndSettle();

    backend
      ..skip(_queue)
      ..recall(ticket.ticketId);
    await _expectRinging(tester, ticket, isTrue);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A completion draws its check once', (tester) async {
    final backend = await pumpCustomer(tester, reduceMotion: false);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    backend
      ..callNext(_queue)
      ..startServing(_queue)
      ..complete(_queue);
    await tester.pump();
    await tester.pump();
    final check = find.byType(CompletionCheck);
    expect(check, isNot(_drawnCheck));
    await tester.pumpAndSettle();
    expect(check, _drawnCheck);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(outcomeCard(ticket));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(check, _drawnCheck);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A completion only History knows is drawn already', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    backend
      ..callNext(_queue)
      ..startServing(_queue)
      ..complete(_queue);
    await pumpRepository(
      tester,
      repository,
      reduceMotion: false,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    final check = find.byType(CompletionCheck);
    expect(check, _drawnCheck);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Reduced motion shows the bell and the check settled', (
    tester,
  ) async {
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await _restingPlace(tester, find.text(ticket.ticketNumber));
    backend.callNext(_queue);
    await _expectRinging(tester, ticket, isFalse);
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    backend
      ..startServing(_queue)
      ..complete(_queue);
    await tester.pump();
    await tester.pump();
    expect(find.byType(CompletionCheck), _drawnCheck);
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Turning motion off settles a ringing bell', (tester) async {
    final backend = await pumpCustomer(tester, reduceMotion: false);
    final ticket = joinBehind(backend, 0);
    await _restingPlace(tester, find.text(ticket.ticketNumber));
    backend.callNext(_queue);
    await _expectRinging(tester, ticket, isTrue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    await _expectRinging(tester, ticket, isFalse);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Two Tickets called together both stay visible', (tester) async {
    final backend = await pumpCustomer(tester);
    final first = joinBehind(backend, 0);
    final second = backend.joinQueue(
      demoCustomer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await _restingPlace(tester, find.text(first.ticketNumber));
    backend
      ..callNext(first.queueId)
      ..callNext(second.queueId);
    await tester.pumpAndSettle();

    expect(find.byType(StatusBanner), findsNWidgets(2));
    expect(find.text('It’s your turn. Go to the desk.'), findsNWidgets(2));
    expect(find.text('Called'), findsNWidgets(2));
    final coral = Theme.of(tester.element(find.byType(Navigator).first))
        .colorScheme
        .primary;
    final badge = find.ancestor(
      of: find.text('Called'),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color == coral,
      ),
    );
    expect(badge, findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Tickets are followed while no screen shows them', (
    tester,
  ) async {
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await _restingPlace(tester, find.text(ticket.ticketNumber));
    final router = ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(appRouterProvider);
    unawaited(router.push<void>(AppRoutes.settings));
    await tester.pumpAndSettle();

    backend.callNext(_queue);
    await tester.pumpAndSettle();
    expect(find.textContaining('It’s your turn'), findsOneWidget);
    backend.skip(_queue);
    await tester.pumpAndSettle();
    expect(find.textContaining('You missed your turn'), findsOneWidget);
    backend.recall(ticket.ticketId);
    await tester.pumpAndSettle();

    router.pop();
    await tester.pumpAndSettle();
    // Only a session that saw the miss can say so.
    expect(find.text('Called again'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A fresh launch on a recalled Ticket reads Called', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    backend
      ..callNext(_queue)
      ..skip(_queue)
      ..recall(ticket.ticketId);
    await pumpRepository(tester, repository);
    expect(find.text('Called'), findsOneWidget);
    expect(find.text('Called again'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A recall of a Ticket only opened as Missed reads Called', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    backend
      ..callNext(_queue)
      ..skip(_queue);
    await pumpRepository(
      tester,
      repository,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    expect(find.text('Turn missed'), findsOneWidget);
    backend.recall(ticket.ticketId);
    await tester.pumpAndSettle();
    expect(find.text('Called'), findsOneWidget);
    expect(find.text('Called again'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A Ticket that ended before this session leaves no card', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    joinBehind(backend, 0);
    backend
      ..callNext(_queue)
      ..skip(_queue);
    await pumpRepository(tester, repository);
    expect(find.text('No active tickets'), findsOneWidget);
    expect(find.text('A-001'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Opening a card shows the outcome and retires the card', (
    tester,
  ) async {
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend
      ..callNext(_queue)
      ..skip(_queue);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, outcomeCard(ticket));
    expect(find.text('Turn missed'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(outcomeCard(ticket), findsNothing);
    expect(find.text('No active tickets'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A recalled Ticket that ends again leaves a fresh card', (
    tester,
  ) async {
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend
      ..callNext(_queue)
      ..skip(_queue);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_dismissLabel(ticket)));
    await tester.pumpAndSettle();
    expect(outcomeCard(ticket), findsNothing);

    backend.recall(ticket.ticketId);
    await tester.pumpAndSettle();
    expect(find.text('Called again'), findsOneWidget);
    expect(outcomeCard(ticket), findsNothing);
    backend.skip(_queue);
    await tester.pumpAndSettle();
    expect(outcomeCard(ticket), findsOneWidget);

    // The card also goes with the recall itself.
    backend.recall(ticket.ticketId);
    await tester.pumpAndSettle();
    expect(outcomeCard(ticket), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Cards stack newest first above the active Tickets', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final backend = await pumpCustomer(tester, clock: clock);
    final first = joinBehind(backend, 0);
    final second = backend.joinQueue(
      demoCustomer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    final waiting = backend.joinQueue(
      demoCustomer,
      'Nour',
      FakeBackend.arabicOnlyCode,
    );
    await tester.pumpAndSettle();
    for (final ticket in [first, second]) {
      clock.time = clock.time.add(const Duration(minutes: 1));
      backend
        ..callNext(ticket.queueId)
        ..skip(ticket.queueId);
      await tester.pumpAndSettle();
    }
    final tops = [
      for (final finder in [
        outcomeCard(second),
        outcomeCard(first),
        find.text(waiting.ticketNumber),
      ])
        tester.getTopLeft(finder).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A recalled visit ends beside a newer one in the same Queue', (
    tester,
  ) async {
    final backend = await pumpCustomer(tester);
    final first = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend
      ..callNext(_queue)
      ..skip(_queue);
    final second = backend.joinQueue(demoCustomer, 'Nour', _queueCode);
    await tester.pumpAndSettle();
    expect(outcomeCard(first), findsOneWidget);

    backend
      ..recall(first.ticketId)
      ..startServing(_queue)
      ..complete(_queue);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: outcomeCard(first), matching: find.text('Completed')),
      findsOneWidget,
    );
    expect(find.text(second.ticketNumber), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A completion stays reported after rejoining the same Queue', (
    tester,
  ) async {
    final backend = await pumpCustomer(tester);
    final first = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend
      ..callNext(_queue)
      ..startServing(_queue)
      ..complete(_queue);
    await tester.pumpAndSettle();

    final second = backend.joinQueue(demoCustomer, 'Nour', _queueCode);
    await tester.pumpAndSettle();

    expect(outcomeCard(first), findsOneWidget);
    expect(find.text(second.ticketNumber), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An ending heard on the Live Ticket is not announced again', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    backend
      ..callNext(_queue)
      ..startServing(_queue)
      ..complete(_queue);
    await tester.pumpAndSettle();
    expect(_isLive(tester, 'ended_ticket', 'Completed'), isTrue);
    // A rebuild does not take the announcement back.
    backend.setQueueStatus(_queue, QueueStatus.paused);
    await tester.pumpAndSettle();
    expect(_isLive(tester, 'ended_ticket', 'Completed'), isTrue);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(_isLive(tester, 'outcome_${ticket.ticketId}', 'Completed'), isFalse);

    await scrollAndTap(tester, outcomeCard(ticket));
    expect(_isLive(tester, 'ended_ticket', 'Completed'), isFalse);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An ending heard on Home is not announced again', (tester) async {
    final semantics = tester.ensureSemantics();
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend.cancelTicket(demoCustomer, ticket.ticketId);
    await tester.pumpAndSettle();
    final card = 'outcome_${ticket.ticketId}';
    expect(_isLive(tester, card, 'Canceled'), isTrue);
    // Home does not use the announcement up by rebuilding.
    backend.setQueueStatus(_queue, QueueStatus.paused);
    await tester.pumpAndSettle();
    expect(_isLive(tester, card, 'Canceled'), isTrue);

    await scrollAndTap(tester, outcomeCard(ticket));
    expect(_isLive(tester, 'ended_ticket', 'Canceled'), isFalse);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An ending wins over an active list that still names it', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await pumpRepository(tester, snapshots);
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    final missed = ticket.copyWith(
      status: TicketStatus.missed,
      finalizedAt: DateTime.utc(2026, 1, 1, 1),
    );
    snapshots.tickets.set(
      CustomerTicketSnapshot.server(
        [ticket],
        [(ticket: missed, canceledByClosure: false)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
    expect(find.text('Leave queue'), findsNothing);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(outcomeCard(ticket), findsOneWidget);
    expect(find.text(ticket.ticketNumber), findsOneWidget);
    expect(find.text('No active tickets'), findsOneWidget);

    // A recall still brings it back.
    snapshots.tickets.set(
      LiveSnapshot.server([
        missed.copyWith(
          status: TicketStatus.called,
          calledAt: DateTime.utc(2026, 1, 1, 2),
          graceExpiresAt: DateTime.utc(2026, 1, 1, 2, 3),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(outcomeCard(ticket), findsNothing);
    expect(find.text('Called again'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A departure History cannot find is named, never guessed', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await pumpRepository(tester, snapshots);
    snapshots.history = TicketHistoryPage(
      items: const [],
      hasMore: false,
      nextCursor: null,
    );
    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    final unconfirmed = find.text(
      'We couldn’t confirm how ticket '
      '${const PaperPassFormat('en').identifier(ticket.ticketNumber)} ended.',
    );
    expect(unconfirmed, findsOneWidget);
    expect(outcomeCard(ticket), findsNothing);
    for (final status in ['Missed', 'Completed', 'Canceled']) {
      expect(find.text(status), findsNothing, reason: status);
    }

    backend.cancelTicket(demoCustomer, ticket.ticketId);
    snapshots.history = null;
    await scrollAndTap(tester, find.text('Try again'));
    expect(unconfirmed, findsNothing);
    expect(outcomeCard(ticket), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Leaving from the app leaves no card', (tester) async {
    final backend = await pumpCustomer(tester);
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    final leave = find.text('Leave queue');
    await scrollAndTap(tester, leave);
    await tester.tap(leave.last);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This ticket was canceled and no longer holds a place in the queue.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(outcomeCard(ticket), findsNothing);
    expect(find.text('No active tickets'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (cause, cancel, body) in [
    (
      'the venue closing the Queue',
      (FakeBackend backend, Ticket ticket) =>
          backend.setQueueStatus(ticket.queueId, QueueStatus.closed),
      'The venue canceled the remaining turns in this queue.',
    ),
    (
      'an unknown cause',
      (FakeBackend backend, Ticket ticket) =>
          backend.cancelTicket(demoCustomer, ticket.ticketId),
      'This ticket was canceled and no longer holds a place in the queue.',
    ),
  ]) {
    testWidgets('A Waiting Ticket canceled by $cause leaves a card', (
      tester,
    ) async {
      final backend = await pumpCustomer(tester);
      final ticket = joinBehind(backend, 0);
      await tester.pumpAndSettle();
      cancel(backend, ticket);
      await tester.pumpAndSettle();
      for (final text in ['Canceled', body]) {
        expect(
          find.descendant(of: outcomeCard(ticket), matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('An ending the snapshot does not carry is read from History', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await pumpRepository(tester, snapshots);
    backend.setQueueStatus(ticket.queueId, QueueStatus.closed);
    final history = Completer<void>();
    snapshots.historyGate = history.future;
    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    // Left, but nothing yet says how.
    expect(find.byType(TicketSkeleton), findsOneWidget);
    expect(find.text('Canceled'), findsNothing);

    history.complete();
    await tester.pumpAndSettle();
    expect(find.byType(TicketSkeleton), findsNothing);
    expect(
      find.text('The venue canceled the remaining turns in this queue.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A History read that fails is retried, never guessed', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await pumpRepository(tester, snapshots);
    backend.cancelTicket(demoCustomer, ticket.ticketId);
    snapshots.historyFailure = const ApiFailure(
      errorCode: 'service_unavailable',
    );
    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    expect(outcomeCard(ticket), findsNothing);
    expect(find.text('Canceled'), findsNothing);

    // The next fresh snapshot asks again by itself.
    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    snapshots.historyFailure = null;
    await scrollAndTap(tester, find.text('Try again'));
    expect(find.text('Try again'), findsNothing);
    expect(outcomeCard(ticket), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A History read lost to an outage is asked again', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final (:backend, :repository) = customerFakes();
    final ticket = joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await pumpRepository(tester, snapshots, connectivity: connectivity);
    backend.cancelTicket(demoCustomer, ticket.ticketId);
    // The request goes out and its answer never comes back.
    snapshots.historyGate = Completer<void>().future;
    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    expect(find.byType(TicketSkeleton), findsOneWidget);

    connectivity.online = false;
    await tester.pumpAndSettle();
    snapshots.historyGate = null;
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.byType(TicketSkeleton), findsNothing);
    expect(outcomeCard(ticket), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (age, offered) in [
    (const Duration(hours: 24), true),
    (const Duration(hours: 24, seconds: 1), false),
  ]) {
    testWidgets('A visit completed $age ago offers a review: $offered', (
      tester,
    ) async {
      final clock = FixedClock(DateTime.utc(2026));
      final backend = await pumpCustomer(tester, clock: clock);
      final ticket = joinBehind(backend, 0);
      await tester.pumpAndSettle();
      backend
        ..callNext(_queue)
        ..startServing(_queue)
        ..complete(_queue);
      await tester.pumpAndSettle();
      clock.time = clock.time.add(age);
      await scrollAndTap(tester, outcomeCard(ticket));
      expect(find.text('Service complete'), findsOneWidget);
      expect(
        find.byKey(const Key('leave_private_review_button')),
        offered ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  eachVariant('A call leads to serving and a review', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    final ticket = joinBehind(backend, 0, uid: variantCustomer);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    final number = find.text(ticket.ticketNumber);

    Future<void> shows(List<String> texts) async {
      await tester.pumpAndSettle();
      for (final text in [ticket.ticketNumber, ...texts]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await expectAccessible(tester, look, number);
    }

    final instruction = look.pick(
      en: 'It’s your turn. Go to the desk.',
      ar: 'حان دورك. توجّه إلى الشباك.',
    );
    backend.callNext(_queue);
    await shows([
      look.pick(en: 'Called', ar: 'تم النداء'),
      instruction,
      '03:00',
    ]);
    backend
      ..skip(_queue)
      ..recall(ticket.ticketId);
    await shows([
      look.pick(en: 'Called again', ar: 'تم النداء مجددًا'),
      instruction,
    ]);
    backend.startServing(_queue);
    await shows(
      look.pick(
        en: [
          'Serving',
          'Now at the desk',
          'Your visit is underway.',
          'Leave queue',
          'Locked while service is in progress.',
        ],
        ar: [
          'قيد الخدمة',
          'أنت الآن عند الشباك',
          'تتم خدمتك الآن.',
          'مغادرة الطابور',
          'مقفل أثناء تقديم الخدمة.',
        ],
      ),
    );
    backend.complete(_queue);
    await shows(
      look.pick(
        en: [
          'Completed',
          'Service complete',
          'Your visit is complete.',
          'Leave a private review',
          'History',
        ],
        ar: [
          'مكتملة',
          'تمت الخدمة بنجاح',
          'تم إتمام زيارتك بنجاح.',
          'أضف تقييمًا خاصًا',
          'السجل',
        ],
      ),
    );
    await tapVisible(
      tester,
      find.byKey(const Key('leave_private_review_button')),
    );
    expect(find.byKey(const Key('review_screen')), findsOneWidget);
    await expectAccessible(
      tester,
      look,
      find.text('\u2066${ticket.ticketNumber}\u2069'),
    );
  });

  eachVariant('A missed or canceled Ticket says why', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    final router = ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(appRouterProvider);
    for (final (code, end, texts) in [
      (
        FakeBackend.primaryCode,
        (Ticket ticket) => backend
          ..callNext(ticket.queueId)
          ..skip(ticket.queueId),
        look.pick(
          en: [
            'Missed',
            'Turn missed',
            'Your turn was missed. Only staff can recall this ticket.',
          ],
          ar: [
            'فاتك الدور',
            'انتهى وقت النداء',
            'فاتك دورك. يمكن للموظف فقط إعادة النداء على التذكرة.',
          ],
        ),
      ),
      (
        FakeBackend.arabicOnlyCode,
        (Ticket ticket) =>
            backend..setQueueStatus(ticket.queueId, QueueStatus.closed),
        look.pick(
          en: [
            'Canceled',
            'Ticket canceled',
            'The venue canceled the remaining turns in this queue.',
          ],
          ar: [
            'ملغاة',
            'تذكرة ملغاة',
            'ألغى المكان الأدوار المتبقية في هذا الطابور.',
          ],
        ),
      ),
      (
        FakeBackend.englishOnlyCode,
        (Ticket ticket) =>
            backend..cancelTicket(variantCustomer, ticket.ticketId),
        look.pick(
          en: [
            'Canceled',
            'Ticket canceled',
            'This ticket was canceled and no longer holds a place in the queue.',
          ],
          ar: [
            'ملغاة',
            'تذكرة ملغاة',
            'أُلغيت هذه التذكرة ولم تعد تحجز مكانًا في الطابور.',
          ],
        ),
      ),
    ]) {
      final ticket = backend.joinQueue(variantCustomer, 'Nour', code);
      await tester.pumpAndSettle();
      router.go(AppRoutes.customerTicket(ticket.ticketId));
      await tester.pumpAndSettle();
      end(ticket);
      await tester.pumpAndSettle();
      for (final text in [ticket.ticketNumber, ...texts]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await expectAccessible(tester, look, find.text(ticket.ticketNumber));
    }
  });

  eachVariant('A call at zero is being checked, or can be refreshed', (
    tester,
    look,
  ) async {
    // Called a whole grace period before the variant's clock.
    final (:backend, :repository) = customerFakes(
      clock: FixedClock(DateTime.utc(2026, 12, 20, 11, 57)),
    );
    final called = backend.callNext(joinBehind(backend, 0).queueId);
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final snapshots = SnapshotRepository(
      repository,
      tickets: CustomerTicketSnapshot.server([called], const []),
      projection: LiveSnapshot.server(projectionFor(called)),
    );
    addTearDown(snapshots.close);
    await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
      customerRepository: snapshots,
      initialLocation: AppRoutes.customerTicket(called.ticketId),
    );
    final number = find.text(called.ticketNumber);
    expect(find.text('00:00'), findsOneWidget);
    expect(
      find.text(
        look.pick(
          en: 'Time is up. Checking your ticket’s status…',
          ar: 'انتهى الوقت. جارٍ التحقق من حالة تذكرتك…',
        ),
      ),
      findsOneWidget,
    );
    await expectAccessible(tester, look, number);

    connectivity.online = false;
    await tester.pumpAndSettle();
    expect(
      find.text(
        look.pick(
          en: 'Refresh to check your ticket’s status.',
          ar: 'حدّث لمعرفة حالة تذكرتك.',
        ),
      ),
      findsOneWidget,
    );
    final refresh = find.widgetWithText(
      OutlinedButton,
      look.pick(en: 'Refresh', ar: 'تحديث'),
    );
    await tester.ensureVisible(refresh);
    await expectAccessible(tester, look, number);
  });

  eachVariant('Home cards report how Tickets ended', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    final missed = backend.joinQueue(
      variantCustomer,
      'Nour',
      FakeBackend.longNameCode,
    );
    final completed = backend.joinQueue(
      variantCustomer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    final canceled = backend.joinQueue(
      variantCustomer,
      'Nour',
      FakeBackend.arabicOnlyCode,
    );
    await tester.pumpAndSettle();
    backend
      ..callNext(missed.queueId)
      ..skip(missed.queueId)
      ..callNext(completed.queueId)
      ..startServing(completed.queueId)
      ..complete(completed.queueId)
      ..setQueueStatus(canceled.queueId, QueueStatus.closed);
    await tester.pumpAndSettle();
    for (final (ticket, status, body) in [
      (
        missed,
        look.pick(en: 'Missed', ar: 'فاتك الدور'),
        look.pick(
          en: 'Your turn was missed. Only staff can recall this ticket.',
          ar: 'فاتك دورك. يمكن للموظف فقط إعادة النداء على التذكرة.',
        ),
      ),
      (
        completed,
        look.pick(en: 'Completed', ar: 'مكتملة'),
        look.pick(en: 'Your visit is complete.', ar: 'تم إتمام زيارتك بنجاح.'),
      ),
      (
        canceled,
        look.pick(en: 'Canceled', ar: 'ملغاة'),
        look.pick(
          en: 'The venue canceled the remaining turns in this queue.',
          ar: 'ألغى المكان الأدوار المتبقية في هذا الطابور.',
        ),
      ),
    ]) {
      for (final text in [ticket.ticketNumber, status, body]) {
        expect(
          find.descendant(of: outcomeCard(ticket), matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      final card = outcomeCard(ticket);
      final dismiss = tester.getRect(
        find.descendant(of: card, matching: find.byType(IconButton)),
      );
      final texts = find.descendant(of: card, matching: find.byType(Text));
      for (var i = 0; i < texts.evaluate().length; i++) {
        expect(
          dismiss.overlaps(tester.getRect(texts.at(i))),
          isFalse,
          reason: '${tester.widget<Text>(texts.at(i)).data} under Dismiss',
        );
      }
    }
    await tester.ensureVisible(outcomeCard(missed));
    await expectAccessible(tester, look, outcomeCard(missed));
  });
}

const _queue = FakeBackend.primaryQueueId;
const _queueCode = FakeBackend.primaryCode;

/// The settled check: both of its strokes, to their ends.
final _drawnCheck = paints
  ..line(p2: const Offset(21, 32))
  ..line(p2: const Offset(35, 17));

/// Whether the [status] badge under [key] is a live region.
bool _isLive(WidgetTester tester, String key, String status) => tester
    .getSemantics(
      find.descendant(of: find.byKey(Key(key)), matching: find.text(status)),
    )
    .flagsCollection
    .isLiveRegion;

/// Watches the bell on [ticket]'s alert for the length of a ring. Its resting
/// place is upright, a fixed spot within its banner.
Future<void> _expectRinging(
  WidgetTester tester,
  Ticket ticket,
  Matcher ringing, {
  int pumps = 8,
}) async {
  final banner = find.ancestor(
    of: find.textContaining(ticket.ticketNumber),
    matching: find.byType(StatusBanner),
  );
  var swung = false;
  for (var i = 0; i < pumps; i++) {
    await tester.pump(const Duration(milliseconds: 70));
    if (banner.evaluate().isEmpty) continue;
    final bell = find.descendant(of: banner, matching: find.byType(Icon));
    final place = tester.getTopLeft(bell) - tester.getTopLeft(banner);
    // Upright, the icon sits at the banner's page margin.
    swung |= (place.dx - PaperPassMetrics.pageMargin).abs() > 0.01;
  }
  expect(banner, findsOneWidget);
  expect(swung, ringing);
}

/// A Called Ticket whose snapshots the test hands out, so that nothing changes
/// its status when the grace period runs out.
final class _HeldCall {
  _HeldCall(this.clock, this.snapshots, this.called);

  final FixedClock clock;
  final SnapshotRepository snapshots;
  final Ticket called;

  Future<void> wait(WidgetTester tester, Duration time) async {
    clock.time = clock.time.add(time);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  /// What the server says next. An ended Ticket leaves the active list and is
  /// reported as finalized.
  void hear(TicketStatus status) {
    final next = called.copyWith(
      status: status,
      servingStartedAt: status == TicketStatus.serving ? clock.time : null,
      finalizedAt: status.isActive ? null : clock.time,
    );
    snapshots.tickets.set(
      CustomerTicketSnapshot.server(
        [if (status.isActive) next],
        [if (!status.isActive) (ticket: next, canceledByClosure: false)],
      ),
    );
  }
}

/// Opens the Live Ticket of a call made [elapsed] ago.
Future<_HeldCall> _pumpCalled(
  WidgetTester tester, {
  required Duration elapsed,
  ConnectivitySource? connectivity,
}) async {
  final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
  final (:backend, :repository) = customerFakes(clock: clock);
  final joined = joinBehind(backend, 0);
  final called = backend.callNext(joined.queueId);
  clock.time = clock.time.add(elapsed);
  final snapshots = SnapshotRepository(
    repository,
    tickets: CustomerTicketSnapshot.server([called], const []),
    projection: LiveSnapshot.server(projectionFor(called)),
  );
  addTearDown(snapshots.close);
  await pumpRepository(
    tester,
    snapshots,
    clock: clock,
    connectivity: connectivity,
    initialLocation: AppRoutes.customerTicket(called.ticketId),
  );
  return _HeldCall(clock, snapshots, called);
}

/// Where [target] is once the alert banners, which push the app down, are gone.
Future<Offset> _restingPlace(WidgetTester tester, Finder target) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
  return tester.getTopLeft(target);
}

String _dismissLabel(Ticket ticket) =>
    'Dismiss ticket ${const PaperPassFormat('en').identifier(ticket.ticketNumber)}';
