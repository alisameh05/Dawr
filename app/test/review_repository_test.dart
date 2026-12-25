import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/reviews/data/fake_review_repository.dart';

import 'support/app_harness.dart';
import 'support/review_repository_contract.dart';

void main() {
  defineReviewRepositoryContract(
    name: 'Fake',
    createFixture: () async {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 10, 0));
      final backend = FakeBackend(clock: clock, seedHistory: false);
      final admin = CallerIdentity(
        uid: FakeBackend.primaryAdminUid,
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        lastAuthAt: clock.now(),
      );
      const staffUid = 'staff_reviews_1';
      final staffCaller = CallerIdentity(
        uid: staffUid,
        role: CallerRole.serviceProvider,
        displayName: 'Staff',
        lastAuthAt: clock.now(),
      );
      final invite = backend.createStaffInvite(
        admin,
        requestId: '00000000-0000-4000-8000-000000002001',
        orgId: FakeBackend.primaryOrgId,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
      );
      backend.redeemStaffInvite(staffCaller, invite.invite.inviteCode);

      final secondary = backend.createQueue(
        admin,
        requestId: '00000000-0000-4000-8000-000000002002',
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'شباك البيانات',
        nameEn: 'Transcripts Desk',
        prefix: 'T',
      );
      backend.setQueueStatus(secondary.queueId, QueueStatus.open);

      var nextWalkInRequest = 0;

      return (
        orgId: FakeBackend.primaryOrgId,
        primaryQueueId: FakeBackend.primaryQueueId,
        secondaryQueueId: secondary.queueId,
        secondaryQueueCode: secondary.fallbackCode,
        customer: FakeReviewRepository(
          backend: backend,
          callerUid: 'cust_1',
          callerRole: AccountRole.customer,
        ),
        otherCustomer: FakeReviewRepository(
          backend: backend,
          callerUid: 'cust_2',
          callerRole: AccountRole.customer,
        ),
        admin: FakeReviewRepository(
          backend: backend,
          callerUid: FakeBackend.primaryAdminUid,
          callerRole: AccountRole.serviceProvider,
        ),
        otherOrgAdmin: FakeReviewRepository(
          backend: backend,
          callerUid: 'admin_org_clinic',
          callerRole: AccountRole.serviceProvider,
        ),
        staff: FakeReviewRepository(
          backend: backend,
          callerUid: staffUid,
          callerRole: AccountRole.serviceProvider,
        ),
        unauthenticated: FakeReviewRepository(
          backend: backend,
          callerUid: null,
          callerRole: null,
        ),
        joinQueue: (String customerUid, String code) async =>
            backend.joinQueue(customerUid, 'Customer $customerUid', code),
        addWalkIn: (String queueId) async => backend.addWalkInTicket(
          admin,
          requestId:
              '00000000-0000-4000-8000-${(++nextWalkInRequest + 2100).toString().padLeft(12, '0')}',
          orgId: FakeBackend.primaryOrgId,
          queueId: queueId,
          walkInLabel: 'Walk-in Guest',
        ),
        callNext: (String queueId) async => backend.callNext(queueId),
        startServing: (String queueId) async => backend.startServing(queueId),
        complete: (String queueId) async => backend.complete(queueId),
        skip: (String queueId) async => backend.skip(queueId),
        autoCloseServing: (String queueId) async =>
            backend.autoCloseServing(queueId),
        cancelTicket: (String customerUid, String ticketId) async {
          backend.cancelTicket(customerUid, ticketId);
        },
        readTicket: (String customerUid, String ticketId) async {
          final page = backend.listCustomerTicketHistory(
            customerUid,
            pageSize: 20,
          );
          return page.items
              .where((item) => item.ticketId == ticketId)
              .firstOrNull;
        },
        advanceClock: (Duration delta) async {
          clock.time = clock.time.add(delta);
        },
        dispose: backend.close,
      );
    },
  );
}
