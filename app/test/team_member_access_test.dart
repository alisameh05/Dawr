import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);
  const enFormat = PaperPassFormat('en');

  AuthUser makeUser(String uid) => AuthUser(
    uid: uid,
    email: '$uid@example.com',
    emailVerified: true,
    lastAuthAt: now,
  );

  UserAccount makeAdminProfile({
    String uid = FakeBackend.primaryAdminUid,
    String orgId = FakeBackend.primaryOrgId,
    String language = 'en',
  }) => UserAccount(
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
  );

  UserAccount makeStaffProfile({
    String uid = FakeBackend.demoStaffUid,
    String orgId = FakeBackend.primaryOrgId,
    List<String> assignedQueueIds = const [
      FakeBackend.primaryQueueId,
      FakeBackend.secondaryQueueId,
    ],
    String language = 'en',
  }) => UserAccount(
    uid: uid,
    role: AccountRole.serviceProvider,
    displayName: 'Demo staff',
    language: language,
    orgId: orgId,
    memberRole: MemberRole.staff,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  CallerIdentity adminCaller([String uid = FakeBackend.primaryAdminUid]) =>
      CallerIdentity(
        uid: uid,
        role: CallerRole.serviceProvider,
        displayName: 'Tariq Admin',
        emailVerified: true,
        lastAuthAt: now,
      );

  bool isEnabled(WidgetTester tester, Key key) {
    final widget = tester.widget<Widget>(find.byKey(key));
    return switch (widget) {
      DawrPrimaryButton(:final onPressed) => onPressed != null,
      DawrSecondaryButton(:final onPressed) => onPressed != null,
      DawrDestructiveButton(:final onPressed) => onPressed != null,
      FilledButton(:final onPressed) => onPressed != null,
      OutlinedButton(:final onPressed) => onPressed != null,
      _ => throw StateError('Unexpected button type: ${widget.runtimeType}'),
    };
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Future<({FakeBackend backend, Ticket called, Ticket waiting})>
  seedDeskWithVisitors(FakeBackend backend) async {
    final admin = adminCaller();
    // Ensure the primary Queue is open with a called Ticket and a waiting Ticket.
    backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.open);
    final first = backend.addWalkInTicket(
      admin,
      requestId: '11111111-1111-4111-8111-111111111111',
      orgId: FakeBackend.primaryOrgId,
      queueId: FakeBackend.primaryQueueId,
      walkInLabel: 'Salma First',
    );
    final second = backend.addWalkInTicket(
      admin,
      requestId: '22222222-2222-4222-8222-222222222222',
      orgId: FakeBackend.primaryOrgId,
      queueId: FakeBackend.primaryQueueId,
      walkInLabel: 'Youssef Waiting',
    );
    final called = backend.callNext(FakeBackend.primaryQueueId);
    expect(called.ticketId, first.ticketId);
    return (backend: backend, called: called, waiting: second);
  }

  group('Admin reassigns Staff member Queues', () {
    testWidgets(
      'requires at least one queue, disables Save when unchanged, and updates live team on change',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeam,
        );

        await tapKey(
          tester,
          const Key('team_assign_${FakeBackend.demoStaffUid}'),
        );
        expect(find.byKey(const Key('team_assign_sheet')), findsOneWidget);
        expect(find.text('Current'), findsNWidgets(2));
        expect(isEnabled(tester, const Key('team_assign_save')), isFalse);

        // Uncheck secondary queue -> shows Removed diff tag and enables Save.
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        expect(find.text('Removed'), findsOneWidget);
        expect(isEnabled(tester, const Key('team_assign_save')), isTrue);

        // Uncheck primary queue too -> 0 selected shows error and disables Save.
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.primaryQueueId}'),
        );
        expect(find.byKey(const Key('team_assign_error')), findsOneWidget);
        expect(find.text('Select at least one queue.'), findsOneWidget);
        expect(isEnabled(tester, const Key('team_assign_save')), isFalse);

        // Re-check both -> back to initial state, Save disabled again.
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        expect(find.byKey(const Key('team_assign_error')), findsNothing);
        expect(isEnabled(tester, const Key('team_assign_save')), isFalse);

        // Uncheck secondary and save -> updates roster and announces once.
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        await tapKey(tester, const Key('team_assign_save'));
        expect(find.byKey(const Key('team_assign_sheet')), findsNothing);
        expect(find.text('Updated queues for Demo staff.'), findsOneWidget);
        expect(find.text('Queues: Certificates Window'), findsOneWidget);

        // Reopen sheet -> shows only primary as Current and secondary available.
        await tapKey(
          tester,
          const Key('team_assign_${FakeBackend.demoStaffUid}'),
        );
        expect(find.text('Current'), findsOneWidget);
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        expect(find.text('Added'), findsOneWidget);
        await tapKey(tester, const Key('team_assign_cancel'));
      },
    );

    testWidgets('shows no-active-queues notice when all queues are archived', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      final admin = adminCaller();
      backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
      backend.setQueueStatus(FakeBackend.secondaryQueueId, QueueStatus.closed);
      backend.archiveQueue(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
      );
      backend.archiveQueue(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.secondaryQueueId,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminTeam,
      );

      await tapKey(
        tester,
        const Key('team_assign_${FakeBackend.demoStaffUid}'),
      );
      expect(find.byKey(const Key('team_assign_no_queues')), findsOneWidget);
      expect(isEnabled(tester, const Key('team_assign_save')), isFalse);
    });
  });

  group('Admin removes Staff member', () {
    testWidgets(
      'asks confirmation stating effect and freed place, cancel keeps member, confirm removes',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeam,
        );

        expect(find.text('2 of 10 used'), findsOneWidget);
        await tapKey(
          tester,
          const Key('team_remove_${FakeBackend.demoStaffUid}'),
        );
        expect(find.byKey(const Key('team_remove_sheet')), findsOneWidget);
        expect(find.text('Remove Demo staff?'), findsOneWidget);
        expect(find.text('2 of 10 → 1 of 10'), findsOneWidget);

        // Cancel keeps the member.
        await tapKey(tester, const Key('team_remove_cancel'));
        expect(find.byKey(const Key('team_remove_sheet')), findsNothing);
        expect(find.text('Demo staff'), findsOneWidget);
        expect(find.text('2 of 10 used'), findsOneWidget);

        // Confirm removes member and frees place.
        await tapKey(
          tester,
          const Key('team_remove_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(tester, const Key('team_remove_confirm'));
        expect(find.byKey(const Key('team_remove_sheet')), findsNothing);
        expect(
          find.text(
            'Demo staff was removed. Their access ended and this freed one place.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('one place is free'), findsNothing);
        expect(find.text('1 of 10 used'), findsOneWidget);
        expect(find.text('9 free'), findsOneWidget);
        expect(
          find.byKey(const Key('team_member_${FakeBackend.demoStaffUid}')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'removing a member from a full team frees the tenth place and re-enables Invite',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final admin = adminCaller();
        // Seed starts at 2 of 10 used (1 staff + 1 pending invite). Add 8 invites.
        for (var i = 0; i < 8; i++) {
          backend.createStaffInvite(
            admin,
            requestId: 'aaaaaaaa-aaaa-4aaa-8aaa-00000000000$i',
            orgId: FakeBackend.primaryOrgId,
            assignedQueueIds: const [FakeBackend.primaryQueueId],
          );
        }
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeam,
        );

        expect(find.text('10 of 10 used'), findsOneWidget);
        expect(isEnabled(tester, const Key('team_invite_button')), isFalse);

        await tapKey(
          tester,
          const Key('team_remove_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(tester, const Key('team_remove_confirm'));
        expect(find.text('9 of 10 used'), findsOneWidget);
        expect(isEnabled(tester, const Key('team_invite_button')), isTrue);
      },
    );

    testWidgets(
      'Arabic removal message says it freed one place rather than one place is free',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(language: 'ar'),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          locales: const [Locale('ar')],
          initialLocation: AppRoutes.adminTeam,
        );

        await tapKey(
          tester,
          const Key('team_remove_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(tester, const Key('team_remove_confirm'));
        expect(
          find.text(
            'تمت إزالة Demo staff. انتهى وصوله وأتاح ذلك مكانًا واحدًا إضافيًا.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('مكان واحد متاح'), findsNothing);
        expect(find.text('٩ أماكن متاحة'), findsOneWidget);
      },
    );
  });

  group('Team conflicts, unconfirmed results, and offline guards', () {
    testWidgets(
      'closes assign sheet when member queues change meanwhile and never names who acted',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeam,
        );

        await tapKey(
          tester,
          const Key('team_assign_${FakeBackend.demoStaffUid}'),
        );
        expect(find.byKey(const Key('team_assign_sheet')), findsOneWidget);

        backend.assignStaffQueues(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('team_assign_sheet')), findsNothing);
        expect(
          find.text(
            'This member’s access changed meanwhile. Showing the current team.',
          ),
          findsOneWidget,
        );
        expect(find.text('Queues: Certificates Window'), findsOneWidget);
        expect(find.textContaining('another admin'), findsNothing);
        expect(find.textContaining('Tariq'), findsNothing);
      },
    );

    testWidgets('closes remove sheet when member disappears meanwhile', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminTeam,
      );

      await tapKey(
        tester,
        const Key('team_remove_${FakeBackend.demoStaffUid}'),
      );
      expect(find.byKey(const Key('team_remove_sheet')), findsOneWidget);

      backend.removeStaffMember(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        staffUid: FakeBackend.demoStaffUid,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('team_remove_sheet')), findsNothing);
      expect(
        find.text(
          'This member’s access changed meanwhile. Showing the current team.',
        ),
        findsOneWidget,
      );
      expect(find.text('1 of 10 used'), findsOneWidget);
    });

    testWidgets(
      'shows changed status on not_found (assign and remove) and invalid_input without blind retry',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final inner = FakeOrganizationRepository(
          backend: backend,
          caller: adminCaller(),
        );
        var assignCalls = 0;
        var removeCalls = 0;
        Object assignError = const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'assignedQueueIds'},
        );
        final wrapped = _InterceptingOrgRepo(
          inner,
          onAssign: (orgId, staffUid, queueIds) {
            assignCalls++;
            throw assignError;
          },
          onRemove: (orgId, staffUid) {
            removeCalls++;
            throw const ApiFailure(errorCode: 'not_found');
          },
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeam,
          organizationRepositoryFor: (_) => wrapped,
        );

        // invalid_input(assignedQueueIds) on assign.
        await tapKey(
          tester,
          const Key('team_assign_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        await tapKey(tester, const Key('team_assign_save'));
        expect(assignCalls, 1);
        expect(
          find.text(
            'This member’s access changed meanwhile. Showing the current team.',
          ),
          findsOneWidget,
        );

        // not_found on assign.
        assignError = const ApiFailure(errorCode: 'not_found');
        await tapKey(
          tester,
          const Key('team_assign_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        await tapKey(tester, const Key('team_assign_save'));
        expect(assignCalls, 2);
        expect(
          find.text(
            'This member’s access changed meanwhile. Showing the current team.',
          ),
          findsOneWidget,
        );

        // not_found on remove.
        await tapKey(
          tester,
          const Key('team_remove_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(tester, const Key('team_remove_confirm'));
        expect(removeCalls, 1);
        expect(
          find.text(
            'This member’s access changed meanwhile. Showing the current team.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'unconfirmed assign and remove offer live team refresh and never auto-retry',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final inner = FakeOrganizationRepository(
          backend: backend,
          caller: adminCaller(),
        );
        var assignCalls = 0;
        var removeCalls = 0;
        final wrapped = _InterceptingOrgRepo(
          inner,
          onAssign: (orgId, staffUid, queueIds) {
            assignCalls++;
            throw const ApiFailure(errorCode: 'service_unavailable');
          },
          onRemove: (orgId, staffUid) {
            removeCalls++;
            throw const ApiFailure(errorCode: 'internal_error');
          },
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeam,
          organizationRepositoryFor: (_) => wrapped,
        );

        // Unconfirmed assign.
        await tapKey(
          tester,
          const Key('team_assign_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        await tapKey(tester, const Key('team_assign_save'));
        expect(assignCalls, 1);
        expect(
          find.text(
            'Couldn’t confirm whether the queues were updated. Refresh to check the current team.',
          ),
          findsOneWidget,
        );
        await tapKey(tester, const Key('team_refresh_button'));
        expect(assignCalls, 1);
        expect(find.byKey(const Key('team_refresh_button')), findsNothing);

        // Unconfirmed remove.
        await tapKey(
          tester,
          const Key('team_remove_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(tester, const Key('team_remove_confirm'));
        expect(removeCalls, 1);
        expect(
          find.text(
            'Couldn’t confirm whether this member was removed. Refresh to check the current team.',
          ),
          findsOneWidget,
        );
        await tapKey(tester, const Key('team_refresh_button'));
        expect(removeCalls, 1);
      },
    );

    testWidgets(
      'disables Edit queues and Remove offline, including inside already-open sheets',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          connectivity: connectivity,
          initialLocation: AppRoutes.adminTeam,
        );

        // Going offline on Team disables both actions.
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          isEnabled(
            tester,
            const Key('team_assign_${FakeBackend.demoStaffUid}'),
          ),
          isFalse,
        );
        expect(
          isEnabled(
            tester,
            const Key('team_remove_${FakeBackend.demoStaffUid}'),
          ),
          isFalse,
        );
        connectivity.online = true;
        await tester.pumpAndSettle();

        // Open Assign sheet, make a change, then go offline -> Save disabled.
        await tapKey(
          tester,
          const Key('team_assign_${FakeBackend.demoStaffUid}'),
        );
        await tapKey(
          tester,
          const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
        );
        expect(isEnabled(tester, const Key('team_assign_save')), isTrue);
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('team_assign_sheet_offline')),
          findsOneWidget,
        );
        expect(isEnabled(tester, const Key('team_assign_save')), isFalse);
        connectivity.online = true;
        await tester.pumpAndSettle();
        expect(isEnabled(tester, const Key('team_assign_save')), isTrue);
        await tapKey(tester, const Key('team_assign_cancel'));

        // Open Remove sheet, then go offline -> Confirm disabled.
        await tapKey(
          tester,
          const Key('team_remove_${FakeBackend.demoStaffUid}'),
        );
        expect(isEnabled(tester, const Key('team_remove_confirm')), isTrue);
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('team_remove_sheet_offline')),
          findsOneWidget,
        );
        expect(isEnabled(tester, const Key('team_remove_confirm')), isFalse);
      },
    );
  });

  group('Affected Staff member screen reacts at once', () {
    testWidgets(
      'unassigning the active Queue closes an open Walk-in sheet, clears visitor details, and removes it from the switcher',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final seeded = await seedDeskWithVisitors(backend);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
        );

        // Visitor details visible on primary Queue.
        expect(
          find.text(enFormat.identifier(seeded.called.ticketNumber)),
          findsWidgets,
        );
        expect(find.text('Salma First'), findsOneWidget);
        if (find.text('Youssef Waiting').evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.text('Youssef Waiting'),
            150,
            scrollable: find.descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(find.text('Youssef Waiting'), findsOneWidget);

        // Open Walk-in sheet.
        await tapKey(tester, const Key('staff_action_walkin'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsOneWidget);

        // Admin unassigns primary Queue.
        backend.assignStaffQueues(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
          assignedQueueIds: const [FakeBackend.secondaryQueueId],
        );
        await tester.pumpAndSettle();

        // Sheet closes, visitor details disappear at once, switcher drops Queue.
        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(find.text('Salma First'), findsNothing);
        expect(find.text('Youssef Waiting'), findsNothing);
        expect(
          find.text(enFormat.identifier(seeded.called.ticketNumber)),
          findsNothing,
        );
        expect(find.text('Transcripts Window'), findsOneWidget);
        await tapKey(tester, const Key('staff_queue_switcher'));
        expect(find.text('Certificates Window'), findsNothing);
        expect(find.text('Transcripts Window'), findsWidgets);
      },
    );

    testWidgets(
      'unassigning the active Queue closes an open Mark absent sheet and clears visitor details',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final seeded = await seedDeskWithVisitors(backend);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
        );

        expect(find.text('Salma First'), findsOneWidget);
        await tapKey(tester, const Key('staff_action_absent'));
        expect(find.byKey(const Key('staff_absent_sheet')), findsOneWidget);

        backend.assignStaffQueues(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
          assignedQueueIds: const [FakeBackend.secondaryQueueId],
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('staff_absent_sheet')), findsNothing);
        expect(find.text('Salma First'), findsNothing);
        expect(find.text('Youssef Waiting'), findsNothing);
        expect(
          find.text(enFormat.identifier(seeded.called.ticketNumber)),
          findsNothing,
        );
      },
    );

    testWidgets(
      'unassigning a Queue closes an open Queue picker sheet and removes the Queue',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        await seedDeskWithVisitors(backend);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
        );

        await tapKey(tester, const Key('staff_queue_switcher'));
        expect(find.text('Certificates Window'), findsWidgets);
        expect(find.text('Transcripts Window'), findsWidgets);

        backend.assignStaffQueues(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
          assignedQueueIds: const [FakeBackend.secondaryQueueId],
        );
        await tester.pumpAndSettle();

        expect(find.text('Certificates Window'), findsNothing);
        expect(find.text('Salma First'), findsNothing);
      },
    );

    testWidgets(
      'unassigning the last Queue closes an open sheet, clears visitor details, and shows no-queues state',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final seeded = await seedDeskWithVisitors(backend);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(
            assignedQueueIds: const [FakeBackend.primaryQueueId],
          ),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
        );

        expect(find.text('Salma First'), findsOneWidget);
        if (find.byKey(const Key('staff_action_close')).evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.byKey(const Key('staff_action_close')),
            150,
            scrollable: find.descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
        }
        await tapKey(tester, const Key('staff_action_close'));
        expect(find.byKey(const Key('staff_close_sheet')), findsOneWidget);

        backend.assignStaffQueues(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
          assignedQueueIds: const [],
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('staff_close_sheet')), findsNothing);
        expect(find.text('Salma First'), findsNothing);
        expect(find.text('Youssef Waiting'), findsNothing);
        expect(
          find.text(enFormat.identifier(seeded.called.ticketNumber)),
          findsNothing,
        );
        expect(
          find.byKey(const Key('staff_no_assigned_queues')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'removing the Staff member closes open sheet, clears visitor details, shows "Your access ended", allows starting again, and is not stored',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final seeded = await seedDeskWithVisitors(backend);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
        );

        expect(find.text('Salma First'), findsOneWidget);
        await tapKey(tester, const Key('staff_action_walkin'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsOneWidget);

        backend.removeStaffMember(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
        );
        await tester.pumpAndSettle();

        // Sheet closed, desk & visitor details gone, banner above entry choices.
        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);
        expect(find.text('Salma First'), findsNothing);
        expect(find.text('Youssef Waiting'), findsNothing);
        expect(
          find.text(enFormat.identifier(seeded.called.ticketNumber)),
          findsNothing,
        );
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('provider_access_ended_banner')),
          findsOneWidget,
        );
        expect(find.text('Your access ended'), findsOneWidget);

        // Banner is above Create organization and Join with invite.
        final bannerTop = tester
            .getTopLeft(find.byKey(const Key('provider_access_ended_banner')))
            .dy;
        final createTop = tester
            .getTopLeft(find.byKey(const Key('provider_create_org_action')))
            .dy;
        expect(bannerTop, lessThan(createTop));

        // Can open Create organization and Join with invite.
        await tapKey(tester, const Key('provider_create_org_action'));
        expect(
          find.byKey(const Key('create_organization_screen')),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Join with invite code'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Join with invite code'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('join_with_invite_screen')),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );

        // Sign out and sign the same user back in within the same running app:
        // the router must clear the in-memory notice on sign-out.
        await auth.signOut();
        await tester.pumpAndSettle();
        auth.setActiveSession(user: makeUser(FakeBackend.demoStaffUid));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('provider_access_ended_banner')),
          findsNothing,
        );
        expect(find.text('Your access ended'), findsNothing);

        // Simulate fresh app restart: no stored "Your access ended" message.
        final freshAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(
            orgId: FakeBackend.primaryOrgId,
            assignedQueueIds: const [],
          ).copyWithNoOrg(),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: freshAuth,
          initialLocation: AppRoutes.providerOnboarding,
        );
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('provider_access_ended_banner')),
          findsNothing,
        );
        expect(find.text('Your access ended'), findsNothing);
      },
    );

    testWidgets(
      'joining or creating an Organization clears the access-ended notice within the same app session',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
        );

        backend.removeStaffMember(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('provider_access_ended_banner')),
          findsOneWidget,
        );

        // Becoming an Admin clears the notice; later leaving as Admin must not
        // bring the old banner back.
        auth.updateMembership(
          FakeBackend.demoStaffUid,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);

        auth.updateMembership(
          FakeBackend.demoStaffUid,
          orgId: null,
          memberRole: null,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('provider_access_ended_banner')),
          findsNothing,
        );
        expect(find.text('Your access ended'), findsNothing);
      },
    );

    testWidgets(
      'Admin leaving an Organization does not show "Your access ended"',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminOverview,
        );
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);

        auth.updateMembership(
          FakeBackend.primaryAdminUid,
          orgId: null,
          memberRole: null,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('provider_access_ended_banner')),
          findsNothing,
        );
        expect(find.text('Your access ended'), findsNothing);
      },
    );

    testWidgets(
      'forbidden_org_access on desk tickets closes open sheet and hides visitor details before profile updates',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final seeded = await seedDeskWithVisitors(backend);
        final ticketController =
            StreamController<LiveSnapshot<List<Ticket>>>.broadcast();
        addTearDown(ticketController.close);

        final fakeOps = _InterceptingQueueOpsRepo(
          backend: backend,
          ticketStream: ticketController.stream,
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
          queueOpsRepositoryFor: (_) => fakeOps,
        );

        // Emit visitor details into desk stream.
        ticketController.add(
          LiveSnapshot.server([seeded.called, seeded.waiting]),
        );
        await tester.pumpAndSettle();
        expect(find.text('Salma First'), findsOneWidget);

        await tapKey(tester, const Key('staff_action_absent'));
        expect(find.byKey(const Key('staff_absent_sheet')), findsOneWidget);

        // Emit forbidden_org_access before profile changes.
        ticketController.addError(
          const ApiFailure(errorCode: 'forbidden_org_access'),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('staff_absent_sheet')), findsNothing);
        expect(find.text('Salma First'), findsNothing);
        expect(find.text('Youssef Waiting'), findsNothing);
        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );
      },
    );
  });
}

extension on UserAccount {
  UserAccount copyWithNoOrg() => UserAccount(
    uid: uid,
    role: role,
    displayName: displayName,
    language: language,
    orgId: null,
    memberRole: null,
    assignedQueueIds: const [],
    hasFcmToken: hasFcmToken,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

final class _InterceptingOrgRepo implements OrganizationRepository {
  _InterceptingOrgRepo(this.inner, {this.onAssign, this.onRemove});

  final OrganizationRepository inner;
  final StaffMember Function(String orgId, String staffUid, List<String> ids)?
  onAssign;
  final void Function(String orgId, String staffUid)? onRemove;

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) async => onAssign != null
      ? onAssign!(orgId, staffUid, assignedQueueIds)
      : inner.assignStaffQueues(
          orgId: orgId,
          staffUid: staffUid,
          assignedQueueIds: assignedQueueIds,
        );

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
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      inner.redeemStaffInvite(inviteCode);

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) async => onRemove != null
      ? onRemove!(orgId, staffUid)
      : inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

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
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) =>
      inner.watchOrganizationAndQueues(orgId, includeArchived: includeArchived);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      inner.watchOrganizationTeam(orgId);
}

final class _InterceptingQueueOpsRepo implements QueueOpsRepository {
  _InterceptingQueueOpsRepo({
    required this.backend,
    required this.ticketStream,
  });

  final FakeBackend backend;
  final Stream<LiveSnapshot<List<Ticket>>> ticketStream;

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => throw UnimplementedError();

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => throw UnimplementedError();

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => throw UnimplementedError();

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => ticketStream;

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => backend.watchPublicQueueProjection(queueId).map(LiveSnapshot.server);
}
