import 'dart:async';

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
  DateTime? lastSyncedAt,
});

final class OfflineGuard extends Notifier<OfflineState> {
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
      if (reconnecting) {
        for (final read in _reads) {
          read.reconnecting = true;
          read.reconnect();
        }
      }
      _publish();
    });
    return (isOffline: false, canMutate: false, lastSyncedAt: null);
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
    late T readable;
    late final _LiveRead read;

    void attach() {
      final current = ++generation;
      unawaited(subscription?.cancel());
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
            read.reconnecting = false;
            read.syncedAt = ref.read(clockProvider).now();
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
          if (hasValue && (_online == false || read.reconnecting)) return;
          output.addError(error, stack);
        },
      );
    }

    read = _LiveRead(attach);
    scheduleMicrotask(() {
      if (canceled || !ref.mounted) return;
      _reads.add(read);
      attach();
      _publish();
    });
    output.onCancel = () {
      canceled = true;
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
        _reads.every((read) => !read.isFromCache && read.syncedAt != null);
    if (canMutate && _reads.isNotEmpty) {
      _lastSyncedAt = _reads
          .map((read) => read.syncedAt!)
          .reduce((first, second) => first.isAfter(second) ? first : second);
    }
    state = (
      isOffline: offline,
      canMutate: canMutate,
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
  DateTime? syncedAt;
}
