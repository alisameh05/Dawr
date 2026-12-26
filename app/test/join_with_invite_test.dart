import 'dart:async';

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
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;
import 'support/flaky_customer_ticket_repository.dart';
import 'support/join_harness.dart';

final _now = DateTime.utc(2026, 12, 20, 12);

final _adminCaller = CallerIdentity(
  uid: FakeBackend.primaryAdminUid,
  role: CallerRole.serviceProvider,
  displayName: 'Tariq Admin',
  emailVerified: true,
  lastAuthAt: _now,
);

final _inviteField = find.byKey(const Key('invite_code_field'));

/// Shared hooks across provider rebuilds (e.g. when `SessionProviderNeedsOrg`
/// becomes `SessionStaff` after joining).
final class _FlakyOrgHooks {
  final List<String> redeemedCodes = [];
  Future<RedeemStaffInviteResult> Function(String code)? onRedeem;
  bool failNextQueuesStream = false;
}

/// Wraps [FakeOrganizationRepository] so tests can inject delays, refusals,
/// and unconfirmed outcomes on `redeemStaffInvite` and stream errors on
/// `watchOrganizationAndQueues`.
final class _FlakyOrgRepository implements OrganizationRepository {
  _FlakyOrgRepository(this.inner, this.hooks);

  final OrganizationRepository inner;
  final _FlakyOrgHooks hooks;

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) {
    hooks.redeemedCodes.add(inviteCode);
    final hook = hooks.onRedeem;
    if (hook != null) return hook(inviteCode);
    return inner.redeemStaffInvite(inviteCode);
  }

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) {
    if (hooks.failNextQueuesStream) {
      hooks.failNextQueuesStream = false;
      return Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
    }
    return inner.watchOrganizationAndQueues(
      orgId,
      includeArchived: includeArchived,
    );
  }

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
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      inner.watchOrganizationTeam(orgId);
}

typedef _ProviderApp = ({
  FakeBackend backend,
  FakeAuthRepository auth,
  _FlakyOrgHooks orgRepo,
  FixedClock clock,
  SwitchableConnectivity connectivity,
});

Future<_ProviderApp> _pumpProvider(
  WidgetTester tester, {
  String uid = 'invited_staff_1',
  String language = 'en',
  String? orgId,
  MemberRole? memberRole,
  List<String> assignedQueueIds = const [],
  String? initialLocation,
  bool openJoin = true,
}) async {
  final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
  final connectivity = SwitchableConnectivity();
  addTearDown(connectivity.close);
  final backend = FakeBackend(clock: clock);
  addTearDown(backend.close);
  final auth = FakeAuthRepository(
    clock: clock,
    initialUser: AuthUser(
      uid: uid,
      email: '$uid@example.com',
      emailVerified: true,
      lastAuthAt: clock.now(),
    ),
    initialProfile: UserAccount(
      uid: uid,
      role: AccountRole.serviceProvider,
      displayName: 'Mona Staff',
      language: language,
      orgId: orgId,
      memberRole: memberRole,
      assignedQueueIds: assignedQueueIds,
      hasFcmToken: false,
      createdAt: clock.now(),
      updatedAt: clock.now(),
    ),
  );
  addTearDown(auth.dispose);

  final orgHooks = _FlakyOrgHooks();
  await pumpDawrApp(
    tester,
    clock: clock,
    connectivity: connectivity,
    backend: backend,
    authRepository: auth,
    locales: [Locale(language)],
    initialLocation: initialLocation,
    organizationRepositoryFor: (ref) {
      final caller = ref.watch(providerCallerProvider);
      if (caller == null) return null;
      return _FlakyOrgRepository(
        FakeOrganizationRepository(
          backend: ref.watch(fakeBackendProvider),
          caller: caller,
        ),
        orgHooks,
      );
    },
  );
  if (openJoin && orgId == null && initialLocation == null) {
    await tapText(tester, 'Join with invite code');
  }
  return (
    backend: backend,
    auth: auth,
    orgRepo: orgHooks,
    clock: clock,
    connectivity: connectivity,
  );
}

Future<void> _enterInvite(WidgetTester tester, String code) async {
  await tester.enterText(_inviteField, code);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('entry opens join screen, validates LTR code with Paste and L', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    expect(find.byKey(const Key('join_with_invite_screen')), findsOneWidget);
    final field = tester.widget<TextField>(
      find.descendant(of: _inviteField, matching: find.byType(TextField)),
    );
    expect(field.textDirection, TextDirection.ltr);

    // Disallowed characters are named immediately, while L is accepted.
    for (final (typed, named) in [
      ('0', '0'),
      ('w4o', 'O'),
      ('w41', '1'),
      ('i', 'I'),
      ('w4-r', '-'),
    ]) {
      await _enterInvite(tester, typed);
      expect(
        find.text(
          '\u2066$named\u2069 can’t be used in invite codes. Use letters A–Z '
          '(except I and O) and digits 2–9.',
        ),
        findsOneWidget,
        reason: typed,
      );
    }

    // L is valid in invite codes.
    await _enterInvite(tester, 'w4l9r2np');
    expect(find.textContaining('can’t be used in invite codes'), findsNothing);

    // Cursor stays in the middle while uppercasing in place.
    final controller = field.controller!;
    controller.value = const TextEditingValue(
      text: 'W4L9R2NP',
      selection: TextSelection.collapsed(offset: 4),
    );
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'W4l9R2NP',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    expect(controller.text, 'W4L9R2NP');
    expect(controller.selection, const TextSelection.collapsed(offset: 3));

    // Paste trims and uppercases.
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': '  k7l4p9  '} : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.byTooltip('Paste'));
    await tester.pumpAndSettle();
    expect(controller.text, 'K7L4P9');
    expect(
      find.text(
        'Queue codes don’t work here. Enter the eight-character staff invite '
        'code from your admin.',
      ),
      findsOneWidget,
    );
    await tapText(tester, 'Join organization');
    expect(app.orgRepo.redeemedCodes, isEmpty);

    // Incomplete code explains only after submit.
    await _enterInvite(tester, 'W4L9R');
    expect(
      find.text('Enter all eight characters of your staff invite code.'),
      findsNothing,
    );
    await tapText(tester, 'Join organization');
    expect(
      find.text('Enter all eight characters of your staff invite code.'),
      findsOneWidget,
    );
    expect(app.orgRepo.redeemedCodes, isEmpty);
  });

  testWidgets('success shows receipt surviving session change and opens desk', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    final created = app.backend.createStaffInvite(
      _adminCaller,
      requestId: '11111111-1111-4111-8111-111111111111',
      orgId: FakeBackend.primaryOrgId,
      assignedQueueIds: const [
        FakeBackend.primaryQueueId,
        FakeBackend.secondaryQueueId,
      ],
    );
    final code = created.invite.inviteCode;

    // Delay the response so we confirm no flash of StaffDeskScreen while held.
    final gate = Completer<RedeemStaffInviteResult>();
    final realInner = FakeOrganizationRepository(
      backend: app.backend,
      caller: CallerIdentity(
        uid: 'invited_staff_1',
        role: CallerRole.serviceProvider,
        displayName: 'Mona Staff',
        emailVerified: true,
        lastAuthAt: app.clock.now(),
      ),
    );
    late RedeemStaffInviteResult savedResult;
    app.orgRepo.onRedeem = (submitted) async {
      savedResult = await realInner.redeemStaffInvite(submitted);
      return gate.future;
    };

    await _enterInvite(tester, ' ${code.toLowerCase()} ');
    await tapText(tester, 'Join organization');
    // Double-tap while pending does nothing.
    await tapText(tester, 'Joining organization…');
    expect(app.orgRepo.redeemedCodes, [code]);
    expect(find.byKey(const Key('join_with_invite_screen')), findsOneWidget);
    expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);

    gate.complete(savedResult);
    await tester.pumpAndSettle();

    // Receipt survives the session change to SessionStaff.
    expect(find.byKey(const Key('invite_joined_screen')), findsOneWidget);
    expect(find.text('Engineering Student Affairs Office'), findsOneWidget);
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Certificates Window'), findsOneWidget);
    expect(find.text('Transcripts Window'), findsOneWidget);

    await tapText(tester, 'Go to desk');
    expect(find.byKey(const Key('invite_joined_screen')), findsNothing);
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
  });

  testWidgets(
    'receipt shows empty state when no Queues remain and retries error',
    (tester) async {
      final app = await _pumpProvider(tester);
      app.orgRepo.failNextQueuesStream = true;
      await _enterInvite(tester, FakeBackend.demoInviteCode);
      await tapText(tester, 'Join organization');
      expect(find.byKey(const Key('invite_joined_screen')), findsOneWidget);
      expect(
        find.text('Assigned queues couldn’t be loaded right now.'),
        findsOneWidget,
      );
      await tapText(tester, 'Retry');
      expect(find.text('Certificates Window'), findsOneWidget);
    },
  );

  testWidgets('receipt closes immediately if membership is removed', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    await _enterInvite(tester, FakeBackend.demoInviteCode);
    await tapText(tester, 'Join organization');
    expect(find.byKey(const Key('invite_joined_screen')), findsOneWidget);

    app.backend.removeStaffMember(
      _adminCaller,
      orgId: FakeBackend.primaryOrgId,
      staffUid: 'invited_staff_1',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invite_joined_screen')), findsNothing);
    expect(find.byKey(const Key('dawr_provider_onboarding')), findsOneWidget);
  });

  testWidgets('used, revoked and expired codes share one message', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    final revoked = app.backend.createStaffInvite(
      _adminCaller,
      requestId: '22222222-2222-4222-8222-222222222222',
      orgId: FakeBackend.primaryOrgId,
      assignedQueueIds: const [FakeBackend.primaryQueueId],
    );
    app.backend.revokeStaffInvite(
      _adminCaller,
      orgId: FakeBackend.primaryOrgId,
      inviteId: revoked.invite.inviteId,
    );
    final used = app.backend.createStaffInvite(
      _adminCaller,
      requestId: '33333333-3333-4333-8333-333333333333',
      orgId: FakeBackend.primaryOrgId,
      assignedQueueIds: const [FakeBackend.primaryQueueId],
    );
    app.backend.redeemStaffInvite(
      CallerIdentity(
        uid: 'other_staff',
        role: CallerRole.serviceProvider,
        displayName: 'Other Staff',
        emailVerified: true,
        lastAuthAt: _now,
      ),
      used.invite.inviteCode,
    );
    final expired = app.backend.createStaffInvite(
      _adminCaller,
      requestId: '44444444-4444-4444-8444-444444444444',
      orgId: FakeBackend.primaryOrgId,
      assignedQueueIds: const [FakeBackend.primaryQueueId],
    );
    // Advance past 7 days so the invite is expired, and keep clock safe.
    final createdAfter = expired.invite.inviteCode;

    const expected =
        'This invite code is invalid, already used, revoked, or expired. Ask '
        'an admin for a new invite.';
    for (final code in [revoked.invite.inviteCode, used.invite.inviteCode]) {
      await _enterInvite(tester, code);
      await tapText(tester, 'Join organization');
      expect(find.text(expected), findsOneWidget, reason: code);
    }

    app.clock.time = app.clock.now().add(const Duration(days: 8));
    await _enterInvite(tester, createdAfter);
    await tapText(tester, 'Join organization');
    expect(find.text(expected), findsOneWidget);
  });

  testWidgets(
    'rate_limited shows countdown, persists across back and unlocks',
    (tester) async {
      final app = await _pumpProvider(tester);
      app.orgRepo.onRedeem = (_) async => throw const ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': 3},
      );

      await _enterInvite(tester, 'W4L9R2NP');
      await tapText(tester, 'Join organization');
      expect(find.text('Too many attempts'), findsOneWidget);
      expect(find.text('Try again in \u206600:03\u2069.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Join organization'),
            )
            .onPressed,
        isNull,
      );

      // Leaving and reopening does not unlock Join.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapText(tester, 'Join with invite code');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Join organization'),
            )
            .onPressed,
        isNull,
      );

      // Advance past countdown and let the periodic tick fire.
      app.clock.time = app.clock.now().add(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('You can try again now.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Join organization'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('staff_cap_reached and already_in_organization have own steps', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    app.orgRepo.onRedeem = (_) async =>
        throw const ApiFailure(errorCode: 'staff_cap_reached');
    await _enterInvite(tester, 'W4L9R2NP');
    await tapText(tester, 'Join organization');
    expect(
      find.text(
        'This organization has reached its staff limit of 10. Ask an admin to '
        'free a spot and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Back to setup choices'), findsOneWidget);

    // Simulate second device joining and server rejecting already_in_organization.
    app.orgRepo.onRedeem = (code) async {
      app.backend.redeemStaffInvite(
        CallerIdentity(
          uid: 'invited_staff_1',
          role: CallerRole.serviceProvider,
          displayName: 'Mona Staff',
          emailVerified: true,
          lastAuthAt: _now,
        ),
        FakeBackend.demoInviteCode,
      );
      throw const ApiFailure(errorCode: 'already_in_organization');
    };
    await _enterInvite(tester, 'W4L9R2NP');
    await tapText(tester, 'Join organization');
    expect(find.text('You already belong to an organization.'), findsOneWidget);
    await tapText(tester, 'Go to your organization');
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
  });

  testWidgets('unconfirmed result keeps code and checks live membership first', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    app.orgRepo.onRedeem = (_) async =>
        throw const ApiFailure(errorCode: 'service_unavailable');
    await _enterInvite(tester, 'W4L9R2NP');
    await tapText(tester, 'Join organization');
    expect(find.byKey(const Key('invite_unconfirmed_status')), findsOneWidget);
    expect(app.orgRepo.redeemedCodes, ['W4L9R2NP']);

    // Typed code is kept.
    final controller = tester
        .widget<TextField>(
          find.descendant(of: _inviteField, matching: find.byType(TextField)),
        )
        .controller!;
    expect(controller.text, 'W4L9R2NP');

    // First live check sees no membership yet; nothing is sent again.
    await tapText(tester, 'Check membership');
    expect(
      find.text(
        'You haven’t joined an organization yet. Try again when you’re ready.',
      ),
      findsOneWidget,
    );
    expect(app.orgRepo.redeemedCodes, ['W4L9R2NP']);
    expect(controller.text, 'W4L9R2NP');

    // Second unconfirmed call actually committed on the server before throwing.
    app.orgRepo.onRedeem = (code) async {
      app.backend.redeemStaffInvite(
        CallerIdentity(
          uid: 'invited_staff_1',
          role: CallerRole.serviceProvider,
          displayName: 'Mona Staff',
          emailVerified: true,
          lastAuthAt: _now,
        ),
        FakeBackend.demoInviteCode,
      );
      throw const ApiFailure(errorCode: 'internal_error');
    };
    await tapText(tester, 'Join organization');
    expect(find.byKey(const Key('invite_unconfirmed_status')), findsOneWidget);
    await tapText(tester, 'Check membership');
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
  });

  testWidgets('offline disables joining, keeps code and never replays', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    await _enterInvite(tester, 'W4L9R2NP');
    app.connectivity.online = false;
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('invite_offline_note')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Join organization'),
          )
          .onPressed,
      isNull,
    );

    // Reconnecting enables Join again without sending anything.
    app.connectivity.online = true;
    await tester.pumpAndSettle();
    expect(app.orgRepo.redeemedCodes, isEmpty);
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: _inviteField, matching: find.byType(TextField)),
          )
          .controller!
          .text,
      'W4L9R2NP',
    );
  });

  testWidgets(
    'Customer join field catches 8-char invite code (with L) without lookup',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final customerRepo = FlakyCustomerTicketRepository(
        FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'cust_1',
          displayLabel: () => 'Nour',
        ),
      );
      final auth = FakeAuthRepository(
        clock: clock,
        initialUser: AuthUser(uid: 'cust_1', lastAuthAt: clock.now()),
        initialProfile: UserAccount(
          uid: 'cust_1',
          role: AccountRole.customer,
          displayName: 'Nour',
          language: 'en',
          orgId: null,
          memberRole: null,
          assignedQueueIds: const [],
          hasFcmToken: false,
          createdAt: clock.now(),
          updatedAt: clock.now(),
        ),
      );
      addTearDown(auth.dispose);

      await pumpDawrApp(
        tester,
        clock: clock,
        backend: backend,
        authRepository: auth,
        customerRepository: customerRepo,
      );
      await tapText(tester, 'Enter code');

      await typeCode(tester, 'w4l9r2np');
      expect(
        find.text(
          'Staff invites require a Service Provider account. Sign out and '
          'register as a Service Provider to join an organization.',
        ),
        findsOneWidget,
      );
      // Does not show the Queue-code L error when it's an 8-char invite code.
      expect(find.textContaining('is never used in queue codes'), findsNothing);
      expect(find.text('Sign out'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Preview queue'),
            )
            .onPressed,
        isNull,
      );

      // Keyboard submit also must never trigger lookup.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(customerRepo.lookups, isEmpty);

      // Six characters with L still show the normal Queue-code error.
      await typeCode(tester, 'K7L4P9');
      expect(
        find.textContaining('is never used in queue codes'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('customer_invite_guard')), findsNothing);

      // Eight chars with disallowed invite char (0) still show disallowed error.
      await typeCode(tester, 'W409R2NP');
      expect(
        find.textContaining('is never used in queue codes'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('customer_invite_guard')), findsNothing);

      // Sign out from the R-01 guard works cleanly.
      await typeCode(tester, 'W4L9R2NP');
      await tapText(tester, 'Sign out');
      expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
      expect(customerRepo.lookups, isEmpty);
    },
  );

  testWidgets('role guards protect join and receipt routes', (tester) async {
    // Staff without a receipt deep-linking to /staff/joined lands on desk.
    await _pumpProvider(
      tester,
      uid: FakeBackend.demoStaffUid,
      orgId: FakeBackend.primaryOrgId,
      memberRole: MemberRole.staff,
      assignedQueueIds: const [FakeBackend.primaryQueueId],
      initialLocation: AppRoutes.staffInviteReceipt,
      openJoin: false,
    );
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
    expect(find.byKey(const Key('invite_joined_screen')), findsNothing);

    // Provider without Org deep-linking to /staff/joined lands on entry.
    expect(
      resolveRoleRedirect(
        session: SessionProviderNeedsOrg(
          AuthUser(uid: 'p1', lastAuthAt: DateTime.utc(2026)),
          UserAccount(
            uid: 'p1',
            role: AccountRole.serviceProvider,
            displayName: 'P',
            language: 'en',
            orgId: null,
            memberRole: null,
            assignedQueueIds: const [],
            hasFcmToken: false,
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ),
        location: AppRoutes.staffInviteReceipt,
      ),
      AppRoutes.providerOnboarding,
    );
    expect(
      resolveRoleRedirect(
        session: SessionCustomer(
          AuthUser(uid: 'c1', lastAuthAt: DateTime.utc(2026)),
          UserAccount(
            uid: 'c1',
            role: AccountRole.customer,
            displayName: 'C',
            language: 'en',
            orgId: null,
            memberRole: null,
            assignedQueueIds: const [],
            hasFcmToken: false,
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ),
        location: AppRoutes.providerJoinInvite,
      ),
      AppRoutes.customerHome,
    );
  });
}
