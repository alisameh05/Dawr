import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart';
import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/ticket_harness.dart';
import 'support/variants.dart';

final _explanation = find.byKey(const Key('alerts_explanation_screen'));

const _offNotice = 'Alerts only work while the app is open.';

/// Android before anyone has answered: a status read says denied.
FakeNotificationPermission _notAsked() =>
    FakeNotificationPermission(NotificationAccess.denied);

/// Opens the app as a Customer who is already signed in.
Future<void> _pumpCustomer(
  WidgetTester tester,
  NotificationPermission permission, {
  PreferencesStore? preferences,
  DeviceSettingsOpener? deviceSettings,
}) => pumpDawrApp(
  tester,
  authRepository: fakeAuth(signedInAs: AccountRole.customer),
  notificationPermission: permission,
  preferences: preferences,
  deviceSettings: deviceSettings,
);

void _sendToBackgroundAndBack(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  testWidgets(
    'a restored Customer is told why alerts help before Android asks',
    (tester) async {
      final permission = _notAsked();
      await pumpDawrApp(
        tester,
        authRepository: fakeAuth(signedInAs: AccountRole.customer),
        notificationPermission: permission,
      );

      expect(_explanation, findsOneWidget);
      expect(find.text('Know when to move'), findsOneWidget);
      expect(
        find.text('Get notified as your turn approaches and when called.'),
        findsOneWidget,
      );
      expect(permission.requests, 0);

      await tapButton(tester, 'Not now');
      expect(customerHome, findsOneWidget);
      expect(permission.requests, 0);
      await closeApp(tester);
    },
  );

  testWidgets('allowing notifications reports that alerts are on', (
    tester,
  ) async {
    final permission = _notAsked();
    await _pumpCustomer(tester, permission);

    await tapButton(tester, 'Enable notifications');
    expect(permission.requests, 1);
    expect(find.text('Alerts enabled'), findsOneWidget);
    expect(
      find.text('Alerts are on even when the app is closed.'),
      findsOneWidget,
    );

    await tapButton(tester, 'Continue to Home');
    expect(customerHome, findsOneWidget);
    expect(find.text(_offNotice), findsNothing);
    expect(find.text('Device settings'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('a refusal can be asked again until Android stops asking', (
    tester,
  ) async {
    final permission = _notAsked()..answer = NotificationAccess.denied;
    final settings = FakeDeviceSettings();
    await _pumpCustomer(tester, permission, deviceSettings: settings);

    await tapButton(tester, 'Enable notifications');
    expect(find.text('Alerts only while app is open'), findsOneWidget);
    expect(
      find.text(
        'You can turn on notifications anytime in your device settings.',
      ),
      findsOneWidget,
    );
    expect(find.text('Device settings'), findsNothing);
    expect(permission.requests, 1);

    permission.answer = NotificationAccess.permanentlyDenied;
    await tapButton(tester, 'Enable notifications');
    expect(permission.requests, 2);
    expect(find.text('Enable notifications'), findsNothing);
    // The read that follows a resume says only "denied" again.
    _sendToBackgroundAndBack(tester);
    await tester.pumpAndSettle();
    await tapButton(tester, 'Device settings');
    expect(settings.openings, 1);

    await tapButton(tester, 'Continue to Home');
    expect(customerHome, findsOneWidget);
    expect(permission.requests, 2);
    await closeApp(tester);
  });

  for (final (way, signUp) in <(String, Future<void> Function(WidgetTester))>[
    (
      'email',
      (tester) async {
        await openRegister(tester, AccountRole.customer);
        await fillRegister(tester);
        await tapButton(tester, en.registerCustomerAction);
      },
    ),
    (
      'Google',
      (tester) async {
        await openRegister(tester, AccountRole.customer);
        final google = const PaperPassFormat('en').identifier('Google');
        await scrollAndTap(tester, find.text(en.continueWithGoogle(google)));
      },
    ),
  ]) {
    testWidgets('a Customer who registers with $way is told too', (
      tester,
    ) async {
      final permission = _notAsked();
      await pumpDawrApp(
        tester,
        authRepository: fakeAuth(),
        notificationPermission: permission,
      );
      expect(_explanation, findsNothing);

      await signUp(tester);
      expect(_explanation, findsOneWidget);
      expect(permission.requests, 0);
      await closeApp(tester);
    });
  }

  testWidgets('Staff, Admins, new providers and visitors are never told', (
    tester,
  ) async {
    for (final user in [null, 'new', 'provider', 'staff', 'admin']) {
      final permission = _notAsked();
      await const Look(
        'en',
        Brightness.light,
        1,
      ).pump(tester, user: user, notificationPermission: permission);
      expect(_explanation, findsNothing, reason: '$user');
      await closeApp(tester);
    }
  });

  final outcomes = <String, (NotificationAccess?, String)>{
    'skipped': (null, 'Not now'),
    'granted': (NotificationAccess.granted, 'Continue to Home'),
    'denied': (NotificationAccess.denied, 'Continue to Home'),
    'permanently denied': (
      NotificationAccess.permanentlyDenied,
      'Continue to Home',
    ),
  };
  for (final MapEntry(key: outcome, value: (answer, leave))
      in outcomes.entries) {
    testWidgets('once $outcome, the next launch does not ask again', (
      tester,
    ) async {
      final preferences = MemoryPreferences();
      final permission = _notAsked();
      await _pumpCustomer(tester, permission, preferences: preferences);
      if (answer != null) {
        permission.answer = answer;
        await tapButton(tester, 'Enable notifications');
      }
      await tapButton(tester, leave);
      expect(customerHome, findsOneWidget);
      // Nothing of the answer is kept, only that the explanation was shown.
      expect(preferences.values, {'alerts.explained': 'true'});
      await closeApp(tester);

      // A device where notifications are off again, as after a reset.
      await _pumpCustomer(tester, _notAsked(), preferences: preferences);
      expect(customerHome, findsOneWidget);
      expect(_explanation, findsNothing);
      await closeApp(tester);
    });
  }

  testWidgets('a device that already allows notifications skips the step', (
    tester,
  ) async {
    final preferences = MemoryPreferences();
    await _pumpCustomer(
      tester,
      FakeNotificationPermission(),
      preferences: preferences,
    );
    expect(customerHome, findsOneWidget);
    expect(_explanation, findsNothing);
    expect(preferences.values, isEmpty);
    await closeApp(tester);
  });

  testWidgets('while alerts are off, Home and the Live Ticket say so and link '
      'to device settings', (tester) async {
    final permission = _notAsked();
    final settings = FakeDeviceSettings();
    final backend = await pumpCustomer(
      tester,
      notificationPermission: permission,
      deviceSettings: settings,
    );
    await tapButton(tester, 'Not now');
    expect(find.text(_offNotice), findsOneWidget);
    await tapVisible(tester, find.text('Device settings'));
    expect(settings.openings, 1);

    final ticket = joinBehind(backend, 3);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    expect(find.text(_offNotice), findsOneWidget);
    await tapVisible(tester, find.text('Device settings'));
    expect(settings.openings, 2);

    // Allowed in device settings.
    permission.status = NotificationAccess.granted;
    _sendToBackgroundAndBack(tester);
    await tester.pumpAndSettle();
    expect(find.text(_offNotice), findsNothing);
    await goBack(tester);
    expect(customerHome, findsOneWidget);
    expect(find.text(_offNotice), findsNothing);

    // Turned off again while using the app: nobody is pulled away.
    permission.status = NotificationAccess.denied;
    _sendToBackgroundAndBack(tester);
    await tester.pumpAndSettle();
    expect(customerHome, findsOneWidget);
    expect(_explanation, findsNothing);
    expect(find.text(_offNotice), findsOneWidget);
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
    expect(find.text(_offNotice), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('settings that cannot be opened are explained in place', (
    tester,
  ) async {
    await _pumpCustomer(
      tester,
      _notAsked(),
      deviceSettings: FakeDeviceSettings(opens: false),
    );
    await tapButton(tester, 'Not now');
    await tapVisible(tester, find.text('Device settings'));

    expect(customerHome, findsOneWidget);
    expect(
      find.text(
        'We couldn’t open device settings. Open them from your phone’s '
        'Settings app.',
      ),
      findsOneWidget,
    );
    await closeApp(tester);
  });

  testWidgets('a device without background alerts says so, with nothing to '
      'change', (tester) async {
    await _pumpCustomer(
      tester,
      FakeNotificationPermission(NotificationAccess.unavailable),
    );

    expect(customerHome, findsOneWidget);
    expect(_explanation, findsNothing);
    expect(
      find.textContaining('Background alerts unavailable'),
      findsOneWidget,
    );
    expect(
      find.textContaining('In-app alerts still work while Dawr is open.'),
      findsOneWidget,
    );
    expect(find.text('Device settings'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('alerts allowed in device settings while the explanation is open '
      'show as enabled', (tester) async {
    final permission = _notAsked();
    await _pumpCustomer(tester, permission);

    permission.status = NotificationAccess.granted;
    _sendToBackgroundAndBack(tester);
    await tester.pumpAndSettle();

    expect(find.text('Alerts enabled'), findsOneWidget);
    expect(permission.requests, 0);
    await closeApp(tester);
  });

  testWidgets('a status read that began earlier does not undo the answer', (
    tester,
  ) async {
    final permission = _notAsked();
    await _pumpCustomer(tester, permission);

    final slowRead = permission.readGate = Completer<void>();
    _sendToBackgroundAndBack(tester);
    await tapButton(tester, 'Enable notifications');
    slowRead.complete();
    await tester.pumpAndSettle();

    expect(find.text('Alerts enabled'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('a request whose answer never comes does not trap anyone', (
    tester,
  ) async {
    final permission = _notAsked()..requestGate = Completer<void>();
    await _pumpCustomer(tester, permission);

    await tapButton(tester, 'Enable notifications');
    expect(isButtonEnabled(tester, 'Enable notifications'), isFalse);
    await tester.tap(find.text('Enable notifications'));
    expect(permission.requests, 1);

    await tapButton(tester, 'Not now');
    expect(customerHome, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('a request that finds no way to deliver says so', (tester) async {
    final permission = _notAsked()..answer = NotificationAccess.unavailable;
    await _pumpCustomer(tester, permission);

    await tapButton(tester, 'Enable notifications');
    expect(find.text('Background alerts unavailable'), findsOneWidget);
    expect(
      find.text('In-app alerts still work while Dawr is open.'),
      findsOneWidget,
    );
    expect(find.text('Enable notifications'), findsNothing);
    expect(find.text('Device settings'), findsNothing);

    await tapButton(tester, 'Continue to Home');
    expect(customerHome, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('system Back leaves the explanation without asking', (
    tester,
  ) async {
    final permission = _notAsked();
    await _pumpCustomer(tester, permission);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(customerHome, findsOneWidget);
    expect(permission.requests, 0);
    await closeApp(tester);
  });

  testWidgets('a link to a Ticket waits behind the explanation, and Home never '
      'shows first', (tester) async {
    final permission = _notAsked()..readGate = Completer<void>();
    await pumpDawrApp(
      tester,
      authRepository: fakeAuth(signedInAs: AccountRole.customer),
      notificationPermission: permission,
      initialLocation: AppRoutes.customerTicket('t1'),
      settle: false,
    );
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(customerHome, findsNothing);
    }
    expect(launchScreen, findsOneWidget);

    permission.readGate!.complete();
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(customerHome, findsNothing);
    }
    expect(_explanation, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('once explained, a link to a Ticket opens it with alerts off', (
    tester,
  ) async {
    await pumpDawrApp(
      tester,
      authRepository: fakeAuth(signedInAs: AccountRole.customer),
      notificationPermission: _notAsked(),
      preferences: MemoryPreferences({'alerts.explained': 'true'}),
      initialLocation: AppRoutes.customerTicket('t1'),
    );

    expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
    expect(_explanation, findsNothing);
    await closeApp(tester);
  });

  testWidgets('a turn alert still shows and chimes with notifications denied', (
    tester,
  ) async {
    final chime = _CaptureChime();
    final backend = await pumpCustomer(
      tester,
      chime: chime,
      notificationPermission: _notAsked(),
    );
    await tapButton(tester, 'Not now');
    final ticket = joinBehind(backend, 0);
    await tester.pumpAndSettle();
    backend.callNext(ticket.queueId);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(StatusBanner),
        matching: find.textContaining('It’s your turn'),
      ),
      findsOneWidget,
    );
    expect(chime.played, contains(startsWith('called:')));
    await closeApp(tester);
  });

  testWidgets('each change is read out once, and opening the explanation or '
      'seeing the reminder is not a change', (tester) async {
    final semantics = tester.ensureSemantics();
    final permission = _notAsked()..answer = NotificationAccess.denied;
    await _pumpCustomer(tester, permission);
    expect(announced(tester), isEmpty);

    await tapButton(tester, 'Enable notifications');
    expect(announced(tester), ['Alerts only while app is open']);

    permission.status = NotificationAccess.granted;
    _sendToBackgroundAndBack(tester);
    await tester.pumpAndSettle();
    expect(announced(tester), ['Alerts enabled']);

    permission.status = NotificationAccess.denied;
    _sendToBackgroundAndBack(tester);
    await tester.pumpAndSettle();
    await tapButton(tester, 'Continue to Home');
    expect(find.text(_offNotice), findsOneWidget);
    expect(announced(tester), isEmpty);
    semantics.dispose();
    await closeApp(tester);
  });

  testWidgets('settings that cannot be opened from the explanation say so', (
    tester,
  ) async {
    final permission = _notAsked()
      ..answer = NotificationAccess.permanentlyDenied;
    await _pumpCustomer(
      tester,
      permission,
      deviceSettings: FakeDeviceSettings(opens: false),
    );
    await tapButton(tester, 'Enable notifications');
    await tapButton(tester, 'Device settings');

    expect(
      find.textContaining('We couldn’t open device settings.'),
      findsOneWidget,
    );
    expect(isButtonEnabled(tester, 'Continue to Home'), isTrue);
    await closeApp(tester);
  });
}

final class _CaptureChime implements ChimePlayer {
  final played = <String>[];

  @override
  Future<void> play(String eventId) async => played.add(eventId);
}
