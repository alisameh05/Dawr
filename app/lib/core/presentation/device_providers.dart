import 'package:dawr/core/data/device_adapters.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final preferencesStoreProvider = Provider<PreferencesStore>(
  (ref) => DevicePreferencesStore(),
);

// The startup gate will supply installed package metadata. This initial
// build has no version check and uses the scaffold's bundled build number.
final buildInformationProvider = Provider<BuildInformation>(
  (ref) => const BuildInformation(number: 1),
);
