/// Compile-time runtime modes selected via `--dart-define=DAWR_ENV=...`.
///
/// [fake] is restricted to debug builds and is rejected in profile/release.
enum DawrRuntimeMode {
  prod,
  staging,
  emulator,
  fake;

  bool get usesFirebase => this != fake;
}

/// Local Firebase Emulator Suite connection settings (`firebase.json`).
final class DawrEmulatorConfig {
  const DawrEmulatorConfig({
    this.host = '',
    this.authPort = defaultAuthPort,
    this.firestorePort = defaultFirestorePort,
    this.functionsPort = defaultFunctionsPort,
    this.projectId = defaultProjectId,
  });

  static const String region = 'europe-west3';
  static const String defaultProjectId = 'demo-dawr';
  static const int defaultAuthPort = 9099;
  static const int defaultFirestorePort = 8080;
  static const int defaultFunctionsPort = 5001;
  static const String androidEmulatorHost = '10.0.2.2';
  static const String loopbackHost = '127.0.0.1';

  /// Explicit host override (`--dart-define=DAWR_EMULATOR_HOST`). When empty,
  /// [resolvedHost] picks `10.0.2.2` on Android and `127.0.0.1` elsewhere.
  final String host;
  final int authPort;
  final int firestorePort;
  final int functionsPort;
  final String projectId;

  String resolvedHost({required bool isAndroid}) {
    final trimmed = host.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return isAndroid ? androidEmulatorHost : loopbackHost;
  }
}

/// Compile-time runtime configuration for the DAWR Mobile App.
///
/// Pure Dart so domain code and unit tests can validate mode resolution without
/// Flutter UI or Firebase SDK imports (`AD-11`).
final class DawrRuntimeConfig {
  const DawrRuntimeConfig({
    required this.mode,
    this.emulator = const DawrEmulatorConfig(),
    this.googleServerClientId = '',
  });

  final DawrRuntimeMode mode;
  final DawrEmulatorConfig emulator;
  final String googleServerClientId;

  static const String stagingProjectId = 'dawr-staging';
  static const String prodProjectId = 'dawr-prod';

  bool get usesFirebase => mode.usesFirebase;

  /// True for live Firebase projects (`prod`, `staging`) that back Remote
  /// Config, Crashlytics collection, and Play Integrity token refresh.
  bool get usesCloudEdgeServices =>
      mode == DawrRuntimeMode.prod || mode == DawrRuntimeMode.staging;

  /// Expected Firebase project ID for [mode] (matching `.firebaserc`).
  String? get expectedProjectId => switch (mode) {
    DawrRuntimeMode.staging => stagingProjectId,
    DawrRuntimeMode.prod => prodProjectId,
    DawrRuntimeMode.emulator => emulator.projectId,
    DawrRuntimeMode.fake => null,
  };

  /// Throws a [StateError] when the initialized Firebase project does not match
  /// [mode] (prevents `DAWR_ENV=staging` from silently targeting `dawr-prod` or
  /// vice versa).
  void validateProjectId(String actualProjectId) => validateFirebaseProjectId(
    mode,
    actualProjectId,
    expected: expectedProjectId,
  );

  /// Resolves [rawEnv] against [isDebugMode].
  ///
  /// When [rawEnv] is empty/omitted, debug builds default to
  /// [DawrRuntimeMode.emulator] (Firebase Emulator Suite, avoiding accidental
  /// writes to `dawr-prod`) and non-debug builds default to
  /// [DawrRuntimeMode.prod]. Pass `DAWR_ENV=fake` in debug builds to run on
  /// in-memory fakes with `DevScenarioPanel`.
  factory DawrRuntimeConfig.resolve({
    required String rawEnv,
    required bool isDebugMode,
    DawrEmulatorConfig emulator = const DawrEmulatorConfig(),
    String googleServerClientId = '',
  }) {
    final normalized = rawEnv.trim().toLowerCase();
    final mode = switch (normalized) {
      '' => isDebugMode ? DawrRuntimeMode.emulator : DawrRuntimeMode.prod,
      'prod' => DawrRuntimeMode.prod,
      'staging' => DawrRuntimeMode.staging,
      'emulator' => DawrRuntimeMode.emulator,
      'fake' when isDebugMode => DawrRuntimeMode.fake,
      'fake' => throw StateError(
        'DAWR_ENV=fake is only permitted in debug builds.',
      ),
      _ => throw ArgumentError.value(
        rawEnv,
        'DAWR_ENV',
        'Expected one of: prod, staging, emulator, fake.',
      ),
    };
    return DawrRuntimeConfig(
      mode: mode,
      emulator: emulator,
      googleServerClientId: googleServerClientId.trim(),
    );
  }

  /// Reads compile-time `--dart-define` values with [isDebugMode] supplied by
  /// the caller (typically `kDebugMode`).
  factory DawrRuntimeConfig.fromEnvironment({required bool isDebugMode}) {
    const rawEnv = String.fromEnvironment('DAWR_ENV');
    const host = String.fromEnvironment('DAWR_EMULATOR_HOST');
    const authPort = int.fromEnvironment(
      'DAWR_AUTH_EMULATOR_PORT',
      defaultValue: DawrEmulatorConfig.defaultAuthPort,
    );
    const firestorePort = int.fromEnvironment(
      'DAWR_FIRESTORE_EMULATOR_PORT',
      defaultValue: DawrEmulatorConfig.defaultFirestorePort,
    );
    const functionsPort = int.fromEnvironment(
      'DAWR_FUNCTIONS_EMULATOR_PORT',
      defaultValue: DawrEmulatorConfig.defaultFunctionsPort,
    );
    const projectId = String.fromEnvironment(
      'DAWR_FIREBASE_PROJECT_ID',
      defaultValue: DawrEmulatorConfig.defaultProjectId,
    );
    const serverClientId = String.fromEnvironment(
      'DAWR_GOOGLE_SERVER_CLIENT_ID',
    );
    return DawrRuntimeConfig.resolve(
      rawEnv: rawEnv,
      isDebugMode: isDebugMode,
      emulator: const DawrEmulatorConfig(
        host: host,
        authPort: authPort,
        firestorePort: firestorePort,
        functionsPort: functionsPort,
        projectId: projectId,
      ),
      googleServerClientId: serverClientId,
    );
  }
}

/// Validates that [actualProjectId] matches the expected Firebase project for
/// [mode] (`dawr-staging` for `staging`, `dawr-prod` for `prod`).
void validateFirebaseProjectId(
  DawrRuntimeMode mode,
  String actualProjectId, {
  String? expected,
}) {
  final expectedId =
      expected ??
      switch (mode) {
        DawrRuntimeMode.staging => DawrRuntimeConfig.stagingProjectId,
        DawrRuntimeMode.prod => DawrRuntimeConfig.prodProjectId,
        DawrRuntimeMode.emulator || DawrRuntimeMode.fake => null,
      };
  if (expectedId == null) return;
  final actual = actualProjectId.trim();
  if (actual != expectedId) {
    throw StateError(
      'DAWR_ENV=${mode.name} expects Firebase project "$expectedId", '
      'but loaded "$actual".',
    );
  }
}

/// Selected Android App Check attestation provider (`SC-13`, `AD-14`).
enum DawrAppCheckProviderKind { playIntegrity, debug }

/// Pure selection rule for Android App Check (`SC-13`, `AD-14`).
///
/// Production and all non-debug builds always require [playIntegrity]; [debug]
/// is restricted strictly to debug builds targeting `staging` or `emulator`.
DawrAppCheckProviderKind selectAndroidAppCheckProvider({
  required DawrRuntimeMode mode,
  required bool isDebugMode,
  required bool isReleaseMode,
}) {
  if (isReleaseMode || !isDebugMode || mode == DawrRuntimeMode.prod) {
    return DawrAppCheckProviderKind.playIntegrity;
  }
  return DawrAppCheckProviderKind.debug;
}
