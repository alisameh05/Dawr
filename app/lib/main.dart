import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/firebase_bootstrap.dart';
import 'package:dawr/core/data/firebase_push_messaging_adapter.dart';
import 'package:dawr/core/data/firebase_startup_config_repository.dart';
import 'package:dawr/dev/dev_scenario_panel.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final runtimeConfig = DawrRuntimeConfig.fromEnvironment(
    isDebugMode: kDebugMode,
  );
  if (runtimeConfig.usesFirebase) {
    await initializeDawrFirebase(
      runtimeConfig,
      isAndroid: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
    );
  }
  final bootstrapContainer = ProviderContainer();
  final buildInformation = await bootstrapContainer
      .read(buildInformationReaderProvider)
      .read();
  bootstrapContainer.dispose();
  runApp(dawrRoot(buildInformation, runtimeConfig: runtimeConfig));
}

/// The app and its provider scope.
///
/// [kDebugMode] is a compile-time constant, so release and profile builds drop
/// the Dev Scenario Panel together with everything only it uses.
///
/// Repository defaults remain fake-backed until SPEC-4.1.9 (#169).
Widget dawrRoot(
  BuildInformation buildInformation, {
  DawrRuntimeConfig? runtimeConfig,
}) => ProviderScope(
  overrides: [
    buildInformationProvider.overrideWithValue(buildInformation),
    if (runtimeConfig != null)
      dawrRuntimeConfigProvider.overrideWithValue(runtimeConfig),
    if (runtimeConfig?.usesFirebase == true)
      pushMessagingAdapterProvider.overrideWith(
        (ref) => FirebasePushMessagingAdapter(),
      ),
    if (runtimeConfig?.usesCloudEdgeServices == true)
      startupConfigRepositoryProvider.overrideWith(
        (ref) => FirebaseStartupConfigRepository.forMode(
          client: FirebaseRemoteConfigClient(FirebaseRemoteConfig.instance),
          mode: runtimeConfig!.mode,
        ),
      ),
    if (kDebugMode) devScenarioConnectivity,
  ],
  child: const DawrApp(debugTools: kDebugMode ? DevScenarioPanel.new : null),
);

/// Active compile-time runtime configuration resolved in [main].
final dawrRuntimeConfigProvider = Provider<DawrRuntimeConfig>(
  (ref) => DawrRuntimeConfig.fromEnvironment(isDebugMode: kDebugMode),
);
