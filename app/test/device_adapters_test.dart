import 'dart:io';
import 'dart:typed_data';

import 'package:dawr/core/data/device_adapters.dart';
import 'package:dawr/core/data/file_export_adapter.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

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

  group('PlatformFileExportAdapter', () {
    final sampleBytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);

    test('saveFile maps saved, canceled, and failed outcomes', () async {
      String? capturedName;
      String? capturedMime;
      final saved = PlatformFileExportAdapter(
        saveWithPlatform:
            ({
              required fileName,
              required bytes,
              required mimeType,
              dialogTitle,
            }) async {
              capturedName = fileName;
              capturedMime = mimeType;
              return Uri.parse('content://downloads/dawr-A-qr.png');
            },
      );
      expect(
        await saved.saveFile(
          bytes: sampleBytes,
          fileName: 'dawr-A-qr.png',
          mimeType: 'image/png',
          dialogTitle: 'Save QR',
        ),
        FileSaveOutcome.saved,
      );
      expect(capturedName, 'dawr-A-qr.png');
      expect(capturedMime, 'image/png');

      final canceled = PlatformFileExportAdapter(
        saveWithPlatform: ({
          required fileName,
          required bytes,
          required mimeType,
          dialogTitle,
        }) async => null,
      );
      expect(
        await canceled.saveFile(
          bytes: sampleBytes,
          fileName: 'dawr-A-qr.png',
          mimeType: 'image/png',
        ),
        FileSaveOutcome.canceled,
      );

      final throwing = PlatformFileExportAdapter(
        saveWithPlatform: ({
          required fileName,
          required bytes,
          required mimeType,
          dialogTitle,
        }) async => throw Exception('SAF error'),
      );
      expect(
        await throwing.saveFile(
          bytes: sampleBytes,
          fileName: 'dawr-A-qr.png',
          mimeType: 'image/png',
        ),
        FileSaveOutcome.failed,
      );
    });

    test('saveFile rejects empty bytes or unsafe file names without calling platform', () async {
      var called = false;
      final adapter = PlatformFileExportAdapter(
        saveWithPlatform:
            ({
              required fileName,
              required bytes,
              required mimeType,
              dialogTitle,
            }) async {
              called = true;
              return Uri.parse('content://test');
            },
      );
      expect(
        await adapter.saveFile(
          bytes: Uint8List(0),
          fileName: 'ok.png',
          mimeType: 'image/png',
        ),
        FileSaveOutcome.failed,
      );
      for (final bad in ['', '   ', '.', '..', '../evil.png', r'a\b.png']) {
        expect(
          await adapter.saveFile(
            bytes: sampleBytes,
            fileName: bad,
            mimeType: 'image/png',
          ),
          FileSaveOutcome.failed,
          reason: 'Should reject "$bad"',
        );
      }
      expect(called, isFalse);
    });

    test(
      'share maps success, dismissed, unavailable, and throws to outcomes',
      () async {
        for (final (status, expected) in [
          (ShareResultStatus.success, ShareOutcome.shared),
          (ShareResultStatus.dismissed, ShareOutcome.dismissed),
          (ShareResultStatus.unavailable, ShareOutcome.unknown),
        ]) {
          final adapter = PlatformFileExportAdapter(
            shareWithPlatform: (_) async => ShareResult('raw', status),
          );
          expect(await adapter.share(text: 'Invite code'), expected);
        }

        final failing = PlatformFileExportAdapter(
          shareWithPlatform: (_) async => throw Exception('share failed'),
        );
        expect(await failing.share(text: 'Invite code'), ShareOutcome.failed);
        expect(await failing.share(), ShareOutcome.failed);
      },
    );

    test(
      'share writes temporary file and deletes it on deleteTemporaryFiles',
      () async {
        late Directory created;
        String? sharedPath;
        List<String>? overrides;
        final adapter = PlatformFileExportAdapter(
          createTempDirectory: () async {
            created = await Directory.systemTemp.createTemp('dawr_test_share_');
            return created;
          },
          shareWithPlatform: (params) async {
            sharedPath = params.files!.single.path;
            overrides = params.fileNameOverrides;
            expect(File(sharedPath!).existsSync(), isTrue);
            return const ShareResult('app', ShareResultStatus.success);
          },
        );

        final outcome = await adapter.share(
          bytes: sampleBytes,
          fileName: 'poster.pdf',
          mimeType: 'application/pdf',
          title: 'Poster',
        );
        expect(outcome, ShareOutcome.shared);
        expect(overrides, ['poster.pdf']);
        expect(File(sharedPath!).existsSync(), isTrue);

        await adapter.deleteTemporaryFiles();
        expect(created.existsSync(), isFalse);
      },
    );

    test(
      'share cleans up temporary file immediately if platform throws',
      () async {
        late Directory created;
        final adapter = PlatformFileExportAdapter(
          createTempDirectory: () async {
            created = await Directory.systemTemp.createTemp('dawr_test_share_');
            return created;
          },
          shareWithPlatform: (_) async => throw Exception('boom'),
        );

        final outcome = await adapter.share(
          bytes: sampleBytes,
          fileName: 'qr.png',
          mimeType: 'image/png',
        );
        expect(outcome, ShareOutcome.failed);
        expect(created.existsSync(), isFalse);
      },
    );
  });
}
