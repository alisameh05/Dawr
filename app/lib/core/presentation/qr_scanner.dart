import 'package:dawr/core/domain/device_services.dart';
import 'package:flutter/widgets.dart';

/// Replaceable QR scanner device adapter exposing camera state, detected
/// payloads and a preview surface (R-06, R-08).
abstract interface class QrScannerAdapter {
  QrScannerState get state;

  Stream<QrScannerState> watchState();

  /// Emits each raw payload string reported by the scanner while active.
  Stream<String> watchPayloads();

  Future<void> start();

  Future<void> stop();

  /// Preview surface that must be mounted while starting or active.
  Widget buildPreview(BuildContext context);

  Future<void> dispose();
}
