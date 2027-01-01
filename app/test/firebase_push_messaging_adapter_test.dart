import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/firebase_push_messaging_adapter.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'registerNotificationChannel invokes dawr/notifications with channelId',
    () async {
      const channel = MethodChannel(dawrNotificationsChannelName);
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final adapter = FirebasePushMessagingAdapter();
      await adapter.registerNotificationChannel();

      expect(calls, hasLength(1));
      expect(calls.single.method, 'registerChannel');
      expect(calls.single.arguments, {'channelId': fcmNotificationChannelId});
    },
  );

  test('registerNotificationChannel ignores MissingPluginException', () async {
    const channel = MethodChannel(dawrNotificationsChannelName);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => throw MissingPluginException(),
        );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final adapter = FirebasePushMessagingAdapter();
    await expectLater(adapter.registerNotificationChannel(), completes);
  });

  group('getToken classification', () {
    test('returns trimmed PushTokenAvailable for valid token', () async {
      final adapter = FirebasePushMessagingAdapter(
        readToken: () async => '  fcm_tok_123  ',
      );
      final result = await adapter.getToken();
      expect(result, isA<PushTokenAvailable>());
      expect((result as PushTokenAvailable).token, 'fcm_tok_123');
    });

    test(
      'returns PushTokenTransientFailure for null, empty, or network errors',
      () async {
        for (final read in <Future<String?> Function()>[
          () async => null,
          () async => '   ',
          () async => throw FirebaseException(
            plugin: 'firebase_messaging',
            code: 'service_not_available',
          ),
          () async => throw FirebaseException(
            plugin: 'firebase_messaging',
            code: 'unknown',
            message: 'java.io.IOException: SERVICE_NOT_AVAILABLE',
          ),
          () async => throw PlatformException(code: 'network-request-failed'),
          () async => throw TimeoutException('slow'),
        ]) {
          final adapter = FirebasePushMessagingAdapter(readToken: read);
          expect(await adapter.getToken(), isA<PushTokenTransientFailure>());
        }
      },
    );

    test(
      'returns PushTokenUnavailable for permanent Play Services failures',
      () async {
        for (final read in <Future<String?> Function()>[
          () async => throw FirebaseException(
            plugin: 'firebase_messaging',
            code: 'MISSING_INSTANCEID_SERVICE',
          ),
          () async => throw FirebaseException(
            plugin: 'firebase_messaging',
            code: 'unknown',
            message: 'java.io.IOException: MISSING_INSTANCEID_SERVICE',
          ),
          () async => throw PlatformException(code: 'SERVICE_MISSING'),
          () async => throw UnsupportedError('unsupported platform'),
          () async => throw MissingPluginException(),
        ]) {
          final adapter = FirebasePushMessagingAdapter(readToken: read);
          expect(await adapter.getToken(), isA<PushTokenUnavailable>());
        }
      },
    );
  });

  test(
    'streams trim refreshed tokens and map RemoteMessage payloads',
    () async {
      final tokenController = StreamController<String>();
      final openedController = StreamController<RemoteMessage>();
      final foregroundController = StreamController<RemoteMessage>();
      addTearDown(() async {
        await tokenController.close();
        await openedController.close();
        await foregroundController.close();
      });

      final adapter = FirebasePushMessagingAdapter(
        tokenRefreshStream: () => tokenController.stream,
        readInitialMessage: () async =>
            const RemoteMessage(messageId: 'm0', data: {'ticketId': 't_cold'}),
        messageOpenedAppStream: () => openedController.stream,
        foregroundMessageStream: () => foregroundController.stream,
      );

      final initial = await adapter.getInitialMessage();
      expect(initial?.messageId, 'm0');
      expect(initial?.data, {'ticketId': 't_cold'});

      final tokens = <String>[];
      final opened = <PushMessage>[];
      final foreground = <PushMessage>[];
      adapter.onTokenRefresh.listen(tokens.add);
      adapter.onMessageOpenedApp.listen(opened.add);
      adapter.onMessage.listen(foreground.add);

      tokenController
        ..add('   ')
        ..add('  tok_2  ');
      openedController.add(
        RemoteMessage(
          messageId: 'm1',
          sentTime: DateTime.utc(2026, 12, 30, 10, 5),
          data: const {'ticketId': 't_bg'},
        ),
      );
      foregroundController.add(
        const RemoteMessage(
          messageId: 'm2',
          data: {
            'eventType': 'queue_closed_canceled',
            'eventId': 'e2',
            'ticketId': 't_fg',
            'reason': 'midnight_reset',
          },
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(tokens, ['tok_2']);
      expect(opened.single.data['ticketId'], 't_bg');
      expect(opened.single.sentAt, DateTime.utc(2026, 12, 30, 10, 5));
      expect(foreground.single.data['reason'], 'midnight_reset');
    },
  );

  test('getInitialMessage returns null when platform call throws', () async {
    final adapter = FirebasePushMessagingAdapter(
      readInitialMessage: () async => throw PlatformException(code: 'boom'),
    );
    expect(await adapter.getInitialMessage(), isNull);
  });
}
