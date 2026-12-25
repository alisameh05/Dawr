import 'package:dawr/core/domain/device_services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart' as handler;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

final class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

final class DevicePreferencesStore implements PreferencesStore {
  DevicePreferencesStore() : _preferences = SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> readString(String key) => _preferences.getString(key);

  @override
  Future<void> writeString(String key, String? value) => value == null
      ? _preferences.remove(key)
      : _preferences.setString(key, value);
}

/// Reads the installed Android versionCode via `package_info_plus`.
final class PackageInfoBuildInformationReader
    implements BuildInformationReader {
  const PackageInfoBuildInformationReader({this.readBuildNumber});

  /// Optional test hook overriding `PackageInfo.fromPlatform().buildNumber`.
  final Future<String> Function()? readBuildNumber;

  @override
  Future<BuildInformation> read() async {
    try {
      final raw = await (readBuildNumber ?? _readPlatformBuildNumber)();
      final parsed = int.tryParse(raw.trim());
      if (parsed != null && parsed >= 1) {
        return BuildInformation(number: parsed);
      }
    } catch (_) {
      // Fall back to the baseline build number if package metadata is unavailable.
    }
    return const BuildInformation(number: 1);
  }

  static Future<String> _readPlatformBuildNumber() async =>
      (await PackageInfo.fromPlatform()).buildNumber;
}

/// Launches external HTTPS update links via `url_launcher`.
final class UrlLauncherLinkLauncher implements ExternalLinkLauncher {
  const UrlLauncherLinkLauncher({this.launchExternal});

  /// Optional test hook overriding `url_launcher`'s `launchUrl`.
  final Future<bool> Function(Uri uri)? launchExternal;

  @override
  Future<bool> openExternalHttps(Uri uri) async {
    if (uri.scheme != 'https' || uri.host.isEmpty) return false;
    try {
      return await (launchExternal ?? _launchInBrowser)(uri);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _launchInBrowser(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Notification permission through `permission_handler`.
final class PermissionHandlerNotificationPermission
    implements NotificationPermission {
  const PermissionHandlerNotificationPermission({
    this.readPlatformStatus,
    this.requestPlatformPermission,
  });

  /// Optional test hooks overriding `Permission.notification`.
  final Future<handler.PermissionStatus> Function()? readPlatformStatus;
  final Future<handler.PermissionStatus> Function()? requestPlatformPermission;

  @override
  Future<NotificationAccess> readStatus() async {
    final access = await _access(readPlatformStatus ?? _readStatus);
    // Only a request can tell that Android will not ask again.
    return access == NotificationAccess.permanentlyDenied
        ? NotificationAccess.denied
        : access;
  }

  @override
  Future<NotificationAccess> request() =>
      _access(requestPlatformPermission ?? _request);

  static Future<NotificationAccess> _access(
    Future<handler.PermissionStatus> Function() ask,
  ) async {
    try {
      return switch (await ask()) {
        handler.PermissionStatus.granted ||
        handler.PermissionStatus.limited ||
        handler.PermissionStatus.provisional => NotificationAccess.granted,
        handler.PermissionStatus.permanentlyDenied =>
          NotificationAccess.permanentlyDenied,
        _ => NotificationAccess.denied,
      };
    } catch (_) {
      return NotificationAccess.unavailable;
    }
  }

  static Future<handler.PermissionStatus> _readStatus() =>
      handler.Permission.notification.status;

  static Future<handler.PermissionStatus> _request() =>
      handler.Permission.notification.request();
}

/// Opens the app's device settings page through `permission_handler`.
final class PermissionHandlerSettingsOpener implements DeviceSettingsOpener {
  const PermissionHandlerSettingsOpener({this.openPlatformSettings});

  /// Optional test hook overriding the plugin's `openAppSettings`.
  final Future<bool> Function()? openPlatformSettings;

  @override
  Future<bool> openAppSettings() async {
    try {
      return await (openPlatformSettings ?? handler.openAppSettings)();
    } catch (_) {
      return false;
    }
  }
}

/// Camera permission through `permission_handler`.
final class PermissionHandlerCameraPermission implements CameraPermission {
  const PermissionHandlerCameraPermission({
    this.readPlatformStatus,
    this.requestPlatformPermission,
  });

  /// Optional test hooks overriding `Permission.camera`.
  final Future<handler.PermissionStatus> Function()? readPlatformStatus;
  final Future<handler.PermissionStatus> Function()? requestPlatformPermission;

  @override
  Future<CameraAccess> readStatus() async {
    final access = await _access(readPlatformStatus ?? _readStatus);
    // Only a request can tell that Android will not ask again.
    return access == CameraAccess.permanentlyDenied
        ? CameraAccess.denied
        : access;
  }

  @override
  Future<CameraAccess> request() =>
      _access(requestPlatformPermission ?? _request);

  static Future<CameraAccess> _access(
    Future<handler.PermissionStatus> Function() ask,
  ) async {
    try {
      return switch (await ask()) {
        handler.PermissionStatus.granted ||
        handler.PermissionStatus.limited ||
        handler.PermissionStatus.provisional => CameraAccess.granted,
        handler.PermissionStatus.permanentlyDenied =>
          CameraAccess.permanentlyDenied,
        _ => CameraAccess.denied,
      };
    } catch (_) {
      return CameraAccess.unavailable;
    }
  }

  static Future<handler.PermissionStatus> _readStatus() =>
      handler.Permission.camera.status;

  static Future<handler.PermissionStatus> _request() =>
      handler.Permission.camera.request();
}
