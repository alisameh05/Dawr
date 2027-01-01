import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Compiles `main.dart` the way `flutter build --release` does (AOT, tree
/// shaken, product mode) and inspects what is left in the program.
void main() {
  test('release builds keep Firebase defaults and tree-shake DevScenarioPanel, fakes, and debug App Check', () async {
    const markers = <({String file, String marker, String reason})>[
      (
        file: 'lib/dev/dev_scenario_panel.dart',
        marker: 'class DevScenarioPanel',
        reason: 'DevScenarioPanel must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/core/data/fake_connectivity.dart',
        marker: 'class FakeConnectivity',
        reason: 'FakeConnectivity must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/core/data/fake_backend.dart',
        marker: 'class FakeBackend',
        reason: 'FakeBackend must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/core/data/fake_startup_config_repository.dart',
        marker: 'class FakeStartupConfigRepository',
        reason: 'FakeStartupConfigRepository must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/features/auth/data/fake_auth_repository.dart',
        marker: 'class FakeAuthRepository',
        reason: 'FakeAuthRepository must be tree-shaken out of release builds',
      ),
      (
        file:
            'lib/features/organization/data/fake_organization_repository.dart',
        marker: 'class FakeOrganizationRepository',
        reason: 'FakeOrganizationRepository must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/features/queue_ops/data/fake_queue_ops_repository.dart',
        marker: 'class FakeQueueOpsRepository',
        reason:
            'FakeQueueOpsRepository must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/features/customer_ticket/data/fake_customer_ticket_repository.dart',
        marker: 'class FakeCustomerTicketRepository',
        reason: 'FakeCustomerTicketRepository must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/features/analytics/data/fake_analytics_repository.dart',
        marker: 'class FakeAnalyticsRepository',
        reason:
            'FakeAnalyticsRepository must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/features/reviews/data/fake_review_repository.dart',
        marker: 'class FakeReviewRepository',
        reason:
            'FakeReviewRepository must be tree-shaken out of release builds',
      ),
      (
        file: 'lib/core/data/firebase_app_check_debug.dart',
        marker: 'abstract final class DawrDebugAppCheckProvider',
        reason: 'Release AOT builds must tree-shake DawrDebugAppCheckProvider (SC-13)',
      ),
    ];

    for (final entry in markers) {
      expect(
        File(entry.file).readAsStringSync(),
        contains(entry.marker),
        reason: 'Marker "${entry.marker}" must match ${entry.file}',
      );
    }

    final program = latin1.decode(await _compileRelease());
    expect(program, contains('class DawrApp'));
    expect(program, contains('class FirebaseAuthRepository'));
    expect(program, contains('class FirebaseOrganizationRepository'));
    expect(program, contains('class FirebaseQueueOpsRepository'));
    expect(program, contains('class FirebaseCustomerTicketRepository'));
    expect(program, contains('class FirebaseAnalyticsRepository'));
    expect(program, contains('class FirebaseReviewRepository'));
    expect(program, contains('class FirebaseStartupConfigRepository'));

    for (final entry in markers) {
      expect(program, isNot(contains(entry.marker)), reason: entry.reason);
    }
    expect(
      program,
      isNot(contains('const AndroidDebugProvider()')),
      reason:
          'Release AOT builds must not construct AndroidDebugProvider (SC-13)',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<List<int>> _compileRelease() async {
  const packages = '.dart_tool/package_config.json';
  final config =
      jsonDecode(File(packages).readAsStringSync()) as Map<String, Object?>;
  final cache = Directory.fromUri(
    Uri.parse('${config['flutterRoot']}/bin/cache/'),
  ).path;
  final output = Directory.systemTemp.createTempSync('dawr_release_');
  addTearDown(() => output.deleteSync(recursive: true));
  final program = File('${output.path}/app.dill');
  final result = await Process.run(
    '$cache/dart-sdk/bin/dartaotruntime${Platform.isWindows ? '.exe' : ''}',
    [
      '$cache/dart-sdk/bin/snapshots/frontend_server_aot.dart.snapshot',
      '--sdk-root',
      '$cache/artifacts/engine/common/flutter_patched_sdk_product/',
      '--target=flutter',
      '-Ddart.vm.profile=false',
      '-Ddart.vm.product=true',
      '--aot',
      '--tfa',
      '--packages',
      packages,
      '--output-dill',
      program.path,
      'package:dawr/main.dart',
    ],
  );
  expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  return program.readAsBytesSync();
}
