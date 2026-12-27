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
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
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
    String language = 'en',
    List<String> assignedQueueIds = const [
      FakeBackend.primaryQueueId,
      FakeBackend.secondaryQueueId,
    ],
  }) => UserAccount(
    uid: uid,
    role: AccountRole.serviceProvider,
    displayName: 'Mona Staff',
    language: language,
    orgId: FakeBackend.primaryOrgId,
    memberRole: MemberRole.staff,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  UserAccount makeCustomerProfile({String uid = 'cust_archive_1'}) =>
      UserAccount(
        uid: uid,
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

  QueueConfig createClosedQueue(
    FakeBackend backend, {
    required int index,
    required String nameEn,
    required String nameAr,
    required String prefix,
  }) => backend.createQueue(
    adminCaller(),
    requestId:
        '00000000-0000-4000-8000-${(100 + index).toString().padLeft(12, '0')}',
    orgId: FakeBackend.primaryOrgId,
    nameEn: nameEn,
    nameAr: nameAr,
    prefix: prefix,
  );

  void openQueue(FakeBackend backend, String queueId) {
    backend.transitionQueueStatus(
      adminCaller(),
      orgId: FakeBackend.primaryOrgId,
      queueId: queueId,
      action: QueueTransitionAction.open,
    );
  }

  group('At the 5-Queue limit', () {
    for (final language in ['en', 'ar']) {
      final m = lookupAppLocalizations(Locale(language));

      testWidgets(
        'names the single Closed Queue that can be archived ($language)',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          final auth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser(FakeBackend.primaryAdminUid),
            initialProfile: makeAdminProfile(language: language),
          );
          final lab = createClosedQueue(
            backend,
            index: 1,
            nameEn: 'Lab',
            nameAr: 'المعمل',
            prefix: 'L',
          );
          final pharmacy = createClosedQueue(
            backend,
            index: 2,
            nameEn: 'Pharmacy',
            nameAr: 'الصيدلية',
            prefix: 'P',
          );
          final billing = createClosedQueue(
            backend,
            index: 3,
            nameEn: 'Billing',
            nameAr: 'الفواتير',
            prefix: 'B',
          );
          openQueue(backend, pharmacy.queueId);
          openQueue(backend, billing.queueId);

          await pumpDawrApp(
            tester,
            backend: backend,
            authRepository: auth,
            locales: [Locale(language)],
            initialLocation: AppRoutes.adminQueues,
          );

          final labName = language == 'ar' ? 'المعمل' : 'Lab';
          expect(
            find.text(m.queueDirectoryLimitClosedSingle(labName)),
            findsOneWidget,
          );
          await tapKey(
            tester,
            Key('queue_directory_review_archive_${lab.queueId}'),
          );
          expect(find.byKey(const Key('queue_archive_screen')), findsOneWidget);
          expect(find.text(m.queueArchiveHeading(labName)), findsOneWidget);
        },
      );
    }

    testWidgets('names multiple Closed Queues and handles none Closed', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      final lab = createClosedQueue(
        backend,
        index: 1,
        nameEn: 'Lab',
        nameAr: 'المعمل',
        prefix: 'L',
      );
      final pharmacy = createClosedQueue(
        backend,
        index: 2,
        nameEn: 'Pharmacy',
        nameAr: 'الصيدلية',
        prefix: 'P',
      );
      final billing = createClosedQueue(
        backend,
        index: 3,
        nameEn: 'Billing',
        nameAr: 'الفواتير',
        prefix: 'B',
      );
      openQueue(backend, billing.queueId);

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminQueues,
      );

      final m = lookupAppLocalizations(const Locale('en'));
      expect(
        find.text(m.queueDirectoryLimitClosedMultiple('Lab, Pharmacy')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('queue_directory_review_archive_${lab.queueId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('queue_directory_review_archive_${pharmacy.queueId}')),
        findsOneWidget,
      );

      // Open both remaining Closed Queues; directory now instructs closing one.
      openQueue(backend, lab.queueId);
      openQueue(backend, pharmacy.queueId);
      await tester.pumpAndSettle();

      expect(find.text(m.queueDirectoryLimitNoneClosed), findsOneWidget);
    });

    testWidgets('uses Arabic comma when multiple Closed Queues are listed', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(language: 'ar'),
      );
      createClosedQueue(
        backend,
        index: 1,
        nameEn: 'Lab',
        nameAr: 'المعمل',
        prefix: 'L',
      );
      createClosedQueue(
        backend,
        index: 2,
        nameEn: 'Pharmacy',
        nameAr: 'الصيدلية',
        prefix: 'P',
      );
      final billing = createClosedQueue(
        backend,
        index: 3,
        nameEn: 'Billing',
        nameAr: 'الفواتير',
        prefix: 'B',
      );
      openQueue(backend, billing.queueId);

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        locales: const [Locale('ar')],
        initialLocation: AppRoutes.adminQueues,
      );

      final m = lookupAppLocalizations(const Locale('ar'));
      expect(
        find.text(m.queueDirectoryLimitClosedMultiple('المعمل، الصيدلية')),
        findsOneWidget,
      );
    });
  });

  group('Archive entry gating in QueueEditorScreen', () {
    testWidgets(
      'Archive is disabled with reason while Open and enabled while Closed',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final closed = createClosedQueue(
          backend,
          index: 1,
          nameEn: 'Lab',
          nameAr: 'المعمل',
          prefix: 'L',
        );
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);

        // Open Queue: disabled with reason.
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          connectivity: connectivity,
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
        );
        final openButton = tester.widget<DawrDestructiveButton>(
          find.byKey(const Key('queue_editor_archive_button')),
        );
        expect(openButton.onPressed, isNull);
        expect(
          find.byKey(const Key('queue_editor_archive_reason')),
          findsOneWidget,
        );

        // Closed Queue, offline: disabled with offline reason.
        connectivity.online = false;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          connectivity: connectivity,
          initialLocation: AppRoutes.adminQueueEdit(closed.queueId),
        );
        final offlineClosedButton = tester.widget<DawrDestructiveButton>(
          find.byKey(const Key('queue_editor_archive_button')),
        );
        expect(offlineClosedButton.onPressed, isNull);
        expect(
          find.text(
            lookupAppLocalizations(const Locale('en'))
                .queueEditorArchiveOfflineReason,
          ),
          findsOneWidget,
        );

        // Back online: enabled and opens confirmation screen.
        connectivity.online = true;
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('queue_editor_archive_button'));
        expect(find.byKey(const Key('queue_archive_screen')), findsOneWidget);
      },
    );
  });

  group('Archive confirmation and side effects', () {
    for (final language in ['en', 'ar']) {
      final m = lookupAppLocalizations(Locale(language));
      final format = PaperPassFormat(language);

      testWidgets(
        'confirms freed slot, dead codes, kept history, and archives ($language)',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          final auth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser(FakeBackend.primaryAdminUid),
            initialProfile: makeAdminProfile(language: language),
          );
          final lab = createClosedQueue(
            backend,
            index: 1,
            nameEn: 'Lab',
            nameAr: 'المعمل',
            prefix: 'L',
          );
          final labName = language == 'ar' ? 'المعمل' : 'Lab';

          await pumpDawrApp(
            tester,
            backend: backend,
            authRepository: auth,
            locales: [Locale(language)],
            initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
          );

          expect(
            find.text(
              m.queueArchiveSlotsChange(
                format.count(3),
                format.count(2),
                format.count(5),
              ),
            ),
            findsOneWidget,
          );
          expect(find.text(m.queueArchiveFreedSlot), findsOneWidget);
          expect(find.text(m.queueArchiveDeadCodes), findsOneWidget);
          expect(find.text(m.queueArchiveKeptHistory), findsOneWidget);

          await tapKey(tester, const Key('queue_archive_confirm'));

          expect(
            find.byKey(const Key('queue_directory_screen')),
            findsOneWidget,
          );
          expect(
            find.text(m.queueDirectoryArchivedBanner(labName)),
            findsOneWidget,
          );
          if (language == 'en') {
            expect(
              find.text('Lab was archived. This freed one queue slot.'),
              findsOneWidget,
            );
            expect(find.textContaining('One queue slot is free'), findsNothing);
          }
          expect(
            find.text(
              m.queueDirectoryActiveCount(format.count(2), format.count(5)),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(Key('directory_queue_row_${lab.queueId}')),
            findsNothing,
          );
          expect(
            find.byKey(Key('directory_archived_queue_row_${lab.queueId}')),
            findsOneWidget,
          );

          // Code no longer works for Customers.
          expect(
            () => backend.lookupQueue('cust_archive_1', lab.fallbackCode),
            throwsA(
              isA<ApiFailure>().having(
                (f) => f.errorCode,
                'errorCode',
                'queue_code_invalid',
              ),
            ),
          );

          // Archived Queue also left Overview.
          await tapKey(tester, const Key('queue_directory_back'));
          expect(
            find.byKey(Key('overview_queue_${lab.queueId}')),
            findsNothing,
          );
        },
      );
    }

    testWidgets(
      'archived Queue leaves Staff switcher; last Queue tells Staff to ask Admin',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final staffAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: staffAuth,
          initialLocation: AppRoutes.staffDesk,
        );
        expect(find.byKey(const Key('staff_queue_switcher')), findsOneWidget);

        // Close and archive both Queues assigned to demo staff.
        backend.transitionQueueStatus(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.secondaryQueueId,
          action: QueueTransitionAction.closeCancel,
        );
        backend.archiveQueue(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.secondaryQueueId,
        );
        await tester.pumpAndSettle();

        // Primary Queue remains in switcher; secondary is gone.
        await tapKey(tester, const Key('staff_queue_switcher'));
        expect(find.text('Certificates Window'), findsWidgets);
        expect(find.text('Transcripts Window'), findsNothing);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Archive the Staff member's only remaining Queue.
        backend.transitionQueueStatus(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: QueueTransitionAction.closeCancel,
        );
        backend.archiveQueue(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
        );
        await tester.pumpAndSettle();

        final m = lookupAppLocalizations(const Locale('en'));
        expect(
          find.byKey(const Key('staff_no_assigned_queues')),
          findsOneWidget,
        );
        expect(find.text(m.staffNoAssignedQueuesTitle), findsOneWidget);
        expect(find.text(m.staffNoAssignedQueuesBody), findsOneWidget);
      },
    );

    testWidgets(
      'separate archived section uses includeArchived filter and opens read-only summary',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final recordedFilters = <bool>[];

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueues,
          organizationRepositoryFor: (ref) => _RecordingOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            onWatch: (_, includeArchived) =>
                recordedFilters.add(includeArchived),
          ),
        );

        expect(recordedFilters, contains(true));
        expect(
          find.byKey(const Key('queue_directory_archived_section')),
          findsOneWidget,
        );
        await tapKey(
          tester,
          const Key(
            'directory_archived_queue_row_${FakeBackend.archivedQueueId}',
          ),
        );

        expect(find.byKey(const Key('queue_archived_screen')), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(DawrDestructiveButton), findsNothing);
        expect(
          find.byKey(const Key('queue_archived_old_code')),
          findsOneWidget,
        );
        expect(find.text('G6 N2 X7'), findsOneWidget);
        final m = lookupAppLocalizations(const Locale('en'));
        expect(find.text(m.queueArchivedHistoryNote), findsOneWidget);
      },
    );
  });

  group('Reopened Queue race while confirmation is open', () {
    testWidgets(
      'live reopen during confirmation blocks archive without blind retry',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final lab = createClosedQueue(
          backend,
          index: 1,
          nameEn: 'Lab',
          nameAr: 'المعمل',
          prefix: 'L',
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
        );
        expect(find.byKey(const Key('queue_archive_confirm')), findsOneWidget);

        // Another device reopens the Queue while the confirmation is open.
        openQueue(backend, lab.queueId);
        await tester.pumpAndSettle();

        final m = lookupAppLocalizations(const Locale('en'));
        expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedTitle('Lab')), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedBody), findsOneWidget);
        expect(find.text(m.queueStatusOpen), findsOneWidget);
        // No blind retry or confirm button.
        expect(find.byKey(const Key('queue_archive_confirm')), findsNothing);
        // Exactly one alert live region on the blocked screen.
        final liveLabels = [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ];
        expect(liveLabels, hasLength(1));
      },
    );

    testWidgets(
      'queues_not_closed server rejection blocks archive without blind retry',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final lab = createClosedQueue(
          backend,
          index: 1,
          nameEn: 'Lab',
          nameAr: 'المعمل',
          prefix: 'L',
        );
        var archiveCalls = 0;

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
          organizationRepositoryFor: (ref) => _RecordingOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            onArchive: (orgId, queueId) async {
              archiveCalls++;
              openQueue(backend, queueId);
              throw const ApiFailure(errorCode: 'queues_not_closed');
            },
          ),
        );

        await tapKey(tester, const Key('queue_archive_confirm'));
        expect(archiveCalls, 1);

        final m = lookupAppLocalizations(const Locale('en'));
        expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedTitle('Lab')), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedBody), findsOneWidget);
        expect(find.text(m.queueStatusOpen), findsOneWidget);
        expect(find.byKey(const Key('queue_archive_confirm')), findsNothing);
      },
    );

    testWidgets(
      'queues_not_closed with lagging Closed stream avoids contradictory copy',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final lab = createClosedQueue(
          backend,
          index: 1,
          nameEn: 'Lab',
          nameAr: 'المعمل',
          prefix: 'L',
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
          organizationRepositoryFor: (ref) => _RecordingOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            onArchive: (orgId, queueId) async {
              throw const ApiFailure(errorCode: 'queues_not_closed');
            },
          ),
        );

        await tapKey(tester, const Key('queue_archive_confirm'));

        final m = lookupAppLocalizations(const Locale('en'));
        expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);
        expect(find.text(m.queueArchiveRejectedPendingBody), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedBody), findsNothing);
        expect(find.text(m.queueStatusClosed), findsNothing);
        expect(find.byKey(const Key('queue_archive_confirm')), findsNothing);

        // AIR-147-001: refreshing while the server reports Closed returns to
        // confirmation instead of leaving the blocked view stuck.
        await tapKey(tester, const Key('queue_archive_refresh'));
        expect(find.byKey(const Key('queue_archive_confirm')), findsOneWidget);
        expect(find.byKey(const Key('queue_archive_blocked')), findsNothing);
      },
    );

    testWidgets(
      'AIR-147-002: reopening during a conflict_retry archive shows blocked view',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final lab = createClosedQueue(
          backend,
          index: 1,
          nameEn: 'Lab',
          nameAr: 'المعمل',
          prefix: 'L',
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
          organizationRepositoryFor: (ref) => _RecordingOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            onArchive: (orgId, queueId) async {
              // Simulate another device reopening while the request is in
              // flight, then let the server abort with conflict_retry.
              openQueue(backend, queueId);
              await Future<void>.delayed(Duration.zero);
              throw const ApiFailure(errorCode: 'conflict_retry');
            },
          ),
        );

        await tapKey(tester, const Key('queue_archive_confirm'));

        final m = lookupAppLocalizations(const Locale('en'));
        expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedTitle('Lab')), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedBody), findsOneWidget);
        expect(find.text(m.queueStatusOpen), findsOneWidget);
        expect(find.byKey(const Key('queue_archive_confirm')), findsNothing);
      },
    );

    testWidgets('blocked Open Queue transitions to confirm once Closed live', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      final lab = createClosedQueue(
        backend,
        index: 1,
        nameEn: 'Lab',
        nameAr: 'المعمل',
        prefix: 'L',
      );
      openQueue(backend, lab.queueId);

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
      );
      expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);

      backend.transitionQueueStatus(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: lab.queueId,
        action: QueueTransitionAction.closeCancel,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('queue_archive_confirm')), findsOneWidget);
      expect(find.byKey(const Key('queue_archive_blocked')), findsNothing);
    });

    testWidgets('opening archive route directly for an Open Queue is blocked', (
      tester,
    ) async {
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
        initialLocation: AppRoutes.adminQueueArchive(
          FakeBackend.primaryQueueId,
        ),
      );

      final m = lookupAppLocalizations(const Locale('en'));
      expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);
      expect(find.text(m.queueArchiveNotClosedTitle), findsOneWidget);
      expect(find.byKey(const Key('queue_archive_confirm')), findsNothing);
    });
  });

  group('Unconfirmed archive and offline behavior', () {
    testWidgets(
      'unconfirmed outcome offers live state check first and settles if archived',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final lab = createClosedQueue(
          backend,
          index: 1,
          nameEn: 'Lab',
          nameAr: 'المعمل',
          prefix: 'L',
        );
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);

        var archiveCalls = 0;
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          connectivity: connectivity,
          initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
          organizationRepositoryFor: (ref) => _RecordingOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            onArchive: (orgId, queueId) async {
              archiveCalls++;
              // Commit server-side, then lose the reply.
              backend.archiveQueue(
                adminCaller(),
                orgId: orgId,
                queueId: queueId,
              );
              throw const ApiFailure(errorCode: 'service_unavailable');
            },
          ),
        );

        await tapKey(tester, const Key('queue_archive_confirm'));
        expect(archiveCalls, 1);
        expect(
          find.byKey(const Key('queue_archive_uncertain')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('queue_archive_confirm')), findsNothing);

        // Checking live state is disabled while offline.
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<DawrPrimaryButton>(
                find.byKey(const Key('queue_archive_check_live')),
              )
              .onPressed,
          isNull,
        );

        // Back online: checking live state sees archived == true and returns
        // to directory without re-sending archiveQueue.
        connectivity.online = true;
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('queue_archive_check_live'));
        expect(archiveCalls, 1);
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
        final m = lookupAppLocalizations(const Locale('en'));
        expect(
          find.text(m.queueDirectoryArchivedBanner('Lab')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'unconfirmed live check reports still Closed and reopened outcomes',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final lab = createClosedQueue(
          backend,
          index: 1,
          nameEn: 'Lab',
          nameAr: 'المعمل',
          prefix: 'L',
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
          organizationRepositoryFor: (ref) => _RecordingOrgRepo(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            onArchive: (_, _) async =>
                throw const ApiFailure(errorCode: 'service_unavailable'),
          ),
        );

        await tapKey(tester, const Key('queue_archive_confirm'));
        expect(
          find.byKey(const Key('queue_archive_uncertain')),
          findsOneWidget,
        );

        // First live check: still active and Closed -> returns to confirm.
        await tapKey(tester, const Key('queue_archive_check_live'));
        final m = lookupAppLocalizations(const Locale('en'));
        expect(find.byKey(const Key('queue_archive_confirm')), findsOneWidget);
        expect(find.text(m.queueArchiveCheckStillClosed), findsOneWidget);

        // Unconfirmed again, then reopened before checking live state.
        await tapKey(tester, const Key('queue_archive_confirm'));
        openQueue(backend, lab.queueId);
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('queue_archive_check_live'));
        expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);
        expect(find.text(m.queueArchiveReopenedTitle('Lab')), findsOneWidget);
        expect(find.text(m.queueStatusOpen), findsOneWidget);
      },
    );

    testWidgets('offline disables Archive button on confirmation screen', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      final lab = createClosedQueue(
        backend,
        index: 1,
        nameEn: 'Lab',
        nameAr: 'المعمل',
        prefix: 'L',
      );
      final connectivity = SwitchableConnectivity();
      connectivity.online = false;
      addTearDown(connectivity.close);

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        connectivity: connectivity,
        initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
      );

      expect(
        find.byKey(const Key('queue_archive_offline_note')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<DawrDestructiveButton>(
              find.byKey(const Key('queue_archive_confirm')),
            )
            .onPressed,
        isNull,
      );
    });
  });

  group('Route guards and unavailable states', () {
    testWidgets('Staff and Customer cannot open archive or archived routes', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final staffAuth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.demoStaffUid),
        initialProfile: makeStaffProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: staffAuth,
        initialLocation: AppRoutes.adminQueueArchive(
          FakeBackend.primaryQueueId,
        ),
      );
      expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
      expect(find.byKey(const Key('queue_archive_screen')), findsNothing);

      final custAuth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser('cust_archive_1'),
        initialProfile: makeCustomerProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: custAuth,
        initialLocation: AppRoutes.adminQueueArchived(
          FakeBackend.archivedQueueId,
        ),
      );
      expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
      expect(find.byKey(const Key('queue_archived_screen')), findsNothing);
    });

    testWidgets(
      'archived route shows unavailable for active or unknown Queues',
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
          initialLocation: AppRoutes.adminQueueArchived(
            FakeBackend.primaryQueueId,
          ),
        );
        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );
        expect(find.textContaining('Certificates Window'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueArchive(
            FakeBackend.archivedQueueId,
          ),
        );
        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );
        expect(find.textContaining('Legacy Desk'), findsNothing);
      },
    );
  });
}

final class _RecordingOrgRepo implements OrganizationRepository {
  _RecordingOrgRepo(this.inner, {this.onWatch, this.onArchive});

  final OrganizationRepository inner;
  final void Function(String orgId, bool includeArchived)? onWatch;
  final Future<ArchiveQueueResult> Function(String orgId, String queueId)?
  onArchive;

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => onArchive != null
      ? onArchive!(orgId, queueId)
      : inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) {
    onWatch?.call(orgId, includeArchived);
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
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      inner.redeemStaffInvite(inviteCode);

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
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      inner.watchOrganizationTeam(orgId);
}
