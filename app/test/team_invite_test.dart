import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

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

  UserAccount makeStaffProfile() => UserAccount(
    uid: FakeBackend.demoStaffUid,
    role: AccountRole.serviceProvider,
    displayName: 'Mona Staff',
    language: 'en',
    orgId: FakeBackend.primaryOrgId,
    memberRole: MemberRole.staff,
    assignedQueueIds: const [FakeBackend.primaryQueueId],
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  UserAccount makeCustomerProfile() => UserAccount(
    uid: 'cust_1',
    role: AccountRole.customer,
    displayName: 'Nadia Customer',
    language: 'en',
    orgId: null,
    memberRole: null,
    assignedQueueIds: const [],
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

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  group('TeamScreen capacity, roster, and empty/full states', () {
    testWidgets(
      'shows 2 of 10 used excluding Admin, hides raw codes, and omits #128 edit/remove actions',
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

        expect(find.byKey(const Key('admin_team_screen')), findsOneWidget);
        expect(find.text('2 of 10 used'), findsOneWidget);
        expect(find.text('8 free'), findsOneWidget);
        expect(find.text('1 staff · 1 pending'), findsOneWidget);
        expect(find.text('Demo staff'), findsOneWidget);
        expect(
          find.byKey(const Key('team_invite_${FakeBackend.demoInviteId}')),
          findsOneWidget,
        );
        // Raw invite code stays off the roster list.
        expect(find.text(FakeBackend.demoInviteCode), findsNothing);
        // Reassigning and removing members belong to #128.
        expect(find.text('Edit queues'), findsNothing);
        expect(find.text('Remove'), findsNothing);
        expect(find.byKey(const Key('dawr_bottom_nav')), findsOneWidget);
      },
    );

    testWidgets('shows empty state with 0 of 10 used for a new Organization', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      final org = backend.createOrganization(
        adminCaller('new_admin'),
        requestId: '00000000-0000-4000-8000-000000000001',
        nameEn: 'Fresh Clinic',
        category: OrganizationCategory.clinic,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser('new_admin'),
        initialProfile: makeAdminProfile(uid: 'new_admin', orgId: org.orgId),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminTeam,
      );

      expect(find.text('0 of 10 used'), findsOneWidget);
      expect(find.text('10 free'), findsOneWidget);
      expect(find.byKey(const Key('team_empty_state')), findsOneWidget);
      expect(
        tester
            .widget<DawrPrimaryButton>(
              find.byKey(const Key('team_invite_button')),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets(
      'at 10 of 10 used, disables Invite and points to pending invites; deep link to invite shows limit state',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final caller = adminCaller();
        // Demo venue starts with 1 staff + 1 pending invite (2 of 10). Add 8 more.
        for (var i = 1; i <= 8; i++) {
          backend.createStaffInvite(
            caller,
            requestId:
                '00000000-0000-4000-8000-0000000000${i.toString().padLeft(2, '0')}',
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
        expect(find.text('Team full'), findsOneWidget);
        expect(find.byKey(const Key('team_full_note')), findsOneWidget);
        expect(find.byKey(const Key('team_review_pending')), findsOneWidget);
        expect(
          tester
              .widget<DawrPrimaryButton>(
                find.byKey(const Key('team_invite_button')),
              )
              .onPressed,
          isNull,
        );
        await tapKey(tester, const Key('team_review_pending'));
        expect(
          find.byKey(const Key('team_invite_${FakeBackend.demoInviteId}')),
          findsOneWidget,
        );

        // Deep link directly to /admin/team/invite shows the limit gate.
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeamInvite,
        );
        expect(find.byKey(const Key('invite_limit_state')), findsOneWidget);
        expect(find.byKey(const Key('invite_staff_form')), findsNothing);
      },
    );
  });

  group('InviteStaffScreen validation, gates, and three result outcomes', () {
    testWidgets(
      'without any active queue, replaces form with link to create a queue',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final org = backend.createOrganization(
          adminCaller('noq_admin'),
          requestId: '00000000-0000-4000-8000-000000000001',
          nameEn: 'Empty Venue',
          category: OrganizationCategory.clinic,
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser('noq_admin'),
          initialProfile: makeAdminProfile(uid: 'noq_admin', orgId: org.orgId),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeamInvite,
        );

        expect(find.byKey(const Key('invite_no_queue_state')), findsOneWidget);
        expect(find.byKey(const Key('invite_staff_form')), findsNothing);
        expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);

        await tapKey(tester, const Key('invite_no_queue_create'));
        expect(find.byKey(const Key('queue_new_screen')), findsOneWidget);
      },
    );

    testWidgets('validates queue selection and email format before sending', (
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
        initialLocation: AppRoutes.adminTeamInvite,
      );

      // Submit with no queue selected.
      await tapKey(tester, const Key('invite_staff_submit'));
      expect(find.byKey(const Key('invite_queue_error')), findsOneWidget);
      expect(find.text('Select at least one queue.'), findsOneWidget);

      // Switch to email delivery and submit invalid email.
      await tapKey(
        tester,
        const Key('invite_queue_${FakeBackend.primaryQueueId}'),
      );
      await tapKey(tester, const Key('invite_delivery_email'));
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('invite_email_field')),
          matching: find.byType(TextField),
        ),
        'bad-email',
      );
      await tapKey(tester, const Key('invite_staff_submit'));
      expect(
        find.text('Enter a valid email address or use code only.'),
        findsOneWidget,
      );
    });

    for (final (scenario, sendEmail, emailOutcome, expectedCopy) in [
      ('no email', false, InviteEmailOutcome.sent, 'Code ready to share'),
      (
        'email sent',
        true,
        InviteEmailOutcome.sent,
        'Email sent, with the code as a backup',
      ),
      (
        'email failed',
        true,
        InviteEmailOutcome.failed,
        'Invite created. We couldn’t confirm the email, so share the code yourself',
      ),
    ]) {
      testWidgets(
        'result shows code first, queues, expiry, and exact copy for $scenario',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          addTearDown(backend.close);
          backend.inviteEmail.outcome = emailOutcome;
          final auth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser(FakeBackend.primaryAdminUid),
            initialProfile: makeAdminProfile(),
          );
          await pumpDawrApp(
            tester,
            backend: backend,
            authRepository: auth,
            initialLocation: AppRoutes.adminTeamInvite,
          );

          await tapKey(
            tester,
            const Key('invite_queue_${FakeBackend.primaryQueueId}'),
          );
          if (sendEmail) {
            await tapKey(tester, const Key('invite_delivery_email'));
            await tester.enterText(
              find.descendant(
                of: find.byKey(const Key('invite_email_field')),
                matching: find.byType(TextField),
              ),
              'mona@example.com',
            );
          }
          await tapKey(tester, const Key('invite_staff_submit'));

          expect(find.byKey(const Key('invite_result_view')), findsOneWidget);
          expect(find.text(expectedCopy), findsOneWidget);
          expect(find.byKey(const Key('invite_result_queues')), findsOneWidget);
          expect(find.byKey(const Key('invite_result_expiry')), findsOneWidget);

          // Code card MUST appear above the email outcome message.
          final codeTop = tester
              .getTopLeft(find.byKey(const Key('invite_result_code_card')))
              .dy;
          final outcomeTop = tester
              .getTopLeft(find.byKey(const Key('invite_result_outcome')))
              .dy;
          expect(codeTop, lessThan(outcomeTop));

          // Code text is a valid 8-char LTR invite code.
          final codeText = tester
              .widget<Text>(find.byKey(const Key('invite_result_code_value')))
              .data!;
          expect(codeText, matches(RegExp(r'^[A-HJ-NP-Z2-9]{8}$')));
          expect(
            Directionality.of(
              tester.element(find.byKey(const Key('invite_result_code_value'))),
            ),
            TextDirection.ltr,
          );
        },
      );
    }

    testWidgets(
      'copy uses plain code; share uses FileExportAdapter and claims nothing on unknown outcome',
      (tester) async {
        final copiedTexts = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<dynamic, dynamic>;
                copiedTexts.add(args['text'] as String);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final exporter = FakeFileExportAdapter(
          shareOutcome: ShareOutcome.shared,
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
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminTeamInvite,
        );

        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        final code = tester
            .widget<Text>(find.byKey(const Key('invite_result_code_value')))
            .data!;

        await tapKey(tester, const Key('invite_result_copy'));
        expect(copiedTexts, [code]);
        expect(find.text('Invite code copied.'), findsOneWidget);

        // Shared outcome. Outgoing text must carry the plain code with no
        // invisible bidi isolate marks (AIR-149-001).
        await tapKey(tester, const Key('invite_result_share'));
        expect(exporter.shares, hasLength(1));
        expect(exporter.shares.single.text, contains(code));
        expect(
          exporter.shares.single.text,
          isNot(matches(RegExp(r'[\u2066-\u2069]'))),
        );
        expect(find.text('Invite code shared.'), findsOneWidget);

        // Dismissed outcome.
        exporter.shareOutcome = ShareOutcome.dismissed;
        await tapKey(tester, const Key('invite_result_share'));
        expect(find.text('Share canceled.'), findsOneWidget);

        // Unknown outcome claims nothing!
        exporter.shareOutcome = ShareOutcome.unknown;
        await tapKey(tester, const Key('invite_result_share'));
        expect(
          find.byKey(const Key('invite_result_share_status')),
          findsNothing,
        );

        // Failed outcome.
        exporter.shareOutcome = ShareOutcome.failed;
        await tapKey(tester, const Key('invite_result_share'));
        expect(
          find.text('Couldn’t share the invite code. Copy it instead.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'unconfirmed invite reuses same requestId on Try again and uses only one place (even on the 10th place)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final caller = adminCaller();
        // Fill to 9 of 10 used so the next invite takes the 10th place.
        for (var i = 1; i <= 7; i++) {
          backend.createStaffInvite(
            caller,
            requestId:
                '00000000-0000-4000-8000-0000000000${i.toString().padLeft(2, '0')}',
            orgId: FakeBackend.primaryOrgId,
            assignedQueueIds: const [FakeBackend.primaryQueueId],
          );
        }

        final seenRequestIds = <String>[];
        var throwOnce = true;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeamInvite,
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingInviteRepository(
              inner,
              onCreateInvite:
                  ({
                    required requestId,
                    required orgId,
                    required assignedQueueIds,
                    email,
                  }) async {
                    seenRequestIds.add(requestId);
                    final created = await inner.createStaffInvite(
                      requestId: requestId,
                      orgId: orgId,
                      assignedQueueIds: assignedQueueIds,
                      email: email,
                    );
                    if (throwOnce) {
                      throwOnce = false;
                      throw const ApiFailure(errorCode: 'service_unavailable');
                    }
                    return created;
                  },
            );
          },
        );

        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('invite_staff_submit'));

        // Live stream is already at 10/10, yet the form stays on "Try again".
        expect(
          find.byKey(const Key('invite_staff_unconfirmed_status')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('invite_limit_state')), findsNothing);
        expect(find.text('Try again'), findsOneWidget);

        await tapKey(tester, const Key('invite_staff_submit'));
        expect(find.byKey(const Key('invite_result_view')), findsOneWidget);
        expect(seenRequestIds, hasLength(2));
        expect(seenRequestIds[1], seenRequestIds[0]);

        final team = await backend
            .watchOrganizationTeam(caller, FakeBackend.primaryOrgId)
            .first;
        expect(team.staffMembers.length + team.pendingInvites.length, 10);
      },
    );

    testWidgets(
      'changing input or leaving the form starts a new requestId; retry replays even after a selected Queue is archived',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final exporter = FakeFileExportAdapter();
        final seenRequestIds = <String>[];
        var failNext = true;
        var commitBeforeThrow = false;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminTeamInvite,
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingInviteRepository(
              inner,
              onCreateInvite:
                  ({
                    required requestId,
                    required orgId,
                    required assignedQueueIds,
                    email,
                  }) async {
                    seenRequestIds.add(requestId);
                    if (failNext) {
                      failNext = false;
                      if (commitBeforeThrow) {
                        await inner.createStaffInvite(
                          requestId: requestId,
                          orgId: orgId,
                          assignedQueueIds: assignedQueueIds,
                          email: email,
                        );
                      }
                      throw const ApiFailure(errorCode: 'service_unavailable');
                    }
                    return inner.createStaffInvite(
                      requestId: requestId,
                      orgId: orgId,
                      assignedQueueIds: assignedQueueIds,
                      email: email,
                    );
                  },
            );
          },
        );

        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        expect(
          find.byKey(const Key('invite_staff_unconfirmed_status')),
          findsOneWidget,
        );

        // Changing input clears the pending requestId -> next submit gets a new one.
        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.secondaryQueueId}'),
        );
        expect(
          find.byKey(const Key('invite_staff_unconfirmed_status')),
          findsNothing,
        );
        failNext = true;
        commitBeforeThrow = true;
        await tapKey(tester, const Key('invite_staff_submit'));
        expect(seenRequestIds, hasLength(2));
        expect(seenRequestIds[1], isNot(seenRequestIds[0]));

        // Close and archive the selected Queues while unconfirmed, then tap Try again:
        // must still replay seenRequestIds[1] cleanly AND keep the assigned Queue names (AIR-149-004).
        final caller = adminCaller();
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
        backend.setQueueStatus(
          FakeBackend.secondaryQueueId,
          QueueStatus.closed,
        );
        backend.archiveQueue(
          caller,
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
        );
        backend.archiveQueue(
          caller,
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.secondaryQueueId,
        );
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('invite_staff_submit'));
        expect(seenRequestIds, hasLength(3));
        expect(seenRequestIds[2], seenRequestIds[1]);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('invite_result_queues')))
              .data,
          'Assigned queues: Certificates Window, Transcripts Window',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('invite_result_queues')))
              .data,
          isNot(contains('Staff invite')),
        );
        await tapKey(tester, const Key('invite_result_share'));
        expect(
          exporter.shares.single.text,
          contains('Certificates Window, Transcripts Window'),
        );
        expect(exporter.shares.single.text, isNot(contains('Staff invite')));
      },
    );

    testWidgets(
      'Arabic share message carries plain invite code with no bidi marks (AIR-149-001)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final exporter = FakeFileExportAdapter();
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(language: 'ar'),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          locales: const [Locale('ar')],
          initialLocation: AppRoutes.adminTeamInvite,
        );
        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        final code = tester
            .widget<Text>(find.byKey(const Key('invite_result_code_value')))
            .data!;
        await tapKey(tester, const Key('invite_result_share'));
        expect(exporter.shares.single.text, contains(code));
        expect(
          exporter.shares.single.text,
          isNot(matches(RegExp(r'[\u2066-\u2069]'))),
        );
      },
    );

    testWidgets(
      'expiry dates use Africa/Cairo calendar day across UTC midnight (AIR-149-002)',
      (tester) async {
        // 2026-12-20T22:30Z is 2026-12-21T00:30 in Cairo (UTC+2).
        // +7 days is 2026-12-27T22:30Z = December 28, 2026 in Cairo.
        final lateNight = DateTime.utc(2026, 12, 20, 22, 30);
        final backend = FakeBackend(clock: FixedClock(lateNight));
        addTearDown(backend.close);
        final exporter = FakeFileExportAdapter();
        final auth = FakeAuthRepository(
          clock: FixedClock(lateNight),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );

        // Team pending card & revoke sheet.
        await pumpDawrApp(
          tester,
          clock: FixedClock(lateNight),
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminTeam,
        );
        expect(find.textContaining('December 28, 2026'), findsOneWidget);
        expect(find.textContaining('December 27, 2026'), findsNothing);
        await tapKey(
          tester,
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        expect(find.textContaining('December 28, 2026'), findsWidgets);
        await tapKey(tester, const Key('team_revoke_cancel'));

        // Invite result view & shared text.
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpDawrApp(
          tester,
          clock: FixedClock(lateNight),
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminTeamInvite,
        );
        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        expect(find.textContaining('December 28, 2026'), findsOneWidget);
        expect(find.textContaining('December 27, 2026'), findsNothing);
        await tapKey(tester, const Key('invite_result_share'));
        expect(exporter.shares.single.text, contains('December 28, 2026'));
      },
    );

    testWidgets(
      'InviteStaffScreen offline disables submit and surfaces offline note',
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
          initialLocation: AppRoutes.adminTeamInvite,
        );

        connectivity.online = false;
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('invite_staff_offline_note')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<DawrPrimaryButton>(
                find.byKey(const Key('invite_staff_submit')),
              )
              .onPressed,
          isNull,
        );
      },
    );

    testWidgets(
      'dual validation failure announces only the focused email error; server invalid_input maps by field',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        var returnField = 'assignedQueueIds';
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeamInvite,
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingInviteRepository(
              inner,
              onCreateInvite:
                  ({
                    required requestId,
                    required orgId,
                    required assignedQueueIds,
                    email,
                  }) async => throw ApiFailure(
                    errorCode: 'invalid_input',
                    params: {'field': returnField},
                  ),
            );
          },
        );

        // No queue + invalid email -> only 1 live region (the focused email field).
        await tapKey(tester, const Key('invite_delivery_email'));
        await tester.enterText(
          find.descendant(
            of: find.byKey(const Key('invite_email_field')),
            matching: find.byType(TextField),
          ),
          'bad',
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        final liveNodes = find.semantics
            .byPredicate((node) => node.flagsCollection.isLiveRegion)
            .evaluate()
            .toList();
        expect(liveNodes, hasLength(1));

        // Select a queue + valid email, server rejects assignedQueueIds (e.g. archived race).
        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tester.enterText(
          find.descendant(
            of: find.byKey(const Key('invite_email_field')),
            matching: find.byType(TextField),
          ),
          'ok@example.com',
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        expect(find.text('Select at least one queue.'), findsNothing);
        expect(
          find.text(
            'A selected queue is no longer available. Review your selection and try again.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('assignedQueueIds'), findsNothing);

        // Server rejects email -> maps to email error and focuses the field.
        returnField = 'email';
        await tapKey(tester, const Key('invite_staff_submit'));
        expect(
          find.text('Enter a valid email address or use code only.'),
          findsOneWidget,
        );
        semantics.dispose();
      },
    );
  });

  group('Revoking pending invites, races, offline, and role guards', () {
    testWidgets(
      'revoke asks confirmation, stops the code, and frees one place',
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
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        expect(find.byKey(const Key('team_revoke_sheet')), findsOneWidget);
        expect(find.text('2 of 10 → 1 of 10'), findsOneWidget);

        // Cancel keeps the invite.
        await tapKey(tester, const Key('team_revoke_cancel'));
        expect(find.text('2 of 10 used'), findsOneWidget);

        // Confirm revokes it.
        await tapKey(
          tester,
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        await tapKey(tester, const Key('team_revoke_confirm'));
        expect(find.text('1 of 10 used'), findsOneWidget);
        expect(
          find.byKey(const Key('team_invite_${FakeBackend.demoInviteId}')),
          findsNothing,
        );
        expect(
          find.text('Invite revoked. Its code no longer works.'),
          findsOneWidget,
        );

        // Revoked code cannot be redeemed.
        expect(
          () => backend.redeemStaffInvite(
            CallerIdentity(
              uid: 'new_staff_attempt',
              role: CallerRole.serviceProvider,
              displayName: 'New Staff',
              emailVerified: true,
              lastAuthAt: now,
            ),
            FakeBackend.demoInviteCode,
          ),
          throwsA(
            isA<ApiFailure>().having(
              (f) => f.errorCode,
              'errorCode',
              'invite_invalid_or_expired',
            ),
          ),
        );
      },
    );

    testWidgets(
      'if pending invite changes while confirmation sheet is open, closes sheet and reports current Team',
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
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        expect(find.byKey(const Key('team_revoke_sheet')), findsOneWidget);

        backend.revokeStaffInvite(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          inviteId: FakeBackend.demoInviteId,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('team_revoke_sheet')), findsNothing);
        expect(
          find.text('This invite changed meanwhile. Showing the current team.'),
          findsOneWidget,
        );
        expect(find.text('1 of 10 used'), findsOneWidget);
      },
    );

    testWidgets(
      'if revoke returns invite_invalid_or_expired, reports changed team without blind retry',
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
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingInviteRepository(
              inner,
              onCreateInvite: inner.createStaffInvite,
              onRevokeInvite: (_, _) async => throw const ApiFailure(
                errorCode: 'invite_invalid_or_expired',
              ),
            );
          },
        );

        await tapKey(
          tester,
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        await tapKey(tester, const Key('team_revoke_confirm'));

        expect(
          find.text('This invite changed meanwhile. Showing the current team.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'conflict_retry during Try again keeps same requestId and creates only one invite (AIR-149-005)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final caller = adminCaller();
        final seenRequestIds = <String>[];
        var attempt = 0;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminTeamInvite,
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingInviteRepository(
              inner,
              onCreateInvite:
                  ({
                    required requestId,
                    required orgId,
                    required assignedQueueIds,
                    email,
                  }) async {
                    attempt++;
                    seenRequestIds.add(requestId);
                    if (attempt == 1) {
                      await inner.createStaffInvite(
                        requestId: requestId,
                        orgId: orgId,
                        assignedQueueIds: assignedQueueIds,
                        email: email,
                      );
                      throw const ApiFailure(errorCode: 'service_unavailable');
                    }
                    if (attempt == 2) {
                      throw const ApiFailure(errorCode: 'conflict_retry');
                    }
                    return inner.createStaffInvite(
                      requestId: requestId,
                      orgId: orgId,
                      assignedQueueIds: assignedQueueIds,
                      email: email,
                    );
                  },
            );
          },
        );

        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        expect(find.text('Try again'), findsOneWidget);

        await tapKey(tester, const Key('invite_staff_submit'));
        expect(find.text('Try again'), findsOneWidget);

        await tapKey(tester, const Key('invite_staff_submit'));
        expect(find.byKey(const Key('invite_result_view')), findsOneWidget);
        expect(seenRequestIds, hasLength(3));
        expect(seenRequestIds[1], seenRequestIds[0]);
        expect(seenRequestIds[2], seenRequestIds[0]);

        final team = await backend
            .watchOrganizationTeam(caller, FakeBackend.primaryOrgId)
            .first;
        // Seeded 1 staff + 1 pending invite + exactly 1 new invite = 3.
        expect(team.staffMembers.length + team.pendingInvites.length, 3);
      },
    );

    testWidgets(
      'opening Invite Staff clears earlier revoke status message (AIR-149-006)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final caller = adminCaller();
        for (var i = 1; i <= 8; i++) {
          backend.createStaffInvite(
            caller,
            requestId:
                '00000000-0000-4000-8000-0000000000${i.toString().padLeft(2, '0')}',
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
        await tapKey(
          tester,
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        await tapKey(tester, const Key('team_revoke_confirm'));
        expect(
          find.text('Invite revoked. Its code no longer works.'),
          findsOneWidget,
        );
        expect(find.text('9 of 10 used'), findsOneWidget);

        await tapKey(tester, const Key('team_invite_button'));
        await tapKey(
          tester,
          const Key('invite_queue_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('invite_staff_submit'));
        await tapKey(tester, const Key('invite_result_done'));

        expect(find.text('10 of 10 used'), findsOneWidget);
        expect(
          find.text('Invite revoked. Its code no longer works.'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Refresh team clears stale unconfirmed revoke error (AIR-149-003)',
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
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingInviteRepository(
              inner,
              onCreateInvite: inner.createStaffInvite,
              onRevokeInvite: (_, _) async =>
                  throw const ApiFailure(errorCode: 'service_unavailable'),
            );
          },
        );

        await tapKey(
          tester,
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        await tapKey(tester, const Key('team_revoke_confirm'));
        expect(
          find.text(
            'Couldn’t confirm whether the invite was revoked. Refresh to check the current team.',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('team_refresh_button')), findsOneWidget);

        await tapKey(tester, const Key('team_refresh_button'));
        expect(
          find.text(
            'Couldn’t confirm whether the invite was revoked. Refresh to check the current team.',
          ),
          findsNothing,
        );
        expect(find.byKey(const Key('team_refresh_button')), findsNothing);
        expect(
          find.byKey(const Key('team_invite_${FakeBackend.demoInviteId}')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'offline disables inviting and revoking including inside an open revoke sheet',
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

        await tapKey(
          tester,
          const Key('team_revoke_${FakeBackend.demoInviteId}'),
        );
        expect(
          tester
              .widget<DawrDestructiveButton>(
                find.byKey(const Key('team_revoke_confirm')),
              )
              .onPressed,
          isNotNull,
        );

        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('team_revoke_sheet_offline')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<DawrDestructiveButton>(
                find.byKey(const Key('team_revoke_confirm')),
              )
              .onPressed,
          isNull,
        );

        await tapKey(tester, const Key('team_revoke_cancel'));
        expect(
          tester
              .widget<DawrPrimaryButton>(
                find.byKey(const Key('team_invite_button')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<DawrDestructiveButton>(
                find.byKey(
                  const Key('team_revoke_${FakeBackend.demoInviteId}'),
                ),
              )
              .onPressed,
          isNull,
        );
      },
    );

    testWidgets(
      'Staff and Customer cannot reach /admin/team or /admin/team/invite',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);

        for (final route in [AppRoutes.adminTeam, AppRoutes.adminTeamInvite]) {
          final staffAuth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser(FakeBackend.demoStaffUid),
            initialProfile: makeStaffProfile(),
          );
          await pumpDawrApp(
            tester,
            backend: backend,
            authRepository: staffAuth,
            initialLocation: route,
          );
          expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
          expect(find.byKey(const Key('admin_team_screen')), findsNothing);
          expect(find.byKey(const Key('invite_staff_screen')), findsNothing);

          await tester.pumpWidget(const SizedBox.shrink());
          final custAuth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser('cust_1'),
            initialProfile: makeCustomerProfile(),
          );
          await pumpDawrApp(
            tester,
            backend: backend,
            authRepository: custAuth,
            initialLocation: route,
          );
          expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
          expect(find.byKey(const Key('admin_team_screen')), findsNothing);
          expect(find.byKey(const Key('invite_staff_screen')), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  });
}

final class _InterceptingInviteRepository implements OrganizationRepository {
  _InterceptingInviteRepository(
    this.inner, {
    required this.onCreateInvite,
    this.onRevokeInvite,
  });

  final OrganizationRepository inner;
  final Future<CreateStaffInviteResult> Function({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  })
  onCreateInvite;
  final Future<void> Function(String orgId, String inviteId)? onRevokeInvite;

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) => onCreateInvite(
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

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
  }) => inner.assignStaffQueues(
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
  }) => inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => onRevokeInvite != null
      ? onRevokeInvite!(orgId, inviteId)
      : inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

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
