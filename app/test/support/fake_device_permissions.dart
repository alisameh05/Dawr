import 'dart:async';
import 'dart:typed_data';

import 'package:dawr/core/core.dart';
import 'package:flutter/widgets.dart';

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

/// Android's camera permission, as a test scripts it.
final class FakeCameraPermission implements CameraPermission {
  FakeCameraPermission([this.status = CameraAccess.denied]);

  /// What a status read reports.
  CameraAccess status;

  /// What the next request answers. Granting changes [status]; any other
  /// answer leaves it, as Android reads every refusal back as denied.
  CameraAccess answer = CameraAccess.granted;

  /// Hold a read or a request until the test completes it.
  Completer<void>? readGate;
  Completer<void>? requestGate;

  int reads = 0;
  int requests = 0;

  @override
  Future<CameraAccess> readStatus() async {
    reads++;
    final seen = status;
    await readGate?.future;
    return seen;
  }

  @override
  Future<CameraAccess> request() async {
    requests++;
    await requestGate?.future;
    final result = answer;
    if (result == CameraAccess.granted) status = result;
    return result;
  }
}

/// Replaceable in-memory QR scanner for widget and lifecycle tests.
final class FakeQrScanner implements QrScannerAdapter {
  FakeQrScanner({this.autoActivate = true, this.startResult});

  /// When true, [start] moves straight to [QrScannerState.active] unless
  /// [startResult] overrides it.
  bool autoActivate;

  /// Optional terminal state emitted by [start] instead of `active`.
  QrScannerState? startResult;

  /// Optional gate to hold [start] in `starting` until completed.
  Completer<void>? startGate;

  /// Optional gate to keep [stop] pending after emitting `stopped`.
  Completer<void>? stopGate;

  /// Optional custom preview builder for lifecycle/remount tests.
  WidgetBuilder? previewBuilder;

  final _states = StreamController<QrScannerState>.broadcast();
  final _payloads = StreamController<String>.broadcast();
  QrScannerState _state = QrScannerState.stopped;

  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  QrScannerState get state => _state;

  @override
  Stream<QrScannerState> watchState() => _states.stream;

  @override
  Stream<String> watchPayloads() => _payloads.stream;

  @override
  Future<void> start() async {
    startCalls++;
    emitState(QrScannerState.starting);
    final gate = startGate;
    if (gate != null) await gate.future;
    if (_state != QrScannerState.starting) return;
    if (startResult case final result?) {
      emitState(result);
    } else if (autoActivate) {
      emitState(QrScannerState.active);
    }
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    emitState(QrScannerState.stopped);
    final gate = stopGate;
    if (gate != null) await gate.future;
  }

  void emitState(QrScannerState next) {
    if (_states.isClosed || _state == next) return;
    _state = next;
    _states.add(next);
  }

  void emitPayload(String raw) {
    if (!_payloads.isClosed) _payloads.add(raw);
  }

  @override
  Widget buildPreview(BuildContext context) =>
      previewBuilder?.call(context) ??
      const ColoredBox(key: Key('fake_qr_preview'), color: Color(0xFF181818));

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _states.close();
    await _payloads.close();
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

/// Recorded call to [FakeFileExportAdapter.saveFile].
typedef RecordedFileSave = ({
  Uint8List bytes,
  String fileName,
  String mimeType,
  String? dialogTitle,
});

/// Recorded call to [FakeFileExportAdapter.share].
typedef RecordedShare = ({
  String? text,
  String? subject,
  String? title,
  Uint8List? bytes,
  String? fileName,
  String? mimeType,
});

/// Replaceable in-memory file save and share adapter for app-seam tests.
final class FakeFileExportAdapter implements FileExportAdapter {
  FakeFileExportAdapter({
    this.saveOutcome = FileSaveOutcome.saved,
    this.shareOutcome = ShareOutcome.shared,
  });

  FileSaveOutcome saveOutcome;
  ShareOutcome shareOutcome;

  /// Optional gate to hold [saveFile] in flight until completed.
  Completer<void>? saveGate;

  /// Optional gate to hold [share] in flight until completed.
  Completer<void>? shareGate;

  final List<RecordedFileSave> saves = [];
  final List<RecordedShare> shares = [];
  int deleteTemporaryFilesCalls = 0;
  int temporaryFileCount = 0;

  @override
  Future<FileSaveOutcome> saveFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? dialogTitle,
  }) async {
    saves.add((
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      dialogTitle: dialogTitle,
    ));
    await saveGate?.future;
    return saveOutcome;
  }

  @override
  Future<ShareOutcome> share({
    String? text,
    String? subject,
    String? title,
    Uint8List? bytes,
    String? fileName,
    String? mimeType,
  }) async {
    shares.add((
      text: text,
      subject: subject,
      title: title,
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
    ));
    if (bytes != null && bytes.isNotEmpty) {
      temporaryFileCount++;
    }
    await shareGate?.future;
    return shareOutcome;
  }

  @override
  Future<void> deleteTemporaryFiles() async {
    deleteTemporaryFilesCalls++;
    temporaryFileCount = 0;
  }
}
