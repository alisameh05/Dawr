import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';

import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/customer_ticket_repository_contract.dart';

void main() {
  test('expiry wins over starting service between clock ticks', () async {
    final clock = FixedClock(DateTime.utc(2026));
    final backend = FakeBackend(clock: clock);
    addTearDown(backend.close);
    final first = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
    final called = backend.callNext(first.queueId);
    clock.time = called.graceExpiresAt!;
    expect(
      () => backend.startServing(first.queueId),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      backend.listCustomerTicketHistory('c1', pageSize: 1).items.single.status,
      TicketStatus.missed,
    );
  });
  defineCustomerTicketRepositoryContract(
    name: 'Fake',
    createFixture: () async {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
      final backend = FakeBackend(clock: clock);
      return (
        primaryQrUrl: 'https://dawr-prod.web.app/q/K7M4P9',
        customer: FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'customer_1',
          displayLabel: () => 'Nour',
        ),
        otherCustomer: FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'customer_2',
          displayLabel: () => 'Salma',
        ),
        createCustomer: (String uid) async => FakeCustomerTicketRepository(
          backend: backend,
          customerUid: uid,
          displayLabel: () => 'Customer $uid',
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
