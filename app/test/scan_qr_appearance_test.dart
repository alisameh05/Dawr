import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart' show closeApp;
import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/screen_checks.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart' show demoCustomer;

void main() {
  Future<({FakeCameraPermission camera, List<FakeQrScanner> scanners})> pump(
    WidgetTester tester,
    ScreenLook look, {
    CameraAccess initialCamera = CameraAccess.denied,
    bool settingsOpens = true,
    QrScannerState? startResult,
    Completer<void>? startGate,
  }) async {
    final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
    final auth = customerAuth(clock);
    final backend = FakeBackend(clock: clock);
    final repo = FakeCustomerTicketRepository(
      backend: backend,
      customerUid: demoCustomer,
      displayLabel: () => 'Nour',
    );
    final camera = FakeCameraPermission(initialCamera);
    final scanners = <FakeQrScanner>[];
    addTearDown(auth.dispose);
    addTearDown(backend.close);

    await look.pump(
      tester,
      authRepository: auth,
      customerRepository: repo,
      cameraPermission: camera,
      deviceSettings: FakeDeviceSettings(opens: settingsOpens),
      qrScannerFactory: () {
        final scanner = FakeQrScanner(startResult: startResult)
          ..startGate = startGate;
        scanners.add(scanner);
        return scanner;
      },
    );
    return (camera: camera, scanners: scanners);
  }

  eachScreenVariant('Home Scan QR beside Enter code and camera intro', (
    tester,
    look,
  ) async {
    final m = look.messages;
    await pump(tester, look, initialCamera: CameraAccess.denied);
    await look.expectSound(tester, shows: [m.scanQrAction, m.enterCodeAction]);

    await look.tap(tester, m.scanQrAction, settles: true);
    await look.expectSound(
      tester,
      shows: [
        m.scanCameraIntroTitle,
        m.scanCameraIntroBody,
        m.scanAllowCameraAction,
        m.enterCodeAction,
      ],
    );
    await closeApp(tester);
  });

  eachScreenVariant('camera denied and settings failure', (tester, look) async {
    final m = look.messages;
    final app = await pump(
      tester,
      look,
      initialCamera: CameraAccess.denied,
      settingsOpens: false,
    );
    app.camera.answer = CameraAccess.denied;
    await look.tap(tester, m.scanQrAction);
    await look.tap(tester, m.scanAllowCameraAction, settles: true);
    await look.expectSound(
      tester,
      shows: [
        m.scanCameraDeniedTitle,
        m.scanCameraDeniedBody,
        m.enterCodeAction,
        m.alertsDeviceSettingsAction,
      ],
      announces: m.scanCameraDeniedTitle,
    );

    await look.tap(tester, m.alertsDeviceSettingsAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.alertsSettingsFailed],
      announces: m.alertsSettingsFailed,
    );
    await closeApp(tester);
  });

  eachScreenVariant('camera opening, active, invalid and error states', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final gate = Completer<void>();
    final app = await pump(
      tester,
      look,
      initialCamera: CameraAccess.granted,
      startGate: gate,
    );
    await look.tap(tester, m.scanQrAction, settles: true);
    await look.expectSound(
      tester,
      shows: [
        m.scanCameraOpeningTitle,
        m.scanCameraOpeningBody,
        m.enterCodeAction,
      ],
      announces: m.scanCameraOpeningTitle,
    );
    expect(tester.binding.transientCallbackCount, 0);

    gate.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [m.scanCameraActive, m.scanCameraGuide, m.enterCodeAction],
      announces: m.scanCameraActive,
    );
    expect(tester.binding.transientCallbackCount, 0);

    app.scanners.single.emitPayload('https://evil.example/q/K7M4P9');
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [
        m.scanInvalidTitle,
        m.errorQueueCodeInvalid,
        m.scanRetryAction,
        m.enterCodeAction,
      ],
      announces: m.scanInvalidTitle,
    );

    // Valid URL format whose code is inactive/replaced shows preview error
    // with Retry scan and Enter code.
    await look.tap(tester, m.scanRetryAction);
    expect(tester.binding.transientCallbackCount, 0);
    app.scanners.last.emitPayload('${AppIdentity.hostingOrigin}/q/ZZZZZZ');
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [
        m.joinCodeInvalidTitle,
        m.errorQueueCodeInvalid,
        m.scanRetryAction,
        m.enterCodeAction,
      ],
      announces: m.joinCodeInvalidTitle,
    );
    await closeApp(tester);
  });

  eachScreenVariant('unavailable camera and start error states', (
    tester,
    look,
  ) async {
    final m = look.messages;
    await pump(tester, look, initialCamera: CameraAccess.unavailable);
    await look.tap(tester, m.scanQrAction, settles: true);
    await look.expectSound(
      tester,
      shows: [
        m.scanCameraUnavailableTitle,
        m.scanCameraUnavailableBody,
        m.enterCodeAction,
      ],
      announces: m.scanCameraUnavailableTitle,
    );
    await closeApp(tester);

    await pump(
      tester,
      look,
      initialCamera: CameraAccess.granted,
      startResult: QrScannerState.error,
    );
    await look.tap(tester, m.scanQrAction);
    expect(tester.binding.transientCallbackCount, 0);
    await look.expectSound(
      tester,
      shows: [
        m.scanCameraErrorTitle,
        m.scanCameraErrorBody,
        m.scanRetryAction,
        m.enterCodeAction,
      ],
      announces: m.scanCameraErrorTitle,
    );
    await closeApp(tester);
  });
}
