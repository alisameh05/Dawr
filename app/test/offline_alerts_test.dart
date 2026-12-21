import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  for (final (locale, brightness) in [
    (const Locale('en'), Brightness.light),
    (const Locale('ar'), Brightness.dark),
  ]) {
    testWidgets(
      'Cache and connectivity lock queue writes in ${locale.languageCode}',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final clock = FixedClock(DateTime.utc(2026, 12, 21, 12));
        final connectivity = TestConnectivity();
        final auth = _customer(clock);
        final backend = FakeBackend(clock: clock);
        final fake = FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'c1',
          displayLabel: () => 'Nour',
        );
        final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
        final projection = _projection(ticket);
        final repository = _SnapshotRepository(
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
        final leave = find.descendant(
          of: find.byType(DawrDestructiveButton),
          matching: find.byType(OutlinedButton),
        );
        final join = find.byType(FilledButton);
        expect(find.text(ticket.ticketNumber), findsOneWidget);
        expect(banner, findsNothing);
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
        expect(
          tester.getSemantics(join).flagsCollection.isEnabled,
          Tristate.isTrue,
        );

        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(banner).label,
          contains(
            locale.languageCode == 'ar' ? 'آخر مزامنة' : 'Last synced at',
          ),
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
        expect(find.byType(AlertDialog), findsNothing);
        final field = find.byType(TextField);
        await tester.ensureVisible(field);
        await tester.enterText(field, FakeBackend.longNameCode);
        await tester.ensureVisible(join);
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
      final auth = _customer(clock);
      final backend = FakeBackend(clock: clock);
      final fake = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final waiting = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      final called = backend.callNext(waiting.queueId);
      final projection = _projection(called);
      final repository = _SnapshotRepository(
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
      expect(find.textContaining('خلال ٣ دقائق'), findsOneWidget);
      expect(tester.takeException(), isNull);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A Customer without push gets alerts for each turn transition', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026));
    final auth = _customer(clock);
    final chime = _CaptureChime();
    addTearDown(auth.dispose);
    await pumpDawrApp(tester, authRepository: auth, clock: clock, chime: chime);
    final backend = ProviderScope.containerOf(
      tester.element(find.byType(TextField)),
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
      find.textContaining('Go to Certificates Window within 3 minutes'),
      findsOneWidget,
    );
    clock.time = clock.time.add(const Duration(minutes: 3));
    backend.tick();
    await tester.pumpAndSettle();
    expect(find.textContaining('You missed your turn'), findsOneWidget);
    backend.recall(ticket.ticketId);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Go to Certificates Window within 3 minutes'),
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
      final auth = _customer(clock);
      final chime = _CaptureChime();
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        clock: clock,
        chime: chime,
      );
      final backend = ProviderScope.containerOf(
        tester.element(find.byType(TextField)),
      ).read(fakeBackendProvider);
      final ticket = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      await tester.pumpAndSettle();
      backend.setQueueStatus(ticket.queueId, QueueStatus.draining);
      final leave = find.text('Leave queue');
      await tester.ensureVisible(leave);
      await tester.tap(leave);
      await tester.pumpAndSettle();
      final confirm = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(DawrDestructiveButton),
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text(ticket.ticketNumber), findsNothing);
      expect(chime.ids.any((id) => id.startsWith('closed:')), isFalse);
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

FakeAuthRepository _customer(Clock clock) => FakeAuthRepository(
  clock: clock,
  initialUser: AuthUser(uid: 'c1', lastAuthAt: clock.now()),
  initialProfile: UserAccount(
    uid: 'c1',
    role: AccountRole.customer,
    displayName: 'Nour',
    language: 'en',
    orgId: null,
    memberRole: null,
    assignedQueueIds: const [],
    hasFcmToken: false,
    createdAt: clock.now(),
    updatedAt: clock.now(),
  ),
);

PublicQueueProjection _projection(Ticket ticket) => PublicQueueProjection(
  queueId: ticket.queueId,
  orgId: ticket.orgId,
  orgNameAr: ticket.orgNameAr,
  orgNameEn: ticket.orgNameEn,
  queueNameAr: ticket.queueNameAr,
  queueNameEn: ticket.queueNameEn,
  status: QueueStatus.open,
  sessionId: ticket.sessionId,
  effectiveAvgServiceMinutes: 5,
  capacityCap: 100,
  countedSessionTickets: 4,
  waitingTicketIds: [
    'ahead_1',
    'ahead_2',
    'ahead_3',
    if (ticket.status == TicketStatus.waiting) ticket.ticketId,
  ],
  nowServingNumber: ticket.status == TicketStatus.called
      ? ticket.ticketNumber
      : null,
  activeTicketStatus: ticket.status == TicketStatus.called
      ? ActiveTicketStatus.called
      : null,
  updatedAt: ticket.calledAt ?? ticket.joinedAt,
);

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

final class _SnapshotRepository implements CustomerTicketRepository {
  _SnapshotRepository(
    this._delegate, {
    required LiveSnapshot<List<Ticket>> tickets,
    required LiveSnapshot<PublicQueueProjection> projection,
  }) : tickets = _Replay(tickets),
       projection = _Replay(projection);

  final CustomerTicketRepository _delegate;
  final _Replay<LiveSnapshot<List<Ticket>>> tickets;
  final _Replay<LiveSnapshot<PublicQueueProjection>> projection;
  int joins = 0;
  int cancels = 0;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      tickets.watch();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => projection.watch();

  @override
  Future<Ticket> joinQueue(String codeOrUrl) {
    joins++;
    return _delegate.joinQueue(codeOrUrl);
  }

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) {
    cancels++;
    return _delegate.cancelTicket(ticketId);
  }

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) => _delegate.listCustomerTicketHistory(
    pageSize: pageSize,
    startAfterCursor: startAfterCursor,
  );

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      _delegate.lookupQueue(codeOrUrl);

  @override
  Future<int> readAlertThreshold(String queueId) =>
      _delegate.readAlertThreshold(queueId);

  Future<void> close() async {
    await Future.wait([tickets.close(), projection.close()]);
  }
}

final class _Replay<T> {
  _Replay(this._value);

  T _value;
  final _changes = StreamController<T>.broadcast();
  int subscriptions = 0;

  void set(T value) {
    _value = value;
    _changes.add(value);
  }

  Stream<T> watch() => Stream.multi((controller) {
    subscriptions++;
    final subscription = _changes.stream.listen(controller.add);
    controller.onCancel = subscription.cancel;
    controller.add(_value);
  });

  Future<void> close() => _changes.close();
}

final class TestConnectivity implements ConnectivitySource {
  final _changes = StreamController<bool>.broadcast();
  bool _online = true;

  set online(bool value) {
    _online = value;
    _changes.add(value);
  }

  @override
  Stream<bool> watchOnline() => Stream.multi((controller) {
    final subscription = _changes.stream.listen(controller.add);
    controller.onCancel = subscription.cancel;
    controller.add(_online);
  });

  Future<void> close() => _changes.close();
}
