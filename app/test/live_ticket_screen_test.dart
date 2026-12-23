import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/snapshot_repository.dart';
import 'support/variants.dart';

void main() {
  testWidgets('A Home card opens the Live Ticket and Back returns', (
    tester,
  ) async {
    final backend = await _pumpCustomer(tester);
    _joinBehind(backend, 3);
    await tester.pumpAndSettle();

    for (final text in [
      'Engineering Student Affairs Office',
      'Certificates Window',
      'A-004',
      'Waiting',
      '3 people ahead',
      'About 15 minutes',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byType(PaperPass), findsNothing);
    expect(find.text('Open details'), findsNothing);

    // A double tap must not stack a second screen behind the first.
    await tester.tap(find.text('A-004'));
    await tester.tap(find.text('A-004'));
    await tester.pumpAndSettle();
    expect(find.byType(PaperPass), findsOneWidget);
    expect(find.text('Live Ticket'), findsOneWidget);
    expect(find.text('Position 4'), findsOneWidget);
    expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);

    backend
      ..callNext(FakeBackend.primaryQueueId)
      ..skip(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(find.text('Position 3'), findsOneWidget);
    expect(find.text('2 people ahead'), findsOneWidget);
    expect(find.text('About 10 minutes'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dawr_bottom_nav')), findsOneWidget);
    expect(find.text('2 people ahead'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Cards with the same number stay apart, in API-23 order', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final (:backend, :repository) = _fakes();
    backend
      ..joinQueue(_customer, 'Nour', FakeBackend.primaryCode)
      ..joinQueue(_customer, 'Nour', FakeBackend.englishOnlyCode);
    await _pumpRepository(tester, RenumberedRepository(repository, 'A-001'));

    expect(find.text('A-001'), findsNWidgets(2));
    final first = tester.getSemantics(find.text('Certificates Window'));
    final second = tester.getSemantics(find.text('Customer Service Desk'));
    expect(first.id, isNot(second.id));
    for (final (node, venue, queue) in [
      (first, 'Engineering Student Affairs Office', 'Certificates Window'),
      (second, 'City Services', 'Customer Service Desk'),
    ]) {
      expect(node, isSemantics(isButton: true, hasTapAction: true));
      expect(node.label.split('\n'), [
        venue,
        queue,
        'A-001',
        'Waiting',
        'No one ahead',
        'Next up',
      ]);
      expect(node.flagsCollection.isLiveRegion, isFalse);
    }
    expect(
      tester.getTopLeft(find.text('Certificates Window')).dy,
      lessThan(tester.getTopLeft(find.text('Customer Service Desk')).dy),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    // Opening a card opens that Ticket, not its namesake.
    await tester.tap(find.text('Customer Service Desk'));
    await tester.pumpAndSettle();
    expect(find.text('Customer Service Desk'), findsOneWidget);
    expect(find.text('Certificates Window'), findsNothing);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A Called card turns coral and names the desk', (tester) async {
    final semantics = tester.ensureSemantics();
    final backend = await _pumpCustomer(tester);
    _joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();

    final card = tester.getSemantics(find.text('Certificates Window'));
    expect(card.label.split('\n'), [
      'Engineering Student Affairs Office',
      'Certificates Window',
      'A-001',
      'Called',
      'It’s your turn. Go to the desk.',
    ]);
    expect(card.flagsCollection.isLiveRegion, isFalse);
    final badge = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.text('Called'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect((badge.decoration as BoxDecoration).color, const Color(0xFFFF385C));

    backend.startServing(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    final serving = tester.getSemantics(find.text('Certificates Window'));
    expect(serving.label.split('\n'), [
      'Engineering Student Affairs Office',
      'Certificates Window',
      'A-001',
      'Serving',
    ]);
    expect(serving.flagsCollection.isLiveRegion, isTrue);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A missed, recalled and missed again Ticket stays on screen', (
    tester,
  ) async {
    final backend = await _pumpCustomer(tester);
    final ticket = _joinBehind(backend, 0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-001'));
    await tester.pumpAndSettle();

    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(find.text('03:00'), findsOneWidget);
    for (var miss = 0; miss < 2; miss++) {
      backend.skip(FakeBackend.primaryQueueId);
      await tester.pumpAndSettle();
      final missed = find.byKey(const Key('missed_ticket'));
      for (final text in [
        'Certificates Window',
        'A-001',
        'Missed',
        'Your turn was missed. Only staff can recall this ticket.',
      ]) {
        expect(
          find.descendant(of: missed, matching: find.text(text)),
          findsOneWidget,
          reason: '$text, miss $miss',
        );
      }
      expect(find.byType(PaperPass), findsNothing);
      expect(find.text('Leave queue'), findsNothing);

      backend.recall(ticket.ticketId);
      await tester.pumpAndSettle();
      expect(missed, findsNothing);
      expect(find.byType(PaperPass), findsOneWidget);
      expect(find.text('It’s your turn. Go to the desk.'), findsOneWidget);
    }
    // A cached miss would hide how the recalled visit really ended.
    backend
      ..startServing(FakeBackend.primaryQueueId)
      ..complete(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('missed_ticket')), findsNothing);
    expect(find.text('Completed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home still reports a Ticket missed while it was covered', (
    tester,
  ) async {
    final backend = await _pumpCustomer(tester);
    _joinBehind(backend, 0);
    final other = backend.joinQueue(
      _customer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-001'));
    await tester.pumpAndSettle();

    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend.skip(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend.callNext(other.queueId);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
    expect(find.text('D-001'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A review sent from the Live Ticket is not asked for again', (
    tester,
  ) async {
    final backend = await _pumpCustomer(tester);
    final ticket = _joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend.startServing(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    backend.complete(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('review_submission_card')), findsOneWidget);

    // As a link to the finished Ticket would, over Home's own review card.
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(appRouterProvider)
        .go(AppRoutes.customerTicket(ticket.ticketId));
    await tester.pumpAndSettle();
    final ended = find.byKey(const Key('ended_ticket'));
    expect(
      find.descendant(of: ended, matching: find.text('Completed')),
      findsOneWidget,
    );

    final stars = find.byKey(const Key('star_rating_4'));
    await tester.ensureVisible(stars);
    await tester.tap(stars);
    await tester.pumpAndSettle();
    final submit = find.text('Submit review');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('review_submitted_confirmation')),
      findsOneWidget,
    );

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    expect(find.byKey(const Key('review_submission_card')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Unknown and foreign Ticket links read the same', (tester) async {
    final semantics = tester.ensureSemantics();
    final (:backend, :repository) = _fakes();
    final theirs = backend.joinQueue('other', 'Mona', FakeBackend.primaryCode);
    backend
      ..callNext(FakeBackend.primaryQueueId)
      ..skip(FakeBackend.primaryQueueId);
    await _pumpRepository(
      tester,
      repository,
      initialLocation: AppRoutes.customerTicket('no such/ticket'),
    );
    final unknown = _screenTexts(tester);
    expect(unknown, [
      'Ticket no longer available',
      'This ticket link has expired or been removed.',
      'Home',
      'History',
      'Live Ticket',
    ]);
    expect(
      tester.getSemantics(find.text('Ticket no longer available')),
      isSemantics(isHeader: true, isLiveRegion: true),
    );

    final router = ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(appRouterProvider);
    router.go(AppRoutes.customerTicket(theirs.ticketId));
    await tester.pumpAndSettle();
    expect(_screenTexts(tester), unknown);

    await tester.tap(find.widgetWithText(DawrSecondaryButton, 'History'));
    await tester.pumpAndSettle();
    expect(find.text('Your past visits will appear here.'), findsOneWidget);
    router.go(AppRoutes.customerTicket(theirs.ticketId));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DawrPrimaryButton, 'Home'));
    await tester.pumpAndSettle();
    expect(find.text('No active tickets'), findsOneWidget);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A link older than the first History page is not searched for', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final backend = FakeBackend(clock: clock);
    addTearDown(backend.close);
    Ticket serveOne() {
      clock.time = clock.time.add(const Duration(minutes: 1));
      final ticket = backend.joinQueue(
        _customer,
        'Nour',
        FakeBackend.primaryCode,
      );
      backend
        ..callNext(FakeBackend.primaryQueueId)
        ..startServing(FakeBackend.primaryQueueId)
        ..complete(FakeBackend.primaryQueueId);
      return ticket;
    }

    // Twenty newer visits push the first one onto the second page.
    final oldest = serveOne();
    for (var visit = 0; visit < 20; visit++) {
      serveOne();
    }
    final repository = SnapshotRepository(
      FakeCustomerTicketRepository(
        backend: backend,
        customerUid: _customer,
        displayLabel: () => 'Nour',
      ),
      tickets: const LiveSnapshot.server([]),
      projection: LiveSnapshot.server(projectionFor(oldest)),
    );
    addTearDown(repository.close);
    await _pumpRepository(
      tester,
      repository,
      initialLocation: AppRoutes.customerTicket(oldest.ticketId),
    );
    expect(find.text('Ticket no longer available'), findsOneWidget);
    expect(repository.historyReads, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Offline keeps the last known Ticket and locks leaving', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final backend = await _pumpCustomer(
      tester,
      connectivity: connectivity,
      // Local, so that the banner's wall time does not depend on the host zone.
      now: DateTime(2026, 12, 20, 12),
    );
    _joinBehind(backend, 3);
    await tester.pumpAndSettle();

    connectivity.online = false;
    await tester.pumpAndSettle();
    // Home
    expect(_bannerText(tester), contains('Last synced at 12:00'));
    for (final text in [
      'Last known: Waiting',
      'Last estimate: about 15 minutes',
      'Frozen until you reconnect',
      'You may have been called since then. Check at the desk.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }

    await tester.tap(find.text('A-004'));
    await tester.pumpAndSettle();
    // The desk moves on while this phone cannot hear it.
    backend
      ..callNext(FakeBackend.primaryQueueId)
      ..skip(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(_bannerText(tester), contains('Last synced at 12:00'));
    for (final text in [
      'Last known: Waiting',
      'Last known position 4',
      '3 people ahead',
      'Last estimate: about 15 minutes',
      'Frozen until you reconnect',
      'You may have been called since then. Check at the desk.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Waiting'), findsNothing);
    expect(find.text('About 15 minutes'), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Leave queue'),
          )
          .onPressed,
      isNull,
    );

    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offline_banner')), findsNothing);
    expect(find.text('Position 3'), findsOneWidget);
    expect(find.text('About 10 minutes'), findsOneWidget);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.textContaining('Last known'), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Leave queue'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (screen, location) in [
    ('Home', null),
    ('the Live Ticket', AppRoutes.customerTicket),
  ]) {
    testWidgets('The sync time outlasts reconnecting and retries on $screen', (
      tester,
    ) async {
      final connectivity = TestConnectivity();
      addTearDown(connectivity.close);
      final (:backend, :repository) = _fakes();
      final ticket = _joinBehind(backend, 0);
      final projection = projectionFor(ticket);
      final snapshots = SnapshotRepository(
        repository,
        tickets: LiveSnapshot.server([ticket]),
        projection: LiveSnapshot.server(projection),
      );
      addTearDown(snapshots.close);
      await _pumpRepository(
        tester,
        snapshots,
        connectivity: connectivity,
        now: DateTime(2026, 12, 20, 12),
        initialLocation: location?.call(ticket.ticketId),
      );
      void expectSyncTime(String when) {
        expect(
          find.byKey(const Key('offline_banner')),
          findsOneWidget,
          reason: when,
        );
        expect(
          _bannerText(tester),
          contains('Last synced at 12:00'),
          reason: when,
        );
        expect(find.text('A-001'), findsOneWidget, reason: when);
      }

      connectivity.online = false;
      await tester.pumpAndSettle();
      expectSyncTime('offline');
      snapshots.projection.fail(const ApiFailure(errorCode: 'internal_error'));
      await tester.pumpAndSettle();
      expectSyncTime('a failure while disconnected');

      // Back online, but the fresh subscriptions only have the cache so far.
      snapshots.tickets.set(
        LiveSnapshot([ticket], isFromCache: true, serverAttempted: false),
      );
      snapshots.projection.set(
        LiveSnapshot(projection, isFromCache: true, serverAttempted: false),
      );
      connectivity.online = true;
      await tester.pumpAndSettle();
      expectSyncTime('reconnecting');

      snapshots.projection.failNextSubscription = true;
      snapshots.projection.disconnect();
      await tester.pump(const Duration(seconds: 1));
      expectSyncTime('after a failed attempt');
      await tester.pump(const Duration(seconds: 2));
      expectSyncTime('after a retry');

      // Whatever goes wrong during an outage is only another failed attempt.
      for (final failure in [
        const ApiFailure(errorCode: 'internal_error'),
        Exception('unexpected'),
      ]) {
        snapshots.projection.fail(failure);
        await tester.pumpAndSettle();
        expectSyncTime('after $failure');
      }
      await tester.pump(const Duration(seconds: 30));
      expectSyncTime('after retrying those');

      snapshots.tickets.set(LiveSnapshot.server([ticket]));
      snapshots.projection.set(LiveSnapshot.server(projection));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsNothing);
      expect(snapshots.joins, 0);
      expect(snapshots.cancels, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final (cache, silent) in [
    ('no value', true),
    ('an empty cache', false),
  ]) {
    testWidgets('Offline with $cache says to connect, not "no tickets"', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final connectivity = TestConnectivity()..online = false;
      addTearDown(connectivity.close);
      final (:backend, :repository) = _fakes();
      final snapshots = SnapshotRepository(
        repository,
        tickets: const LiveSnapshot(
          [],
          isFromCache: true,
          serverAttempted: false,
        ),
        projection: LiveSnapshot.server(projectionFor(_joinBehind(backend, 0))),
        silentTickets: silent,
      );
      addTearDown(snapshots.close);
      await _pumpRepository(tester, snapshots, connectivity: connectivity);
      void expectNothingSaved() {
        expect(find.text('No saved tickets'), findsOneWidget);
        expect(find.text('Connect to check your turn.'), findsOneWidget);
        expect(find.byIcon(Icons.cloud_off_outlined), findsWidgets);
        expect(find.text('No active tickets'), findsNothing);
        // The offline banner already announces the outage.
        expect(
          tester.getSemantics(find.text('No saved tickets')),
          isSemantics(isHeader: true, isLiveRegion: false),
        );
      }

      expectNothingSaved();
      // Joining stays visible but locked.
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Join queue'),
            )
            .onPressed,
        isNull,
      );

      ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
          .read(appRouterProvider)
          .go(AppRoutes.customerTicket('tkt_1'));
      await tester.pumpAndSettle();
      expectNothingSaved();
      expect(find.text('Ticket no longer available'), findsNothing);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('A confirmed empty Home stays empty when it goes offline', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final snapshots = SnapshotRepository(
      repository,
      tickets: const LiveSnapshot.server([]),
      projection: LiveSnapshot.server(projectionFor(_joinBehind(backend, 0))),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(tester, snapshots, connectivity: connectivity);
    // The server stops answering and the read falls back to its cache.
    snapshots.tickets.set(
      const LiveSnapshot([], isFromCache: true, serverAttempted: true),
    );
    await tester.pumpAndSettle();
    connectivity.online = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offline_banner')), findsOneWidget);
    expect(find.text('No active tickets'), findsOneWidget);
    expect(find.text('No saved tickets'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A link not found offline is checked again on reconnecting', (
    tester,
  ) async {
    final connectivity = TestConnectivity()..online = false;
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final snapshots = SnapshotRepository(
      repository,
      tickets: const LiveSnapshot.server([]),
      projection: LiveSnapshot.server(projectionFor(_joinBehind(backend, 0))),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      connectivity: connectivity,
      initialLocation: AppRoutes.customerTicket('unknown'),
    );
    expect(find.text('No saved tickets'), findsOneWidget);
    expect(snapshots.historyReads, 1);

    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.text('Ticket no longer available'), findsOneWidget);
    expect(snapshots.historyReads, 2);

    // Confirmed online, so it stays true through another outage.
    connectivity.online = false;
    await tester.pumpAndSettle();
    expect(find.text('Ticket no longer available'), findsOneWidget);
    expect(find.text('No saved tickets'), findsNothing);
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(snapshots.historyReads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Failed reads stay on the Live Ticket until retried', (
    tester,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    const denied = 'This action is unavailable for your account type.';
    for (final read in [snapshots.tickets, snapshots.projection]) {
      read.fail(const ApiFailure(errorCode: 'forbidden_role'));
      await tester.pumpAndSettle();
      expect(find.text(denied), findsOneWidget);
      expect(find.text('A-001'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text(denied), findsNothing);
      expect(find.byType(PaperPass), findsOneWidget);
    }

    // The Ticket ends and History cannot be read.
    snapshots.historyFailure = const ApiFailure(
      errorCode: 'service_unavailable',
    );
    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The service is temporarily unavailable'),
      findsOneWidget,
    );
    expect(find.text('Ticket no longer available'), findsNothing);
    snapshots.historyFailure = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Ticket no longer available'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A History read that failed offline runs again on reconnecting', (
    tester,
  ) async {
    final connectivity = TestConnectivity()..online = false;
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final snapshots = SnapshotRepository(
      repository,
      tickets: const LiveSnapshot.server([]),
      projection: LiveSnapshot.server(projectionFor(_joinBehind(backend, 0))),
    )..historyFailure = const ApiFailure(errorCode: 'service_unavailable');
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      connectivity: connectivity,
      initialLocation: AppRoutes.customerTicket('unknown'),
    );
    expect(find.text('No saved tickets'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    snapshots.historyFailure = null;
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.text('Ticket no longer available'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (screen, read, location) in [
    ('Home', 'active Tickets', false),
    ('Home', 'projection', false),
    ('Home', 'History', false),
    ('Live Ticket', 'active Tickets', true),
    ('Live Ticket', 'projection', true),
    ('Live Ticket', 'History', true),
  ]) {
    testWidgets(
      'An expired session on the $read read shows Sign in ($screen)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final (:backend, :repository) = _fakes();
        final ticket = _joinBehind(backend, 0);
        final snapshots = SnapshotRepository(
          repository,
          tickets: LiveSnapshot.server([ticket]),
          projection: LiveSnapshot.server(projectionFor(ticket)),
        );
        addTearDown(snapshots.close);
        await _pumpRepository(
          tester,
          snapshots,
          initialLocation: location
              ? AppRoutes.customerTicket(ticket.ticketId)
              : null,
        );
        const expired = ApiFailure(errorCode: 'unauthenticated');
        switch (read) {
          case 'active Tickets':
            snapshots.tickets.fail(expired);
          case 'projection':
            snapshots.projection.fail(expired);
          case _:
            // Home looks up only a Ticket that left after its call.
            snapshots.historyFailure = expired;
            snapshots.tickets.set(
              LiveSnapshot.server([
                ticket.copyWith(status: TicketStatus.called),
              ]),
            );
            await tester.pumpAndSettle();
            snapshots.tickets.set(const LiveSnapshot.server([]));
        }
        await tester.pumpAndSettle();

        expect(
          tester.getSemantics(find.text('Session expired')),
          isSemantics(isHeader: true, isLiveRegion: true),
        );
        expect(find.text('Sign in to see your tickets.'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);
        expect(find.text('A-001'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.widgetWithText(DawrPrimaryButton, 'Sign in'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
        semantics.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('Sign in stays locked while pending and reports a failure', (
    tester,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    final clock = FixedClock(DateTime.utc(2026));
    final signOut = Completer<void>();
    final auth = _SlowSignOut(customerAuth(clock), signOut.future);
    await pumpDawrApp(
      tester,
      clock: clock,
      authRepository: auth,
      customerRepository: snapshots,
    );
    snapshots.tickets.fail(const ApiFailure(errorCode: 'unauthenticated'));
    await tester.pumpAndSettle();

    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.tap(signIn);
    await tester.pump();
    expect(tester.widget<FilledButton>(signIn).onPressed, isNull);
    signOut.completeError(const ApiFailure(errorCode: 'service_unavailable'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('temporarily unavailable'),
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(signIn).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The estimate can be explained from what is known now', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final backend = await _pumpCustomer(tester);
    _joinBehind(backend, 3);
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-004'));
    await tester.pumpAndSettle();

    final toggle = find.text('How this is estimated');
    await tester.ensureVisible(toggle);
    expect(
      tester.getSemantics(toggle),
      isSemantics(
        isButton: true,
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
      ),
    );
    expect(find.text('No one at the desk'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(toggle), isSemantics(isExpanded: true));
    for (final text in [
      '3 people waiting ahead',
      'No one at the desk',
      'About 5 minutes per person on average now, rounded up.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    // It follows the Queue while it stays open.
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(find.text('2 people waiting ahead'), findsOneWidget);
    expect(find.text('1 person at the desk'), findsOneWidget);

    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('1 person at the desk'), findsNothing);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Next up, paused and draining each say what to do', (
    tester,
  ) async {
    final backend = await _pumpCustomer(tester);
    _joinBehind(backend, 0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-001'));
    await tester.pumpAndSettle();
    const wait = 'Wait for your call before going to the desk.';
    const safe = 'Your place is safe. No new tickets are being issued.';
    expect(find.text('Next up'), findsOneWidget);
    expect(find.text(wait), findsOneWidget);
    expect(find.text(safe), findsNothing);
    expect(find.text('How this is estimated'), findsNothing);

    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.paused);
    await tester.pumpAndSettle();
    expect(find.text('Paused — wait time on hold'), findsOneWidget);
    expect(find.text('Your place is saved'), findsOneWidget);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.text(wait), findsNothing);
    expect(find.text('How this is estimated'), findsNothing);

    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.open);
    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.draining);
    await tester.pumpAndSettle();
    expect(find.text('Draining'), findsOneWidget);
    expect(find.text(safe), findsOneWidget);
    expect(find.text(wait), findsOneWidget);

    // Draining is about the Queue: a called Ticket just goes to the desk.
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(find.text(safe), findsNothing);
    expect(find.text(wait), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (screen, opens) in [('Home', false), ('the Live Ticket', true)]) {
    testWidgets('Each status change is announced once on $screen', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final backend = await _pumpCustomer(tester);
      final ticket = _joinBehind(backend, 0);
      await tester.pumpAndSettle();
      if (opens) {
        await tester.tap(find.text('A-001'));
        await tester.pumpAndSettle();
      }
      const queue = FakeBackend.primaryQueueId;
      // The words to listen for and how many live regions should say them.
      for (final (change, apply, words, times) in [
        (
          'pause',
          () => backend.setQueueStatus(queue, QueueStatus.paused),
          'paused',
          1,
        ),
        // Only the Live Ticket's ribbon speaks a resumption: Home's cards have
        // no ribbon and there is no alert for it.
        (
          'resume',
          () => backend.setQueueStatus(queue, QueueStatus.open),
          r'\bopen\b',
          opens ? 1 : 0,
        ),
        ('call', () => backend.callNext(queue), 'your turn|called', 1),
        ('miss', () => backend.skip(queue), 'missed', 1),
        ('recall', () => backend.recall(ticket.ticketId), 'turn|called', 1),
        ('start serving', () => backend.startServing(queue), 'serving', 1),
        // A covered or departed card has nothing to say about a completion.
        ('complete', () => backend.complete(queue), 'completed', opens ? 1 : 0),
      ]) {
        apply();
        await tester.pumpAndSettle();
        final heard = [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            if (node.label.contains(RegExp(words, caseSensitive: false)))
              node.label,
        ];
        expect(heard, hasLength(times), reason: '$change: $heard');
      }
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('A closure and a voluntary leave end on the Live Ticket', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final backend = await _pumpCustomer(tester);
    _joinBehind(backend, 0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-001'));
    await tester.pumpAndSettle();
    SemanticsNode badge() => tester.getSemantics(
      find.descendant(
        of: find.byKey(const Key('ended_ticket')),
        matching: find.text('Canceled'),
      ),
    );

    final leave = find.text('Leave queue');
    await tester.ensureVisible(leave);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    await tester.tap(leave.last);
    await tester.pumpAndSettle();
    expect(badge().flagsCollection.isLiveRegion, isTrue);

    // The closure has its own alert, so the badge stays quiet.
    final other = backend.joinQueue(
      _customer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(appRouterProvider)
        .go(AppRoutes.customerTicket(other.ticketId));
    await tester.pumpAndSettle();
    backend.setQueueStatus(other.queueId, QueueStatus.closed);
    await tester.pumpAndSettle();
    expect(badge().flagsCollection.isLiveRegion, isFalse);
    expect(
      find.textContaining('closed and canceled your ticket'),
      findsOneWidget,
    );
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  eachVariant('Home cards name each Ticket in full', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    for (var guest = 0; guest < 3; guest++) {
      backend.joinQueue('guest_$guest', 'Guest', FakeBackend.longNameCode);
    }
    for (final code in [
      FakeBackend.longNameCode,
      FakeBackend.arabicOnlyCode,
      FakeBackend.englishOnlyCode,
    ]) {
      backend.joinQueue(variantCustomer, 'Nour', code);
    }
    await tester.pumpAndSettle();
    backend.callNext('que_clinic');
    await tester.pumpAndSettle();

    for (final text in [
      ...look.pick(
        en: [
          'Central Office for Student Affairs, International Programs and Institutes',
          'Enrollment, Course Registration and Student Records',
          'Waiting',
          '3 people ahead',
          'About 15 minutes',
          'Called',
          'It’s your turn. Go to the desk.',
          'No one ahead',
          'Next up',
        ],
        ar: [
          'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
          'شباك القيد وتسجيل المقررات وإصدار الإفادات للطلاب',
          'في الانتظار',
          'أمامك ٣ أشخاص',
          'حوالي ١٥ دقيقة',
          'تم النداء',
          'حان دورك. توجّه إلى الشباك.',
          'لا أحد أمامك',
          'دورك قريب',
        ],
      ),
      // Names in one language only are shown in both.
      'عيادة النيل',
      'شباك الاستقبال',
      'City Services',
      'Customer Service Desk',
      'B-004',
      'C-001',
      'D-001',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    await _expectAccessible(tester, look, find.text('B-004'));
  });

  eachVariant('The Live Ticket explains a waiting place', (tester, look) async {
    final backend = await look.pump(tester, user: 'customer');
    _joinBehind(backend, 3, uid: variantCustomer);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text('A-004'));
    await scrollAndTap(
      tester,
      find.text(
        look.pick(en: 'How this is estimated', ar: 'كيف حُسب التقدير؟'),
      ),
    );
    for (final text in [
      'A-004',
      ...look.pick(
        en: [
          'Live Ticket',
          'Position 4',
          '3 people ahead',
          'About 15 minutes',
          '3 people waiting ahead',
          'No one at the desk',
          'About 5 minutes per person on average now, rounded up.',
          'Leave queue',
        ],
        ar: [
          'تذكرتي',
          'ترتيبك ٤',
          'أمامك ٣ أشخاص',
          'حوالي ١٥ دقيقة',
          '٣ أشخاص ينتظرون قبلك',
          'لا أحد عند الشباك',
          'حوالي ٥ دقائق للشخص في المتوسط حاليًا، مع التقريب للأعلى.',
          'مغادرة الطابور',
        ],
      ),
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await _expectAccessible(tester, look, find.text('A-004'));
  });

  eachVariant('The Live Ticket words next up, paused and draining', (
    tester,
    look,
  ) async {
    final backend = await look.pump(tester, user: 'customer');
    _joinBehind(backend, 0, uid: variantCustomer);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text('A-001'));
    for (final (status, texts) in [
      (
        QueueStatus.open,
        look.pick(
          en: ['Next up', 'Wait for your call before going to the desk.'],
          ar: ['دورك قريب', 'انتظر النداء قبل التوجّه إلى الشباك.'],
        ),
      ),
      (
        QueueStatus.paused,
        look.pick(
          en: ['Paused — wait time on hold', 'Your place is saved'],
          ar: ['التقدير معلّق حتى استئناف الخدمة', 'مكانك محفوظ'],
        ),
      ),
      (QueueStatus.open, <String>[]),
      (
        QueueStatus.draining,
        look.pick(
          en: ['Your place is safe. No new tickets are being issued.'],
          ar: ['مكانك محفوظ، ولا تصدر تذاكر جديدة.'],
        ),
      ),
    ]) {
      backend.setQueueStatus(FakeBackend.primaryQueueId, status);
      await tester.pumpAndSettle();
      for (final text in texts) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await _expectAccessible(tester, look, find.text('A-001'));
    }
  });

  eachVariant('The Live Ticket marks what it last knew', (tester, look) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final backend = await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
    );
    _joinBehind(backend, 3, uid: variantCustomer);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text('A-004'));
    connectivity.online = false;
    await tester.pumpAndSettle();
    for (final text in look.pick(
      en: [
        'Last known: Waiting',
        'Last known position 4',
        'Last estimate: about 15 minutes',
        'Frozen until you reconnect',
        'You may have been called since then. Check at the desk.',
      ],
      ar: [
        'آخر حالة معروفة: في الانتظار',
        'آخر ترتيب معروف ٤',
        'آخر تقدير: حوالي ١٥ دقيقة',
        'متوقف حتى عودة الاتصال',
        'ربما نودي عليك بعد ذلك. تحقّق عند الشباك.',
      ],
    )) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await _expectAccessible(tester, look, find.text('A-004'));
  });

  eachVariant('An unavailable link offers the ways out', (tester, look) async {
    await look.pump(
      tester,
      user: 'customer',
      initialLocation: AppRoutes.customerTicket('unknown'),
    );
    for (final text in look.pick(
      en: [
        'Ticket no longer available',
        'This ticket link has expired or been removed.',
        'Home',
        'History',
      ],
      ar: [
        'التذكرة لم تعد متاحة',
        'انتهت صلاحية رابط التذكرة أو تمت إزالته.',
        'الرئيسية',
        'السجل',
      ],
    )) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await _expectAccessible(tester, look, find.byType(BackButton));
  });

  eachVariant('Nothing saved asks to connect', (tester, look) async {
    final connectivity = TestConnectivity()..online = false;
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final snapshots = SnapshotRepository(
      repository,
      tickets: const LiveSnapshot.server([]),
      projection: LiveSnapshot.server(projectionFor(_joinBehind(backend, 0))),
      silentTickets: true,
    );
    addTearDown(snapshots.close);
    await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
      customerRepository: snapshots,
      initialLocation: AppRoutes.customerTicket('tkt_1'),
    );
    for (final text in look.pick(
      en: ['No saved tickets', 'Connect to check your turn.'],
      ar: ['لا توجد تذاكر محفوظة', 'اتصل بالإنترنت للتحقق من دورك.'],
    )) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await _expectAccessible(tester, look, find.byType(BackButton));
  });

  eachVariant('An expired session asks to sign in', (tester, look) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await look.pump(tester, user: 'customer', customerRepository: snapshots);
    snapshots.tickets.fail(const ApiFailure(errorCode: 'unauthenticated'));
    await tester.pumpAndSettle();
    for (final text in look.pick(
      en: ['Session expired', 'Sign in to see your tickets.', 'Sign in'],
      ar: ['انتهت الجلسة', 'سجّل الدخول لعرض تذاكرك.', 'تسجيل الدخول'],
    )) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await _expectAccessible(
      tester,
      look,
      find.text(look.pick(en: 'Session expired', ar: 'انتهت الجلسة')),
    );
  });

  testWidgets('A card shows no numbers while the reads disagree', (
    tester,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    // The projection has not caught up with the join yet.
    final behind = projectionFor(ticket.copyWith(status: TicketStatus.called));
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(behind),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(tester, snapshots);
    for (final text in ['Certificates Window', 'A-001', 'Waiting']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('ahead'), findsNothing);
    expect(find.text('Next up'), findsNothing);

    snapshots.projection.set(LiveSnapshot.server(projectionFor(ticket)));
    await tester.pumpAndSettle();
    expect(find.text('3 people ahead'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The Live Ticket says it is checking until both reads answer', (
    tester,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final history = Completer<void>();
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      // The projection has not caught up with the join yet.
      projection: LiveSnapshot.server(
        projectionFor(ticket.copyWith(status: TicketStatus.called)),
      ),
      historyGate: history.future,
    );
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    const checking = 'Checking ticket and queue…';
    // The pass stays while its place in the Queue is being checked.
    expect(find.text(checking), findsOneWidget);
    expect(find.text('A-001'), findsOneWidget);

    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pump();
    await tester.pump();
    expect(find.text(checking), findsOneWidget);
    history.complete();
    await tester.pumpAndSettle();
    expect(find.text(checking), findsNothing);
    expect(find.text('Ticket no longer available'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A call for another Ticket is heard on the open one', (
    tester,
  ) async {
    final backend = await _pumpCustomer(tester);
    _joinBehind(backend, 3);
    final other = backend.joinQueue(
      _customer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-004'));
    await tester.pumpAndSettle();

    backend.callNext(other.queueId);
    await tester.pumpAndSettle();
    expect(find.textContaining('Go to Customer Service Desk'), findsOneWidget);
    expect(find.text('Position 4'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An auto-closed visit reads as Completed, with no review', (
    tester,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final closed = ticket.copyWith(
      status: TicketStatus.completedAutoClosed,
      completedAt: DateTime.utc(2026),
      finalizedAt: DateTime.utc(2026),
    );
    final snapshots =
        SnapshotRepository(
            repository,
            tickets: const LiveSnapshot.server([]),
            projection: LiveSnapshot.server(projectionFor(ticket)),
          )
          ..history = TicketHistoryPage(
            items: [closed],
            hasMore: false,
            nextCursor: null,
          );
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byKey(const Key('review_submission_card')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A denied Queue read offers a retry in place of its card', (
    tester,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(tester, snapshots);
    const denied = 'This action is unavailable for your account type.';
    snapshots.projection.fail(const ApiFailure(errorCode: 'forbidden_role'));
    await tester.pumpAndSettle();
    expect(find.text(denied), findsOneWidget);
    expect(find.text('A-001'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text(denied), findsNothing);
    expect(find.text('A-001'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (screen, opens) in [('Home', false), ('the Live Ticket', true)]) {
    testWidgets('A Missed ending is read again after an outage on $screen', (
      tester,
    ) async {
      final connectivity = TestConnectivity();
      addTearDown(connectivity.close);
      final (:backend, :repository) = _fakes();
      final ticket = _joinBehind(backend, 0);
      final snapshots = SnapshotRepository(
        repository,
        tickets: const LiveSnapshot.server([]),
        projection: LiveSnapshot.server(projectionFor(ticket)),
        delegateTickets: true,
      );
      addTearDown(snapshots.close);
      await _pumpRepository(
        tester,
        snapshots,
        connectivity: connectivity,
        initialLocation: opens
            ? AppRoutes.customerTicket(ticket.ticketId)
            : null,
      );
      const queue = FakeBackend.primaryQueueId;
      backend.callNext(queue);
      await tester.pumpAndSettle();
      backend.skip(queue);
      await tester.pumpAndSettle();
      final missed = find.byKey(const Key('missed_ticket'));
      final review = find.byKey(const Key('review_submission_card'));
      expect(missed, findsOneWidget);

      connectivity.online = false;
      await tester.pumpAndSettle();
      backend
        ..recall(ticket.ticketId)
        ..startServing(queue)
        ..complete(queue);
      final history = Completer<void>();
      snapshots.historyGate = history.future;
      connectivity.online = true;
      await tester.pumpAndSettle();
      // The old answer stays while the new one is on its way.
      expect(missed, findsOneWidget);
      expect(find.byType(TicketSkeleton), findsNothing);

      history.complete();
      await tester.pumpAndSettle();
      expect(missed, findsNothing);
      expect(find.text('Missed'), findsNothing);
      expect(review, findsOneWidget);
      if (opens) expect(find.text('Completed'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('A covered Home re-reads a Missed ending after an outage', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final backend = await _pumpCustomer(tester, connectivity: connectivity);
    final ticket = _joinBehind(backend, 0);
    final other = backend.joinQueue(
      _customer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await tester.pumpAndSettle();
    const queue = FakeBackend.primaryQueueId;
    backend.callNext(queue);
    await tester.pumpAndSettle();
    backend.skip(queue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
    await scrollAndTap(tester, find.text(other.ticketNumber));

    connectivity.online = false;
    await tester.pumpAndSettle();
    backend
      ..recall(ticket.ticketId)
      ..startServing(queue)
      ..complete(queue);
    connectivity.online = true;
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('missed_ticket')), findsNothing);
    expect(find.byKey(const Key('review_submission_card')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A known Ticket keeps its pass while its Queue is unread', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
      silentProjection: true,
    );
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      connectivity: connectivity,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    connectivity.online = false;
    await tester.pumpAndSettle();
    for (final text in [
      'A-001',
      'Certificates Window',
      'Engineering Student Affairs Office',
      'Last known: Waiting',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('No saved tickets'), findsNothing);
    expect(find.textContaining('position'), findsNothing);
    expect(find.textContaining('ahead'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An ending still being looked up reads as checking', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final other = backend.joinQueue(
      _customer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket, other]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      connectivity: connectivity,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    connectivity.online = false;
    await tester.pumpAndSettle();

    // It ends during the outage. On reconnecting the active list arrives
    // first, so the app still counts itself offline.
    final history = Completer<void>();
    snapshots
      ..historyGate = history.future
      ..tickets.set(LiveSnapshot.server([other]))
      ..projection.set(
        LiveSnapshot(
          projectionFor(ticket),
          isFromCache: true,
          serverAttempted: false,
        ),
      );
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offline_banner')), findsOneWidget);
    expect(find.text('Checking ticket and queue…'), findsOneWidget);
    expect(find.text('No saved tickets'), findsNothing);
    history.complete();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A Queue read that drops the Ticket keeps its number', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(
      tester,
      snapshots,
      connectivity: connectivity,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    const checking = 'Checking ticket and queue…';
    // Out of order: the projection says called before the Ticket does.
    snapshots.projection.set(
      LiveSnapshot.server(
        projectionFor(ticket.copyWith(status: TicketStatus.called)),
      ),
    );
    await tester.pumpAndSettle();
    for (final text in ['A-001', 'Certificates Window', 'Waiting', checking]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('ahead'), findsNothing);

    connectivity.online = false;
    await tester.pumpAndSettle();
    for (final text in [
      'A-001',
      'Certificates Window',
      'Last known: Waiting',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text(checking), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A recall that Home did not see replaces its Missed notice', (
    tester,
  ) async {
    final backend = await _pumpCustomer(tester);
    final ticket = _joinBehind(backend, 0);
    final other = backend.joinQueue(
      _customer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await tester.pumpAndSettle();
    const queue = FakeBackend.primaryQueueId;
    backend.callNext(queue);
    await tester.pumpAndSettle();
    backend.skip(queue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
    await scrollAndTap(tester, find.text(other.ticketNumber));

    for (final apply in [
      () => backend.recall(ticket.ticketId),
      () => backend.startServing(queue),
      () => backend.complete(queue),
    ]) {
      apply();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('missed_ticket')), findsNothing);
    expect(find.byKey(const Key('review_submission_card')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (language, asOf, average, now, how) in [
    (
      'en',
      'As of the last sync:',
      'About 5 minutes per person on average, rounded up.',
      'now,',
      'How this is estimated',
    ),
    (
      'ar',
      'حسب آخر مزامنة:',
      'حوالي ٥ دقائق للشخص في المتوسط، مع التقريب للأعلى.',
      'حاليًا',
      'كيف حُسب التقدير؟',
    ),
  ]) {
    testWidgets(
      'Offline, the estimate is explained as of the sync ($language)',
      (tester) async {
        final connectivity = TestConnectivity();
        addTearDown(connectivity.close);
        final backend = await Look(
          language,
          Brightness.light,
          1,
        ).pump(tester, user: 'customer', connectivity: connectivity);
        _joinBehind(backend, 3, uid: variantCustomer);
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('A-004'));
        await scrollAndTap(tester, find.text(how));
        expect(find.text(asOf), findsNothing);
        expect(find.textContaining(now), findsOneWidget);

        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(find.text(asOf), findsOneWidget);
        expect(find.text(average), findsOneWidget);
        expect(find.textContaining(now), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('A refusal while reconnecting still drops the Queue read', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(tester, snapshots, connectivity: connectivity);
    connectivity.online = false;
    await tester.pumpAndSettle();
    snapshots.projection.set(
      LiveSnapshot(
        projectionFor(ticket),
        isFromCache: true,
        serverAttempted: false,
      ),
    );
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.text('A-001'), findsOneWidget);

    snapshots.projection.fail(const ApiFailure(errorCode: 'forbidden_role'));
    await tester.pumpAndSettle();
    expect(
      find.text('This action is unavailable for your account type.'),
      findsOneWidget,
    );
    expect(find.text('A-001'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Sign in waits for a connection', (tester) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(snapshots.close);
    await _pumpRepository(tester, snapshots, connectivity: connectivity);
    const expired = ApiFailure(errorCode: 'unauthenticated');
    snapshots.tickets
      ..subscriptionFailure = expired
      ..fail(expired);
    await tester.pumpAndSettle();
    final signIn = find.widgetWithText(FilledButton, 'Sign in');

    connectivity.online = false;
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(signIn).onPressed, isNull);
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('Session expired'), findsOneWidget);

    connectivity.online = true;
    await tester.pumpAndSettle();
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  eachVariant('Offline Home cards mark what they last knew', (
    tester,
    look,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    final backend = await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
    );
    _joinBehind(backend, 3, uid: variantCustomer);
    final called = backend.joinQueue(
      variantCustomer,
      'Nour',
      FakeBackend.englishOnlyCode,
    );
    await tester.pumpAndSettle();
    backend.callNext(called.queueId);
    await tester.pumpAndSettle();
    connectivity.online = false;
    await tester.pumpAndSettle();
    for (final text in look.pick(
      en: [
        'Last known: Waiting',
        'Last known: Called',
        'Last estimate: about 15 minutes',
        'Frozen until you reconnect',
        'You may have been called since then. Check at the desk.',
      ],
      ar: [
        'آخر حالة معروفة: في الانتظار',
        'آخر حالة معروفة: تم النداء',
        'آخر تقدير: حوالي ١٥ دقيقة',
        'متوقف حتى عودة الاتصال',
        'ربما نودي عليك بعد ذلك. تحقّق عند الشباك.',
      ],
    )) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await _expectAccessible(tester, look, find.text('A-004'));
  });

  eachVariant('The Live Ticket shows how a Ticket ended', (tester, look) async {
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
            'Your turn was missed. Only staff can recall this ticket.',
          ],
          ar: [
            'فاتك الدور',
            'فاتك دورك. يمكن للموظف فقط إعادة النداء على التذكرة.',
          ],
        ),
      ),
      (
        FakeBackend.englishOnlyCode,
        (Ticket ticket) => backend
          ..callNext(ticket.queueId)
          ..startServing(ticket.queueId)
          ..complete(ticket.queueId),
        look.pick(
          en: ['Completed', 'Rate your service', 'Submit review'],
          ar: ['مكتملة', 'قيّم الخدمة', 'إرسال التقييم'],
        ),
      ),
      (
        FakeBackend.arabicOnlyCode,
        (Ticket ticket) =>
            backend..setQueueStatus(ticket.queueId, QueueStatus.closed),
        [look.pick(en: 'Canceled', ar: 'ملغاة')],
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
      await _expectAccessible(tester, look, find.text(ticket.ticketNumber));
    }
  });

  eachVariant('The Live Ticket says what it is checking or could not read', (
    tester,
    look,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = _joinBehind(backend, 0);
    final history = Completer<void>();
    final snapshots = SnapshotRepository(
      repository,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
      silentProjection: true,
      historyGate: history.future,
    );
    addTearDown(snapshots.close);
    await look.pump(
      tester,
      user: 'customer',
      customerRepository: snapshots,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    final checking = look.pick(
      en: 'Checking ticket and queue…',
      ar: 'جارٍ التحقق من التذكرة والطابور…',
    );
    // In the pass while its Queue is unread.
    expect(find.text(checking), findsOneWidget);
    await _expectAccessible(tester, look, find.text('A-001'));

    // On its own while History says how the Ticket ended.
    snapshots.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    expect(find.byType(TicketSkeleton), findsOneWidget);
    expect(find.text(checking), findsOneWidget);
    await _expectAccessible(tester, look, find.text(checking));

    snapshots.tickets.fail(const ApiFailure(errorCode: 'forbidden_role'));
    await tester.pumpAndSettle();
    final retry = find.text(look.pick(en: 'Try again', ar: 'حاول مرة أخرى'));
    expect(retry, findsOneWidget);
    expect(
      find.text(
        look.pick(
          en: 'This action is unavailable for your account type.',
          ar: 'هذا الإجراء غير متاح لنوع حسابك.',
        ),
      ),
      findsOneWidget,
    );
    await _expectAccessible(tester, look, retry);
    history.complete();
  });

  testWidgets('A Ticket link opens once the session has loaded', (
    tester,
  ) async {
    final (:backend, :repository) = _fakes();
    final ticket = backend.joinQueue(
      _customer,
      'Nour',
      FakeBackend.primaryCode,
    );
    await _pumpRepository(
      tester,
      repository,
      initialLocation: AppRoutes.customerTicket(ticket.ticketId),
    );
    expect(find.byType(PaperPass), findsOneWidget);
    expect(find.text('A-001'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A Ticket link lands a Staff member on the desk', (tester) async {
    final semantics = tester.ensureSemantics();
    final clock = FixedClock(DateTime.utc(2026));
    final auth = FakeAuthRepository(
      clock: clock,
      initialUser: AuthUser(uid: 'staff_1', lastAuthAt: clock.now()),
      initialProfile: UserAccount(
        uid: 'staff_1',
        role: AccountRole.serviceProvider,
        displayName: 'Mona',
        language: 'en',
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
        hasFcmToken: false,
        createdAt: clock.now(),
        updatedAt: clock.now(),
      ),
    );
    addTearDown(auth.dispose);
    await pumpDawrApp(
      tester,
      clock: clock,
      authRepository: auth,
      initialLocation: AppRoutes.customerTicket('tkt_1'),
    );
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
    expect(find.byKey(const Key('live_ticket_screen')), findsNothing);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

const _customer = 'c1';

/// Every text on the Live Ticket, top to bottom.
List<String> _screenTexts(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(
      of: find.byKey(const Key('live_ticket_screen')),
      matching: find.byType(Text),
    ),
  ))
    text.data!,
];

({FakeBackend backend, FakeCustomerTicketRepository repository}) _fakes() {
  final backend = FakeBackend(clock: FixedClock(DateTime.utc(2026)));
  addTearDown(backend.close);
  return (
    backend: backend,
    repository: FakeCustomerTicketRepository(
      backend: backend,
      customerUid: _customer,
      displayLabel: () => 'Nour',
    ),
  );
}

/// Pumps the app signed in as the demo Customer over [repository].
Future<void> _pumpRepository(
  WidgetTester tester,
  CustomerTicketRepository repository, {
  String? initialLocation,
  ConnectivitySource? connectivity,
  DateTime? now,
}) async {
  final clock = FixedClock(now ?? DateTime.utc(2026));
  final auth = customerAuth(clock);
  addTearDown(auth.dispose);
  await pumpDawrApp(
    tester,
    clock: clock,
    authRepository: auth,
    customerRepository: repository,
    initialLocation: initialLocation,
    connectivity: connectivity,
  );
}

String _bannerText(WidgetTester tester) => tester
    .widget<StatusBanner>(
      find.descendant(
        of: find.byKey(const Key('offline_banner')),
        matching: find.byType(StatusBanner),
        matchRoot: true,
      ),
    )
    .message;

/// Signs in the demo Customer and returns the app's own fake.
Future<FakeBackend> _pumpCustomer(
  WidgetTester tester, {
  ConnectivitySource? connectivity,
  DateTime? now,
}) async {
  final clock = FixedClock(now ?? DateTime.utc(2026));
  final auth = customerAuth(clock);
  addTearDown(auth.dispose);
  await pumpDawrApp(
    tester,
    clock: clock,
    authRepository: auth,
    connectivity: connectivity,
  );
  return ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
      .read(fakeBackendProvider);
}

/// What every new screen owes: the locale's direction, labeled 48 dp targets,
/// no overflow and a settled frame under reduced motion.
Future<void> _expectAccessible(
  WidgetTester tester,
  Look look,
  Finder anchor,
) async {
  await tester.pumpAndSettle();
  expect(tester.binding.transientCallbackCount, 0);
  expect(
    Directionality.of(tester.element(anchor)),
    look.pick(en: TextDirection.ltr, ar: TextDirection.rtl),
  );
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  expect(tester.takeException(), isNull);
}

/// Joins [uid] behind [guests] other visitors.
Ticket _joinBehind(FakeBackend backend, int guests, {String uid = _customer}) {
  for (var guest = 0; guest < guests; guest++) {
    backend.joinQueue('guest_$guest', 'Guest', FakeBackend.primaryCode);
  }
  return backend.joinQueue(uid, 'Nour', FakeBackend.primaryCode);
}

/// A signed-in Customer whose sign-out waits for [outcome].
final class _SlowSignOut implements AuthRepository {
  _SlowSignOut(this._delegate, this.outcome);

  final AuthRepository _delegate;
  final Future<void> outcome;

  @override
  Future<void> signOut() => outcome;

  @override
  AuthUser? get currentUser => _delegate.currentUser;

  @override
  Stream<AuthUser?> watchAuthState() => _delegate.watchAuthState();

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      _delegate.watchUserProfile(uid);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
