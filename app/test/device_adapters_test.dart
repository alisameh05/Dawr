import 'package:dawr/core/data/device_adapters.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
