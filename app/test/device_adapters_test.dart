import 'package:dawr/core/data/device_adapters.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  group('PackageInfoBuildInformationReader', () {
    test(
      'parses positive integer build numbers from platform metadata',
      () async {
        final reader = PackageInfoBuildInformationReader(
          readBuildNumber: () async => '42',
        );

        final build = await reader.read();

        expect(build.number, 42);
      },
    );

    test(
      'falls back to build 1 for blank, invalid, or non-positive values',
      () async {
        for (final raw in ['', '   ', 'abc', '0', '-3', '1.2']) {
          final reader = PackageInfoBuildInformationReader(
            readBuildNumber: () async => raw,
          );

          final build = await reader.read();

          expect(build.number, 1, reason: 'Expected fallback for "$raw"');
        }
      },
    );

    test(
      'falls back to build 1 when platform metadata lookup throws',
      () async {
        final reader = PackageInfoBuildInformationReader(
          readBuildNumber: () async => throw Exception('platform error'),
        );

        final build = await reader.read();

        expect(build.number, 1);
      },
    );
  });

  group('UrlLauncherLinkLauncher', () {
    test('launches valid HTTPS URIs with a host', () async {
      Uri? launched;
      final launcher = UrlLauncherLinkLauncher(
        launchExternal: (uri) async {
          launched = uri;
          return true;
        },
      );
      final target = Uri.parse(
        'https://github.com/alisameh05/Dawr/releases/latest',
      );

      expect(await launcher.openExternalHttps(target), isTrue);
      expect(launched, target);
    });

    test(
      'rejects non-HTTPS or hostless URIs without calling platform',
      () async {
        var called = false;
        final launcher = UrlLauncherLinkLauncher(
          launchExternal: (_) async {
            called = true;
            return true;
          },
        );

        for (final raw in [
          'http://github.com/alisameh05/Dawr/releases/latest',
          'javascript:alert(1)',
          'https://',
          '/relative/path',
        ]) {
          expect(
            await launcher.openExternalHttps(Uri.parse(raw)),
            isFalse,
            reason: 'Expected rejection for "$raw"',
          );
        }
        expect(called, isFalse);
      },
    );

    test('returns false when platform launcher fails or throws', () async {
      final returnsFalse = UrlLauncherLinkLauncher(
        launchExternal: (_) async => false,
      );
      final throwsError = UrlLauncherLinkLauncher(
        launchExternal: (_) async => throw Exception('no browser'),
      );
      final target = Uri.parse(
        'https://github.com/alisameh05/Dawr/releases/latest',
      );

      expect(await returnsFalse.openExternalHttps(target), isFalse);
      expect(await throwsError.openExternalHttps(target), isFalse);
    });
  });

  group('PermissionHandlerNotificationPermission', () {
    PermissionHandlerNotificationPermission reporting(
      PermissionStatus status,
    ) => PermissionHandlerNotificationPermission(
      readPlatformStatus: () async => status,
      requestPlatformPermission: () async => status,
    );

    test('maps a request result to what the app can do', () async {
      for (final (status, access) in [
        (PermissionStatus.granted, NotificationAccess.granted),
        (PermissionStatus.limited, NotificationAccess.granted),
        (PermissionStatus.provisional, NotificationAccess.granted),
        (PermissionStatus.denied, NotificationAccess.denied),
        (PermissionStatus.restricted, NotificationAccess.denied),
        (
          PermissionStatus.permanentlyDenied,
          NotificationAccess.permanentlyDenied,
        ),
      ]) {
        expect(await reporting(status).request(), access, reason: status.name);
      }
    });

    test('never takes "permanently denied" from a status read', () async {
      final permission = reporting(PermissionStatus.permanentlyDenied);

      expect(await permission.readStatus(), NotificationAccess.denied);
    });

    test('reports unavailable when the platform fails', () async {
      final permission = PermissionHandlerNotificationPermission(
        readPlatformStatus: () async => throw Exception('no plugin'),
        requestPlatformPermission: () async => throw Exception('no plugin'),
      );

      expect(await permission.readStatus(), NotificationAccess.unavailable);
      expect(await permission.request(), NotificationAccess.unavailable);
    });
  });

  group('PermissionHandlerSettingsOpener', () {
    test('says whether the settings page opened', () async {
      for (final (platform, opened) in <(Future<bool> Function(), bool)>[
        (() async => true, true),
        (() async => false, false),
        (() async => throw Exception('no settings'), false),
      ]) {
        final opener = PermissionHandlerSettingsOpener(
          openPlatformSettings: platform,
        );

        expect(await opener.openAppSettings(), opened);
      }
    });
  });

  group('PermissionHandlerCameraPermission', () {
    PermissionHandlerCameraPermission reporting(PermissionStatus status) =>
        PermissionHandlerCameraPermission(
          readPlatformStatus: () async => status,
          requestPlatformPermission: () async => status,
        );

    test('maps a request result to what the app can do', () async {
      for (final (status, access) in [
        (PermissionStatus.granted, CameraAccess.granted),
        (PermissionStatus.limited, CameraAccess.granted),
        (PermissionStatus.provisional, CameraAccess.granted),
        (PermissionStatus.denied, CameraAccess.denied),
        (PermissionStatus.restricted, CameraAccess.denied),
        (PermissionStatus.permanentlyDenied, CameraAccess.permanentlyDenied),
      ]) {
        expect(await reporting(status).request(), access, reason: status.name);
      }
    });

    test('never takes "permanently denied" from a status read', () async {
      final permission = reporting(PermissionStatus.permanentlyDenied);

      expect(await permission.readStatus(), CameraAccess.denied);
    });

    test('reports unavailable when the platform fails', () async {
      final permission = PermissionHandlerCameraPermission(
        readPlatformStatus: () async => throw Exception('no plugin'),
        requestPlatformPermission: () async => throw Exception('no plugin'),
      );

      expect(await permission.readStatus(), CameraAccess.unavailable);
      expect(await permission.request(), CameraAccess.unavailable);
    });
  });
}
