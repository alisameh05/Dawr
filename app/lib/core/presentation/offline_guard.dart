import 'dart:async';

import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/presentation/device_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared source of mutation permission for commands and their UI controls.
/// Read [OfflineState.canMutate] again immediately before executing a command.
final offlineGuardProvider = NotifierProvider<OfflineGuard, OfflineState>(
  OfflineGuard.new,
);

typedef OfflineState = ({
  bool isOffline,
  bool canMutate,

  /// A live read failed. Without it, [canMutate] false and online means the
  /// reads have yet to answer.
  bool readFailed,
  DateTime? lastSyncedAt,
});

final class OfflineGuard extends Notifier<OfflineState> {
  static const _retrySeconds = [1, 2, 4, 8, 16, 30];

  /// Answers that say the read itself is not allowed or not possible, which an
  /// outage cannot explain.
  static const _refusals = {
    'unauthenticated',
    'app_check_failed',
    'forbidden_role',
    'forbidden_org_access',
    'not_found',
    'invalid_input',
  };

  bool? _online;
  DateTime? _lastSyncedAt;
  final _reads = <_LiveRead>{};

  @override
  OfflineState build() {
    ref.listen(_connectivityProvider, (_, next) {
      final online = next.value;
      if (online == null || online == _online) return;
      final reconnecting = _online == false && online;
      _online = online;
      if (reconnecting) _reconnectReads();
      _publish();
    });
    return (
      isOffline: false,
      canMutate: false,
      readFailed: false,
      lastSyncedAt: null,
    );
  }

  /// Checks connectivity again and re-attaches every live read, keeping the
  /// values on screen. It only reads: no command is replayed.
  void refresh() {
    ref.invalidate(_connectivityProvider);
    _reconnectReads();
    _publish();
  }

  void _reconnectReads() {
    for (final read in _reads) {
      read.reconnect();
    }
  }

  /// Registers a live read for the lifetime of its subscription. Reconnect
  /// replaces the upstream subscription, retaining the value already on screen.
  Stream<LiveSnapshot<T>> watch<T>(
    Stream<LiveSnapshot<T>> Function() subscribe,
  ) => Stream.multi((output) {
    StreamSubscription<LiveSnapshot<T>>? subscription;
    var generation = 0;
    var hasValue = false;
    var canceled = false;
    var retryIndex = 0;
    Timer? retry;
    late T readable;
    late final _LiveRead read;
    late final void Function() attach;

    void failed(Object error, StackTrace stack) {
      final code = error is ApiFailure ? error.errorCode : null;
      // Until an outage is over, anything but a refusal is one more failed
      // attempt at ending it.
      final transient = switch (code) {
        'service_unavailable' || 'unavailable' || 'deadline_exceeded' => true,
        _ =>
          (_online == false || read.reconnecting) && !_refusals.contains(code),
      };
      read.failed = true;
      read.reconnecting = transient && (hasValue || read.reconnecting);
      if (!transient) {
        hasValue = false;
        read.isFromCache = false;
        retry?.cancel();
        retry = null;
      }
      _publish();
      if (!hasValue || !transient) output.addError(error, stack);
      if (read.reconnecting && _online != false) {
        retry ??= Timer(Duration(seconds: _retrySeconds[retryIndex]), () {
          retry = null;
          if (canceled || !ref.mounted || _online == false) return;
          if (retryIndex < _retrySeconds.length - 1) retryIndex++;
          attach();
        });
      }
    }

    attach = () {
      retry?.cancel();
      retry = null;
      final current = ++generation;
      var reportedFailure = false;
      unawaited(subscription?.cancel());
      try {
        subscription = subscribe().listen(
          (snapshot) {
            if (current != generation || canceled) return;
            if (_online == false) {
              // A disconnected fake may still emit. Keep the last readable value
              // on screen and let the fresh subscription advance it on reconnect.
              if (!hasValue) {
                hasValue = true;
                readable = snapshot.data;
                output.add(
                  LiveSnapshot(
                    snapshot.data,
                    isFromCache: true,
                    serverAttempted: false,
                  ),
                );
              }
              return;
            }
            if (!hasValue || !snapshot.isFromCache) readable = snapshot.data;
            hasValue = true;
            read.serverAttempted |=
                snapshot.serverAttempted || !snapshot.isFromCache;
            read.isFromCache = snapshot.isFromCache;
            if (!snapshot.isFromCache) {
              reportedFailure = false;
              read.reconnecting = false;
              read.failed = false;
              read.syncedAt = ref.read(clockProvider).now();
              retry?.cancel();
              retry = null;
              retryIndex = 0;
            }
            _publish();
            output.add(
              snapshot.isFromCache
                  ? LiveSnapshot(
                      readable,
                      isFromCache: true,
                      serverAttempted: snapshot.serverAttempted,
                    )
                  : snapshot,
            );
          },
          onError: (Object error, StackTrace stack) {
            if (current != generation || canceled) return;
            reportedFailure = true;
            failed(error, stack);
          },
          onDone: () {
            if (current != generation || canceled || reportedFailure) return;
            failed(
              const ApiFailure(errorCode: 'service_unavailable'),
              StackTrace.current,
            );
          },
        );
      } on Exception catch (error, stack) {
        failed(error, stack);
      }
    };

    read = _LiveRead(() {
      read.reconnecting = true;
      retryIndex = 0;
      attach();
    });
    scheduleMicrotask(() {
      if (canceled || !ref.mounted) return;
      _reads.add(read);
      attach();
      _publish();
    });
    output.onCancel = () {
      canceled = true;
      retry?.cancel();
      scheduleMicrotask(() {
        if (ref.mounted && _reads.remove(read)) _publish();
      });
      return subscription?.cancel();
    };
  });

  void _publish() {
    final offline =
        _online == false ||
        _reads.any(
          (read) =>
              read.reconnecting || (read.isFromCache && read.serverAttempted),
        );
    final canMutate =
        _online == true &&
        !offline &&
        _reads.every(
          (read) => !read.failed && !read.isFromCache && read.syncedAt != null,
        );
    if (canMutate && _reads.isNotEmpty) {
      _lastSyncedAt = _reads
          .map((read) => read.syncedAt!)
          .reduce((first, second) => first.isAfter(second) ? first : second);
    }
    state = (
      isOffline: offline,
      canMutate: canMutate,
      readFailed: _reads.any((read) => read.failed),
      lastSyncedAt: _lastSyncedAt,
    );
  }
}

final _connectivityProvider = StreamProvider<bool>((ref) {
  return ref.watch(connectivitySourceProvider).watchOnline().distinct();
});

final class _LiveRead {
  _LiveRead(this.reconnect);

  final void Function() reconnect;
  bool isFromCache = false;
  bool serverAttempted = false;
  bool reconnecting = false;
  bool failed = false;
  DateTime? syncedAt;
}
