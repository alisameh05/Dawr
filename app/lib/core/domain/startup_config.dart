import 'package:dawr/core/domain/dawr_language.dart';

/// Launch-time maintenance and minimum build settings (API-31, TR-22).
final class StartupConfig {
  const StartupConfig({
    required this.maintenanceEnabled,
    required this.maintenanceMessageAr,
    required this.maintenanceMessageEn,
    required this.minSupportedBuildNumber,
    required this.updateDownloadUrl,
  });

  /// Bundled safe defaults matching API-31 when offline without cached values.
  static const defaults = StartupConfig(
    maintenanceEnabled: false,
    maintenanceMessageAr: 'التطبيق تحت الصيانة حالياً، سنعود قريباً.',
    maintenanceMessageEn:
        'DAWR is currently under maintenance. Please check back shortly.',
    minSupportedBuildNumber: 1,
    updateDownloadUrl: 'https://github.com/alisameh05/Dawr/releases/latest',
  );

  final bool maintenanceEnabled;
  final String maintenanceMessageAr;
  final String maintenanceMessageEn;
  final int minSupportedBuildNumber;
  final String updateDownloadUrl;

  /// Returns the trimmed message for [languageTag], falling back to the other
  /// filled language and then the bundled default if both are blank.
  String messageFor(String languageTag) {
    final ar = _nonBlank(maintenanceMessageAr);
    final en = _nonBlank(maintenanceMessageEn);
    return switch (DawrLanguage.fromTag(languageTag)) {
      DawrLanguage.arabic => ar ?? en ?? defaults.maintenanceMessageAr,
      DawrLanguage.english => en ?? ar ?? defaults.maintenanceMessageEn,
    };
  }

  /// Parses [updateDownloadUrl] only when it is an absolute HTTPS URL with host.
  Uri? get updateUri {
    final trimmed = updateDownloadUrl.trim();
    if (trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      return null;
    }
    return parsed;
  }

  static String? _nonBlank(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StartupConfig &&
          maintenanceEnabled == other.maintenanceEnabled &&
          maintenanceMessageAr == other.maintenanceMessageAr &&
          maintenanceMessageEn == other.maintenanceMessageEn &&
          minSupportedBuildNumber == other.minSupportedBuildNumber &&
          updateDownloadUrl == other.updateDownloadUrl;

  @override
  int get hashCode => Object.hash(
    maintenanceEnabled,
    maintenanceMessageAr,
    maintenanceMessageEn,
    minSupportedBuildNumber,
    updateDownloadUrl,
  );
}

/// Outcome of applying API-31 startup gates before app routing.
sealed class StartupGateDecision {
  const StartupGateDecision();
}

/// Entry is blocked because maintenance mode is enabled.
final class MaintenanceGateBlocked extends StartupGateDecision {
  const MaintenanceGateBlocked({required this.config});

  final StartupConfig config;
}

/// Entry is blocked because the installed build is below the supported minimum.
final class UpdateGateBlocked extends StartupGateDecision {
  const UpdateGateBlocked({
    required this.config,
    required this.installedBuildNumber,
    required this.minSupportedBuildNumber,
  });

  final StartupConfig config;
  final int installedBuildNumber;
  final int minSupportedBuildNumber;
}

/// Both startup gates passed and routing may proceed.
final class StartupGateAllowed extends StartupGateDecision {
  const StartupGateAllowed();
}

/// Evaluates maintenance before minimum build and clamps invalid minimums to 1.
StartupGateDecision evaluateStartupGate({
  required StartupConfig config,
  required int installedBuildNumber,
}) {
  if (config.maintenanceEnabled) {
    return MaintenanceGateBlocked(config: config);
  }
  final effectiveMinBuild = config.minSupportedBuildNumber < 1
      ? 1
      : config.minSupportedBuildNumber;
  if (installedBuildNumber < effectiveMinBuild) {
    return UpdateGateBlocked(
      config: config,
      installedBuildNumber: installedBuildNumber,
      minSupportedBuildNumber: effectiveMinBuild,
    );
  }
  return const StartupGateAllowed();
}
