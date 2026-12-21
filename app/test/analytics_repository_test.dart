import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/analytics/data/fake_analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';

import 'support/analytics_repository_contract.dart';
import 'support/app_harness.dart';

void main() {
  defineAnalyticsRepositoryContract(
    name: 'Fake',
    createFixture: () async {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 8, 0));
      final backend = FakeBackend(clock: clock, seedHistory: false);
      final admin = CallerIdentity(
        uid: FakeBackend.primaryAdminUid,
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        lastAuthAt: clock.now(),
      );
      const staffUid = 'staff_analytics_1';
      final staffCaller = CallerIdentity(
        uid: staffUid,
        role: CallerRole.serviceProvider,
        displayName: 'Staff',
        lastAuthAt: clock.now(),
      );
      final invite = backend.createStaffInvite(
        admin,
        requestId: '00000000-0000-4000-8000-000000001001',
        orgId: FakeBackend.primaryOrgId,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
      );
      backend.redeemStaffInvite(staffCaller, invite.invite.inviteCode);

      final secondary = backend.createQueue(
        admin,
        requestId: '00000000-0000-4000-8000-000000001002',
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'شباك البيانات',
        nameEn: 'Transcripts Desk',
        prefix: 'T',
      );
      backend.setQueueStatus(secondary.queueId, QueueStatus.open);

      final archived = backend.createQueue(
        admin,
        requestId: '00000000-0000-4000-8000-000000001003',
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'شباك قديم',
        nameEn: 'Legacy Desk',
        prefix: 'L',
      );
      backend.setQueueStatus(archived.queueId, QueueStatus.open);

      return (
        orgId: FakeBackend.primaryOrgId,
        otherOrgId: 'org_clinic',
        primaryQueueId: FakeBackend.primaryQueueId,
        secondaryQueueId: secondary.queueId,
        secondaryQueueCode: secondary.fallbackCode,
        archivedQueueId: archived.queueId,
        archivedQueueCode: archived.fallbackCode,
        admin: FakeAnalyticsRepository(
          backend: backend,
          callerUid: FakeBackend.primaryAdminUid,
          callerRole: AccountRole.serviceProvider,
        ),
        otherOrgAdmin: FakeAnalyticsRepository(
          backend: backend,
          callerUid: 'admin_org_clinic',
          callerRole: AccountRole.serviceProvider,
        ),
        staff: FakeAnalyticsRepository(
          backend: backend,
          callerUid: staffUid,
          callerRole: AccountRole.serviceProvider,
        ),
        customer: FakeAnalyticsRepository(
          backend: backend,
          callerUid: 'cust_1',
          callerRole: AccountRole.customer,
        ),
        unauthenticated: FakeAnalyticsRepository(
          backend: backend,
          callerUid: null,
          callerRole: null,
        ),
        setClock: (DateTime utcInstant) async {
          clock.time = utcInstant;
        },
        joinQueue: (String customerUid, String code) async =>
            backend.joinQueue(customerUid, 'Customer $customerUid', code),
        callNext: (String queueId) async => backend.callNext(queueId),
        startServing: (String queueId) async => backend.startServing(queueId),
        complete: (String queueId) async => backend.complete(queueId),
        skip: (String queueId) async => backend.skip(queueId),
        autoCloseServing: (String queueId) async =>
            backend.autoCloseServing(queueId),
        cancelTicket: (String customerUid, String ticketId) async {
          backend.cancelTicket(customerUid, ticketId);
        },
        setQueueStatus: (String queueId, QueueStatus status) async =>
            backend.setQueueStatus(queueId, status),
        archiveQueue: (String queueId) async {
          backend.archiveQueue(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: queueId,
          );
        },
        revokeStaff: (String orgId) async =>
            backend.removeStaffMember(admin, orgId: orgId, staffUid: staffUid),
        dispose: backend.close,
      );
    },
  );
}
