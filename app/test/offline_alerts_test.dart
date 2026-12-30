import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/snapshot_repository.dart';

void main() {
  setUpAll(loadDawrFonts);

  testWidgets('Offline account and role actions do not run on reconnect', (
    tester,
  ) async {
    final connectivity = TestConnectivity()..online = false;
    final auth = FakeAuthRepository();
    addTearDown(connectivity.close);
    addTearDown(auth.dispose);
    final semantics = tester.ensureSemantics();
    await pumpDawrApp(tester, connectivity: connectivity, authRepository: auth);
    final welcome = find.byKey(const Key('dawr_welcome_screen'));
    final messages = AppLocalizations.of(tester.element(welcome))!;
    final google = find.text(
      messages.continueWithGoogle(
        const PaperPassFormat('en').identifier('Google'),
      ),
    );
    await tester.ensureVisible(google);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(google)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    await tester.tap(google);
    expect(auth.currentUser, isNull);

    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(auth.currentUser, isNull);
    await tester.tap(google);
    await tester.pumpAndSettle();
    final uid = auth.currentUser!.uid;
    await tester.tap(find.text(messages.roleCustomerLabel));
    connectivity.online = false;
    await tester.pumpAndSettle();
    for (final label in [messages.resumeAction, messages.signOutAction]) {
      final control = find.text(label);
      await tester.ensureVisible(control);
      await tester.pump();
      expect(
        tester.getSemantics(control).flagsCollection.isEnabled,
        Tristate.isFalse,
      );
      await tester.tap(control);
    }
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(auth.currentUser!.uid, uid);
    expect(find.byKey(const Key('dawr_role_selection')), findsOneWidget);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An open Arabic Leave confirmation cannot run while offline', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final auth = customerAuth(clock);
    final connectivity = TestConnectivity();
    final backend = FakeBackend(clock: clock);
    final fake = FakeCustomerTicketRepository(
      backend: backend,
      customerUid: 'c1',
      displayLabel: () => 'Nour',
    );
    final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
    final cancellation = Completer<void>();
    final repository = SnapshotRepository(
      fake,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
      cancelGate: cancellation.future,
    );
    addTearDown(auth.dispose);
    addTearDown(connectivity.close);
    addTearDown(backend.close);
    addTearDown(repository.close);
    final semantics = tester.ensureSemantics();
    await pumpDawrApp(
      tester,
      clock: clock,
      connectivity: connectivity,
      authRepository: auth,
      customerRepository: repository,
      locales: const [Locale('ar')],
      textScale: 2,
    );
    final messages = AppLocalizations.of(
      tester.element(find.byType(CustomerTickets)),
    )!;
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    final leave = find.text(messages.ticketLeave);
    await tester.ensureVisible(leave);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    expect(find.textContaining('٥ دقائق'), findsOneWidget);
    expect(find.text(messages.ticketStay), findsOneWidget);
    connectivity.online = false;
    await tester.pumpAndSettle();
    final confirm = leave.last;
    await tester.ensureVisible(confirm);
    await tester.pump();
    expect(
      tester.getSemantics(confirm).flagsCollection.isEnabled,
      Tristate.isFalse,
    );
    await tester.tap(confirm);
    expect(repository.cancels, 0);
    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(repository.cancels, 0);
    expect(find.text(messages.ticketStay), findsOneWidget);
    await tester.ensureVisible(leave.last);
    await tester.tap(leave.last);
    await tester.pumpAndSettle();
    expect(repository.cancels, 1);
    expect(find.text(messages.ticketLeaving), findsOneWidget);
    cancellation.complete();
    await tester.pumpAndSettle();
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'An already expired call gives no instruction to go to the desk',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026));
      final auth = customerAuth(clock);
      final backend = FakeBackend(clock: clock);
      final fake = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final joined = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      final called = backend.callNext(joined.queueId);
      clock.time = clock.time.add(const Duration(minutes: 4));
      final repository = SnapshotRepository(
        fake,
        tickets: LiveSnapshot.server([called]),
        projection: LiveSnapshot.server(projectionFor(called)),
      );
      addTearDown(auth.dispose);
      addTearDown(backend.close);
      addTearDown(repository.close);
      final chime = _CaptureChime();
      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        chime: chime,
        customerRepository: repository,
      );
      expect(
        find.textContaining('has ended. Check your ticket'),
        findsOneWidget,
      );
      expect(find.textContaining('Go to Certificates Window'), findsNothing);
      expect(chime.ids, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A denied live read stays locked without retrying permissions', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final auth = customerAuth(clock);
    final backend = FakeBackend(clock: clock);
    final fake = FakeCustomerTicketRepository(
      backend: backend,
      customerUid: 'c1',
      displayLabel: () => 'Nour',
    );
    final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
    final repository = SnapshotRepository(
      fake,
      tickets: LiveSnapshot.server([ticket]),
      projection: LiveSnapshot.server(projectionFor(ticket)),
    );
    addTearDown(auth.dispose);
    addTearDown(backend.close);
    addTearDown(repository.close);
    final semantics = tester.ensureSemantics();
    await pumpDawrApp(
      tester,
      authRepository: auth,
      clock: clock,
      customerRepository: repository,
    );
    final messages = AppLocalizations.of(
      tester.element(find.byType(CustomerTickets)),
    )!;
    repository.projection.fail(const ApiFailure(errorCode: 'forbidden_role'));
    await tester.pumpAndSettle();
    expect(find.text(messages.errorForbiddenRole), findsOneWidget);
    expect(find.text(ticket.ticketNumber), findsNothing);
    await tester.pump(const Duration(seconds: 31));
    expect(repository.projection.subscriptions, 1);
    await _openPreview(tester, messages, FakeBackend.longNameCode);
    final join = find.text(messages.ticketJoin);
    await tester.ensureVisible(join);
    await tester.pump();
    expect(
      tester.getSemantics(join).flagsCollection.isEnabled,
      Tristate.isFalse,
    );
    expect(find.text(messages.joinLocked), findsOneWidget);
    await tester.tap(join);
    await tester.pump();
    expect(repository.joins, 0);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Uses alertThreshold from the live projection without calling readAlertThreshold',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026));
      final auth = customerAuth(clock);
      final connectivity = TestConnectivity();
      final backend = FakeBackend(clock: clock);
      final fake = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      final repository = SnapshotRepository(
        fake,
        tickets: LiveSnapshot.server([ticket]),
        projection: LiveSnapshot.server(projectionFor(ticket)),
      );
      final chime = _CaptureChime();
      addTearDown(auth.dispose);
      addTearDown(connectivity.close);
      addTearDown(backend.close);
      addTearDown(repository.close);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        clock: clock,
        chime: chime,
        connectivity: connectivity,
        customerRepository: repository,
      );
      expect(chime.ids, isEmpty);
      expect(repository.thresholdReads, 0);

      connectivity.online = false;
      await tester.pumpAndSettle();
      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(chime.ids, isEmpty);
      expect(repository.thresholdReads, 0);

      repository.projection.set(
        LiveSnapshot.server(
          projectionFor(
            ticket,
            alertThreshold: 3,
            updatedAt: clock.time.add(const Duration(seconds: 5)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Your turn is approaching'), findsOneWidget);
      expect(chime.ids, hasLength(1));
      expect(repository.thresholdReads, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'An immediate recall preserves the missed alert while history is delayed',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026));
      final auth = customerAuth(clock);
      final backend = FakeBackend(clock: clock);
      final fake = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final joined = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      final called = backend.callNext(joined.queueId);
      final historyGate = Completer<void>();
      final repository = SnapshotRepository(
        fake,
        tickets: LiveSnapshot.server([called]),
        projection: LiveSnapshot.server(projectionFor(called)),
        delegateTickets: true,
        historyGate: historyGate.future,
      );
      final chime = _CaptureChime();
      addTearDown(auth.dispose);
      addTearDown(backend.close);
      addTearDown(repository.close);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        clock: clock,
        chime: chime,
        customerRepository: repository,
      );
      clock.time = clock.time.add(const Duration(minutes: 3));
      backend.tick();
      backend.recall(joined.ticketId);
      await tester.pumpAndSettle();
      expect(chime.ids.map((id) => id.split(':').first), [
        'called',
        'missed',
        'called',
      ]);
      historyGate.complete();
      await tester.pumpAndSettle();
      expect(chime.ids.toSet(), hasLength(3));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A broken live read locks writes until new server data arrives', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final auth = customerAuth(clock);
    final backend = FakeBackend(clock: clock);
    final fake = FakeCustomerTicketRepository(
      backend: backend,
      customerUid: 'c1',
      displayLabel: () => 'Nour',
    );
    final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
    final projection = LiveSnapshot.server(projectionFor(ticket));
    final repository = SnapshotRepository(
      fake,
      tickets: LiveSnapshot.server([ticket]),
      projection: projection,
    );
    addTearDown(auth.dispose);
    addTearDown(backend.close);
    addTearDown(repository.close);
    await pumpDawrApp(
      tester,
      authRepository: auth,
      clock: clock,
      customerRepository: repository,
    );
    final banner = find.byKey(const Key('offline_banner'));
    expect(banner, findsNothing);

    repository.projection.disconnect();
    await tester.pump();
    await tester.pump();
    expect(banner, findsOneWidget);
    expect(find.text(ticket.ticketNumber), findsOneWidget);
    repository.projection.failNextSubscription = true;
    await tester.pump(const Duration(seconds: 1));
    expect(banner, findsOneWidget);
    expect(find.text(ticket.ticketNumber), findsOneWidget);
    repository.projection.closeNextSubscription = true;
    await tester.pump(const Duration(seconds: 2));
    expect(banner, findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(banner, findsNothing);

    // A preview already open locks its Join when the read breaks again.
    final messages = AppLocalizations.of(
      tester.element(find.byType(CustomerTickets)),
    )!;
    await _openPreview(tester, messages, FakeBackend.longNameCode);
    repository.projection.subscriptionFailure = const ApiFailure(
      errorCode: 'service_unavailable',
    );
    repository.projection.disconnect();
    await tester.pump();
    await tester.pump();
    expect(banner, findsOneWidget);
    final join = find.text(messages.ticketJoin);
    await tester.ensureVisible(join);
    await tester.pump();
    expect(
      tester.getSemantics(join).flagsCollection.isEnabled,
      Tristate.isFalse,
    );
    await tester.tap(join);
    await tester.pump();
    repository.projection.subscriptionFailure = null;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(repository.joins, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (locale, brightness) in [
    (const Locale('en'), Brightness.light),
    (const Locale('ar'), Brightness.dark),
  ]) {
    testWidgets(
      'Cache and connectivity lock queue writes in ${locale.languageCode}',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final clock = FixedClock(DateTime(2026, 12, 21, 12));
        final connectivity = TestConnectivity();
        final auth = customerAuth(clock);
        final backend = FakeBackend(clock: clock);
        final fake = FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'c1',
          displayLabel: () => 'Nour',
        );
        final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
        final projection = projectionFor(ticket);
        final repository = SnapshotRepository(
          fake,
          tickets: LiveSnapshot(
            [ticket],
            isFromCache: true,
            serverAttempted: false,
          ),
          projection: LiveSnapshot(
            projection,
            isFromCache: true,
            serverAttempted: false,
          ),
        );
        addTearDown(connectivity.close);
        addTearDown(auth.dispose);
        addTearDown(backend.close);
        addTearDown(repository.close);
        await pumpDawrApp(
          tester,
          authRepository: auth,
          customerRepository: repository,
          connectivity: connectivity,
          clock: clock,
          locales: [locale],
          brightness: brightness,
          textScale: 2,
        );
        const bannerKey = Key('offline_banner');
        final banner = find.byKey(bannerKey);
        final messages = AppLocalizations.of(
          tester.element(find.byType(CustomerTickets)),
        )!;
        final leave = find.text(messages.ticketLeave);
        final join = find.text(messages.ticketJoin);
        expect(find.text(ticket.ticketNumber), findsOneWidget);
        expect(banner, findsNothing);
        await _openPreview(tester, messages, FakeBackend.longNameCode);
        await tester.ensureVisible(join);
        await tester.pump();
        expect(
          tester.getSemantics(join).flagsCollection.isEnabled,
          Tristate.isFalse,
        );
        repository.projection.set(
          LiveSnapshot(projection, isFromCache: true, serverAttempted: true),
        );
        await tester.pumpAndSettle();
        expect(banner, findsOneWidget);
        final announcement = tester.getSemantics(banner);
        expect(announcement.flagsCollection.isLiveRegion, isTrue);
        expect(
          announcement.label,
          contains(locale.languageCode == 'ar' ? 'غير متصل' : 'Offline'),
        );
        repository.tickets.set(LiveSnapshot.server([ticket]));
        await tester.pumpAndSettle();
        expect(banner, findsOneWidget);
        repository.projection.set(LiveSnapshot.server(projection));
        await tester.pumpAndSettle();
        expect(banner, findsNothing);
        await tester.ensureVisible(join);
        await tester.pump();
        expect(
          tester.getSemantics(join).flagsCollection.isEnabled,
          Tristate.isTrue,
        );

        final router = ProviderScope.containerOf(
          tester.element(find.byType(Navigator).first),
        ).read(appRouterProvider);
        router.go(AppRoutes.customerHome);
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text(ticket.ticketNumber));
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(banner).label,
          contains(
            locale.languageCode == 'ar' ? 'آخر مزامنة' : 'Last synced at',
          ),
        );
        expect(
          tester.getSemantics(banner).label,
          contains(locale.languageCode == 'ar' ? '١٢:٠٠' : '12:00'),
        );
        final announcementId = tester.getSemantics(banner).id;
        await tester.pump(const Duration(seconds: 1));
        expect(tester.getSemantics(banner).id, announcementId);
        await tester.ensureVisible(leave);
        await tester.pump();
        expect(
          tester.getSemantics(leave).flagsCollection.isEnabled,
          Tristate.isFalse,
        );
        await tester.tap(leave);
        expect(find.text(messages.ticketStay), findsNothing);
        connectivity.online = true;
        await tester.pumpAndSettle();
        expect(banner, findsNothing);

        // A tap on Join while offline is dropped, not held for later.
        router.go(AppRoutes.customerHome);
        await tester.pumpAndSettle();
        await _openPreview(tester, messages, FakeBackend.longNameCode);
        connectivity.online = false;
        await tester.pumpAndSettle();
        await tester.ensureVisible(join);
        await tester.pump();
        await tester.tap(join);
        final previousSubscriptions = (
          repository.tickets.subscriptions,
          repository.projection.subscriptions,
        );
        repository.tickets.set(
          LiveSnapshot([ticket], isFromCache: true, serverAttempted: false),
        );
        repository.projection.set(
          LiveSnapshot(projection, isFromCache: true, serverAttempted: false),
        );
        connectivity.online = true;
        await tester.pumpAndSettle();
        expect(
          repository.tickets.subscriptions,
          greaterThan(previousSubscriptions.$1),
        );
        expect(
          repository.projection.subscriptions,
          greaterThan(previousSubscriptions.$2),
        );
        expect(banner, findsOneWidget);
        repository.tickets.set(LiveSnapshot.server([ticket]));
        repository.projection.set(LiveSnapshot.server(projection));
        await tester.pumpAndSettle();
        expect(banner, findsNothing);
        expect(repository.joins, 0);
        expect(repository.cancels, 0);
        expect(tester.takeException(), isNull);
        semantics.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Repeated and reordered snapshots keep one readable Arabic alert',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026));
      final auth = customerAuth(clock);
      final backend = FakeBackend(clock: clock);
      final fake = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final waiting = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      final called = backend.callNext(waiting.queueId);
      final projection = projectionFor(called);
      final repository = SnapshotRepository(
        fake,
        tickets: LiveSnapshot.server([called]),
        projection: LiveSnapshot.server(projection),
      );
      final chime = _CaptureChime(silent: true);
      final connectivity = TestConnectivity();
      addTearDown(auth.dispose);
      addTearDown(backend.close);
      addTearDown(repository.close);
      addTearDown(connectivity.close);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(
        tester,
        authRepository: auth,
        customerRepository: repository,
        connectivity: connectivity,
        clock: clock,
        chime: chime,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        viewport: const Size(320, 568),
      );
      final banner = find.byType(StatusBanner);
      final node = tester.getSemantics(banner);
      expect(node.label, contains('حان دورك'));
      expect(node.label, contains('٣ دقائق'));
      expect(Directionality.of(tester.element(banner)), TextDirection.rtl);
      repository.tickets.set(LiveSnapshot.server([called]));
      repository.tickets.set(LiveSnapshot.server([waiting]));
      repository.tickets.set(LiveSnapshot.server([called]));
      await tester.pump();
      expect(tester.getSemantics(banner).id, node.id);
      expect(chime.ids, hasLength(1));
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsOneWidget);
      expect(find.textContaining('المهلة ٣ دقائق'), findsOneWidget);
      expect(tester.takeException(), isNull);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A Customer without push gets alerts for each turn transition', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final auth = customerAuth(clock);
    final chime = _CaptureChime();
    addTearDown(auth.dispose);
    await pumpDawrApp(tester, authRepository: auth, clock: clock, chime: chime);
    final backend = ProviderScope.containerOf(
      tester.element(find.byType(CustomerTickets)),
    ).read(fakeBackendProvider);
    const queueId = FakeBackend.primaryQueueId;
    for (var i = 0; i < 3; i++) {
      backend.joinQueue('ahead_$i', 'Customer', FakeBackend.primaryCode);
    }
    final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();

    backend.setQueueStatus(queueId, QueueStatus.paused);
    await tester.pumpAndSettle();
    expect(find.textContaining('is paused. Keep your ticket'), findsOneWidget);
    backend.setQueueStatus(queueId, QueueStatus.paused);
    await tester.pump(const Duration(seconds: 6));
    backend.setQueueStatus(queueId, QueueStatus.open);
    for (var i = 0; i < 3; i++) {
      backend.callNext(queueId);
      backend.startServing(queueId);
      backend.complete(queueId);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Your turn is approaching'), findsOneWidget);
    backend.callNext(queueId);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The grace period is 3 minutes from the call'),
      findsOneWidget,
    );
    clock.time = clock.time.add(const Duration(minutes: 3));
    backend.tick();
    await tester.pumpAndSettle();
    expect(find.textContaining('You missed your turn'), findsOneWidget);
    backend.recall(ticket.ticketId);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The grace period is 3 minutes from the call'),
      findsOneWidget,
    );

    clock.time = clock.time.add(const Duration(seconds: 1));
    backend.setQueueStatus(queueId, QueueStatus.closed);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('closed and canceled your ticket'),
      findsOneWidget,
    );
    expect(chime.ids.map((id) => id.split(':').first), [
      'paused',
      'approaching',
      'called',
      'missed',
      'called',
      'closed',
    ]);
    expect(chime.ids.toSet(), hasLength(6));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Leaving the last Ticket in a draining Queue is a voluntary leave',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026));
      final auth = customerAuth(clock);
      final chime = _CaptureChime();
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        clock: clock,
        chime: chime,
      );
      final backend = ProviderScope.containerOf(
        tester.element(find.byType(CustomerTickets)),
      ).read(fakeBackendProvider);
      final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.text(ticket.ticketNumber));
      backend.setQueueStatus(ticket.queueId, QueueStatus.draining);
      final leave = find.text('Leave queue');
      await tester.ensureVisible(leave);
      await tester.tap(leave);
      await tester.pumpAndSettle();
      final confirm = leave.last;
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('Leave queue'), findsNothing);
      expect(find.text('Canceled'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(ticket.ticketNumber), findsNothing);
      expect(chime.ids.any((id) => id.startsWith('closed:')), isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Immediate Recall through QueueOpsRepository fires distinct alerts on a fixed clock',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026));
      final auth = customerAuth(clock);
      final chime = _CaptureChime();
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        clock: clock,
        chime: chime,
      );
      final backend = ProviderScope.containerOf(
        tester.element(find.byType(CustomerTickets)),
      ).read(fakeBackendProvider);
      final operator = FakeQueueOpsRepository(
        backend: backend,
        caller: CallerIdentity(
          uid: 'admin_org_university',
          role: CallerRole.serviceProvider,
          displayName: 'Admin',
          lastAuthAt: clock.now(),
        ),
      );
      final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      await tester.pumpAndSettle();

      await operator.advanceTicket(
        orgId: 'org_university',
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000001',
      );
      await tester.pumpAndSettle();
      await operator.advanceTicket(
        orgId: 'org_university',
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.skip,
        ticketId: ticket.ticketId,
      );
      await tester.pumpAndSettle();
      await operator.advanceTicket(
        orgId: 'org_university',
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.recall,
        ticketId: ticket.ticketId,
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('The grace period is 3 minutes from the call'),
        findsOneWidget,
      );
      expect(chime.ids.map((id) => id.split(':').first), [
        'approaching',
        'called',
        'missed',
        'called',
      ]);
      expect(chime.ids.toSet(), hasLength(4));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('An offline episode stays visible across navigation', (
    tester,
  ) async {
    final connectivity = TestConnectivity();
    addTearDown(connectivity.close);
    await pumpDawrApp(tester, connectivity: connectivity);
    expect(find.byKey(const Key('offline_banner')), findsNothing);

    connectivity.online = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offline_banner')), findsOneWidget);
    await pushDawrScreen(tester, const Scaffold(body: Text('Readable')));
    expect(find.text('Readable'), findsOneWidget);
    expect(find.byKey(const Key('offline_banner')), findsOneWidget);

    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offline_banner')), findsNothing);
  });
}

final class _CaptureChime implements ChimePlayer {
  _CaptureChime({this.silent = false});

  final bool silent;
  final ids = <String>[];

  @override
  Future<void> play(String eventId) async {
    ids.add(eventId);
    if (silent) throw StateError('Audio output unavailable');
  }
}

/// Goes from Home to the preview of [code].
Future<void> _openPreview(
  WidgetTester tester,
  AppLocalizations messages,
  String code,
) async {
  await tapVisible(tester, find.text(messages.enterCodeAction));
  await tester.enterText(find.byType(TextField), code);
  await tapVisible(tester, find.text(messages.joinPreviewAction));
}
