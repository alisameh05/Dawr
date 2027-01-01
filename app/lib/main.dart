import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/firebase_bootstrap.dart';
import 'package:dawr/core/data/firebase_push_messaging_adapter.dart';
import 'package:dawr/dev/dev_scenario_panel.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:dawr/core/presentation/firebase_providers.dart'
    show dawrRuntimeConfigProvider;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final runtimeConfig = DawrRuntimeConfig.fromEnvironment(
    isDebugMode: kDebugMode,
  );
  await initializeDawrFirebase(
    runtimeConfig,
    isAndroid: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  );
  final bootstrapContainer = ProviderContainer();
  final buildInformation = await bootstrapContainer
      .read(buildInformationReaderProvider)
      .read();
  bootstrapContainer.dispose();
  runApp(dawrRoot(buildInformation, runtimeConfig: runtimeConfig));
}

/// The app and its provider scope.
///
/// All 7 repository providers default to their live Firebase implementations.
/// [kDebugMode] is a compile-time constant, so release and profile builds drop
/// the Dev Scenario Panel, fake repositories, and debug connectivity helpers.
Widget dawrRoot(
  BuildInformation buildInformation, {
  DawrRuntimeConfig? runtimeConfig,
}) {
  final resolvedConfig =
      runtimeConfig ??
      DawrRuntimeConfig.fromEnvironment(isDebugMode: kDebugMode);
  final fakeModeSelected = resolvedConfig.mode == DawrRuntimeMode.fake;
  return ProviderScope(
    overrides: [
      buildInformationProvider.overrideWithValue(buildInformation),
      dawrRuntimeConfigProvider.overrideWithValue(resolvedConfig),
      if (resolvedConfig.usesFirebase)
        pushMessagingAdapterProvider.overrideWith(
          (ref) => FirebasePushMessagingAdapter(),
        ),
      if (resolvedConfig.mode == DawrRuntimeMode.emulator)
        startupConfigRepositoryProvider.overrideWith(
          (ref) => const _DefaultStartupConfigRepository(),
        ),
      // Keep kDebugMode directly on each branch (not in a local final) so the
      // AOT compiler constant-folds and tree-shakes all fakes and dev tools.
      if (kDebugMode) ...[
        if (fakeModeSelected) ...fakeRepositoryOverrides(),
        if (fakeModeSelected) devScenarioConnectivity,
      ],
    ],
    child: DawrApp(
      debugTools: kDebugMode
          ? (fakeModeSelected ? DevScenarioPanel.new : null)
          : null,
    ),
  );
}

/// Local emulator runs skip live cloud Remote Config fetches (`demo-dawr` has
/// no Remote Config emulator) and serve bundled [StartupConfig.defaults].
final class _DefaultStartupConfigRepository implements StartupConfigRepository {
  const _DefaultStartupConfigRepository();

  @override
  Future<StartupConfig> fetchStartupConfig() async => StartupConfig.defaults;
}
