import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/reviews/reviews.dart';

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

  test('demo Customer is seeded to page across every Review row without affecting primary org or unseeded fakes', () async {
    final now = DateTime.utc(2026, 12, 20, 12);
    final clock = FixedClock(now);
    final seeded = FakeBackend(clock: clock);
    final unseeded = FakeBackend(clock: clock, seedHistory: false);
    addTearDown(seeded.close);
    addTearDown(unseeded.close);

    final repo = FakeCustomerTicketRepository(
      backend: seeded,
      customerUid: FakeBackend.demoCustomerUid,
      displayLabel: () => 'Demo customer',
    );
    final page1 = await repo.listCustomerTicketHistory(pageSize: 20);
    expect(page1.items, hasLength(20));
    expect(page1.hasMore, isTrue);
    expect(page1.nextCursor, isNotNull);

    final page2 = await repo.listCustomerTicketHistory(
      pageSize: 20,
      startAfterCursor: page1.nextCursor,
    );
    expect(page2.items.length, greaterThanOrEqualTo(5));
    expect(page2.hasMore, isFalse);

    final all = [...page1.items, ...page2.items];
    expect(
      all.every((t) => t.orgId != FakeBackend.primaryOrgId),
      isTrue,
      reason: 'Demo Customer visits must not alter primaryOrgId counts',
    );
    expect(
      all.every(
        (t) => t.finalizedAt!.isAfter(now.subtract(const Duration(days: 365))),
      ),
      isTrue,
    );
    expect(
      all.map((t) => visitReviewStatus(t, now)).toSet(),
      containsAll(VisitReviewStatus.values),
    );
    expect(
      all.map((t) => t.status).toSet(),
      containsAll([
        TicketStatus.completed,
        TicketStatus.completedAutoClosed,
        TicketStatus.missed,
        TicketStatus.canceled,
      ]),
    );
    // Includes a visit just after midnight in Africa/Cairo (00:15).
    expect(
      all.any((t) {
        final wall = CairoTime.toWallClock(t.finalizedAt!);
        return wall.hour == 0 && wall.minute == 15;
      }),
      isTrue,
    );
    // Includes a served visit under 1 minute (rounded up to 1 min minimum).
    expect(
      all.any(
        (t) =>
            t.status.isCompleted &&
            t.waitDurationSeconds != null &&
            t.waitDurationSeconds! < 60,
      ),
      isTrue,
    );

    // Unseeded backend stays completely empty for the demo Customer.
    expect(
      unseeded
          .listCustomerTicketHistory(FakeBackend.demoCustomerUid, pageSize: 20)
          .items,
      isEmpty,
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
