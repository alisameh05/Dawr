import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/presentation/notification_access.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Process-scoped push coordinator state preserved across `StartupGate`
/// rebuilds while remaining isolated per [ProviderScope] in tests.
final _pushProcessStateProvider = Provider<_PushProcessState>(
  (ref) => _PushProcessState(),
);

final class _PushProcessState {
  bool channelRegistered = false;
  bool initialMessageChecked = false;
  bool pushUnavailable = false;
  String? pendingTicketId;
  String? lastSyncedUid;
  String? lastSyncedToken;
}

/// Coordinates Android notification channel registration, FCM token sync via
/// `API-02`, permanent registration failure fallback, cold-start/background
/// deep-linking with role guards, and foreground `EV-03`–`EV-07` deduplication.
///
/// Mounted inside `StartupGate` so blocked maintenance/update launches never
/// trigger token syncs or notification deep-link navigation.
class PushNotificationKeeper extends ConsumerStatefulWidget {
  const PushNotificationKeeper({
    required this.onOpenTicket,
    required this.child,
    super.key,
  });

  /// Navigates to the Customer Live Ticket route for [ticketId].
  final ValueChanged<String> onOpenTicket;
  final Widget child;

  @override
  ConsumerState<PushNotificationKeeper> createState() =>
      _PushNotificationKeeperState();
}

class _PushNotificationKeeperState
    extends ConsumerState<PushNotificationKeeper> {
  static const _retrySeconds = [1, 2, 4, 8, 16, 30];

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<PushMessage>? _openedAppSub;
  StreamSubscription<PushMessage>? _foregroundSub;
  late final AppLifecycleListener _lifecycle;

  int _sessionGeneration = 0;
  bool _fetchInFlight = false;
  int _retryIndex = 0;
  Timer? _retryTimer;
  String? _syncInFlightUid;
  String? _syncInFlightToken;
  String? _pendingSyncToken;
  String? _observedUid;
  bool? _lastHasFcmToken;
  bool _flushScheduled = false;

  _PushProcessState get _process => ref.read(_pushProcessStateProvider);
  PushMessagingAdapter get _adapter => ref.read(pushMessagingAdapterProvider);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onAppResumed);
    _attachAdapter(_adapter);
    scheduleMicrotask(() {
      if (!mounted) return;
      _onSessionChanged(ref.read(sessionStateProvider));
      _maybeSyncToken();
      _tryFlushPendingTap();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _cancelRetry();
    _cancelSubscriptions();
    super.dispose();
  }

  void _onAppResumed() {
    if (!mounted) return;
    _cancelRetry();
    _maybeSyncToken();
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _scheduleTokenRetry(int generation) {
    if (!mounted || generation != _sessionGeneration || _retryTimer != null) {
      return;
    }
    final delay = Duration(seconds: _retrySeconds[_retryIndex]);
    if (_retryIndex < _retrySeconds.length - 1) _retryIndex++;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (!mounted || generation != _sessionGeneration) return;
      _maybeSyncToken();
    });
  }

  void _cancelSubscriptions() {
    unawaited(_tokenRefreshSub?.cancel());
    unawaited(_openedAppSub?.cancel());
    unawaited(_foregroundSub?.cancel());
    _tokenRefreshSub = null;
    _openedAppSub = null;
    _foregroundSub = null;
  }

  void _attachAdapter(PushMessagingAdapter adapter) {
    _cancelSubscriptions();
    final process = _process;
    if (!process.channelRegistered) {
      process.channelRegistered = true;
      unawaited(adapter.registerNotificationChannel());
    }
    _tokenRefreshSub = adapter.onTokenRefresh.listen(
      _onTokenRefreshed,
      onError: (_) {},
    );
    _openedAppSub = adapter.onMessageOpenedApp.listen(
      _onMessageOpenedApp,
      onError: (_) {},
    );
    _foregroundSub = adapter.onMessage.listen(
      _onForegroundMessage,
      onError: (_) {},
    );
    if (!process.initialMessageChecked) {
      process.initialMessageChecked = true;
      unawaited(_readInitialMessage(adapter));
    }
  }

  Future<void> _readInitialMessage(PushMessagingAdapter adapter) async {
    final message = await adapter.getInitialMessage();
    if (!mounted || message == null) return;
    final ticketId = extractPushTicketId(message.data);
    if (ticketId == null) return;
    _queueDeepLink(ticketId);
  }

  void _onMessageOpenedApp(PushMessage message) {
    if (!mounted) return;
    final ticketId = extractPushTicketId(message.data);
    if (ticketId == null) return;
    _queueDeepLink(ticketId);
  }

  void _queueDeepLink(String ticketId) {
    _process.pendingTicketId = ticketId;
    _tryFlushPendingTap();
  }

  void _tryFlushPendingTap() {
    final pending = _process.pendingTicketId;
    if (pending == null || !mounted) return;
    final session = ref.read(sessionStateProvider);
    if (session is SessionLoading || session is SessionCheckFailed) return;

    if (session is SessionCustomer) {
      final accessReady = ref.read(notificationAccessProvider).hasValue;
      final explainedReady = ref.read(alertsExplainedProvider).hasValue;
      if (!accessReady || !explainedReady) return;
      _process.pendingTicketId = null;
      if (_flushScheduled) return;
      _flushScheduled = true;
      // Run after the current frame so app_router's own SessionLoading ->
      // SessionCustomer redirect completes first and cannot overwrite the
      // ticket deep link.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _flushScheduled = false;
        if (!mounted) return;
        if (ref.read(sessionStateProvider) is! SessionCustomer) return;
        widget.onOpenTicket(pending);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }

    // Signed out or Service Provider / incomplete registration: reject and
    // discard so a stale tap can never cross role boundaries later.
    _process.pendingTicketId = null;
  }

  void _onForegroundMessage(PushMessage message) {
    if (!mounted) return;
    if (ref.read(sessionStateProvider) is! SessionCustomer) return;
    final payload = parsePushAlertPayload(message.data, sentAt: message.sentAt);
    if (payload == null) return;
    final repo = ref.read(customerTicketRepositoryProvider);
    if (repo == null) return;
    ref
        .read(ticketSessionProvider(repo).notifier)
        .handleForegroundPush(payload);
  }

  void _onSessionChanged(SessionState session) {
    final nextUid = session.profile?.uid;
    final nextHasFcmToken = session.profile?.hasFcmToken;
    if (nextUid != _observedUid) {
      _observedUid = nextUid;
      _lastHasFcmToken = nextHasFcmToken;
      _sessionGeneration++;
      _cancelRetry();
      _retryIndex = 0;
      _pendingSyncToken = null;
      _syncInFlightUid = null;
      _syncInFlightToken = null;
      if (nextUid != _process.lastSyncedUid) {
        _process.lastSyncedUid = nextUid;
        _process.lastSyncedToken = null;
      }
      if (nextUid == null && session is SessionSignedOut) {
        _process.pendingTicketId = null;
      }
      return;
    }

    // If another device signed out and cleared the account's sole token on the
    // server (true -> false edge), re-sync once. During this device's own
    // sign-out, FirebaseAuthRepository._signingOut rejects the non-null write.
    if (nextUid != null &&
        _lastHasFcmToken == true &&
        nextHasFcmToken == false) {
      _process.lastSyncedToken = null;
      _pendingSyncToken = null;
      _cancelRetry();
    }
    _lastHasFcmToken = nextHasFcmToken;
  }

  void _onTokenRefreshed(String rawToken) {
    if (!mounted) return;
    final token = rawToken.trim();
    if (token.isEmpty) return;
    _process.pushUnavailable = false;
    ref.read(notificationAccessProvider.notifier).setPushUnavailable(false);
    _pendingSyncToken = token;
    unawaited(_syncToken(token));
  }

  void _maybeSyncToken({bool forceRetryNow = false}) {
    if (!mounted) return;
    final session = ref.read(sessionStateProvider);
    final profile = session.profile;
    if (profile == null) return;

    final access = ref.read(notificationAccessProvider).value;
    if (access != NotificationAccess.granted) return;

    final offlineState = ref.read(offlineGuardProvider);
    if (offlineState.isOffline || !offlineState.canMutate) return;

    if (forceRetryNow) _cancelRetry();
    if (_retryTimer != null) return;

    final pending = _pendingSyncToken;
    if (pending != null) {
      unawaited(_syncToken(pending));
      return;
    }

    if (_process.pushUnavailable || _fetchInFlight) return;
    // Do not re-upload after a token has already been synced for this session,
    // even if a sign-out clear emits `hasFcmToken: false` before Auth ends.
    final alreadySynced =
        _process.lastSyncedUid == profile.uid &&
        _process.lastSyncedToken != null;
    if (alreadySynced) return;

    unawaited(_fetchAndSyncToken(profile.uid, _sessionGeneration));
  }

  Future<void> _fetchAndSyncToken(String uid, int generation) async {
    _fetchInFlight = true;
    final PushTokenResult result;
    try {
      result = await _adapter.getToken();
    } finally {
      _fetchInFlight = false;
    }
    if (!mounted) return;
    if (generation != _sessionGeneration) {
      _maybeSyncToken();
      return;
    }
    final session = ref.read(sessionStateProvider);
    if (session.profile?.uid != uid) return;

    switch (result) {
      case PushTokenAvailable(:final token):
        _cancelRetry();
        _process.pushUnavailable = false;
        ref.read(notificationAccessProvider.notifier).setPushUnavailable(false);
        _pendingSyncToken = token;
        await _syncToken(token);
      case PushTokenUnavailable():
        if (ref.read(offlineGuardProvider).isOffline) return;
        _cancelRetry();
        _process.pushUnavailable = true;
        ref.read(notificationAccessProvider.notifier).setPushUnavailable(true);
      case PushTokenTransientFailure():
        _scheduleTokenRetry(generation);
    }
  }

  Future<void> _syncToken(String token) async {
    if (!mounted) return;
    final session = ref.read(sessionStateProvider);
    final profile = session.profile;
    if (profile == null) return;

    final access = ref.read(notificationAccessProvider).value;
    if (access != NotificationAccess.granted) return;

    final offlineState = ref.read(offlineGuardProvider);
    if (offlineState.isOffline || !offlineState.canMutate) return;

    final uid = profile.uid;
    final generation = _sessionGeneration;
    if (_process.lastSyncedUid == uid && _process.lastSyncedToken == token) {
      _pendingSyncToken = null;
      _cancelRetry();
      return;
    }
    if (_syncInFlightUid == uid && _syncInFlightToken == token) return;

    _syncInFlightUid = uid;
    _syncInFlightToken = token;
    try {
      await ref
          .read(authRepositoryProvider)
          .updateUserProfile(fcmToken: ProfileFieldSet(token));
      if (!mounted || generation != _sessionGeneration) return;
      _process.lastSyncedUid = uid;
      _process.lastSyncedToken = token;
      _cancelRetry();
      _retryIndex = 0;
      if (_pendingSyncToken == token) _pendingSyncToken = null;
    } on ApiFailure catch (error) {
      if (error.errorCode == 'unauthenticated') {
        _cancelRetry();
        if (_pendingSyncToken == token) _pendingSyncToken = null;
        return;
      }
      _scheduleTokenRetry(generation);
    } catch (_) {
      // Best-effort sync: never block navigation or break offline sessions.
      _scheduleTokenRetry(generation);
    } finally {
      if (_syncInFlightUid == uid && _syncInFlightToken == token) {
        _syncInFlightUid = null;
        _syncInFlightToken = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<PushMessagingAdapter>(pushMessagingAdapterProvider, (
      prev,
      next,
    ) {
      if (!identical(prev, next)) _attachAdapter(next);
    });
    ref.listen<SessionState>(sessionStateProvider, (_, next) {
      _onSessionChanged(next);
      _maybeSyncToken();
      _tryFlushPendingTap();
    });
    ref.listen<AsyncValue<NotificationAccess>>(notificationAccessProvider, (
      _,
      _,
    ) {
      _maybeSyncToken();
      _tryFlushPendingTap();
    });
    ref.listen<AsyncValue<bool>>(alertsExplainedProvider, (_, _) {
      _tryFlushPendingTap();
    });
    ref.listen<OfflineState>(offlineGuardProvider, (prev, next) {
      if (next.canMutate &&
          (prev?.canMutate != true || prev?.isOffline == true)) {
        _maybeSyncToken(forceRetryNow: prev?.isOffline == true);
      }
    });
    return widget.child;
  }
}
