import 'dart:async';

import 'package:dawr/core/core.dart';

/// Android's notification permission, as a test scripts it.
final class FakeNotificationPermission implements NotificationPermission {
  FakeNotificationPermission([this.status = NotificationAccess.granted]);

  /// What a status read reports.
  NotificationAccess status;

  /// What the next request answers. Granting changes [status]; any other
  /// answer leaves it, as Android reads every refusal back as denied.
  NotificationAccess answer = NotificationAccess.granted;

  /// Hold a read or a request until the test completes it.
  Completer<void>? readGate;
  Completer<void>? requestGate;

  int requests = 0;

  @override
  Future<NotificationAccess> readStatus() async {
    final seen = status;
    await readGate?.future;
    return seen;
  }

  @override
  Future<NotificationAccess> request() async {
    requests++;
    await requestGate?.future;
    final result = answer;
    if (result == NotificationAccess.granted) status = result;
    return result;
  }
}

final class FakeDeviceSettings implements DeviceSettingsOpener {
  FakeDeviceSettings({this.opens = true});

  bool opens;
  int openings = 0;

  @override
  Future<bool> openAppSettings() async {
    openings++;
    return opens;
  }
}
