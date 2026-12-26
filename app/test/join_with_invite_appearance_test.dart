import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

final _now = DateTime.utc(2026, 12, 20, 12);

final class _ScriptedOrgHooks {
  Future<RedeemStaffInviteResult> Function(String code)? onRedeem;
}

final class _ScriptedOrgRepo implements OrganizationRepository {
  _ScriptedOrgRepo(this.inner, this.hooks);

  final OrganizationRepository inner;
  final _ScriptedOrgHooks hooks;

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      hooks.onRedeem != null
      ? hooks.onRedeem!(inviteCode)
      : inner.redeemStaffInvite(inviteCode);

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) => inner.createOrganization(
    requestId: requestId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) => inner.updateOrganization(
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) => inner.createStaffInvite(
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) => inner.assignStaffQueues(
    orgId: orgId,
    staffUid: staffUid,
    assignedQueueIds: assignedQueueIds,
  );

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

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
  }) => inner.createQueue(
    requestId: requestId,
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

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
  }) => inner.updateQueueConfig(
    orgId: orgId,
    queueId: queueId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) =>
      inner.watchOrganizationAndQueues(orgId, includeArchived: includeArchived);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      inner.watchOrganizationTeam(orgId);
}

FakeAuthRepository _providerAuth(String language) => FakeAuthRepository(
  clock: FixedClock(_now),
  initialUser: AuthUser(
    uid: 'invited_visual',
    email: 'invited@example.com',
    emailVerified: true,
    lastAuthAt: _now,
  ),
  initialProfile: UserAccount(
    uid: 'invited_visual',
    role: AccountRole.serviceProvider,
    displayName: 'Mona Staff',
    language: language,
    orgId: null,
    memberRole: null,
    assignedQueueIds: const [],
    hasFcmToken: false,
    createdAt: _now,
    updatedAt: _now,
  ),
);

void main() {
  eachScreenVariant(
    'join with invite states and receipt meet layout and a11y checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(_now));
      addTearDown(backend.close);
      final auth = _providerAuth(look.language);
      addTearDown(auth.dispose);
      final orgRepo = _ScriptedOrgHooks();
      final m = look.messages;

      await pumpDawrApp(
        tester,
        clock: FixedClock(_now),
        connectivity: look.connectivity,
        backend: backend,
        authRepository: auth,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        organizationRepositoryFor: (ref) {
          final caller = ref.watch(providerCallerProvider);
          if (caller == null) return null;
          return _ScriptedOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: caller,
            ),
            orgRepo,
          );
        },
      );

      // Entry screen.
      await look.expectSound(tester, shows: [m.redeemInviteAction]);
      await look.tap(tester, m.redeemInviteAction, settles: true);
      await look.expectSound(tester, shows: [m.inviteJoinHelp]);

      // Six-character Queue code message.
      final field = find.byKey(const Key('invite_code_field'));
      await tester.enterText(field, 'K7M4P9');
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.inviteCodeQueueLength],
        announces: null,
      );

      // Invalid/used/revoked/expired message.
      await tester.enterText(field, 'W4L9R2NP');
      await look.tap(tester, m.inviteJoinAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.errorInviteInvalidOrExpired],
        announces: m.errorInviteInvalidOrExpired,
      );

      // rate_limited countdown.
      orgRepo.onRedeem = (_) async => throw const ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': 30},
      );
      await look.tap(tester, m.inviteJoinAction);
      expect(tester.binding.transientCallbackCount, 0);
      await look.expectSound(
        tester,
        shows: [m.joinRateLimitTitle, m.joinRetryIn('\u206600:30\u2069')],
        announces: m.joinRateLimitTitle,
      );
    },
  );

  eachScreenVariant(
    'receipt, staff_cap, unconfirmed, already_in_org and Customer guard',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(_now));
      addTearDown(backend.close);
      final auth = _providerAuth(look.language);
      addTearDown(auth.dispose);
      final orgRepo = _ScriptedOrgHooks();
      final m = look.messages;

      await pumpDawrApp(
        tester,
        clock: FixedClock(_now),
        connectivity: look.connectivity,
        backend: backend,
        authRepository: auth,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        organizationRepositoryFor: (ref) {
          final caller = ref.watch(providerCallerProvider);
          if (caller == null) return null;
          return _ScriptedOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: caller,
            ),
            orgRepo,
          );
        },
      );

      await look.tap(tester, m.redeemInviteAction, settles: true);
      final field = find.byKey(const Key('invite_code_field'));
      await tester.enterText(field, 'W4L9R2NP');
      await tester.pumpAndSettle();

      // staff_cap_reached.
      orgRepo.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'staff_cap_reached');
      await look.tap(tester, m.inviteJoinAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.errorStaffCapReached, m.inviteJoinBackToEntry],
        announces: m.errorStaffCapReached,
      );

      // Unconfirmed result.
      orgRepo.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'service_unavailable');
      await look.tap(tester, m.inviteJoinAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.inviteCheckMembershipAction],
        announces: '${m.inviteUnconfirmedTitle} ${m.inviteUnconfirmedBody}',
      );
      await look.tap(tester, m.inviteCheckMembershipAction, settles: true);

      // Long venue name receipt (survives session change).
      final longInvite = backend.createStaffInvite(
        CallerIdentity(
          uid: 'admin_org_registrar',
          role: CallerRole.serviceProvider,
          displayName: 'Admin',
          emailVerified: true,
          lastAuthAt: _now,
        ),
        requestId: '55555555-5555-4555-8555-555555555555',
        orgId: 'org_registrar',
        assignedQueueIds: const ['que_registrar'],
      );
      orgRepo.onRedeem = null;
      await tester.enterText(field, longInvite.invite.inviteCode);
      await tester.pumpAndSettle();
      await look.tap(tester, m.inviteJoinAction, settles: true);
      final longName = look.pick(
        en: 'Central Office for Student Affairs, International Programs and Institutes',
        ar: 'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
      );
      await look.expectSound(
        tester,
        shows: [m.inviteJoinedTitle, longName, m.inviteJoinedRoleStaff],
        announces: m.inviteJoinedAnnounced(longName),
      );
    },
  );

  testWidgets('receipt handles single-language venue name and tablet width', (
    tester,
  ) async {
    final backend = FakeBackend(clock: FixedClock(_now));
    addTearDown(backend.close);
    final auth = _providerAuth('en');
    addTearDown(auth.dispose);
    final invite = backend.createStaffInvite(
      CallerIdentity(
        uid: 'admin_org_clinic',
        role: CallerRole.serviceProvider,
        displayName: 'Clinic Admin',
        emailVerified: true,
        lastAuthAt: _now,
      ),
      requestId: '66666666-6666-4666-8666-666666666666',
      orgId: 'org_clinic',
      assignedQueueIds: const ['que_clinic'],
    );
    await pumpDawrApp(
      tester,
      clock: FixedClock(_now),
      backend: backend,
      authRepository: auth,
      viewport: const Size(834, 1194),
    );
    await tester.tap(find.text('Join with invite code'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('invite_code_field')),
      invite.invite.inviteCode,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Join organization'));
    await tester.pumpAndSettle();
    expect(find.text('عيادة النيل'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  eachScreenVariant(
    'Customer join field invite guard meets layout and a11y checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(_now));
      addTearDown(backend.close);
      final customerRepo = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'cust_visual',
        displayLabel: () => 'Nour',
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(_now),
        initialUser: AuthUser(uid: 'cust_visual', lastAuthAt: _now),
        initialProfile: UserAccount(
          uid: 'cust_visual',
          role: AccountRole.customer,
          displayName: 'Nour',
          language: look.language,
          orgId: null,
          memberRole: null,
          assignedQueueIds: const [],
          hasFcmToken: false,
          createdAt: _now,
          updatedAt: _now,
        ),
      );
      addTearDown(auth.dispose);
      final m = look.messages;

      await pumpDawrApp(
        tester,
        clock: FixedClock(_now),
        connectivity: look.connectivity,
        backend: backend,
        authRepository: auth,
        customerRepository: customerRepo,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
      );

      await look.tap(tester, m.enterCodeAction, settles: true);
      await tester.enterText(find.byType(TextField), 'W4L9R2NP');
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.errorCustomerCannotRedeemInvite, m.signOutAction],
        announces: m.errorCustomerCannotRedeemInvite,
      );
    },
  );
}
