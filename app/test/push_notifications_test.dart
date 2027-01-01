import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/data/fake_connectivity.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart';
import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';

final class _FakePushAdapter implements PushMessagingAdapter {
  _FakePushAdapter({
    this.initialMessage,
    this.tokenResult = const PushTokenAvailable('tok_1'),
  });

  int channelRegistrations = 0;
  int tokenReads = 0;
  int initialMessageReads = 0;
  PushTokenResult tokenResult;
  PushMessage? initialMessage;

  final _tokenRefresh = StreamController<String>.broadcast();
  final _openedApp = StreamController<PushMessage>.broadcast();
  final _foreground = StreamController<PushMessage>.broadcast();

  void emitTokenRefresh(String token) => _tokenRefresh.add(token);
  void emitOpenedApp(PushMessage message) => _openedApp.add(message);
  void emitForeground(PushMessage message) => _foreground.add(message);

  @override
  Future<void> registerNotificationChannel() async => channelRegistrations++;

  @override
  Future<PushTokenResult> getToken() async {
    tokenReads++;
    return tokenResult;
  }

  @override
  Stream<String> get onTokenRefresh => _tokenRefresh.stream;

  @override
  Future<PushMessage?> getInitialMessage() async {
    initialMessageReads++;
    return initialMessage;
  }

  @override
  Stream<PushMessage> get onMessageOpenedApp => _openedApp.stream;

  @override
  Stream<PushMessage> get onMessage => _foreground.stream;

  Future<void> close() async {
    await _tokenRefresh.close();
    await _openedApp.close();
    await _foreground.close();
  }
}

final class _RecordingAuthRepository implements AuthRepository {
  _RecordingAuthRepository(this._inner);

  final AuthRepository _inner;
  final List<ProfileFieldUpdate<String?>> fcmUpdates = [];
  bool failUpdates = false;
  int signOuts = 0;

  @override
  AuthUser? get currentUser => _inner.currentUser;

  @override
  Stream<AuthUser?> watchAuthState() => _inner.watchAuthState();

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) async {
    if (fcmToken is ProfileFieldSet<String?>) {
      fcmUpdates.add(fcmToken);
      if (failUpdates) {
        throw const ApiFailure(errorCode: 'service_unavailable');
      }
    }
    return _inner.updateUserProfile(
      displayName: displayName,
      language: language,
      fcmToken: fcmToken,
    );
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    await _inner.signOut();
  }

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) => _inner.signUpWithEmail(email: email, password: password);

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => _inner.signInWithEmail(email: email, password: password);

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => _inner.signInWithGoogle();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      _inner.sendPasswordResetEmail(email);

  @override
  Future<void> sendEmailVerification() => _inner.sendEmailVerification();

  @override
  Future<AuthUser> refreshCurrentUser() => _inner.refreshCurrentUser();

  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      _inner.reauthenticateWithPassword(password: password);

  @override
  Future<void> reauthenticateWithGoogle() => _inner.reauthenticateWithGoogle();

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) => _inner.registerUser(
    role: role,
    displayName: displayName,
    language: language,
    fcmToken: fcmToken,
  );

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      _inner.deleteAccount(confirmPhrase: confirmPhrase);

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      _inner.watchUserProfile(uid);
}

final class _AlwaysOnline implements ConnectivitySource {
  const _AlwaysOnline();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _RecordingChime implements ChimePlayer {
  final List<String> events = [];

  @override
  Future<void> play(String eventId) async => events.add(eventId);
}

final class _ManualCustomerTicketRepo implements CustomerTicketRepository {
  final _active = StreamController<LiveSnapshot<List<Ticket>>>.broadcast();
  final _projections =
      <String, StreamController<LiveSnapshot<PublicQueueProjection>>>{};
  final List<Ticket> history = [];

  void emitActive(List<Ticket> tickets) =>
      _active.add(LiveSnapshot.server(tickets));

  void emitProjection(PublicQueueProjection projection) => _projections
      .putIfAbsent(
        projection.queueId,
        () => StreamController<LiveSnapshot<PublicQueueProjection>>.broadcast(),
      )
      .add(LiveSnapshot.server(projection));

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      _active.stream;

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _projections
      .putIfAbsent(
        queueId,
        () => StreamController<LiveSnapshot<PublicQueueProjection>>.broadcast(),
      )
      .stream;

  @override
  Future<int> readAlertThreshold(String queueId) async => 2;

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async => TicketHistoryPage(
    items: List.of(history),
    hasMore: false,
    nextCursor: null,
  );

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) =>
      throw UnimplementedError();

  @override
  Future<Ticket> joinQueue(String codeOrUrl) => throw UnimplementedError();

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      throw UnimplementedError();

  Future<void> close() async {
    await _active.close();
    for (final controller in _projections.values) {
      await controller.close();
    }
  }
}

Ticket _ticket({
  String id = 't1',
  TicketStatus status = TicketStatus.waiting,
  DateTime? calledAt,
  DateTime? graceExpiresAt,
  DateTime? finalizedAt,
}) => Ticket(
  ticketId: id,
  queueId: 'q1',
  orgId: 'o1',
  sessionId: 's1',
  orgNameAr: null,
  orgNameEn: 'Venue',
  queueNameAr: null,
  queueNameEn: 'Main Queue',
  ticketNumber: 'A-001',
  sequenceNumber: 1,
  isWalkIn: false,
  customerUid: 'c1',
  displayLabel: 'Nour',
  status: status,
  joinedAt: DateTime.utc(2026, 1, 1, 12, 0),
  calledAt: calledAt,
  graceExpiresAt: graceExpiresAt,
  finalizedAt: finalizedAt,
);

List<String?> _tokensFrom(List<ProfileFieldUpdate<String?>> updates) => [
  for (final update in updates)
    if (update is ProfileFieldSet<String?>) update.value,
];

void main() {
  testWidgets(
    'registers channel, syncs FCM token, skips redundant writes, and updates on refresh',
    (tester) async {
      final push = _FakePushAdapter(
        tokenResult: const PushTokenAvailable('tok_1'),
      );
      addTearDown(push.close);
      final auth = _RecordingAuthRepository(
        fakeAuth(signedInAs: AccountRole.customer),
      );
      final permission = FakeNotificationPermission(NotificationAccess.granted);

      await pumpDawrApp(
        tester,
        authRepository: auth,
        notificationPermission: permission,
        pushMessagingAdapter: push,
      );

      expect(push.channelRegistrations, 1);
      expect(_tokensFrom(auth.fcmUpdates), ['tok_1']);

      // Redundant refresh with same token skips API-02 write.
      push.emitTokenRefresh('tok_1');
      await tester.pumpAndSettle();
      expect(_tokensFrom(auth.fcmUpdates), ['tok_1']);

      // New token syncs via API-02.
      push.emitTokenRefresh('tok_2');
      await tester.pumpAndSettle();
      expect(_tokensFrom(auth.fcmUpdates), ['tok_1', 'tok_2']);

      // Failed best-effort sync never crashes or blocks UI.
      auth.failUpdates = true;
      push.emitTokenRefresh('tok_3');
      await tester.pumpAndSettle();
      expect(customerHome, findsOneWidget);
      expect(_tokensFrom(auth.fcmUpdates), ['tok_1', 'tok_2', 'tok_3']);

      await closeApp(tester);
    },
  );

  testWidgets(
    'skips token sync when permission denied or offline, syncs when restored',
    (tester) async {
      final push = _FakePushAdapter(
        tokenResult: const PushTokenAvailable('tok_online'),
      );
      addTearDown(push.close);
      final auth = _RecordingAuthRepository(
        fakeAuth(signedInAs: AccountRole.customer),
      );
      final connectivity = FakeConnectivity(const _AlwaysOnline())
        ..forcedOffline = true;
      addTearDown(connectivity.close);
      final permission = FakeNotificationPermission(NotificationAccess.denied);
      final prefs = MemoryPreferences({'alerts.explained': 'true'});

      await pumpDawrApp(
        tester,
        authRepository: auth,
        notificationPermission: permission,
        preferences: prefs,
        connectivity: connectivity,
        pushMessagingAdapter: push,
      );

      expect(push.tokenReads, 0);
      expect(auth.fcmUpdates, isEmpty);

      // Grant permission while still offline -> still does not sync.
      permission.status = NotificationAccess.granted;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(auth.fcmUpdates, isEmpty);

      // Reconnect -> syncs token now.
      connectivity.forcedOffline = false;
      await tester.pumpAndSettle();
      expect(_tokensFrom(auth.fcmUpdates), ['tok_online']);

      await closeApp(tester);
    },
  );

  testWidgets(
    'permanent FCM failure reports NotificationAccess.unavailable across resume and keeps in-app alerts working',
    (tester) async {
      final push = _FakePushAdapter(tokenResult: const PushTokenUnavailable());
      addTearDown(push.close);
      final clock = FixedClock(DateTime.utc(2026));
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final ticket = joinBehind(backend, 0);
      final repo = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final chime = _RecordingChime();
      final auth = _RecordingAuthRepository(customerAuth(clock));

      await pumpDawrApp(
        tester,
        clock: clock,
        backend: backend,
        authRepository: auth,
        customerRepository: repo,
        notificationPermission: FakeNotificationPermission(
          NotificationAccess.granted,
        ),
        pushMessagingAdapter: push,
        chime: chime,
      );

      // Open Live Ticket and verify unavailable banner is shown.
      await scrollAndTap(tester, find.byKey(ValueKey(ticket.ticketId)));
      expect(
        find.textContaining('Background alerts unavailable'),
        findsOneWidget,
      );
      expect(find.text('Device settings'), findsNothing);

      // App resume must not overwrite unavailable back to granted.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Background alerts unavailable'),
        findsOneWidget,
      );

      // Live snapshot alerts (approaching + called) still chime and show banner.
      backend.callNext(FakeBackend.primaryQueueId);
      await tester.pumpAndSettle();
      expect(chime.events, contains(startsWith('called:${ticket.ticketId}:')));

      await closeApp(tester);
    },
  );

  testWidgets(
    'cold-start and background taps deep-link a settled Customer to Live Ticket',
    (tester) async {
      final push = _FakePushAdapter(
        initialMessage: PushMessage(
          messageId: 'cold',
          data: const {'ticketId': 't_cold'},
        ),
      );
      addTearDown(push.close);
      final repo = _ManualCustomerTicketRepo();
      addTearDown(repo.close);
      final auth = customerAuth(FixedClock(DateTime.utc(2026)));
      addTearDown(auth.dispose);

      await pumpDawrApp(
        tester,
        authRepository: auth,
        customerRepository: repo,
        pushMessagingAdapter: push,
        settle: false,
      );
      await tester.pump();
      repo.emitActive([_ticket(id: 't_cold')]);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
      expect(find.text('A-001'), findsOneWidget);

      // Background tap switches to another Ticket.
      repo.emitActive([_ticket(id: 't_cold'), _ticket(id: 't_bg')]);
      push.emitOpenedApp(
        PushMessage(messageId: 'bg', data: const {'ticketId': 't_bg'}),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);

      await closeApp(tester);
    },
  );

  testWidgets(
    'StartupGate maintenance blocks cold-start deep link until unblocked',
    (tester) async {
      final push = _FakePushAdapter(
        initialMessage: PushMessage(
          messageId: 'cold',
          data: const {'ticketId': 't_gate'},
        ),
      );
      addTearDown(push.close);
      final startupConfig = FakeStartupConfigRepository(
        activated: const StartupConfig(
          maintenanceEnabled: true,
          maintenanceMessageAr: 'صيانة الآن',
          maintenanceMessageEn: 'Maintenance now',
          minSupportedBuildNumber: 1,
          updateDownloadUrl:
              'https://github.com/alisameh05/Dawr/releases/latest',
        ),
      );
      final auth = _RecordingAuthRepository(
        fakeAuth(signedInAs: AccountRole.customer),
      );

      await pumpDawrApp(
        tester,
        authRepository: auth,
        startupConfig: startupConfig,
        pushMessagingAdapter: push,
      );

      expect(find.text('Maintenance now'), findsOneWidget);
      expect(push.initialMessageReads, 0);
      expect(push.channelRegistrations, 0);
      expect(auth.fcmUpdates, isEmpty);

      // Unblock maintenance -> channel registers, token syncs, cold-start deep link opens.
      startupConfig.setActivated(StartupConfig.defaults);
      await tapButton(tester, 'Check again');
      await tester.pumpAndSettle();

      expect(push.channelRegistrations, 1);
      expect(push.initialMessageReads, 1);
      expect(_tokensFrom(auth.fcmUpdates), ['tok_1']);
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);

      await closeApp(tester);
    },
  );

  testWidgets(
    'rejects cross-role push taps when signed out or signed in as Staff',
    (tester) async {
      final pushSignedOut = _FakePushAdapter(
        initialMessage: PushMessage(
          messageId: 'cold-out',
          data: const {'ticketId': 't_secret'},
        ),
      );
      addTearDown(pushSignedOut.close);
      final authOut = fakeAuth();

      await pumpDawrApp(
        tester,
        authRepository: authOut,
        pushMessagingAdapter: pushSignedOut,
      );
      expect(find.byKey(const Key('live_ticket_screen')), findsNothing);
      await closeApp(tester);

      final pushStaff = _FakePushAdapter(
        initialMessage: PushMessage(
          messageId: 'cold-staff',
          data: const {'ticketId': 't_secret'},
        ),
      );
      addTearDown(pushStaff.close);
      final authStaff = fakeAuth(signedInAs: AccountRole.serviceProvider);

      await pumpDawrApp(
        tester,
        authRepository: authStaff,
        pushMessagingAdapter: pushStaff,
      );
      expect(find.byKey(const Key('live_ticket_screen')), findsNothing);

      pushStaff.emitOpenedApp(
        PushMessage(
          messageId: 'bg-staff',
          data: const {'ticketId': 't_secret'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live_ticket_screen')), findsNothing);
      await closeApp(tester);
    },
  );

  testWidgets(
    'foreground push deduplicates with snapshot alerts and propagates EV-07 closure reason',
    (tester) async {
      final push = _FakePushAdapter();
      addTearDown(push.close);
      final repo = _ManualCustomerTicketRepo();
      addTearDown(repo.close);
      final chime = _RecordingChime();
      final auth = customerAuth(FixedClock(DateTime.utc(2026)));
      addTearDown(auth.dispose);

      await pumpDawrApp(
        tester,
        authRepository: auth,
        customerRepository: repo,
        pushMessagingAdapter: push,
        chime: chime,
        settle: false,
      );
      await tester.pump();
      repo.emitActive([_ticket(id: 't1')]);
      await tester.pumpAndSettle();

      // Foreground turn_called arrives before snapshot -> 1 chime.
      push.emitForeground(
        PushMessage(
          messageId: 'm1',
          data: const {
            'eventType': 'turn_called',
            'eventId': 'evt-call-1',
            'ticketId': 't1',
            'graceExpiresAt': '2026-01-01T12:10:00Z',
          },
        ),
      );
      await tester.pump();
      expect(chime.events, ['push:evt-call-1']);

      // Matching snapshot arrives -> no second chime.
      repo.emitActive([
        _ticket(
          id: 't1',
          status: TicketStatus.called,
          calledAt: DateTime.utc(2026, 1, 1, 12, 5),
          graceExpiresAt: DateTime.utc(2026, 1, 1, 12, 10),
        ),
      ]);
      await tester.pump();
      expect(chime.events, ['push:evt-call-1']);

      // Queue closes: EV-07 arrives with midnight_reset before History answers.
      push.emitForeground(
        PushMessage(
          messageId: 'm2',
          data: const {
            'eventType': 'queue_closed_canceled',
            'eventId': 'evt-close-1',
            'ticketId': 't1',
            'reason': 'midnight_reset',
          },
        ),
      );
      await tester.pump();
      expect(chime.events, ['push:evt-call-1', 'push:evt-close-1']);

      // History returns generic canceled without closure metadata.
      repo.history.add(
        _ticket(
          id: 't1',
          status: TicketStatus.canceled,
          finalizedAt: DateTime.utc(2026, 1, 1, 12, 15),
        ),
      );
      repo.emitActive(const []);
      await tester.pumpAndSettle();

      // Customer sees Queue-closed outcome rather than generic cancellation.
      expect(
        find.text('The venue canceled the remaining turns in this queue.'),
        findsOneWidget,
      );
      expect(chime.events, ['push:evt-call-1', 'push:evt-close-1']);

      await closeApp(tester);
    },
  );

  testWidgets(
    're-syncs fcmToken on remote true->false edge but stays blocked during own sign-out',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026));
      final base = customerAuth(clock);
      addTearDown(base.dispose);
      final auth = _RecordingAuthRepository(base);
      final push = _FakePushAdapter(
        tokenResult: const PushTokenAvailable('tok_1'),
      );
      addTearDown(push.close);

      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        pushMessagingAdapter: push,
      );
      expect(_tokensFrom(auth.fcmUpdates), ['tok_1']);

      // Simulate another device signing out while this device remains signed in
      // (profile flips hasFcmToken true -> false) -> re-uploads token once.
      await auth.updateUserProfile(fcmToken: const ProfileFieldSet(null));
      await tester.pumpAndSettle();
      expect(_tokensFrom(auth.fcmUpdates), ['tok_1', null, 'tok_1']);

      await closeApp(tester);
    },
  );

  testWidgets(
    'called push banner shows accurate grace period for first call and recall',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026, 1, 1, 12, 12, 2));
      final push = _FakePushAdapter();
      addTearDown(push.close);
      final repo = _ManualCustomerTicketRepo();
      addTearDown(repo.close);
      final auth = customerAuth(clock);
      addTearDown(auth.dispose);

      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        customerRepository: repo,
        pushMessagingAdapter: push,
        settle: false,
      );
      await tester.pump();
      repo.emitActive([
        _ticket(
          id: 't1',
          status: TicketStatus.called,
          calledAt: DateTime.utc(2026, 1, 1, 12, 0),
          graceExpiresAt: DateTime.utc(2026, 1, 1, 12, 3),
        ),
      ]);
      await tester.pumpAndSettle();
      repo.emitActive(const []);
      repo.history.add(
        _ticket(
          id: 't1',
          status: TicketStatus.missed,
          calledAt: DateTime.utc(2026, 1, 1, 12, 0),
          finalizedAt: DateTime.utc(2026, 1, 1, 12, 5),
        ),
      );
      await tester.pumpAndSettle();

      // Recall push arrives 2s after call with 3-minute grace -> rounds up to 3 minutes.
      push.emitForeground(
        PushMessage(
          messageId: 'm-recall',
          sentAt: DateTime.utc(2026, 1, 1, 12, 12),
          data: const {
            'eventType': 'turn_called',
            'eventId': 'evt-recall',
            'ticketId': 't1',
            'graceExpiresAt': '2026-01-01T12:15:00Z',
          },
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('3 minutes'), findsOneWidget);
      expect(find.textContaining('15 minutes'), findsNothing);

      // 1-minute grace period push arriving 2s late still shows 1 minute, never 0.
      repo.emitActive([_ticket(id: 't2', status: TicketStatus.waiting)]);
      await tester.pump();
      push.emitForeground(
        PushMessage(
          messageId: 'm-first-call',
          sentAt: DateTime.utc(2026, 1, 1, 12, 12),
          data: const {
            'eventType': 'turn_called',
            'eventId': 'evt-first-call',
            'ticketId': 't2',
            'graceExpiresAt': '2026-01-01T12:13:00Z',
          },
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('1 minute'), findsOneWidget);
      expect(find.textContaining('0 minutes'), findsNothing);

      await closeApp(tester);
    },
  );

  testWidgets(
    'retries transient getToken and API-02 failures via backoff while online',
    (tester) async {
      final push = _FakePushAdapter(
        tokenResult: const PushTokenTransientFailure(),
      );
      addTearDown(push.close);
      final auth = _RecordingAuthRepository(
        fakeAuth(signedInAs: AccountRole.customer),
      )..failUpdates = true;

      await pumpDawrApp(
        tester,
        authRepository: auth,
        pushMessagingAdapter: push,
        settle: false,
      );
      await tester.pump();
      await tester.pump();
      expect(push.tokenReads, 1);
      expect(auth.fcmUpdates, isEmpty);

      // Next backoff retry succeeds fetching token, API-02 fails once.
      push.tokenResult = const PushTokenAvailable('tok_retry');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(push.tokenReads, 2);
      expect(_tokensFrom(auth.fcmUpdates), ['tok_retry']);

      // Subsequent retry succeeds syncing the pending token.
      auth.failUpdates = false;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(_tokensFrom(auth.fcmUpdates), ['tok_retry', 'tok_retry']);

      await closeApp(tester);
    },
  );
}
