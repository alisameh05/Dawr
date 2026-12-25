import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'snapshot_repository.dart';
import 'variants.dart';

/// The uid [customerAuth] signs in.
const demoCustomer = 'c1';

({FakeBackend backend, FakeCustomerTicketRepository repository}) customerFakes({
  Clock? clock,
}) {
  final backend = FakeBackend(clock: clock ?? FixedClock(DateTime.utc(2026)));
  addTearDown(backend.close);
  return (
    backend: backend,
    repository: FakeCustomerTicketRepository(
      backend: backend,
      customerUid: demoCustomer,
      displayLabel: () => 'Nour',
    ),
  );
}

/// Pumps the app signed in as the demo Customer over [repository].
Future<void> pumpRepository(
  WidgetTester tester,
  CustomerTicketRepository repository, {
  String? initialLocation,
  ConnectivitySource? connectivity,
  DateTime? now,
  Clock? clock,
  ChimePlayer? chime,
  bool reduceMotion = true,
}) async {
  final time = clock ?? FixedClock(now ?? DateTime.utc(2026));
  final auth = customerAuth(time);
  addTearDown(auth.dispose);
  await pumpDawrApp(
    tester,
    clock: time,
    authRepository: auth,
    customerRepository: repository,
    initialLocation: initialLocation,
    connectivity: connectivity,
    chime: chime,
    reduceMotion: reduceMotion,
  );
}

/// Signs in the demo Customer and returns the app's own fake.
Future<FakeBackend> pumpCustomer(
  WidgetTester tester, {
  ConnectivitySource? connectivity,
  DateTime? now,
  Clock? clock,
  ChimePlayer? chime,
  NotificationPermission? notificationPermission,
  DeviceSettingsOpener? deviceSettings,
  bool reduceMotion = true,
}) async {
  final time = clock ?? FixedClock(now ?? DateTime.utc(2026));
  final auth = customerAuth(time);
  addTearDown(auth.dispose);
  await pumpDawrApp(
    tester,
    clock: time,
    authRepository: auth,
    connectivity: connectivity,
    chime: chime,
    notificationPermission: notificationPermission,
    deviceSettings: deviceSettings,
    reduceMotion: reduceMotion,
  );
  return ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
      .read(fakeBackendProvider);
}

/// What every new screen owes: the locale's direction, labeled 48 dp targets,
/// no overflow and a settled frame under reduced motion.
Future<void> expectAccessible(
  WidgetTester tester,
  Look look,
  Finder anchor,
) async {
  await tester.pumpAndSettle();
  expect(tester.binding.transientCallbackCount, 0);
  expect(
    Directionality.of(tester.element(anchor)),
    look.pick(en: TextDirection.ltr, ar: TextDirection.rtl),
  );
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  expect(tester.takeException(), isNull);
}

/// Joins [uid] behind [guests] other visitors.
Ticket joinBehind(
  FakeBackend backend,
  int guests, {
  String uid = demoCustomer,
}) {
  for (var guest = 0; guest < guests; guest++) {
    backend.joinQueue('guest_$guest', 'Guest', FakeBackend.primaryCode);
  }
  return backend.joinQueue(uid, 'Nour', FakeBackend.primaryCode);
}

/// Home's card for a Ticket that ended during the session.
Finder outcomeCard(Ticket ticket) =>
    find.byKey(ValueKey('outcome_${ticket.ticketId}'));
