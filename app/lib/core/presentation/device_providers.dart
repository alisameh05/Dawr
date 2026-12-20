import 'package:dawr/core/data/device_adapters.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final preferencesStoreProvider = Provider<PreferencesStore>(
  (ref) => DevicePreferencesStore(),
);

final buildInformationReaderProvider = Provider<BuildInformationReader>(
  (ref) => const PackageInfoBuildInformationReader(),
);

/// Installed build metadata populated by [main] from [buildInformationReaderProvider]
/// and overridden directly in widget tests.
final buildInformationProvider = Provider<BuildInformation>(
  (ref) => const BuildInformation(number: 1),
);

final externalLinkLauncherProvider = Provider<ExternalLinkLauncher>(
  (ref) => const UrlLauncherLinkLauncher(),
);
