import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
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
    displayName: 'Mona Staff',
    language: language,
    orgId: orgId,
    memberRole: MemberRole.staff,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  CallerIdentity adminCaller() => CallerIdentity(
    uid: FakeBackend.primaryAdminUid,
    role: CallerRole.serviceProvider,
    displayName: 'Tariq Admin',
    emailVerified: true,
    lastAuthAt: now,
  );

  Future<void> tapKey(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    if (finder.evaluate().isEmpty &&
        find.byKey(const Key('staff_desk_list')).evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('Admin Overview Queue list and API-24 projections', () {
    for (final language in ['en', 'ar']) {
      final messages = lookupAppLocalizations(Locale(language));
      final format = PaperPassFormat(language);

      testWidgets(
        'lists only non-archived Queues with live status and waiting count ($language)',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          final watchedQueues = <String>[];
          final user = makeUser(FakeBackend.primaryAdminUid);
          final auth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: user,
            initialProfile: makeAdminProfile(language: language),
          );

          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            backend: backend,
            authRepository: auth,
            queueOpsRepositoryFor: (ref) => _CountingQueueOpsRepository(
              FakeQueueOpsRepository(
                backend: ref.watch(fakeBackendProvider),
                caller: ref.watch(providerCallerProvider)!,
              ),
              onWatchProjection: watchedQueues.add,
            ),
          );

          expect(
            find.byKey(const Key('admin_overview_screen')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('dawr_bottom_nav')),
              matching: find.text(language == 'ar' ? 'نظرة عامة' : 'Overview'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(
              const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(
              const Key('overview_queue_row_${FakeBackend.secondaryQueueId}'),
            ),
            findsOneWidget,
          );
          // Archived Queue must not appear on Overview.
          expect(
            find.byKey(
              const Key('overview_queue_row_${FakeBackend.archivedQueueId}'),
            ),
            findsNothing,
          );
          expect(
            find.text(language == 'ar' ? 'شباك قديم' : 'Legacy Desk'),
            findsNothing,
          );

          // Placeholder text and "open detail" button are gone.
          expect(
            find.text('Live queue summaries will appear here.'),
            findsNothing,
          );
          expect(find.text('Open details'), findsNothing);
          expect(find.text('فتح التفاصيل'), findsNothing);
          expect(watchedQueues.length, lessThanOrEqualTo(5));

          // Waiting count updates live from API-24 projection with localized digits.
          for (var i = 1; i <= 3; i++) {
            backend.joinQueue('cust_$i', 'Visitor $i', FakeBackend.primaryCode);
          }
          backend.setQueueStatus(
            FakeBackend.secondaryQueueId,
            QueueStatus.paused,
          );
          await tester.pumpAndSettle();

          final waitingText = messages.adminQueueWaitingCount(
            3,
            format.count(3),
          );
          expect(
            find.descendant(
              of: find.byKey(
                const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
              ),
              matching: find.text(waitingText),
            ),
            findsOneWidget,
          );
          if (language == 'ar') {
            expect(waitingText, contains('٣'));
            expect(waitingText, isNot(contains('3')));
          }
          expect(
            find.descendant(
              of: find.byKey(
                const Key('overview_queue_row_${FakeBackend.secondaryQueueId}'),
              ),
              matching: find.text(messages.queueStatusPaused),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('caps projection subscriptions at 5 streams', (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final watchedQueues = <String>[];
      final org = Organization(
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'اختبار',
        nameEn: 'Test Venue',
        category: OrganizationCategory.serviceCenter,
        adminUid: FakeBackend.primaryAdminUid,
        activeQueueCount: 6,
        staffCount: 0,
        createdAt: now,
        updatedAt: now,
      );
      final sixQueues = [
        for (var i = 1; i <= 6; i++)
          QueueConfig(
            queueId: 'que_$i',
            orgId: org.orgId,
            nameAr: 'طابور $i',
            nameEn: 'Queue $i',
            prefix: String.fromCharCode(64 + i),
            fallbackCode: 'K7M4P$i',
            qrUrl: 'https://example.com/q/K7M4P$i',
            status: QueueStatus.open,
            archived: false,
            defaultServiceMinutes: 5,
            alertThreshold: 2,
            graceTimerMinutes: 3,
            capacityCap: null,
            effectiveAvgServiceMinutes: 5,
            currentSessionId: 'ses_$i',
            createdAt: now,
            updatedAt: now,
          ),
      ];
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        organizationRepositoryFor: (_) => _StubOrganizationRepository(
          Stream.multi(
            (controller) => controller.add(
              LiveSnapshot.server(
                OrganizationAndQueues(organization: org, queues: sixQueues),
              ),
            ),
          ),
        ),
        queueOpsRepositoryFor: (ref) => _CountingQueueOpsRepository(
          FakeQueueOpsRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          onWatchProjection: watchedQueues.add,
        ),
      );

      expect(watchedQueues.length, 5);
      expect(find.byKey(const Key('overview_queue_row_que_5')), findsOneWidget);
      expect(find.byKey(const Key('overview_queue_row_que_6')), findsNothing);
    });
  });

  group('Admin opens the shared desk and runs all desk actions', () {
    testWidgets(
      'Queue row opens shared StaffQueuePanel hiding the tab bar and executes desk actions',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
        );

        await tapKey(
          tester,
          const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
        );

        expect(
          find.byKey(const Key('admin_queue_desk_screen')),
          findsOneWidget,
        );
        expect(find.byType(StaffQueuePanel), findsOneWidget);
        expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);

        // Add walk-in.
        await tapKey(tester, const Key('staff_action_walkin'));
        await tester.enterText(
          find.byKey(const Key('staff_walkin_label')),
          'Hana',
        );
        await tapKey(tester, const Key('staff_walkin_submit'));
        expect(find.byKey(const Key('staff_walkin_receipt')), findsOneWidget);
        await tapKey(tester, const Key('staff_walkin_done'));
        expect(find.text('Hana'), findsOneWidget);

        // Call next -> Mark absent -> confirm.
        await tapKey(tester, const Key('staff_primary_action'));
        expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);
        await tapKey(tester, const Key('staff_action_absent'));
        await tapKey(tester, const Key('staff_sheet_confirm'));
        expect(find.byKey(const Key('staff_active_ticket')), findsNothing);

        // Add second walk-in -> Call next -> Start serving -> Complete.
        await tapKey(tester, const Key('staff_action_walkin'));
        await tester.enterText(
          find.byKey(const Key('staff_walkin_label')),
          'Omar',
        );
        await tapKey(tester, const Key('staff_walkin_submit'));
        await tapKey(tester, const Key('staff_walkin_done'));
        await tapKey(tester, const Key('staff_primary_action'));
        await tapKey(tester, const Key('staff_primary_action'));
        await tapKey(tester, const Key('staff_primary_action'));
        expect(find.byKey(const Key('staff_active_ticket')), findsNothing);

        // Pause -> Resume -> Close.
        await tapKey(tester, const Key('staff_action_pause'));
        await tapKey(tester, const Key('session_pause_confirm'));
        await tester.scrollUntilVisible(
          find.text('Paused'),
          -200,
          scrollable: find.descendant(
            of: find.byKey(const Key('staff_desk_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Paused'), findsOneWidget);
        await tapKey(tester, const Key('staff_action_resume'));
        await tester.scrollUntilVisible(
          find.text('Open'),
          -200,
          scrollable: find.descendant(
            of: find.byKey(const Key('staff_desk_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsOneWidget);
        await tapKey(tester, const Key('staff_action_close'));
        await tapKey(tester, const Key('staff_sheet_confirm'));
        await tester.scrollUntilVisible(
          find.text('Closed'),
          -200,
          scrollable: find.descendant(
            of: find.byKey(const Key('staff_desk_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Closed'), findsOneWidget);

        // Back returns to Overview with the tab bar visible.
        await tapKey(tester, const Key('admin_queue_desk_back'));
        expect(find.byKey(const Key('admin_overview_screen')), findsOneWidget);
        expect(find.byKey(const Key('dawr_bottom_nav')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Unavailable Queues, Staff assignment, and live revocation', () {
    for (final (label, queueId, forbiddenName) in [
      ('unknown', 'que_does_not_exist', 'que_does_not_exist'),
      ('archived', FakeBackend.archivedQueueId, 'Legacy Desk'),
      ('other org', 'que_clinic', 'Reception'),
    ]) {
      testWidgets(
        '$label Queue detail route shows generic not available state without naming the Queue',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          final auth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser(FakeBackend.primaryAdminUid),
            initialProfile: makeAdminProfile(),
          );
          await pumpDawrApp(
            tester,
            backend: backend,
            authRepository: auth,
            initialLocation: AppRoutes.adminQueueDesk(queueId),
          );

          expect(
            find.byKey(const Key('queue_unavailable_state')),
            findsOneWidget,
          );
          expect(find.text('Queue not available'), findsOneWidget);
          expect(find.textContaining(forbiddenName), findsNothing);
          expect(find.textContaining(queueId), findsNothing);

          await tapKey(tester, const Key('queue_unavailable_back'));
          expect(
            find.byKey(const Key('admin_overview_screen')),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets(
      'Staff with no assigned Queues is told to ask an Admin and sees no switcher',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(assignedQueueIds: const []),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
        );

        expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
        expect(
          find.byKey(const Key('staff_no_assigned_queues')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Ask an admin to assign a queue to you so you can run its desk.',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('staff_queue_switcher')), findsNothing);
        expect(find.text('Open details'), findsNothing);
      },
    );

    testWidgets('Staff switcher lists only assigned non-archived Queues', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.demoStaffUid),
        initialProfile: makeStaffProfile(
          assignedQueueIds: const [
            FakeBackend.primaryQueueId,
            FakeBackend.archivedQueueId,
          ],
        ),
      );
      await pumpDawrApp(tester, backend: backend, authRepository: auth);

      await tapKey(tester, const Key('staff_queue_switcher'));
      expect(find.text('Certificates Window'), findsWidgets);
      expect(find.text('Transcripts Window'), findsNothing);
      expect(find.text('Legacy Desk'), findsNothing);
    });

    testWidgets(
      'removing Staff while a Walk-in sheet is open closes sheet and hides visitor details immediately',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        backend.joinQueue(
          'cust_secret',
          'Secret Visitor',
          FakeBackend.primaryCode,
        );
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
        );

        if (find.text('Secret Visitor').evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.text('Secret Visitor'),
            150,
            scrollable: find.descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(find.text('Secret Visitor'), findsOneWidget);
        await tapKey(tester, const Key('staff_action_walkin'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsOneWidget);

        auth.updateMembership(
          FakeBackend.demoStaffUid,
          orgId: null,
          memberRole: null,
          assignedQueueIds: const [],
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(find.text('Secret Visitor'), findsNothing);
      },
    );

    testWidgets(
      'unassigning Staff active Queue while a Walk-in sheet is open closes sheet and clears visitor details immediately',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        backend.joinQueue(
          'cust_secret',
          'Secret Visitor',
          FakeBackend.primaryCode,
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(
            assignedQueueIds: const [
              FakeBackend.primaryQueueId,
              FakeBackend.secondaryQueueId,
            ],
          ),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
        );

        if (find.text('Secret Visitor').evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.text('Secret Visitor'),
            150,
            scrollable: find.descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(find.text('Secret Visitor'), findsOneWidget);
        await tapKey(tester, const Key('staff_action_walkin'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsOneWidget);

        auth.updateMembership(
          FakeBackend.demoStaffUid,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.secondaryQueueId],
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(find.text('Secret Visitor'), findsNothing);
        expect(find.text('Transcripts Window'), findsOneWidget);
      },
    );

    testWidgets(
      'archiving Queue while Admin has its desk and Walk-in sheet open closes sheet and shows unavailable state',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
        );

        await tapKey(
          tester,
          const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('staff_action_walkin'));
        await tester.enterText(
          find.byKey(const Key('staff_walkin_label')),
          'Temp Visitor',
        );
        await tapKey(tester, const Key('staff_walkin_submit'));
        await tapKey(tester, const Key('staff_walkin_done'));
        expect(find.text('Temp Visitor'), findsOneWidget);

        await tapKey(tester, const Key('staff_action_walkin'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsOneWidget);

        // Close and archive via backend.
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
        backend.archiveQueue(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );
        expect(find.text('Temp Visitor'), findsNothing);
      },
    );

    testWidgets(
      'deleting Organization while Admin has desk and Walk-in sheet open closes sheet and desk immediately',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
        );

        await tapKey(
          tester,
          const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
        );
        await tapKey(tester, const Key('staff_action_walkin'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsOneWidget);

        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
        backend.setQueueStatus(
          FakeBackend.secondaryQueueId,
          QueueStatus.closed,
        );
        backend.deleteOrganization(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          confirmPhrase: 'DELETE',
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(find.byKey(const Key('admin_queue_desk_screen')), findsNothing);
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'API-25 removing selected Queue before API-22 closes open Staff picker and clears selection',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final orgController =
            StreamController<LiveSnapshot<OrganizationAndQueues>>.broadcast();
        addTearDown(orgController.close);
        final org = Organization(
          orgId: FakeBackend.primaryOrgId,
          nameAr: 'جامعة النيل',
          nameEn: 'Nile University',
          category: OrganizationCategory.universityOffice,
          adminUid: FakeBackend.primaryAdminUid,
          activeQueueCount: 2,
          staffCount: 1,
          createdAt: now,
          updatedAt: now,
        );
        QueueConfig queue(String id, String en, String ar, String prefix) =>
            QueueConfig(
              queueId: id,
              orgId: org.orgId,
              nameAr: ar,
              nameEn: en,
              prefix: prefix,
              fallbackCode: 'K7M4P9',
              qrUrl: 'https://example.com/q/K7M4P9',
              status: QueueStatus.open,
              archived: false,
              defaultServiceMinutes: 5,
              alertThreshold: 2,
              graceTimerMinutes: 3,
              capacityCap: null,
              effectiveAvgServiceMinutes: 5,
              currentSessionId: 'ses_$id',
              createdAt: now,
              updatedAt: now,
            );
        final q1 = queue(
          FakeBackend.primaryQueueId,
          'Certificates Window',
          'شباك الشهادات',
          'A',
        );
        final q2 = queue(
          FakeBackend.secondaryQueueId,
          'Transcripts Window',
          'شباك البيانات',
          'T',
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(
            assignedQueueIds: const [
              FakeBackend.primaryQueueId,
              FakeBackend.secondaryQueueId,
            ],
          ),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          organizationRepositoryFor: (_) => _StubOrganizationRepository(
            Stream.multi((controller) {
              controller.add(
                LiveSnapshot.server(
                  OrganizationAndQueues(organization: org, queues: [q1, q2]),
                ),
              );
              final sub = orgController.stream.listen(controller.add);
              controller.onCancel = sub.cancel;
            }),
          ),
        );

        // Select the second Queue and re-open the picker sheet.
        await tapKey(tester, const Key('staff_queue_switcher'));
        await tester.tap(find.text('Transcripts Window'));
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byKey(const Key('dawr_staff_shell'))),
        );
        expect(
          container.read(staffSelectedQueueProvider),
          FakeBackend.secondaryQueueId,
        );

        await tapKey(tester, const Key('staff_queue_switcher'));
        expect(find.text('Certificates Window'), findsOneWidget);

        // API-25 drops Q2 before API-22 (profile) updates.
        orgController.add(
          LiveSnapshot.server(
            OrganizationAndQueues(organization: org, queues: [q1]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ListTile), findsNothing);
        expect(container.read(staffSelectedQueueProvider), isNull);
        expect(
          find.descendant(
            of: find.byKey(const Key('staff_queue_switcher')),
            matching: find.text('Certificates Window'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'adding a Queue then removing it while Staff picker is open closes the picker immediately',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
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
        );

        // Admin assigns a second Queue during the active session.
        backend.assignStaffQueues(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
          assignedQueueIds: const [
            FakeBackend.primaryQueueId,
            FakeBackend.secondaryQueueId,
          ],
        );
        await tester.pumpAndSettle();

        // Staff opens the Queue picker while viewing the first Queue.
        await tapKey(tester, const Key('staff_queue_switcher'));
        expect(find.text('Transcripts Window'), findsOneWidget);
        expect(find.byType(ListTile), findsNWidgets(2));

        // Admin removes the second Queue while the picker is open.
        backend.assignStaffQueues(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          staffUid: FakeBackend.demoStaffUid,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
        );
        await tester.pumpAndSettle();

        expect(find.byType(ListTile), findsNothing);
      },
    );

    testWidgets(
      'unrelated API-25 update after ticket access loss keeps Admin desk header generic',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final orgController =
            StreamController<LiveSnapshot<OrganizationAndQueues>>.broadcast();
        final ticketController =
            StreamController<LiveSnapshot<List<Ticket>>>.broadcast();
        addTearDown(orgController.close);
        addTearDown(ticketController.close);
        final org = Organization(
          orgId: FakeBackend.primaryOrgId,
          nameAr: 'شؤون الطلاب',
          nameEn: 'Student Affairs',
          category: OrganizationCategory.universityOffice,
          adminUid: FakeBackend.primaryAdminUid,
          activeQueueCount: 1,
          staffCount: 0,
          createdAt: now,
          updatedAt: now,
        );
        final q1 = QueueConfig(
          queueId: FakeBackend.primaryQueueId,
          orgId: org.orgId,
          nameAr: 'شباك الشهادات',
          nameEn: 'Certificates Window',
          prefix: 'A',
          fallbackCode: FakeBackend.primaryCode,
          qrUrl: 'https://example.com/q/${FakeBackend.primaryCode}',
          status: QueueStatus.open,
          archived: false,
          defaultServiceMinutes: 5,
          alertThreshold: 2,
          graceTimerMinutes: 3,
          capacityCap: null,
          effectiveAvgServiceMinutes: 5,
          currentSessionId: 'ses_1',
          createdAt: now,
          updatedAt: now,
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
          initialLocation: AppRoutes.adminQueueDesk(FakeBackend.primaryQueueId),
          organizationRepositoryFor: (_) => _StubOrganizationRepository(
            Stream.multi((controller) {
              controller.add(
                LiveSnapshot.server(
                  OrganizationAndQueues(organization: org, queues: [q1]),
                ),
              );
              final sub = orgController.stream.listen(controller.add);
              controller.onCancel = sub.cancel;
            }),
          ),
          queueOpsRepositoryFor: (ref) => _CountingQueueOpsRepository(
            FakeQueueOpsRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            ticketsStreamOverride: Stream.multi((controller) {
              controller.add(const LiveSnapshot.server(<Ticket>[]));
              final sub = ticketController.stream.listen(
                controller.add,
                onError: controller.addError,
              );
              controller.onCancel = sub.cancel;
            }),
          ),
        );

        expect(find.text('Certificates Window'), findsOneWidget);

        // Ticket stream loses access first.
        ticketController.addError(
          const ApiFailure(errorCode: 'forbidden_org_access'),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );
        expect(find.text('Certificates Window'), findsNothing);
        expect(find.text('Queue desk'), findsOneWidget);

        // An unrelated Organization update still lists q1; header must stay generic.
        orgController.add(
          LiveSnapshot.server(
            OrganizationAndQueues(
              organization: Organization(
                orgId: org.orgId,
                nameAr: 'شؤون الطلاب المحدّثة',
                nameEn: 'Student Affairs Updated',
                category: org.category,
                adminUid: org.adminUid,
                activeQueueCount: 1,
                staffCount: 0,
                createdAt: now,
                updatedAt: now,
              ),
              queues: [q1],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );
        expect(find.text('Certificates Window'), findsNothing);
        expect(find.text('Queue desk'), findsOneWidget);
      },
    );
  });

  group('Overview empty, error, retry, and offline saved-data states', () {
    testWidgets('shows clear empty state when venue has no Queues', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final emptyOrg = Organization(
        orgId: 'org_empty',
        nameAr: 'مكان جديد',
        nameEn: 'New Venue',
        category: OrganizationCategory.clinic,
        adminUid: FakeBackend.primaryAdminUid,
        activeQueueCount: 0,
        staffCount: 0,
        createdAt: now,
        updatedAt: now,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(orgId: 'org_empty'),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        organizationRepositoryFor: (_) => _StubOrganizationRepository(
          Stream.multi(
            (controller) => controller.add(
              LiveSnapshot.server(
                OrganizationAndQueues(organization: emptyOrg, queues: const []),
              ),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('admin_overview_empty')), findsOneWidget);
      expect(find.text('Create your first queue'), findsOneWidget);
      expect(find.text('Create venue'), findsOneWidget);
      expect(
        find.byKey(const Key('admin_overview_manage_queues')),
        findsNothing,
      );
    });

    testWidgets('failed Organization read shows Retry and recovers', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      var attempts = 0;
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        organizationRepositoryFor: (ref) {
          final real = FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          );
          return _RetryableOrganizationRepository(real, () {
            attempts++;
            return attempts == 1;
          });
        },
      );

      expect(find.byKey(const Key('admin_overview_error')), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('admin_overview_error')), findsNothing);
      expect(
        find.byKey(
          const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('failed Queue projection shows Retry and recovers', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      var failedOnce = false;
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        queueOpsRepositoryFor: (ref) => _CountingQueueOpsRepository(
          FakeQueueOpsRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          failQueueId: (queueId) {
            if (queueId == FakeBackend.primaryQueueId && !failedOnce) {
              failedOnce = true;
              return true;
            }
            return false;
          },
        ),
      );

      expect(
        find.byKey(
          const Key('overview_queue_retry_${FakeBackend.primaryQueueId}'),
        ),
        findsOneWidget,
      );
      await tapKey(
        tester,
        const Key('overview_queue_retry_${FakeBackend.primaryQueueId}'),
      );
      expect(
        find.byKey(
          const Key('overview_queue_retry_${FakeBackend.primaryQueueId}'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(
          const Key('overview_queue_waiting_${FakeBackend.primaryQueueId}'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'offline keeps saved Overview readable and disables desk actions',
      (tester) async {
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final backend = FakeBackend(clock: FixedClock(now));
        backend.joinQueue('cust_1', 'Ali', FakeBackend.primaryCode);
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
        );

        expect(find.text('1 waiting'), findsOneWidget);

        connectivity.online = false;
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('offline_banner')), findsOneWidget);
        expect(
          find.byKey(const Key('admin_overview_offline_note')),
          findsOneWidget,
        );
        expect(find.text('1 waiting'), findsOneWidget);

        // Opening a desk offline keeps actions disabled.
        await tapKey(
          tester,
          const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
        );
        final primaryButton = tester.widget<ButtonStyleButton>(
          find.descendant(
            of: find.byKey(const Key('staff_primary_action')),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(primaryButton.onPressed, isNull);
      },
    );
  });
}

final class _CountingQueueOpsRepository implements QueueOpsRepository {
  _CountingQueueOpsRepository(
    this._inner, {
    this.onWatchProjection,
    this.failQueueId,
    this.ticketsStreamOverride,
  });

  final QueueOpsRepository _inner;
  final void Function(String queueId)? onWatchProjection;
  final bool Function(String queueId)? failQueueId;
  final Stream<LiveSnapshot<List<Ticket>>>? ticketsStreamOverride;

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
  }) =>
      ticketsStreamOverride ??
      _inner.watchActiveSessionTickets(
        orgId: orgId,
        queueId: queueId,
        sessionId: sessionId,
        statuses: statuses,
      );

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) {
    onWatchProjection?.call(queueId);
    if (failQueueId?.call(queueId) ?? false) {
      return Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
    }
    return _inner.watchPublicQueueProjection(queueId);
  }
}

final class _StubOrganizationRepository implements OrganizationRepository {
  _StubOrganizationRepository(this._stream);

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

final class _RetryableOrganizationRepository implements OrganizationRepository {
  _RetryableOrganizationRepository(this._inner, this._shouldFail);

  final OrganizationRepository _inner;
  final bool Function() _shouldFail;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) => _shouldFail()
      ? Stream.error(const ApiFailure(errorCode: 'service_unavailable'))
      : _inner.watchOrganizationAndQueues(
          orgId,
          includeArchived: includeArchived,
        );

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => _inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) => _inner.assignStaffQueues(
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
  }) => _inner.createOrganization(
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
  }) => _inner.createQueue(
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
  }) => _inner.createStaffInvite(
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => _inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      _inner.redeemStaffInvite(inviteCode);

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => _inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => _inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => _inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) => _inner.updateOrganization(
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
  }) => _inner.updateQueueConfig(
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
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      _inner.watchOrganizationTeam(orgId);
}
