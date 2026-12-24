import 'package:dawr/core/core.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart' show closeApp;
import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/screen_checks.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart' show joinBehind;

void main() {
  Future<void> pump(
    WidgetTester tester,
    ScreenLook look,
    FakeNotificationPermission permission,
  ) {
    final auth = customerAuth(FixedClock(DateTime.utc(2026)));
    addTearDown(auth.dispose);
    return look.pump(
      tester,
      authRepository: auth,
      notificationPermission: permission,
      deviceSettings: FakeDeviceSettings(opens: false),
    );
  }

  eachScreenVariant('the explanation and each of its outcomes', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final permission = FakeNotificationPermission(NotificationAccess.denied)
      ..answer = NotificationAccess.denied;
    await pump(tester, look, permission);
    await look.expectSound(
      tester,
      shows: [
        m.alertsIntroTitle,
        m.alertsIntroBody,
        m.alertsEnableAction,
        m.alertsNotNowAction,
      ],
    );

    await look.tap(tester, m.alertsEnableAction, settles: true);
    await look.expectSound(
      tester,
      shows: [
        m.alertsDeniedTitle,
        m.alertsDeniedBody,
        m.alertsContinueAction,
        m.alertsEnableAction,
      ],
      announces: m.alertsDeniedTitle,
    );

    permission.answer = NotificationAccess.permanentlyDenied;
    await look.tap(tester, m.alertsEnableAction);
    await look.tap(tester, m.alertsDeviceSettingsAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.alertsDeviceSettingsAction, m.alertsSettingsFailed],
      announces: null,
    );
    await closeApp(tester);
  });

  eachScreenVariant('the enabled and unavailable outcomes', (
    tester,
    look,
  ) async {
    final m = look.messages;
    for (final (answer, title, body) in [
      (NotificationAccess.granted, m.alertsEnabledTitle, m.alertsEnabledBody),
      (
        NotificationAccess.unavailable,
        m.alertsUnavailableTitle,
        m.alertsUnavailableBody,
      ),
    ]) {
      await pump(
        tester,
        look,
        FakeNotificationPermission(NotificationAccess.denied)..answer = answer,
      );
      await look.tap(tester, m.alertsEnableAction, settles: true);
      await look.expectSound(
        tester,
        shows: [title, body, m.alertsContinueAction],
        announces: title,
      );
      await closeApp(tester);
    }
  });

  eachScreenVariant('the reminder on Home and the Live Ticket', (
    tester,
    look,
  ) async {
    final m = look.messages;
    await pump(
      tester,
      look,
      FakeNotificationPermission(NotificationAccess.denied),
    );
    await look.tap(tester, m.alertsNotNowAction);
    await look.expectSound(
      tester,
      shows: [m.alertsOffNotice, m.alertsDeviceSettingsAction],
    );

    final backend = ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(fakeBackendProvider);
    final ticket = joinBehind(backend, 3, uid: 'c1');
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(ticket.ticketNumber));
    await look.expectSound(
      tester,
      shows: [m.alertsOffNotice, m.alertsDeviceSettingsAction],
      announces: null,
    );
    await look.tap(tester, m.alertsDeviceSettingsAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.alertsSettingsFailed],
      announces: null,
    );
    await closeApp(tester);
  });

  eachScreenVariant('the reminder where alerts cannot be delivered', (
    tester,
    look,
  ) async {
    final m = look.messages;
    await pump(
      tester,
      look,
      FakeNotificationPermission(NotificationAccess.unavailable),
    );
    await look.expectSound(
      tester,
      shows: ['${m.alertsUnavailableTitle}\n${m.alertsUnavailableBody}'],
    );
    expect(find.text(m.alertsDeviceSettingsAction), findsNothing);
    await closeApp(tester);
  });
}
