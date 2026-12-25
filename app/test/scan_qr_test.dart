import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/flaky_customer_ticket_repository.dart';
import 'support/join_harness.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';

typedef _ScanApp = ({
  FakeBackend backend,
  FlakyCustomerTicketRepository repository,
  FakeCameraPermission camera,
  FakeDeviceSettings settings,
  List<FakeQrScanner> scanners,
});

Future<_ScanApp> _pumpScanApp(
  WidgetTester tester, {
  CameraAccess initialCamera = CameraAccess.denied,
  bool settingsOpens = true,
  bool autoActivate = true,
  QrScannerState? startResult,
  Completer<void>? startGate,
  Completer<void>? stopGate,
  WidgetBuilder? previewBuilder,
  bool reduceMotion = true,
}) async {
  final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
  final auth = customerAuth(clock);
  final backend = FakeBackend(clock: clock);
  final inner = FakeCustomerTicketRepository(
    backend: backend,
    customerUid: demoCustomer,
    displayLabel: () => 'Nour',
  );
  final repository = FlakyCustomerTicketRepository(inner);
  final camera = FakeCameraPermission(initialCamera);
  final settings = FakeDeviceSettings(opens: settingsOpens);
  final scanners = <FakeQrScanner>[];

  addTearDown(auth.dispose);
  addTearDown(backend.close);
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

  await pumpDawrApp(
    tester,
    clock: clock,
    authRepository: auth,
    customerRepository: repository,
    cameraPermission: camera,
    deviceSettings: settings,
    reduceMotion: reduceMotion,
    qrScannerFactory: () {
      final scanner =
          FakeQrScanner(autoActivate: autoActivate, startResult: startResult)
            ..startGate = startGate
            ..stopGate = stopGate
            ..previewBuilder = previewBuilder;
      scanners.add(scanner);
      return scanner;
    },
  );

  return (
    backend: backend,
    repository: repository,
    camera: camera,
    settings: settings,
    scanners: scanners,
  );
}

void main() {
  testWidgets(
    'R-06 Home offers Scan QR beside Enter code and hides both at limit',
    (tester) async {
      final app = await _pumpScanApp(tester);
      expect(find.widgetWithText(DawrPrimaryButton, 'Scan QR'), findsOneWidget);
      expect(
        find.widgetWithText(DawrSecondaryButton, 'Enter code'),
        findsOneWidget,
      );

      for (final code in [
        FakeBackend.primaryCode,
        FakeBackend.longNameCode,
        FakeBackend.arabicOnlyCode,
      ]) {
        for (var guest = 0; guest < 5; guest++) {
          app.backend.joinQueue('g$guest', 'Guest', code);
        }
        app.backend.joinQueue(demoCustomer, 'Nour', code);
      }
      await tester.pumpAndSettle();
      expect(find.text('Scan QR'), findsNothing);
      expect(find.text('Enter code'), findsNothing);
      expect(find.textContaining('3 active tickets'), findsOneWidget);
    },
  );

  testWidgets('R-06 explains camera use before asking Android', (tester) async {
    final app = await _pumpScanApp(tester, initialCamera: CameraAccess.denied);
    await tapVisible(tester, find.text('Scan QR'));

    expect(find.text('Camera access for desk QR'), findsOneWidget);
    expect(
      find.textContaining('only to scan the venue desk QR sign'),
      findsOneWidget,
    );
    expect(app.camera.requests, 0);
    expect(app.scanners, isEmpty);

    await tapVisible(tester, find.text('Allow camera'));
    expect(app.camera.requests, 1);
    expect(app.scanners, hasLength(1));
    expect(app.scanners.single.startCalls, 1);
    expect(find.byKey(const Key('fake_qr_preview')), findsOneWidget);
    expect(find.text('Camera active'), findsOneWidget);
  });

  testWidgets(
    'R-08 camera denied leads with Enter code, offers Device settings, and re-reads on resume',
    (tester) async {
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.denied,
        settingsOpens: false,
      );
      app.camera.answer = CameraAccess.permanentlyDenied;
      await tapVisible(tester, find.text('Scan QR'));
      await tapVisible(tester, find.text('Allow camera'));

      expect(find.text('Camera is off'), findsOneWidget);
      expect(
        find.widgetWithText(DawrPrimaryButton, 'Enter code'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(DawrSecondaryButton, 'Device settings'),
        findsOneWidget,
      );

      await tapVisible(tester, find.text('Device settings'));
      expect(app.settings.openings, 1);
      expect(
        find.textContaining('couldn’t open device settings'),
        findsOneWidget,
      );

      // Simulate returning from Settings after granting Camera access.
      final readsBefore = app.camera.reads;
      app.camera.status = CameraAccess.granted;
      await _sendToBackground(tester);
      await _returnToForeground(tester);

      expect(app.camera.reads, greaterThan(readsBefore));
      expect(find.text('Camera active'), findsOneWidget);
      expect(app.scanners.single.startCalls, 1);
    },
  );

  testWidgets(
    'R-08 Enter code is available while camera starts and when no camera exists',
    (tester) async {
      final gate = Completer<void>();
      await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
        startGate: gate,
      );
      await tapVisible(tester, find.text('Scan QR'));

      expect(find.text('Preparing camera…'), findsOneWidget);
      expect(find.byKey(const Key('scan_sweep_line')), findsNothing);
      expect(find.text('Enter code'), findsOneWidget);

      await tapVisible(tester, find.text('Enter code'));
      expect(find.byKey(const Key('join_code_screen')), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      // Unavailable camera path.
      final unavailable = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.unavailable,
      );
      await tapVisible(tester, find.text('Scan QR'));
      expect(find.text('No camera available'), findsOneWidget);
      expect(
        find.widgetWithText(DawrPrimaryButton, 'Enter code'),
        findsOneWidget,
      );
      expect(unavailable.scanners, isEmpty);
    },
  );

  testWidgets(
    'API-15 invalid scanned payloads stop camera and never call lookupQueue',
    (tester) async {
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
      );
      await tapVisible(tester, find.text('Scan QR'));
      final scanner = app.scanners.single;

      for (final bad in [
        'https://evil.example/q/${FakeBackend.primaryCode}',
        'http://dawr-prod.web.app/q/${FakeBackend.primaryCode}',
        '${AppIdentity.hostingOrigin}/q/${FakeBackend.primaryCode}/extra',
        '${AppIdentity.hostingOrigin}/q/${FakeBackend.primaryCode}?x=1',
        '${AppIdentity.hostingOrigin}/q/${FakeBackend.primaryCode.toLowerCase()}',
        '${AppIdentity.hostingOrigin}/q/K7M0P9',
        'not-a-dawr-qr',
      ]) {
        final stopsBefore = scanner.stopCalls;
        scanner.emitPayload(bad);
        await tester.pumpAndSettle();

        expect(scanner.stopCalls, stopsBefore + 1, reason: bad);
        expect(
          find.text('QR code not recognized'),
          findsOneWidget,
          reason: bad,
        );
        expect(
          find.text(
            'This queue code is invalid or no longer active. Please check the code at the service desk.',
          ),
          findsOneWidget,
          reason: bad,
        );
        expect(find.widgetWithText(DawrPrimaryButton, 'Retry scan'), findsOne);
        expect(
          find.widgetWithText(DawrSecondaryButton, 'Enter code'),
          findsOne,
        );
        expect(app.repository.lookups, isEmpty, reason: bad);

        await tapVisible(tester, find.text('Retry scan'));
        expect(find.text('Camera active'), findsOneWidget, reason: bad);
      }
    },
  );

  testWidgets(
    'API-15 valid scan stops camera, opens preview straight away with exactly one lookup, and Back returns to scanning',
    (tester) async {
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
      );
      await tapVisible(tester, find.text('Scan QR'));
      final scanner = app.scanners.single;
      expect(scanner.startCalls, 1);

      const url = '${AppIdentity.hostingOrigin}/q/${FakeBackend.primaryCode}';
      // Simulate repeated frames from the camera.
      for (var i = 0; i < 10; i++) {
        scanner.emitPayload(url);
      }
      await tester.pumpAndSettle();

      expect(scanner.stopCalls, greaterThanOrEqualTo(1));
      expect(app.repository.lookups, [url]);
      expect(find.textContaining('Queue recognized'), findsNothing);
      expect(find.byKey(const Key('join_preview_screen')), findsOneWidget);
      expect(find.text('Join queue'), findsOneWidget);

      await tapVisible(tester, find.byType(BackButton));
      expect(find.byKey(const Key('scan_qr_screen')), findsOneWidget);
      expect(find.text('Camera active'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-112-001 system Back from scanned preview returns to scanner, not code entry',
    (tester) async {
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
      );
      await tapVisible(tester, find.text('Scan QR'));
      const url = '${AppIdentity.hostingOrigin}/q/${FakeBackend.primaryCode}';
      app.scanners.single.emitPayload(url);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('join_preview_screen')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('join_code_screen')), findsNothing);
      expect(find.byKey(const Key('scan_qr_screen')), findsOneWidget);
      expect(find.text('Camera active'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-112-002 viewfinder keeps preview mounted across opening and active transitions',
    (tester) async {
      var initCount = 0;
      var disposeCount = 0;
      final gate = Completer<void>();

      await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
        startGate: gate,
        previewBuilder: (_) => _CountingPreview(
          onInit: () => initCount++,
          onDispose: () => disposeCount++,
        ),
      );
      await tapVisible(tester, find.text('Scan QR'));

      expect(find.text('Preparing camera…'), findsOneWidget);
      expect(initCount, 1);
      expect(disposeCount, 0);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Camera active'), findsOneWidget);
      expect(initCount, 1);
      expect(disposeCount, 0);

      await _sendToBackground(tester);
      expect(find.text('Camera active'), findsNothing);
      expect(initCount, 1);
      expect(disposeCount, 0);

      await _returnToForeground(tester);
      expect(find.text('Camera active'), findsOneWidget);
      expect(initCount, 1);
      expect(disposeCount, 0);
    },
  );

  testWidgets(
    'AIR-112-003 background and resume during endOfFrame wait does not overlap start calls',
    (tester) async {
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
      );
      await tester.ensureVisible(find.text('Scan QR'));
      await tester.tap(find.text('Scan QR'));
      // First pump builds ScanQrScreen and lets readStatus() resolve into
      // _startScanning(), which now awaits endOfFrame.
      await tester.pump();
      expect(app.scanners.single.startCalls, 0);
      // Cycle background -> resume before endOfFrame completes.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(app.scanners.single.startCalls, 1);
      expect(find.text('Camera active'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-112-004 resuming during initial camera check shows intro instead of denied',
    (tester) async {
      final readGate = Completer<void>();
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.denied,
      );
      app.camera.readGate = readGate;

      await tester.ensureVisible(find.text('Scan QR'));
      await tester.tap(find.text('Scan QR'));
      await tester.pump();
      await tester.pump();

      await _sendToBackground(tester);
      await _returnToForeground(tester, settle: false);

      readGate.complete();
      await tester.pumpAndSettle();

      expect(app.camera.requests, 0);
      expect(find.text('Camera access for desk QR'), findsOneWidget);
      expect(find.text('Camera is off'), findsNothing);
    },
  );

  testWidgets(
    'AIR-112-005 dispose waits for stop to settle before disposing scanner',
    (tester) async {
      final stopGate = Completer<void>();
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
        stopGate: stopGate,
      );
      await tapVisible(tester, find.text('Scan QR'));
      final scanner = app.scanners.single;
      expect(scanner.state, QrScannerState.active);

      appContainer(tester).read(appRouterProvider).go(AppRoutes.customerHome);
      await tester.pump();
      await tester.pump();

      expect(scanner.stopCalls, 1);
      expect(scanner.disposeCalls, 0);

      stopGate.complete();
      await tester.pumpAndSettle();

      expect(scanner.stopCalls, 1);
      expect(scanner.disposeCalls, 1);
    },
  );

  testWidgets(
    'AIR-112-005 leaving via Back waits for in-flight stop without stopping twice',
    (tester) async {
      final stopGate = Completer<void>();
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
        stopGate: stopGate,
      );
      await tapVisible(tester, find.text('Scan QR'));
      final scanner = app.scanners.single;

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump();

      expect(scanner.stopCalls, 1);
      expect(scanner.disposeCalls, 0);

      stopGate.complete();
      await tester.pumpAndSettle();

      expect(scanner.stopCalls, 1);
      expect(scanner.disposeCalls, 1);
    },
  );

  testWidgets(
    'R-08 inactive or replaced scanned QR shows R-08 message with Retry scan and Enter code',
    (tester) async {
      final app = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
      );
      await tapVisible(tester, find.text('Scan QR'));
      // Valid format, but not an active queue code in FakeBackend.
      app.scanners.single.emitPayload('${AppIdentity.hostingOrigin}/q/ZZZZZZ');
      await tester.pumpAndSettle();

      expect(app.repository.lookups, ['${AppIdentity.hostingOrigin}/q/ZZZZZZ']);
      expect(find.byKey(const Key('join_preview_screen')), findsOneWidget);
      expect(
        find.text(
          'This queue code is invalid or no longer active. Please check the code at the service desk.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(DawrPrimaryButton, 'Retry scan'), findsOne);
      expect(find.widgetWithText(DawrSecondaryButton, 'Enter code'), findsOne);

      await tapVisible(tester, find.text('Retry scan'));
      expect(find.byKey(const Key('scan_qr_screen')), findsOneWidget);
      expect(find.text('Camera active'), findsOneWidget);

      app.scanners.last.emitPayload('${AppIdentity.hostingOrigin}/q/ZZZZZZ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Enter code'));
      expect(find.byKey(const Key('join_code_screen')), findsOneWidget);
    },
  );

  testWidgets(
    'M2 camera and sweep stop on background, leave, and error; sweep stays still under reduced motion',
    (tester) async {
      // With motion allowed, the sweep animates while active.
      final live = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
        reduceMotion: false,
      );
      await tester.ensureVisible(find.text('Scan QR'));
      await tester.tap(find.text('Scan QR'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final scanner = live.scanners.single;
      expect(find.byKey(const Key('scan_sweep_line')), findsOneWidget);
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      // Backgrounding stops the camera and removes the running sweep.
      final stopsBeforeBg = scanner.stopCalls;
      await _sendToBackground(tester);
      expect(scanner.stopCalls, greaterThan(stopsBeforeBg));
      expect(find.byKey(const Key('scan_sweep_line')), findsNothing);

      // Resuming with permission still granted restarts scanning.
      await _returnToForeground(tester, settle: false);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scanner.startCalls, 2);
      expect(find.byKey(const Key('scan_sweep_line')), findsOneWidget);

      // Leaving stops and disposes the scanner.
      final stopsBeforeLeave = scanner.stopCalls;
      appContainer(tester).read(appRouterProvider).go(AppRoutes.customerHome);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(scanner.stopCalls, greaterThan(stopsBeforeLeave));
      expect(scanner.disposeCalls, 1);

      // Under reduced motion, the sweep does not animate.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
        reduceMotion: true,
      );
      await tapVisible(tester, find.text('Scan QR'));
      expect(find.text('Camera active'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);

      // Camera error stops scanner and offers Retry scan + Enter code.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final errored = await _pumpScanApp(
        tester,
        initialCamera: CameraAccess.granted,
        startResult: QrScannerState.error,
      );
      await tapVisible(tester, find.text('Scan QR'));
      expect(errored.scanners.single.stopCalls, greaterThanOrEqualTo(1));
      expect(find.text('Couldn’t start camera'), findsOneWidget);
      expect(find.widgetWithText(DawrPrimaryButton, 'Retry scan'), findsOne);
      expect(find.widgetWithText(DawrSecondaryButton, 'Enter code'), findsOne);
    },
  );
}

Future<void> _sendToBackground(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  await tester.pump();
}

Future<void> _returnToForeground(
  WidgetTester tester, {
  bool settle = true,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

final class _CountingPreview extends StatefulWidget {
  const _CountingPreview({required this.onInit, required this.onDispose});

  final VoidCallback onInit;
  final VoidCallback onDispose;

  @override
  State<_CountingPreview> createState() => _CountingPreviewState();
}

class _CountingPreviewState extends State<_CountingPreview> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(key: Key('fake_qr_preview'), color: Color(0xFF181818));
}
