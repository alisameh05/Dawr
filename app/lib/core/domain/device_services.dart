import 'dart:typed_data';

/// Source of local time for behavior that depends on the clock.
abstract interface class Clock {
  DateTime now();
}

/// Emits the current network state on subscription and subsequent changes.
/// A network interface can be available while live reads still serve cache.
abstract interface class ConnectivitySource {
  Stream<bool> watchOnline();
}

/// Plays the bundled turn alert. The ID identifies the event for test captures.
abstract interface class ChimePlayer {
  Future<void> play(String eventId);
}

/// Device-local preferences. A null write removes the value.
abstract interface class PreferencesStore {
  Future<String?> readString(String key);
  Future<void> writeString(String key, String? value);
}

/// Build metadata consumed by the app independently of its platform source.
final class BuildInformation {
  const BuildInformation({required this.number});

  final int number;
}

/// Reads installed build metadata from the host platform.
abstract interface class BuildInformationReader {
  Future<BuildInformation> read();
}

/// Opens external HTTPS URLs outside the app.
abstract interface class ExternalLinkLauncher {
  Future<bool> openExternalHttps(Uri uri);
}

/// Whether alerts can reach this device while the app is closed (R-17).
enum NotificationAccess {
  granted,
  denied,

  /// Android will not ask again. Only ever the result of a request.
  permanentlyDenied,

  /// Background alerts can't be delivered on this device. SPEC-4.1 also reports
  /// it when push registration fails.
  unavailable,
}

/// The permission to post notifications.
abstract interface class NotificationPermission {
  Future<NotificationAccess> readStatus();

  /// Asks Android, which answers at once without a dialog if it won't ask again.
  Future<NotificationAccess> request();
}

/// Opens this app's page in the device settings.
abstract interface class DeviceSettingsOpener {
  Future<bool> openAppSettings();
}

/// Whether this device allows the app to open the camera for QR scanning (R-06).
enum CameraAccess {
  granted,
  denied,

  /// Android will not ask again. Only ever the result of a request.
  permanentlyDenied,

  /// Camera access cannot be checked or granted on this device.
  unavailable,
}

/// The permission to use the device camera.
abstract interface class CameraPermission {
  Future<CameraAccess> readStatus();

  /// Asks Android, which answers at once without a dialog if it won't ask again.
  Future<CameraAccess> request();
}

/// Live state of the replaceable QR scanner device adapter (R-06, R-08).
enum QrScannerState {
  stopped,
  starting,
  active,
  permissionDenied,
  unavailable,
  error,
}

/// Outcome of saving bytes through the platform's system save dialog.
enum FileSaveOutcome { saved, canceled, failed }

/// Outcome of sharing text or a file through the platform share sheet.
enum ShareOutcome { shared, dismissed, unknown, failed }

/// Generic platform adapter for saving user-chosen files and sharing text or
/// files without requesting storage permissions (reused by R-04, R-06, R-07).
abstract interface class FileExportAdapter {
  /// Opens the platform save dialog for [bytes] using [fileName] and [mimeType].
  /// Never throws; reports [FileSaveOutcome.saved], [FileSaveOutcome.canceled],
  /// or [FileSaveOutcome.failed].
  Future<FileSaveOutcome> saveFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? dialogTitle,
  });

  /// Opens the platform share sheet for [text] and/or [bytes].
  ///
  /// When [bytes] are provided, [fileName] must be non-empty; the adapter
  /// writes them to a temporary file that is removed when
  /// [deleteTemporaryFiles] is called. Never throws.
  Future<ShareOutcome> share({
    String? text,
    String? subject,
    String? title,
    Uint8List? bytes,
    String? fileName,
    String? mimeType,
  });

  /// Deletes temporary files created by prior [share] calls on this adapter.
  Future<void> deleteTemporaryFiles();
}
