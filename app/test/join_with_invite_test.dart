import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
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
import 'support/flaky_organization_repository.dart';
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

typedef _ProviderApp = ({
  FakeBackend backend,
  FakeAuthRepository auth,
  FlakyOrganizationHooks orgRepo,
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
  final clock = FixedClock(_now);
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

  final orgHooks = FlakyOrganizationHooks();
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
      return FlakyOrganizationRepository(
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

    // Internal space shows a readable message instead of a blank character.
    await _enterInvite(tester, 'W4L9 R2NP');
    expect(
      find.text(
        'Spaces aren’t allowed in invite codes. Use letters A–Z (except I '
        'and O) and digits 2–9.',
      ),
      findsOneWidget,
    );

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

    // Too-short and too-long codes explain only after submit.
    await _enterInvite(tester, 'W4L9R');
    expect(
      find.text('Enter exactly eight characters for your staff invite code.'),
      findsNothing,
    );
    await tapText(tester, 'Join organization');
    expect(
      find.text('Enter exactly eight characters for your staff invite code.'),
      findsOneWidget,
    );
    await _enterInvite(tester, 'W4L9R2NPX');
    await tapText(tester, 'Join organization');
    expect(
      find.text('Enter exactly eight characters for your staff invite code.'),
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
      final semantics = tester.ensureSemantics();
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

      // Advance past countdown and verify expiry announces once.
      app.clock.time = app.clock.now().add(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('You can try again now.'), findsOneWidget);
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        ['You can try again now.'],
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Join organization'),
            )
            .onPressed,
        isNotNull,
      );
      semantics.dispose();
    },
  );

  testWidgets('rate_limited without retryAfterSeconds shows fallback message', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    app.orgRepo.onRedeem = (_) async =>
        throw const ApiFailure(errorCode: 'rate_limited');
    await _enterInvite(tester, 'W4L9R2NP');
    await tapText(tester, 'Join organization');
    expect(
      find.text('Too many attempts. Wait a moment and try again.'),
      findsOneWidget,
    );
  });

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
        'This organization has reached its limit of 10 staff members. Ask an '
        'admin to free a spot and try again.',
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
    // Code field is locked while waiting to return to the existing Organization.
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: _inviteField, matching: find.byType(TextField)),
          )
          .enabled,
      isFalse,
    );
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

    // Typed code is kept and locked until checked.
    final field = tester.widget<TextField>(
      find.descendant(of: _inviteField, matching: find.byType(TextField)),
    );
    expect(field.enabled, isFalse);
    expect(field.controller!.text, 'W4L9R2NP');

    // First live check sees no membership yet; nothing is sent again.
    await tapText(tester, 'Check membership');
    expect(
      find.text(
        'You haven’t joined an organization yet. Try again when you’re ready.',
      ),
      findsOneWidget,
    );
    expect(app.orgRepo.redeemedCodes, ['W4L9R2NP']);
    expect(field.controller!.text, 'W4L9R2NP');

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

  testWidgets('AIR-144-001 going Back after unconfirmed keeps code on reopen', (
    tester,
  ) async {
    final app = await _pumpProvider(tester);
    app.orgRepo.onRedeem = (_) async =>
        throw const ApiFailure(errorCode: 'service_unavailable');
    await _enterInvite(tester, 'W4L9R2NP');
    await tapText(tester, 'Join organization');
    expect(find.byKey(const Key('invite_unconfirmed_status')), findsOneWidget);
    expect(find.textContaining('kept above'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tapText(tester, 'Join with invite code');

    final reopenedField = tester.widget<TextField>(
      find.descendant(of: _inviteField, matching: find.byType(TextField)),
    );
    expect(reopenedField.controller!.text, 'W4L9R2NP');
    expect(reopenedField.enabled, isFalse);

    await tapText(tester, 'Check membership');
    expect(
      find.text(
        'You haven’t joined an organization yet. Try again when you’re ready.',
      ),
      findsOneWidget,
    );
    expect(reopenedField.controller!.text, 'W4L9R2NP');
    expect(app.orgRepo.redeemedCodes, ['W4L9R2NP']);
  });

  for (final errorCode in ['internal_error', 'already_in_organization']) {
    testWidgets('AIR-144-001 Back after committed $errorCode routes to desk', (
      tester,
    ) async {
      final uid = 'back_member_$errorCode';
      final app = await _pumpProvider(tester, uid: uid);
      app.orgRepo.onRedeem = (_) async {
        app.backend.redeemStaffInvite(
          CallerIdentity(
            uid: uid,
            role: CallerRole.serviceProvider,
            displayName: 'Mona Staff',
            emailVerified: true,
            lastAuthAt: _now,
          ),
          FakeBackend.demoInviteCode,
        );
        throw ApiFailure(errorCode: errorCode);
      };

      await _enterInvite(tester, 'W4L9R2NP');
      await tapText(tester, 'Join organization');
      expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
      expect(find.byKey(const Key('dawr_provider_onboarding')), findsNothing);
    });
  }

  testWidgets(
    'AIR-144-002 already_in_organization with no Org unlocks Join and keeps code',
    (tester) async {
      final app = await _pumpProvider(tester);
      app.orgRepo.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'already_in_organization');
      await _enterInvite(tester, 'W4L9R2NP');
      await tapText(tester, 'Join organization');
      expect(
        find.text('You already belong to an organization.'),
        findsOneWidget,
      );

      await tapText(tester, 'Go to your organization');
      expect(
        find.text(
          'You haven’t joined an organization yet. Try again when you’re ready.',
        ),
        findsOneWidget,
      );
      final field = tester.widget<TextField>(
        find.descendant(of: _inviteField, matching: find.byType(TextField)),
      );
      expect(field.enabled, isTrue);
      expect(field.controller!.text, 'W4L9R2NP');
      expect(app.orgRepo.redeemedCodes, ['W4L9R2NP']);

      app.orgRepo.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'invite_invalid_or_expired');
      await tapText(tester, 'Join organization');
      expect(app.orgRepo.redeemedCodes, ['W4L9R2NP', 'W4L9R2NP']);
    },
  );

  testWidgets(
    'AIR-144-003 reopening after a refused code clears the old error',
    (tester) async {
      final app = await _pumpProvider(tester);
      app.orgRepo.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'staff_cap_reached');
      await _enterInvite(tester, 'W4L9R2NP');
      await tapText(tester, 'Join organization');
      expect(
        find.byKey(const Key('invite_error_staff_cap_reached')),
        findsOneWidget,
      );

      await tapText(tester, 'Back to setup choices');
      await tapText(tester, 'Join with invite code');
      expect(
        find.byKey(const Key('invite_error_staff_cap_reached')),
        findsNothing,
      );

      app.orgRepo.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'invite_invalid_or_expired');
      await _enterInvite(tester, 'W4L9R2NP');
      await tapText(tester, 'Join organization');
      expect(
        find.byKey(const Key('invite_error_invite_invalid_or_expired')),
        findsOneWidget,
      );

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapText(tester, 'Join with invite code');
      expect(
        find.byKey(const Key('invite_error_invite_invalid_or_expired')),
        findsNothing,
      );
    },
  );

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
      final clock = FixedClock(_now);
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
