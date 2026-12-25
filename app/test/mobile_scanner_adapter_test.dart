import 'dart:async';

import 'package:dawr/core/data/mobile_scanner_adapter.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

final class _FakeMobileScannerController extends MobileScannerController {
  _FakeMobileScannerController() : super(autoStart: false);

  final startHandlers = <Future<void> Function()>[];
  Future<void> Function()? stopHandler;
  Future<void> Function()? disposeHandler;

  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> start({CameraFacing? cameraDirection}) {
    final index = startCalls++;
    if (index < startHandlers.length) {
      return startHandlers[index]();
    }
    return Future<void>.value();
  }

  @override
  Future<void> stop() {
    stopCalls++;
    return stopHandler?.call() ?? Future<void>.value();
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await disposeHandler?.call();
    try {
      await super.dispose();
    } catch (_) {
      // No platform channel exists in pure Dart unit tests.
    }
  }

  void setRunning({required bool isRunning, bool isStarting = false}) {
    value = value.copyWith(
      isInitialized: true,
      isRunning: isRunning,
      isStarting: isStarting,
    );
  }
}

void main() {
  test(
    'AIR-112-003 stale start resolution after stop and restart is ignored',
    () async {
      final controller = _FakeMobileScannerController();
      final firstStart = Completer<void>();
      final secondStart = Completer<void>();
      controller.startHandlers.addAll([
        () => firstStart.future,
        () => secondStart.future,
      ]);

      final adapter = MobileQrScannerAdapter(controller: controller);
      final states = <QrScannerState>[];
      final sub = adapter.watchState().listen(states.add);
      addTearDown(() async {
        await sub.cancel();
        await adapter.dispose();
      });

      final first = adapter.start();
      await adapter.stop();
      final second = adapter.start();

      // Superseded start resolves without setting isRunning: must neither
      // force active, emit error, nor stop the newer start.
      firstStart.complete();
      await first;
      expect(adapter.state, QrScannerState.starting);
      expect(controller.stopCalls, 1);

      controller.setRunning(isRunning: true);
      secondStart.complete();
      await second;
      await Future<void>.delayed(Duration.zero);

      expect(adapter.state, QrScannerState.active);
      expect(states, [
        QrScannerState.starting,
        QrScannerState.stopped,
        QrScannerState.starting,
        QrScannerState.active,
      ]);
    },
  );

  test(
    'AIR-112-003 stale start error after stop and restart is ignored',
    () async {
      final controller = _FakeMobileScannerController();
      final firstStart = Completer<void>();
      final secondStart = Completer<void>();
      controller.startHandlers.addAll([
        () => firstStart.future,
        () => secondStart.future,
      ]);

      final adapter = MobileQrScannerAdapter(controller: controller);
      final states = <QrScannerState>[];
      final sub = adapter.watchState().listen(states.add);
      addTearDown(() async {
        await sub.cancel();
        await adapter.dispose();
      });

      final first = adapter.start();
      await adapter.stop();
      final second = adapter.start();

      firstStart.completeError(
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.genericError,
        ),
      );
      await first;
      expect(adapter.state, QrScannerState.starting);

      controller.setRunning(isRunning: true);
      secondStart.complete();
      await second;
      await Future<void>.delayed(Duration.zero);

      expect(adapter.state, QrScannerState.active);
      expect(states, isNot(contains(QrScannerState.error)));
    },
  );

  test('AIR-112-003 start returning without isRunning emits error instead of active', () async {
    final controller = _FakeMobileScannerController();
    final adapter = MobileQrScannerAdapter(controller: controller);
    final states = <QrScannerState>[];
    final sub = adapter.watchState().listen(states.add);
    addTearDown(() async {
      await sub.cancel();
      await adapter.dispose();
    });

    await adapter.start();
    await Future<void>.delayed(Duration.zero);

    expect(adapter.state, QrScannerState.error);
    expect(states, [QrScannerState.starting, QrScannerState.error]);
  });

  test(
    'AIR-112-005 dispose waits for in-flight stop before disposing controller',
    () async {
      final controller = _FakeMobileScannerController();
      final stopGate = Completer<void>();
      controller.stopHandler = () => stopGate.future;

      final adapter = MobileQrScannerAdapter(controller: controller);
      final stopFuture = adapter.stop();
      final disposeFuture = adapter.dispose();

      await Future<void>.delayed(Duration.zero);
      expect(controller.stopCalls, 1);
      expect(controller.disposeCalls, 0);

      stopGate.complete();
      await Future.wait([stopFuture, disposeFuture]);
      expect(controller.disposeCalls, 1);
    },
  );

  test('AIR-112-006 start waits for in-flight stop before calling controller.start', () async {
    final controller = _FakeMobileScannerController();
    final stopGate = Completer<void>();
    controller.stopHandler = () => stopGate.future;
    controller.startHandlers.add(() async {
      controller.setRunning(isRunning: true);
    });

    final adapter = MobileQrScannerAdapter(controller: controller);
    addTearDown(adapter.dispose);

    final stopFuture = adapter.stop();
    final startFuture = adapter.start();

    await Future<void>.delayed(Duration.zero);
    expect(controller.stopCalls, 1);
    expect(controller.startCalls, 0);

    stopGate.complete();
    await Future.wait([stopFuture, startFuture]);
    expect(controller.startCalls, 1);
    expect(adapter.state, QrScannerState.active);
  });

  test('AIR-112-006 start waiting on in-flight stop cancels when stop or dispose runs', () async {
    // Cancelled by stop().
    final stopController = _FakeMobileScannerController();
    final stopGate = Completer<void>();
    stopController.stopHandler = () => stopGate.future;
    final stopAdapter = MobileQrScannerAdapter(controller: stopController);
    addTearDown(stopAdapter.dispose);

    final firstStop = stopAdapter.stop();
    final cancelledStart = stopAdapter.start();
    await Future<void>.delayed(Duration.zero);
    final secondStop = stopAdapter.stop();
    stopGate.complete();
    await Future.wait([firstStop, cancelledStart, secondStop]);
    expect(stopController.startCalls, 0);
    expect(stopAdapter.state, QrScannerState.stopped);

    // Cancelled by dispose().
    final disposeController = _FakeMobileScannerController();
    final disposeGate = Completer<void>();
    disposeController.stopHandler = () => disposeGate.future;
    final disposeAdapter = MobileQrScannerAdapter(
      controller: disposeController,
    );

    final pendingStop = disposeAdapter.stop();
    final disposedStart = disposeAdapter.start();
    await Future<void>.delayed(Duration.zero);
    final disposing = disposeAdapter.dispose();
    expect(disposeController.disposeCalls, 0);
    disposeGate.complete();
    await Future.wait([pendingStop, disposedStart, disposing]);
    expect(disposeController.startCalls, 0);
    expect(disposeController.disposeCalls, 1);
  });

  test('AIR-112-006 trailing stop from superseded start is tracked in _pendingStop', () async {
    final controller = _FakeMobileScannerController();
    final firstStart = Completer<void>();
    final trailingStop = Completer<void>();
    var stopAttempt = 0;
    controller.startHandlers.add(() => firstStart.future);
    controller.stopHandler = () {
      stopAttempt++;
      return stopAttempt == 1 ? Future<void>.value() : trailingStop.future;
    };

    final adapter = MobileQrScannerAdapter(controller: controller);
    final first = adapter.start();
    await adapter.stop();
    expect(stopAttempt, 1);

    // Superseded start settles while stopped and starts a trailing stop.
    firstStart.complete();
    await Future<void>.delayed(Duration.zero);
    expect(stopAttempt, 2);

    final disposing = adapter.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(controller.disposeCalls, 0);

    trailingStop.complete();
    await Future.wait([first, disposing]);
    expect(controller.disposeCalls, 1);
  });
}
