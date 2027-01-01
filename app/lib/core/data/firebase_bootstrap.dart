import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/crashlytics_telemetry.dart';
import 'package:dawr/core/data/firebase_app_check_bootstrap.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';

/// Synthetic Firebase app options used strictly for local emulator runs so no
/// real project credentials or `google-services.json` are needed in Git.
FirebaseOptions emulatorFirebaseOptions(DawrRuntimeConfig config) =>
    FirebaseOptions(
      apiKey: 'demo-dawr-api-key',
      appId: '1:000000000000:android:0000000000000000',
      messagingSenderId: '000000000000',
      projectId: config.emulator.projectId,
    );

/// Initializes Firebase for [config], configures Crashlytics (`SC-10`) and App
/// Check (`SC-13`, `AD-14`), and connects Auth, Firestore, and Functions
/// (`europe-west3`) to the local Emulator Suite when
/// `config.mode == DawrRuntimeMode.emulator`.
///
/// Returns `null` in [DawrRuntimeMode.fake].
Future<FirebaseApp?> initializeDawrFirebase(
  DawrRuntimeConfig config, {
  required bool isAndroid,
  bool isTest = false,
}) async {
  if (!config.usesFirebase) {
    if (Firebase.apps.isNotEmpty) {
      try {
        await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
          false,
        );
      } catch (_) {}
    }
    return null;
  }

  final FirebaseApp app;
  if (Firebase.apps.isNotEmpty) {
    app = Firebase.app();
  } else if (config.mode == DawrRuntimeMode.emulator) {
    app = await Firebase.initializeApp(
      options: emulatorFirebaseOptions(config),
    );
  } else {
    app = await Firebase.initializeApp();
  }

  final firestore = FirebaseFirestore.instanceFor(app: app);
  if (config.mode == DawrRuntimeMode.emulator) {
    final host = config.emulator.resolvedHost(isAndroid: isAndroid);
    await FirebaseAuth.instanceFor(app: app)
        .useAuthEmulator(host, config.emulator.authPort);
    firestore.settings = const Settings(
      persistenceEnabled: true,
      sslEnabled: false,
    );
    firestore.useFirestoreEmulator(host, config.emulator.firestorePort);
    FirebaseFunctions.instanceFor(
      app: app,
      region: DawrEmulatorConfig.region,
    ).useFunctionsEmulator(host, config.emulator.functionsPort);
  } else {
    config.validateProjectId(app.options.projectId);
    firestore.settings = const Settings(persistenceEnabled: true);
  }

  final crashlytics = DawrCrashlyticsTelemetry(
    client: FirebaseCrashlyticsClient(FirebaseCrashlytics.instance),
    enabled: shouldEnableCrashlytics(config, isTest: isTest),
  );
  await crashlytics.configureCollection();
  crashlytics.installErrorHandlers();

  await activateDawrAppCheck(config, app: app, isAndroid: isAndroid);

  return app;
}
