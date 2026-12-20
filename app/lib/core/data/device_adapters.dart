import 'package:dawr/core/domain/device_services.dart';
import 'package:package_info_plus/package_info_plus.dart';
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
