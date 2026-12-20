import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  testWidgets('a route in DawrApp can use the supplied device seams', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 20);
    final preferences = MemoryPreferences({'example': 'fixture'});
    await pumpDawrApp(
      tester,
      clock: FixedClock(now),
      preferences: preferences,
      build: const BuildInformation(number: 65),
    );
    await pushDawrScreen(
      tester,
      Consumer(
        builder: (context, ref, _) {
          final time = ref.watch(clockProvider).now();
          final build = ref.watch(buildInformationProvider).number;
          return Scaffold(body: Text('${time.toIso8601String()} / $build'));
        },
      ),
    );

    expect(find.text('2026-12-20T00:00:00.000Z / 65'), findsOneWidget);
    final context = tester.element(find.text('2026-12-20T00:00:00.000Z / 65'));
    final store = ProviderScope.containerOf(context)
        .read(preferencesStoreProvider);
    expect(await store.readString('example'), 'fixture');
    await store.writeString('example', 'updated');
    expect(await preferences.readString('example'), 'updated');
  });
}
