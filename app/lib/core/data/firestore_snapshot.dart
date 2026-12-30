import 'dart:async';

import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;

/// Default wait before marking an initial cached-only Firestore snapshot as
/// having attempted server sync (`AD-12`, `TR-06`).
const Duration firestoreInitialServerCheckTimeout = Duration(seconds: 10);

/// Translates Firestore snapshot stream errors into canonical [ApiFailure]s.
///
/// When [isCustomer] returns `true` on `permission-denied`, maps to
/// `forbidden_role` so Service Provider-only reads still report role denial
/// accurately without bypassing server `Access Rules`.
ApiFailure mapFirestoreStreamError(
  Object error, {
  bool userProfileScope = false,
  bool Function()? isCustomer,
}) {
  if (error is ApiFailure) return error;
  if (error is FirebaseException) {
    if (error.code.toLowerCase() == 'permission-denied' &&
        (isCustomer?.call() ?? false)) {
      return const ApiFailure(errorCode: 'forbidden_role');
    }
    return mapFirestoreException(error, userProfileScope: userProfileScope);
  }
  return const ApiFailure(errorCode: 'internal_error');
}

/// Converts raw `(data, isFromCache)` snapshot events into [LiveSnapshot]s
/// while guaranteeing `serverAttempted` flips to `true` after [timeout] if the
/// initial server check neither succeeds nor errors (`AD-12`, `TR-06`).
Stream<LiveSnapshot<T>> applyInitialServerAttemptTimeout<T>(
  Stream<({T data, bool isFromCache})> source, {
  Duration timeout = firestoreInitialServerCheckTimeout,
}) => Stream<LiveSnapshot<T>>.multi((controller) {
  var serverAttempted = false;
  var hasLatest = false;
  T? latestData;
  var closed = false;
  Timer? timer;

  void cancelTimer() {
    timer?.cancel();
    timer = null;
  }

  timer = Timer(timeout, () {
    if (closed || serverAttempted) return;
    serverAttempted = true;
    if (hasLatest) {
      controller.add(
        LiveSnapshot<T>(
          latestData as T,
          isFromCache: true,
          serverAttempted: true,
        ),
      );
    } else {
      controller.addError(const ApiFailure(errorCode: 'service_unavailable'));
    }
  });

  final subscription = source.listen(
    (event) {
      if (closed) return;
      if (!event.isFromCache && !serverAttempted) {
        serverAttempted = true;
        cancelTimer();
      }
      hasLatest = true;
      latestData = event.data;
      controller.add(
        LiveSnapshot<T>(
          event.data,
          isFromCache: event.isFromCache,
          serverAttempted: serverAttempted,
        ),
      );
    },
    onError: (Object error, StackTrace stackTrace) {
      if (closed) return;
      if (!serverAttempted) {
        serverAttempted = true;
        cancelTimer();
      }
      controller.addError(error, stackTrace);
    },
    onDone: () {
      if (closed) return;
      closed = true;
      cancelTimer();
      unawaited(controller.close());
    },
  );

  controller.onCancel = () {
    closed = true;
    cancelTimer();
    return subscription.cancel();
  };
});

/// Combines two metadata-aware [LiveSnapshot] streams so callers only unlock
/// mutations once **every** constituent stream has confirmed server data
/// (`AD-12`, `TR-06`):
///
/// - `isFromCache` is `true` whenever **any** constituent snapshot is cached.
/// - `serverAttempted` is `true` only once **all** constituent snapshots have
///   attempted server sync.
///
/// Any error from either stream tears down both subscriptions and propagates
/// immediately so live access revocation closes composed views at once.
Stream<LiveSnapshot<R>> combineLiveSnapshots<A, B, R>(
  Stream<LiveSnapshot<A>> first,
  Stream<LiveSnapshot<B>> second,
  R Function(A first, B second) combine,
) => Stream<LiveSnapshot<R>>.multi((controller) {
  LiveSnapshot<A>? latestA;
  LiveSnapshot<B>? latestB;
  var doneA = false;
  var doneB = false;
  var closed = false;
  StreamSubscription<LiveSnapshot<A>>? subA;
  StreamSubscription<LiveSnapshot<B>>? subB;

  Future<void> cancelAll() => Future.wait<void>([
    if (subA != null) subA.cancel(),
    if (subB != null) subB.cancel(),
  ]);

  void fail(Object error, StackTrace stackTrace) {
    if (closed) return;
    closed = true;
    controller.addError(error, stackTrace);
    unawaited(cancelAll());
    unawaited(controller.close());
  }

  void emitIfReady() {
    if (closed) return;
    final a = latestA;
    final b = latestB;
    if (a == null || b == null) return;
    controller.add(
      LiveSnapshot<R>(
        combine(a.data, b.data),
        isFromCache: a.isFromCache || b.isFromCache,
        serverAttempted: a.serverAttempted && b.serverAttempted,
      ),
    );
  }

  void maybeClose() {
    if (closed) return;
    final starved = (doneA && latestA == null) || (doneB && latestB == null);
    if (starved || (doneA && doneB)) {
      closed = true;
      unawaited(cancelAll());
      unawaited(controller.close());
    }
  }

  subA = first.listen(
    (snapshot) {
      if (closed) return;
      latestA = snapshot;
      emitIfReady();
    },
    onError: fail,
    onDone: () {
      doneA = true;
      maybeClose();
    },
  );

  subB = second.listen(
    (snapshot) {
      if (closed) return;
      latestB = snapshot;
      emitIfReady();
    },
    onError: fail,
    onDone: () {
      doneB = true;
      maybeClose();
    },
  );

  controller.onCancel = () {
    closed = true;
    return cancelAll();
  };
});
