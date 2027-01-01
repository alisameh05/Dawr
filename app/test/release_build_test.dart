import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Compiles `main.dart` the way `flutter build --release` does (AOT, tree
/// shaken, product mode) and inspects what is left in the program.
void main() {
  test('release builds contain the app but not the Dev Scenario Panel', () async {
    const panel = 'class DevScenarioPanel';
    const debugAppCheck = 'abstract final class DawrDebugAppCheckProvider';
    expect(
      File('lib/dev/dev_scenario_panel.dart').readAsStringSync(),
      contains(panel),
      reason: 'The marker below must name the real panel class',
    );
    expect(
      File('lib/core/data/firebase_app_check_debug.dart').readAsStringSync(),
      contains(debugAppCheck),
      reason: 'The marker below must name the real debug App Check class',
    );

    final program = latin1.decode(await _compileRelease());
    expect(program, contains('class DawrApp'));
    expect(program, isNot(contains(panel)));
    expect(program, isNot(contains('class FakeConnectivity')));
    expect(
      program,
      isNot(contains(debugAppCheck)),
      reason: 'Release AOT builds must tree-shake DawrDebugAppCheckProvider (SC-13)',
    );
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
