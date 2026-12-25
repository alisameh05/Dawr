import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';

import 'app_harness.dart';
import 'provider_fixture.dart';

ProviderSession fakeProviderSession(
  FakeBackend backend,
  CallerIdentity caller,
) => (
  uid: caller.uid,
  organization: FakeOrganizationRepository(backend: backend, caller: caller),
  queueOps: FakeQueueOpsRepository(backend: backend, caller: caller),
);

/// A fixture over [FakeBackend] for the Organization and Queue Ops contracts.
Future<ProviderFixture> createFakeProviderFixture({
  FakeBackend Function(FixedClock clock)? createBackend,
}) async {
  final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
  final backend = createBackend?.call(clock) ?? FakeBackend(clock: clock);
  var accounts = 0;

  ProviderSession session(CallerIdentity caller) =>
      fakeProviderSession(backend, caller);

  return (
    createProvider:
        ({
          bool emailVerified = true,
          Duration reauthAge = Duration.zero,
        }) async {
          final number = ++accounts;
          return session(
            CallerIdentity(
              uid: 'provider_$number',
              role: CallerRole.serviceProvider,
              displayName: 'Provider $number',
              emailVerified: emailVerified,
              lastAuthAt: clock.now().subtract(reauthAge),
            ),
          );
        },
    createCustomerCaller: () async {
      final number = ++accounts;
      return session(
        CallerIdentity(
          uid: 'customer_caller_$number',
          role: CallerRole.customer,
          displayName: 'Customer $number',
          lastAuthAt: clock.now(),
        ),
      );
    },
    createCustomer: () async {
      final number = ++accounts;
      return FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'customer_$number',
        displayLabel: () => 'Customer $number',
      );
    },
    setInviteEmailDelivery: (bool delivers) async {
      backend.inviteEmail.outcome = delivers
          ? InviteEmailOutcome.sent
          : InviteEmailOutcome.failed;
    },
    advanceClock: (Duration duration) async {
      clock.time = clock.time.add(duration);
      backend.tick();
    },
    dispose: backend.close,
  );
}
