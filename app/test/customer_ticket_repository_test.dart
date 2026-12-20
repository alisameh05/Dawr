import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';

import 'support/app_harness.dart';
import 'support/customer_ticket_repository_contract.dart';

void main() {
  defineCustomerTicketRepositoryContract(
    name: 'Fake',
    createFixture: () async {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
      final backend = FakeBackend(clock: clock);
      return (
        customer: FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'customer_1',
          displayLabel: 'Nour',
        ),
        otherCustomer: FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'customer_2',
          displayLabel: 'Salma',
        ),
        createCustomer: (String uid) async => FakeCustomerTicketRepository(
          backend: backend,
          customerUid: uid,
          displayLabel: 'Customer $uid',
        ),
        callNext: (String queueId) async => backend.callNext(queueId),
        startServing: (String queueId) async => backend.startServing(queueId),
        complete: (String queueId) async => backend.complete(queueId),
        setQueueStatus: (String queueId, QueueStatus status) async =>
            backend.setQueueStatus(queueId, status),
        advanceClock: (Duration duration) async {
          clock.time = clock.time.add(duration);
          backend.tick();
        },
        dispose: backend.close,
      );
    },
  );
}
