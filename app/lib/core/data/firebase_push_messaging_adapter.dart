import 'package:dawr/core/domain/push_messaging.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';

/// Method channel bridging Dart startup to Android's `NotificationManager`
/// channel registration (`dawr_queue_alerts`).
const String dawrNotificationsChannelName = 'dawr/notifications';

/// Production [PushMessagingAdapter] backed by `firebase_messaging` (`EXT-02`).
///
/// Hooks may be injected in tests so error classification and payload mapping
/// run deterministically without native Google Play Services.
final class FirebasePushMessagingAdapter implements PushMessagingAdapter {
  FirebasePushMessagingAdapter({
    this.messaging,
    this.registerChannel,
    this.readToken,
    this.tokenRefreshStream,
    this.readInitialMessage,
    this.messageOpenedAppStream,
    this.foregroundMessageStream,
    this.methodChannel = const MethodChannel(dawrNotificationsChannelName),
  });

  final FirebaseMessaging? messaging;
  final Future<void> Function()? registerChannel;
  final Future<String?> Function()? readToken;
  final Stream<String> Function()? tokenRefreshStream;
  final Future<RemoteMessage?> Function()? readInitialMessage;
  final Stream<RemoteMessage> Function()? messageOpenedAppStream;
  final Stream<RemoteMessage> Function()? foregroundMessageStream;
  final MethodChannel methodChannel;

  FirebaseMessaging get _client => messaging ?? FirebaseMessaging.instance;

  @override
  Future<void> registerNotificationChannel() async {
    try {
      if (registerChannel != null) {
        await registerChannel!();
        return;
      }
      await methodChannel.invokeMethod<void>('registerChannel', const {
        'channelId': fcmNotificationChannelId,
      });
    } on MissingPluginException {
      // Non-Android host or unit test environment.
    } on PlatformException {
      // Native MainActivity.onCreate also registers the channel directly.
    }
  }

  @override
  Future<PushTokenResult> getToken() async {
    try {
      // Backend API-02 / EV-03–07 uses classic FCM registration tokens rather
      // than opt-in FID registration (`register`/`onRegistered`).
      // ignore: deprecated_member_use
      final raw = await (readToken ?? _client.getToken)();
      final token = raw?.trim();
      if (token == null || token.isEmpty) {
        return const PushTokenTransientFailure();
      }
      return PushTokenAvailable(token);
    } on UnsupportedError {
      return const PushTokenUnavailable();
    } on MissingPluginException {
      return const PushTokenUnavailable();
    } on FirebaseException catch (error) {
      return isPermanentPushFailure(error.code, message: error.message)
          ? const PushTokenUnavailable()
          : const PushTokenTransientFailure();
    } on PlatformException catch (error) {
      return isPermanentPushFailure(error.code, message: error.message)
          ? const PushTokenUnavailable()
          : const PushTokenTransientFailure();
    } catch (_) {
      return const PushTokenTransientFailure();
    }
  }

  @override
  Stream<String> get onTokenRefresh =>
      // Backend API-02 / EV-03–07 uses classic FCM registration tokens rather
      // than opt-in FID registration (`register`/`onRegistered`).
      // ignore: deprecated_member_use
      (tokenRefreshStream ?? () => _client.onTokenRefresh)()
          .map((token) => token.trim())
          .where((token) => token.isNotEmpty);

  @override
  Future<PushMessage?> getInitialMessage() async {
    try {
      final message = await (readInitialMessage ?? _client.getInitialMessage)();
      return message == null ? null : remoteMessageToPushMessage(message);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<PushMessage> get onMessageOpenedApp =>
      (messageOpenedAppStream ?? () => FirebaseMessaging.onMessageOpenedApp)()
          .map(remoteMessageToPushMessage);

  @override
  Stream<PushMessage> get onMessage =>
      (foregroundMessageStream ?? () => FirebaseMessaging.onMessage)().map(
        remoteMessageToPushMessage,
      );
}

/// Converts a Firebase [RemoteMessage] into the pure [PushMessage] seam model.
PushMessage remoteMessageToPushMessage(RemoteMessage message) => PushMessage(
  messageId: message.messageId,
  sentAt: message.sentTime?.toUtc(),
  data: Map<String, Object?>.from(message.data),
);

/// Inert [PushMessagingAdapter] used in fake mode and widget tests where
/// Firebase is not initialized.
final class DisabledPushMessagingAdapter implements PushMessagingAdapter {
  const DisabledPushMessagingAdapter();

  @override
  Future<void> registerNotificationChannel() async {}

  @override
  Future<PushTokenResult> getToken() async => const PushTokenTransientFailure();

  @override
  Stream<String> get onTokenRefresh => const Stream.empty();

  @override
  Future<PushMessage?> getInitialMessage() async => null;

  @override
  Stream<PushMessage> get onMessageOpenedApp => const Stream.empty();

  @override
  Stream<PushMessage> get onMessage => const Stream.empty();
}
