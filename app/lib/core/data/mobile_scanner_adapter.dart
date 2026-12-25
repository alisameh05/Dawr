import 'dart:async';

import 'package:dawr/core/domain/device_services.dart';
import 'package:dawr/core/presentation/qr_scanner.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Android QR scanner backed by `mobile_scanner` 7.x using its default bundled
/// barcode model (no Play Services download needed at the desk).
final class MobileQrScannerAdapter implements QrScannerAdapter {
  MobileQrScannerAdapter({MobileScannerController? controller})
    : _controller =
          controller ??
          MobileScannerController(
            autoStart: false,
            formats: const [BarcodeFormat.qrCode],
            detectionSpeed: DetectionSpeed.normal,
          ) {
    _controller.addListener(_syncFromController);
  }

  final MobileScannerController _controller;
  final _states = StreamController<QrScannerState>.broadcast();
  final _payloads = StreamController<String>.broadcast();
  QrScannerState _state = QrScannerState.stopped;
  bool _disposed = false;
  bool _shouldRun = false;
  int _generation = 0;
  Future<void>? _pendingStop;

  @override
  QrScannerState get state => _state;

  @override
  Stream<QrScannerState> watchState() => _states.stream;

  @override
  Stream<String> watchPayloads() => _payloads.stream;

  @override
  Future<void> start() async {
    if (_disposed) return;
    final generation = ++_generation;
    _shouldRun = true;
    _emitState(QrScannerState.starting);
    final pendingStop = _pendingStop;
    if (pendingStop != null) {
      await pendingStop;
      if (_disposed || generation != _generation) return;
    }
    try {
      await _controller.start();
      if (_disposed || generation != _generation) {
        if (!_disposed && !_shouldRun) await _ensureStopping();
        return;
      }
      _syncFromController();
      if (_state == QrScannerState.starting &&
          !_controller.value.isRunning &&
          !_controller.value.isStarting) {
        _emitState(QrScannerState.error);
      }
    } on MobileScannerException catch (error) {
      if (_disposed || generation != _generation) return;
      if (error.errorCode ==
              MobileScannerErrorCode.controllerAlreadyInitialized ||
          error.errorCode == MobileScannerErrorCode.controllerInitializing) {
        _syncFromController();
        return;
      }
      _emitState(_mapError(error.errorCode));
    } on MissingPluginException {
      if (_disposed || generation != _generation) return;
      _emitState(QrScannerState.unavailable);
    } on PlatformException catch (error) {
      if (_disposed || generation != _generation) return;
      _emitState(
        _mapError(MobileScannerErrorCode.fromPlatformException(error)),
      );
    } catch (_) {
      if (_disposed || generation != _generation) return;
      _emitState(QrScannerState.error);
    }
  }

  @override
  Future<void> stop() {
    if (_disposed) return Future<void>.value();
    _generation++;
    _shouldRun = false;
    _emitState(QrScannerState.stopped);
    return _ensureStopping();
  }

  Future<void> _ensureStopping() {
    final existing = _pendingStop;
    if (existing != null) return existing;
    late final Future<void> future;
    future = _safeStop().whenComplete(() {
      if (identical(_pendingStop, future)) _pendingStop = null;
    });
    _pendingStop = future;
    return future;
  }

  @override
  Widget buildPreview(BuildContext context) => MobileScanner(
    controller: _controller,
    onDetect: _onDetect,
    errorBuilder: (_, _) => const SizedBox.shrink(),
    placeholderBuilder: (_) => const SizedBox.shrink(),
  );

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _shouldRun = false;
    _controller.removeListener(_syncFromController);
    await _states.close();
    await _payloads.close();
    final pendingStop = _pendingStop;
    if (pendingStop != null) {
      await pendingStop;
    }
    try {
      await _controller.dispose();
    } catch (_) {
      // Best-effort teardown when the platform camera was never started.
    }
  }

  void _syncFromController() {
    if (_disposed || !_shouldRun) return;
    final value = _controller.value;
    if (value.error case final error?) {
      _emitState(_mapError(error.errorCode));
      return;
    }
    if (value.isRunning) {
      _emitState(QrScannerState.active);
    } else if (value.isStarting) {
      _emitState(QrScannerState.starting);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_disposed || !_shouldRun) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw != null && raw.isNotEmpty) {
        _payloads.add(raw);
      }
    }
  }

  Future<void> _safeStop() async {
    try {
      await _controller.stop();
    } catch (_) {
      // Stopping an unstarted or already-stopped camera is a safe no-op.
    }
  }

  void _emitState(QrScannerState next) {
    if (_disposed || _state == next) return;
    _state = next;
    _states.add(next);
  }

  static QrScannerState _mapError(MobileScannerErrorCode code) =>
      switch (code) {
        MobileScannerErrorCode.permissionDenied =>
          QrScannerState.permissionDenied,
        MobileScannerErrorCode.unsupported => QrScannerState.unavailable,
        _ => QrScannerState.error,
      };
}
