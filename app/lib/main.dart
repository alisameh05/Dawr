import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/dev/dev_scenario_panel.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final bootstrapContainer = ProviderContainer();
  final buildInformation = await bootstrapContainer
      .read(buildInformationReaderProvider)
      .read();
  bootstrapContainer.dispose();
  runApp(dawrRoot(buildInformation));
}

/// The app and its provider scope.
///
/// [kDebugMode] is a compile-time constant, so release and profile builds drop
/// the Dev Scenario Panel together with everything only it uses.
Widget dawrRoot(BuildInformation buildInformation) => ProviderScope(
  overrides: [
    buildInformationProvider.overrideWithValue(buildInformation),
    if (kDebugMode) devScenarioConnectivity,
  ],
  child: const DawrApp(debugTools: kDebugMode ? DevScenarioPanel.new : null),
);
