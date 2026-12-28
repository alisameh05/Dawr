import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  FakeAuthRepository adminAuth({
    required String language,
    required String orgId,
  }) {
    final uid = 'admin_$orgId';
    return FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: AuthUser(
        uid: uid,
        email: '$uid@example.com',
        emailVerified: true,
        lastAuthAt: now,
      ),
      initialProfile: UserAccount(
        uid: uid,
        role: AccountRole.serviceProvider,
        displayName: 'Tariq Admin',
        language: language,
        orgId: orgId,
        memberRole: MemberRole.admin,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  eachScreenVariant(
    'Admin Overview and Admin desk meet accessibility and layout checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      final auth = adminAuth(
        language: look.language,
        orgId: FakeBackend.primaryOrgId,
      );
      await look.pump(
        tester,
        clock: FixedClock(now),
        backend: backend,
        authRepository: auth,
      );
      final m = look.messages;

      await look.expectSound(
        tester,
        shows: [
          look.pick(
            en: 'Engineering Student Affairs Office',
            ar: 'شؤون الطلاب - كلية الهندسة',
          ),
          m.adminQueuesHeading,
          look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
          look.pick(en: 'Transcripts Window', ar: 'شباك البيانات'),
        ],
      );

      // Navigate to the shared desk and confirm reduced-motion settle & single announcement.
      final queueRow = find.byKey(
        const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(queueRow);
      await tester.pumpAndSettle();
      await tester.tap(queueRow);
      await tester.pump();
      // Split the 40 ms reduced-motion budget into two frames so the desk's
      // initial counts read finishes without exceeding the original window.
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
          m.staffActionCallNext,
        ],
        announces: m.queueStatusOpen,
      );

      // Status transitions announce once per change.
      backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.paused);
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.queueStatusPaused],
        announces: m.queueStatusPaused,
      );

      backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.queueStatusClosed],
        announces: m.queueStatusClosed,
      );
    },
  );

  eachScreenVariant('Queue unavailable and Staff empty states are sound', (
    tester,
    look,
  ) async {
    final backend = FakeBackend(clock: FixedClock(now));
    final m = look.messages;

    // Staff with no assigned Queues.
    final staffAuth = FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: AuthUser(
        uid: FakeBackend.demoStaffUid,
        email: 'staff@example.com',
        emailVerified: true,
        lastAuthAt: now,
      ),
      initialProfile: UserAccount(
        uid: FakeBackend.demoStaffUid,
        role: AccountRole.serviceProvider,
        displayName: 'Mona Staff',
        language: look.language,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await look.pump(tester, backend: backend, authRepository: staffAuth);
    await look.expectSound(
      tester,
      shows: [m.staffNoAssignedQueuesTitle, m.staffNoAssignedQueuesBody],
    );

    await tester.pumpWidget(const SizedBox.shrink());

    // Admin Queue unavailable state.
    await pumpDawrApp(
      tester,
      locales: [Locale(look.language)],
      brightness: look.brightness,
      textScale: look.textScale,
      backend: backend,
      authRepository: adminAuth(
        language: look.language,
        orgId: FakeBackend.primaryOrgId,
      ),
      initialLocation: AppRoutes.adminQueueDesk(FakeBackend.archivedQueueId),
    );
    await look.expectSound(
      tester,
      shows: [m.queueUnavailableTitle, m.queueUnavailableBack],
    );
  });

  eachScreenVariant(
    'Overview empty, offline, and error states are sound across variants',
    (tester, look) async {
      final m = look.messages;
      final backend = FakeBackend(clock: FixedClock(now));

      // Empty venue state.
      final emptyOrg = Organization(
        orgId: 'org_empty',
        nameAr: 'مكان جديد',
        nameEn: 'New Venue',
        category: OrganizationCategory.clinic,
        adminUid: 'admin_org_empty',
        activeQueueCount: 0,
        staffCount: 0,
        createdAt: now,
        updatedAt: now,
      );
      await pumpDawrApp(
        tester,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        backend: backend,
        authRepository: adminAuth(language: look.language, orgId: 'org_empty'),
        organizationRepositoryFor: (_) => _StaticOrganizationRepository(
          Stream.multi(
            (controller) => controller.add(
              LiveSnapshot.server(
                OrganizationAndQueues(organization: emptyOrg, queues: const []),
              ),
            ),
          ),
        ),
      );
      await look.expectSound(
        tester,
        shows: [
          m.setupStepCreateVenue,
          m.setupStepFirstQueueTitle,
          m.setupStepFirstQueueAction,
          m.setupStepCodes,
          m.setupStepPoster,
          m.setupStepInviteStaff,
        ],
      );

      // Failed Organization read with Retry.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpDawrApp(
        tester,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        backend: backend,
        authRepository: adminAuth(
          language: look.language,
          orgId: FakeBackend.primaryOrgId,
        ),
        organizationRepositoryFor: (_) => _StaticOrganizationRepository(
          Stream.error(const ApiFailure(errorCode: 'service_unavailable')),
        ),
      );
      await look.expectSound(
        tester,
        shows: [m.errorServiceUnavailable, m.ticketRetry],
        announces: m.errorServiceUnavailable,
      );

      // Per-row projection error with Retry (live region announcement).
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpDawrApp(
        tester,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        backend: backend,
        authRepository: adminAuth(
          language: look.language,
          orgId: FakeBackend.primaryOrgId,
        ),
        queueOpsRepositoryFor: (ref) => _FailingProjectionQueueOps(
          FakeQueueOpsRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          failingQueueId: FakeBackend.primaryQueueId,
        ),
      );
      await look.expectSound(
        tester,
        shows: [m.adminQueueStatusUnavailable, m.ticketRetry],
        announces: m.adminQueueStatusUnavailable,
      );

      // Offline with saved data: single live region from OfflineBanner.
      await tester.pumpWidget(const SizedBox.shrink());
      await look.pump(
        tester,
        backend: backend,
        authRepository: adminAuth(
          language: look.language,
          orgId: FakeBackend.primaryOrgId,
        ),
      );
      look.connectivity.online = false;
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.adminOverviewOfflineNote],
        announces: null,
      );
    },
  );

  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      testWidgets(
        'long venue and Queue names wrap cleanly at 2x text ($brightness $language)',
        (tester) async {
          final look = ScreenLook(language, brightness, 2);
          addTearDown(look.connectivity.close);
          final backend = FakeBackend(clock: FixedClock(now));
          final venueName = look.pick(
            en: 'Central Office for Student Affairs, International Programs and Institutes',
            ar: 'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
          );
          final queueName = look.pick(
            en: 'Enrollment, Course Registration and Student Records',
            ar: 'شباك القيد وتسجيل المقررات وإصدار الإفادات للطلاب',
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: 2,
            backend: backend,
            authRepository: adminAuth(
              language: language,
              orgId: 'org_registrar',
            ),
          );
          await look.expectSound(tester, shows: [venueName, queueName]);

          final row = find.byKey(const Key('overview_queue_row_que_registrar'));
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
          await look.expectSound(
            tester,
            shows: [queueName],
            announces: look.messages.queueStatusOpen,
          );
        },
      );
    }
  }

  for (final language in ['en', 'ar']) {
    for (final (caseName, orgId, expectedName) in [
      ('Arabic-only venue name', 'org_clinic', 'عيادة النيل'),
      ('English-only venue name', 'org_services', 'City Services'),
    ]) {
      testWidgets('Overview renders $caseName cleanly at 2x text ($language)', (
        tester,
      ) async {
        final look = ScreenLook(language, Brightness.light, 2);
        addTearDown(look.connectivity.close);
        final backend = FakeBackend(clock: FixedClock(now));
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          textScale: 2,
          backend: backend,
          authRepository: adminAuth(language: language, orgId: orgId),
        );
        await look.expectSound(tester, shows: [expectedName]);
      });
    }

    testWidgets(
      'Overview and desk fit tablet width without overflow ($language)',
      (tester) async {
        final look = ScreenLook(language, Brightness.light, 1);
        addTearDown(look.connectivity.close);
        final backend = FakeBackend(clock: FixedClock(now));
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          viewport: const Size(1024, 768),
          backend: backend,
          authRepository: adminAuth(
            language: language,
            orgId: FakeBackend.primaryOrgId,
          ),
        );
        await look.expectSound(
          tester,
          shows: [
            look.messages.adminQueuesHeading,
            look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
          ],
        );

        await tester.tap(
          find.byKey(
            const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
          ),
        );
        await tester.pumpAndSettle();
        await look.expectSound(
          tester,
          shows: [
            look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
            look.messages.staffActionCallNext,
          ],
          announces: look.messages.queueStatusOpen,
        );
      },
    );
  }
}

final class _StaticOrganizationRepository implements OrganizationRepository {
  _StaticOrganizationRepository(this._stream);

  final Stream<LiveSnapshot<OrganizationAndQueues>> _stream;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) => _stream;

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => throw UnimplementedError();

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) => throw UnimplementedError();

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) => throw UnimplementedError();

  @override
  Future<QueueConfig> createQueue({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  }) => throw UnimplementedError();

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) => throw UnimplementedError();

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => throw UnimplementedError();

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      throw UnimplementedError();

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => throw UnimplementedError();

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => throw UnimplementedError();

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => throw UnimplementedError();

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) => throw UnimplementedError();

  @override
  Future<QueueConfig> updateQueueConfig({
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  }) => throw UnimplementedError();

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      throw UnimplementedError();
}

final class _FailingProjectionQueueOps implements QueueOpsRepository {
  _FailingProjectionQueueOps(this._inner, {required this.failingQueueId});

  final QueueOpsRepository _inner;
  final String failingQueueId;

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => _inner.addWalkInTicket(
    requestId: requestId,
    orgId: orgId,
    queueId: queueId,
    walkInLabel: walkInLabel,
  );

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => _inner.advanceTicket(
    orgId: orgId,
    queueId: queueId,
    action: action,
    requestId: requestId,
    ticketId: ticketId,
  );

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => _inner.transitionQueueStatus(
    orgId: orgId,
    queueId: queueId,
    action: action,
  );

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _inner.watchActiveSessionTickets(
    orgId: orgId,
    queueId: queueId,
    sessionId: sessionId,
    statuses: statuses,
  );

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => queueId == failingQueueId
      ? Stream.error(const ApiFailure(errorCode: 'service_unavailable'))
      : _inner.watchPublicQueueProjection(queueId);
}
