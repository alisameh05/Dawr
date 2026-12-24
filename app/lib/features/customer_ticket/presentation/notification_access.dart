import 'package:dawr/core/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The notification permission as last read, read again whenever the app
/// resumes because it can be changed in device settings.
final notificationAccessProvider =
    AsyncNotifierProvider<NotificationAccessNotifier, NotificationAccess>(
      NotificationAccessNotifier.new,
    );

final class NotificationAccessNotifier
    extends AsyncNotifier<NotificationAccess> {
  /// Moves on with every read and request, so that a slow read can't undo
  /// what was learned after it began.
  int _revision = 0;

  @override
  Future<NotificationAccess> build() {
    final lifecycle = AppLifecycleListener(onResume: _readAgain);
    ref.onDispose(lifecycle.dispose);
    return _read();
  }

  Future<NotificationAccess> _read() async {
    try {
      return await ref.read(notificationPermissionProvider).readStatus();
    } catch (_) {
      return NotificationAccess.unavailable;
    }
  }

  Future<void> _readAgain() async {
    final revision = ++_revision;
    final access = await _read();
    if (ref.mounted && revision == _revision) state = AsyncData(access);
  }

  /// Shows Android's prompt, or returns at once if Android won't show it.
  Future<NotificationAccess> request() async {
    _revision++;
    final result = await ref.read(notificationPermissionProvider).request();
    if (ref.mounted) {
      // Also outdates reads that began while the request was open.
      _revision++;
      state = AsyncData(result);
    }
    return result;
  }
}

/// Whether alerts need the app open, so a reminder is owed.
final alertsOffProvider = Provider<bool>((ref) {
  final access = ref.watch(notificationAccessProvider).value;
  return access != null && access != NotificationAccess.granted;
});

/// Whether this device has already shown the explanation. Only that is stored.
final alertsExplainedProvider = AsyncNotifierProvider<AlertsExplained, bool>(
  AlertsExplained.new,
);

final class AlertsExplained extends AsyncNotifier<bool> {
  static const _key = 'alerts.explained';

  @override
  Future<bool> build() async {
    try {
      return await ref.watch(preferencesStoreProvider).readString(_key) ==
          'true';
    } catch (_) {
      // Better to skip it than to show it on every launch.
      return true;
    }
  }

  Future<void> markExplained() async {
    state = const AsyncData(true);
    try {
      await ref.read(preferencesStoreProvider).writeString(_key, 'true');
    } catch (_) {
      // It still shows only once while the app is running.
    }
  }
}
