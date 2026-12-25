import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'flaky_customer_ticket_repository.dart';
import 'snapshot_repository.dart';
import 'ticket_harness.dart';

/// The app signed in as the demo Customer, over a repository that can fail.
typedef JoinApp = ({
  FakeBackend backend,
  FlakyCustomerTicketRepository repository,
  FixedClock clock,
  TestConnectivity connectivity,
});

/// Pumps the app over a fresh fake, after [arrange] has set it up.
Future<JoinApp> pumpJoin(
  WidgetTester tester, {
  void Function(FakeBackend backend, FixedClock clock)? arrange,
  String? preview,
  bool reduceMotion = true,
}) async {
  final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
  final (:backend, :repository) = customerFakes(clock: clock);
  arrange?.call(backend, clock);
  final flaky = FlakyCustomerTicketRepository(repository);
  final connectivity = TestConnectivity();
  addTearDown(connectivity.close);
  // Ends the app, and with it any countdown still ticking.
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
  await pumpRepository(
    tester,
    flaky,
    clock: clock,
    connectivity: connectivity,
    reduceMotion: reduceMotion,
    initialLocation: preview == null
        ? null
        : AppRoutes.customerJoinPreview(preview),
  );
  return (
    backend: backend,
    repository: flaky,
    clock: clock,
    connectivity: connectivity,
  );
}

Finder get codeField => find.byType(TextField);

/// Types [code] on code entry, opening it from Home first if need be.
Future<void> typeCode(WidgetTester tester, String code) async {
  if (codeField.evaluate().isEmpty) {
    await tapVisible(tester, find.text('Enter code'));
  }
  await tester.enterText(codeField, code);
  await tester.pumpAndSettle();
}

/// Goes from wherever code entry can be reached to the preview of [code].
Future<void> previewCode(
  WidgetTester tester, [
  String code = FakeBackend.primaryCode,
]) async {
  await typeCode(tester, code);
  await tapVisible(tester, find.text('Preview queue'));
}

Future<void> tapText(WidgetTester tester, String label) =>
    tapVisible(tester, find.text(label));

/// Moves the clock on and lets the countdown tick.
Future<void> passTime(
  WidgetTester tester,
  FixedClock clock,
  Duration duration,
) async {
  clock.time = clock.time.add(duration);
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

/// Whether the button labeled [label] accepts a tap.
bool isEnabled(WidgetTester tester, String label) => tester
    .widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    )
    .enabled;

/// Everything TalkBack would announce on its own.
List<String> liveLabels() => [
  for (final node
      in find.semantics
          .byPredicate((node) => node.flagsCollection.isLiveRegion)
          .evaluate())
    node.getSemanticsData().label,
];

ProviderContainer appContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first));
