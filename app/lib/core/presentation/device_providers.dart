import 'package:dawr/core/data/asset_chime_player.dart';
import 'package:dawr/core/data/device_adapters.dart';
import 'package:dawr/core/data/file_export_adapter.dart';
import 'package:dawr/core/data/firebase_push_messaging_adapter.dart';
import 'package:dawr/core/data/mobile_scanner_adapter.dart';
import 'package:dawr/core/data/platform_connectivity.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:dawr/core/domain/push_messaging.dart';
import 'package:dawr/core/presentation/qr_scanner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final connectivitySourceProvider = Provider<ConnectivitySource>(
  (ref) => PlatformConnectivity(),
);

final chimePlayerProvider = Provider<ChimePlayer>((ref) {
  final player = AssetChimePlayer();
  ref.onDispose(player.dispose);
  return player;
});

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

final notificationPermissionProvider = Provider<NotificationPermission>(
  (ref) => const PermissionHandlerNotificationPermission(),
);

/// Push messaging seam; defaults to [DisabledPushMessagingAdapter] in fake
/// mode/widget tests and is overridden with [FirebasePushMessagingAdapter] in
/// Firebase runtime modes (`EXT-02`).
final pushMessagingAdapterProvider = Provider<PushMessagingAdapter>(
  (ref) => const DisabledPushMessagingAdapter(),
);

final deviceSettingsOpenerProvider = Provider<DeviceSettingsOpener>(
  (ref) => const PermissionHandlerSettingsOpener(),
);

final cameraPermissionProvider = Provider<CameraPermission>(
  (ref) => const PermissionHandlerCameraPermission(),
);

final qrScannerFactoryProvider = Provider<QrScannerAdapter Function()>(
  (ref) => MobileQrScannerAdapter.new,
);

/// Generic file save and share adapter (no storage permissions).
final fileExportAdapterProvider = Provider<FileExportAdapter>((ref) {
  final adapter = PlatformFileExportAdapter();
  ref.onDispose(() {
    adapter.deleteTemporaryFiles();
  });
  return adapter;
});
