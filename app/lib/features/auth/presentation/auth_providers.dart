import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/data/google_sign_in_adapter.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/auth_repository.dart';
import 'package:dawr/features/auth/domain/session_state.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Replaceable authentication repository provider (EXT-01, AD-11).
///
/// Defaults to the live [FirebaseAuthRepository]; tests and explicit debug
/// fake mode override this with `FakeAuthRepository`.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final repo = FirebaseAuthRepository(
    auth: FirebaseAuth.instance,
    firestore: FirebaseFirestore.instance,
    callableClient: ref.watch(dawrCallableClientProvider),
    googleSignIn: PlatformGoogleSignInAdapter(
      serverClientId: ref.watch(dawrRuntimeConfigProvider).googleServerClientId,
    ),
    isOffline: () => ref.read(offlineGuardProvider).isOffline,
  );
  ref.onDispose(repo.dispose);
  return repo;
});

/// Live stream of the signed-in [AuthUser], or `null` when signed out.
final authStateProvider = StreamProvider<AuthUser?>((ref) {
  return ref.watch(authRepositoryProvider).watchAuthState();
});

/// Live API-22 stream of the signed-in user's own [UserAccount] profile, or
/// `null` once the server confirms that there is none.
///
/// Failed reads stay visible until the person retries or the connection
/// returns, when [OfflineGuard] attaches the same stream again.
final userProfileProvider = StreamProvider<UserAccount?>((ref) {
  // Only another account needs another read. Reading the same one again, as
  // "Check again" does, must not send the session back to loading.
  final uid = ref.watch(authStateProvider.select((auth) => auth.value?.uid));
  if (uid == null) return Stream.value(null);
  final repository = ref.watch(authRepositoryProvider);
  final profiles = StreamController<UserAccount?>();

  // A device cache without a profile proves nothing: treating it as "no
  // profile" could register an account twice. Wait for the server, and report
  // a failed read once the app is offline and the server can't answer. After
  // the server has answered, a reconnect may serve that empty cache again
  // before the fresh snapshot, which says nothing new.
  var serverAnswered = false;
  var awaitingServer = false;
  void failIfOffline() {
    if (!awaitingServer || !ref.read(offlineGuardProvider).isOffline) return;
    awaitingServer = false;
    profiles.addError(const ApiFailure(errorCode: 'service_unavailable'));
  }

  ref.listen(offlineGuardProvider, (_, _) => failIfOffline());
  final subscription = ref
      .read(offlineGuardProvider.notifier)
      .watch(() => repository.watchUserProfile(uid))
      .listen((snapshot) {
        final isEmptyCache = snapshot.data == null && snapshot.isFromCache;
        if (isEmptyCache && serverAnswered) return;
        serverAnswered |= !snapshot.isFromCache;
        awaitingServer = isEmptyCache;
        if (awaitingServer) {
          failIfOffline();
        } else {
          profiles.add(snapshot.data);
        }
      }, onError: profiles.addError);
  ref.onDispose(() {
    unawaited(subscription.cancel());
    unawaited(profiles.close());
  });
  return profiles.stream;
}, retry: (_, _) => null);

/// The account's session exactly as the Auth and own-profile streams report it.
///
/// Screens and guards read `sessionStateProvider` instead, which keeps a form
/// in place while its own submission changes this one.
final accountSessionProvider = Provider<SessionState>((ref) {
  final authAsync = ref.watch(authStateProvider);
  final user = authAsync.value;
  final profileAsync = ref.watch(userProfileProvider);
  // Treat a profile belonging to a previously signed-in user as loading while
  // the new uid's stream attaches, avoiding a transient needs-role flash.
  final hasStaleProfile =
      user != null &&
      profileAsync.hasValue &&
      profileAsync.value != null &&
      profileAsync.value!.uid != user.uid;
  return deriveSessionState(
    authLoading: !authAsync.hasValue && authAsync.isLoading,
    user: user,
    // Retry keeps the previous error while it loads, so loading comes first.
    profileLoading: user != null && (profileAsync.isLoading || hasStaleProfile),
    profileFailed: profileAsync.hasError,
    profile: profileAsync.value,
  );
});

/// Waits until the signed-in account's session is [settled], or until nobody is
/// signed in any more.
Future<SessionState> accountSessionAfter(
  Ref ref,
  bool Function(SessionState session) settled,
) async {
  final result = Completer<SessionState>();
  void check() {
    final session = ref.read(accountSessionProvider);
    // Reading it can recompute it and run this check again first.
    if (result.isCompleted) return;
    // The Auth stream reports new credentials just after the call returns, so
    // a signed-out session only counts when nobody is signed in.
    final done = session is SessionSignedOut
        ? ref.read(authRepositoryProvider).currentUser == null
        : settled(session);
    if (done) result.complete(session);
  }

  final subscriptions = [
    ref.listen(accountSessionProvider, (_, _) => check()),
    ref.listen(authStateProvider, (_, _) => check()),
  ];
  check();
  try {
    return await result.future;
  } finally {
    for (final subscription in subscriptions) {
      subscription.close();
    }
  }
}

/// Reads one live server snapshot of [UserAccount] from [read], failing with
/// `service_unavailable` when the stream falls back to cache, errors, closes,
/// or [cutOff] fires first.
Future<UserAccount?> askServerProfile(
  Stream<LiveSnapshot<UserAccount?>> read,
  Future<Never> cutOff,
) async {
  const unavailable = ApiFailure(errorCode: 'service_unavailable');
  final answer = Completer<UserAccount?>();
  void fail(Object error) {
    if (!answer.isCompleted) answer.completeError(error);
  }

  final subscription = read.listen(
    (snapshot) {
      if (answer.isCompleted) return;
      if (!snapshot.isFromCache) return answer.complete(snapshot.data);
      if (snapshot.serverAttempted) fail(unavailable);
    },
    onError: fail,
    onDone: () => fail(unavailable),
  );
  try {
    return await Future.any([answer.future, cutOff]);
  } finally {
    unawaited(subscription.cancel());
  }
}

/// Runs [check] with a `cutOff` future that fails when the connection drops,
/// the owning [Ref] disposes, or the subscription returned by [watchStop]
/// triggers cancellation.
Future<T> runUntilCheckCutOff<T>(
  Ref ref, {
  required void Function() Function(void Function() cancel) watchStop,
  required Future<T> Function(Future<Never> cutOff) check,
}) async {
  const unavailable = ApiFailure(errorCode: 'service_unavailable');
  final cutOff = Completer<Never>();
  void end() {
    if (!cutOff.isCompleted) cutOff.completeError(unavailable);
  }

  cutOff.future.ignore();
  final offlineSub = ref.listen(offlineGuardProvider, (_, next) {
    if (next.isOffline) end();
  });
  final stopState = watchStop(end);
  ref.onDispose(end);
  try {
    return await check(cutOff.future);
  } finally {
    offlineSub.close();
    stopState();
  }
}

/// In-memory `uid` of a Service Provider whose Organization membership ended
/// during the current app session (R-04, story 53). Never persisted.
final accessEndedNoticeProvider =
    NotifierProvider<AccessEndedNoticeController, String?>(
      AccessEndedNoticeController.new,
    );

final class AccessEndedNoticeController extends Notifier<String?> {
  @override
  String? build() => null;

  void markEndedFor(String uid) => state = uid;

  void clear() => state = null;
}
