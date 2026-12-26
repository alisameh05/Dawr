import 'dart:async';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/request_id.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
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

  UserAccount makeStaffProfile({String language = 'en'}) => UserAccount(
    uid: FakeBackend.demoStaffUid,
    role: AccountRole.serviceProvider,
    displayName: 'Mona Staff',
    language: language,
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

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Future<void> enterInField(
    WidgetTester tester,
    Key fieldKey,
    String text,
  ) async {
    final input = find.descendant(
      of: find.byKey(fieldKey),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(input);
    await tester.pump();
    await tester.enterText(input, text);
    await tester.pumpAndSettle();
  }

  String readFieldText(WidgetTester tester, Key fieldKey) => tester
      .widget<TextField>(
        find.descendant(
          of: find.byKey(fieldKey),
          matching: find.byType(TextField),
        ),
      )
      .controller!
      .text;

  group('Queue directory and Overview entry points', () {
    for (final language in ['en', 'ar']) {
      final messages = lookupAppLocalizations(Locale(language));
      final format = PaperPassFormat(language);

      testWidgets(
        'shows active count N of 5, hides tab bar, and disables Add at limit ($language)',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          final auth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser(FakeBackend.primaryAdminUid),
            initialProfile: makeAdminProfile(language: language),
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            backend: backend,
            authRepository: auth,
          );

          // Overview has Add queue and Manage queues.
          expect(
            find.byKey(const Key('admin_overview_add_queue')),
            findsOneWidget,
          );
          await tapKey(tester, const Key('admin_overview_manage_queues'));

          expect(
            find.byKey(const Key('queue_directory_screen')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);
          // Demo venue has 2 active Queues (plus 1 archived, excluded).
          expect(
            find.text(
              messages.queueDirectoryActiveCount(
                format.count(2),
                format.count(5),
              ),
            ),
            findsOneWidget,
          );
          if (language == 'ar') {
            expect(find.text('٢ من ٥ نشطة'), findsOneWidget);
          }

          // Archived Queue is excluded from active rows and listed in the
          // separate archived section (#126).
          expect(
            find.byKey(
              const Key('directory_queue_row_${FakeBackend.archivedQueueId}'),
            ),
            findsNothing,
          );
          expect(
            find.byKey(
              const Key(
                'directory_archived_queue_row_${FakeBackend.archivedQueueId}',
              ),
            ),
            findsOneWidget,
          );

          // Fill to 5 active Queues and verify Add is disabled with reason.
          final container = ProviderScope.containerOf(
            tester.element(find.byKey(const Key('queue_directory_screen'))),
          );
          final repo = container.read(organizationRepositoryProvider)!;
          for (var i = 0; i < 3; i++) {
            await repo.createQueue(
              requestId:
                  '00000000-0000-4000-8000-${(10 + i).toString().padLeft(12, '0')}',
              orgId: FakeBackend.primaryOrgId,
              nameEn: 'Extra $i',
              prefix: String.fromCharCode(67 + i), // C, D, E
            );
          }
          await tester.pumpAndSettle();

          expect(
            find.text(
              messages.queueDirectoryActiveCount(
                format.count(5),
                format.count(5),
              ),
            ),
            findsOneWidget,
          );
          final addButton = tester.widget<DawrPrimaryButton>(
            find.byKey(const Key('queue_directory_add')),
          );
          expect(addButton.onPressed, isNull);
          expect(
            find.byKey(const Key('queue_directory_full_note')),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('empty directory suggests A and creates first Queue', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser('new_admin'),
        initialProfile: makeAdminProfile(uid: 'new_admin', orgId: 'org_empty'),
      );
      final org = backend.createOrganization(
        makeAdminCaller('new_admin', now),
        requestId: '00000000-0000-4000-8000-000000000001',
        nameEn: 'Fresh Clinic',
        category: OrganizationCategory.clinic,
      );
      auth.updateMembership(
        'new_admin',
        orgId: org.orgId,
        memberRole: MemberRole.admin,
        assignedQueueIds: const [],
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminQueues,
      );

      expect(find.byKey(const Key('queue_directory_empty')), findsOneWidget);
      expect(find.text('0 of 5 active'), findsOneWidget);

      await tapKey(tester, const Key('queue_directory_create_first'));
      expect(find.byKey(const Key('queue_new_screen')), findsOneWidget);
      expect(readFieldText(tester, const Key('queue_field_prefix')), 'A');
      expect(find.text('A-001'), findsOneWidget);
    });
  });

  group('Create Queue flow, prefix preview, duplicates, and review', () {
    testWidgets(
      'suggests next unused letter, previews ticket number, catches duplicate naming Queue, and reviews starting Closed',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(tester, backend: backend, authRepository: auth);

        await tapKey(tester, const Key('admin_overview_add_queue'));
        expect(find.byKey(const Key('queue_new_screen')), findsOneWidget);

        // Demo has prefixes A (Certificates Window) and T (Transcripts Window).
        expect(readFieldText(tester, const Key('queue_field_prefix')), 'B');
        expect(find.text('B-001'), findsOneWidget);

        // Live preview updates as prefix changes.
        await enterInField(tester, const Key('queue_field_prefix'), 'med');
        expect(find.text('MED-001'), findsOneWidget);

        // Duplicate prefix names the Queue using it.
        await enterInField(tester, const Key('queue_field_name_en'), 'Dental');
        await enterInField(tester, const Key('queue_field_prefix'), 'a');
        await tapKey(tester, const Key('queue_editor_review_button'));
        expect(
          find.text(
            'Prefix ${const PaperPassFormat('en').identifier('A')} is already used by Certificates Window.',
          ),
          findsOneWidget,
        );

        // R-05 edge validation beyond bounds on the device.
        await enterInField(tester, const Key('queue_field_prefix'), 'D');
        await enterInField(tester, const Key('queue_field_service'), '121');
        await enterInField(tester, const Key('queue_field_alert'), '11');
        await enterInField(tester, const Key('queue_field_grace'), '0');
        await tapKey(tester, const Key('queue_capacity_unlimited'));
        await enterInField(tester, const Key('queue_field_capacity'), '9');
        await tapKey(tester, const Key('queue_editor_review_button'));

        expect(
          find.text('Enter a whole number from 1 to 120.'),
          findsOneWidget,
        );
        expect(
          find.text('Enter a whole number from 1 to 10.'),
          findsNWidgets(2),
        );
        expect(
          find.text('Enter a whole number from 10 to 500.'),
          findsOneWidget,
        );

        // Valid edge values pass into review screen.
        await enterInField(tester, const Key('queue_field_service'), '120');
        await enterInField(tester, const Key('queue_field_alert'), '10');
        await enterInField(tester, const Key('queue_field_grace'), '10');
        await enterInField(tester, const Key('queue_field_capacity'), '500');
        await tapKey(tester, const Key('queue_editor_review_button'));

        expect(find.byKey(const Key('queue_review_view')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_review_starts_closed')),
          findsOneWidget,
        );
        expect(
          find.text(const PaperPassFormat('en').identifier('D-001')),
          findsOneWidget,
        );

        await tapKey(tester, const Key('queue_confirm_submit'));
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
        expect(find.text('Dental'), findsOneWidget);
        expect(find.text('3 of 5 active'), findsOneWidget);
        expect(
          find.byKey(const Key('queue_directory_created_banner')),
          findsOneWidget,
        );
      },
    );

    testWidgets('maps server invalid_input error to the named field', (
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
        initialLocation: AppRoutes.adminQueueNew,
        organizationRepositoryFor: (ref) => _InterceptingOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          onCreateQueue: (_) async => throw const ApiFailure(
            errorCode: 'invalid_input',
            params: {'field': 'graceTimerMinutes'},
          ),
        ),
      );

      await enterInField(tester, const Key('queue_field_name_en'), 'Billing');
      await tapKey(tester, const Key('queue_editor_review_button'));
      await tapKey(tester, const Key('queue_confirm_submit'));

      expect(find.byKey(const Key('queue_editor_form')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('queue_field_grace')),
          matching: find.text('Enter a whole number from 1 to 10.'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('graceTimerMinutes'), findsNothing);
    });

    testWidgets(
      'unconfirmed create retries with the same requestId; editing input starts a new requestId',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final seenRequestIds = <String>[];
        var failNext = true;
        var nextId = 1;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final platform = tester.binding.platformDispatcher;
        platform.localesTestValue = const [Locale('en')];
        platform.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 884);
        addTearDown(platform.clearLocalesTestValue);
        addTearDown(platform.clearAccessibilityFeaturesTestValue);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              clockProvider.overrideWithValue(FixedClock(now)),
              preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
              connectivitySourceProvider.overrideWithValue(connectivity),
              fakeBackendProvider.overrideWithValue(backend),
              authRepositoryProvider.overrideWithValue(auth),
              requestIdGeneratorProvider.overrideWithValue(
                _SequenceRequestIds(() => nextId++),
              ),
              organizationRepositoryProvider.overrideWith(
                (ref) => _InterceptingOrganizationRepository(
                  FakeOrganizationRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                  onCreateQueue: (req) async {
                    seenRequestIds.add(req.requestId);
                    if (failNext) {
                      failNext = false;
                      throw const ApiFailure(errorCode: 'service_unavailable');
                    }
                    return null;
                  },
                ),
              ),
            ],
            child: const DawrApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tapKey(tester, const Key('admin_overview_add_queue'));
        await enterInField(
          tester,
          const Key('queue_field_name_en'),
          'Pharmacy',
        );
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tapKey(tester, const Key('queue_confirm_submit'));

        expect(find.byKey(const Key('queue_create_uncertain')), findsOneWidget);
        expect(seenRequestIds.length, 1);

        // Retry reuses the exact same requestId.
        await tapKey(tester, const Key('queue_try_again'));
        expect(seenRequestIds.length, 2);
        expect(seenRequestIds[1], seenRequestIds[0]);
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
        expect(find.text('3 of 5 active'), findsOneWidget);

        // Starting another create and changing input before retry rotates ID.
        failNext = true;
        await tapKey(tester, const Key('queue_directory_add'));
        await enterInField(tester, const Key('queue_field_name_en'), 'Optics');
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tapKey(tester, const Key('queue_confirm_submit'));
        final thirdId = seenRequestIds[2];
        expect(thirdId, isNot(seenRequestIds[0]));

        await tapKey(tester, const Key('queue_review_back_to_edit'));
        await enterInField(tester, const Key('queue_field_name_en'), 'Optical');
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tapKey(tester, const Key('queue_confirm_submit'));
        expect(seenRequestIds[3], isNot(thirdId));
      },
    );

    testWidgets(
      'losing the last slot (queue_cap_reached) says nothing changed and shows the live directory',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final adminCaller = makeAdminCaller(FakeBackend.primaryAdminUid, now);
        // Pre-fill 4 active Queues so the UI thinks 1 slot remains.
        backend.createQueue(
          adminCaller,
          requestId: '00000000-0000-4000-8000-000000000020',
          orgId: FakeBackend.primaryOrgId,
          nameEn: 'Extra One',
          prefix: 'C',
        );
        backend.createQueue(
          adminCaller,
          requestId: '00000000-0000-4000-8000-000000000021',
          orgId: FakeBackend.primaryOrgId,
          nameEn: 'Extra Two',
          prefix: 'D',
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueNew,
        );

        await enterInField(tester, const Key('queue_field_name_en'), 'Dental');
        await enterInField(tester, const Key('queue_field_prefix'), 'E');
        await tapKey(tester, const Key('queue_editor_review_button'));

        // Another device takes the 5th slot right before submission.
        backend.createQueue(
          adminCaller,
          requestId: '00000000-0000-4000-8000-000000000022',
          orgId: FakeBackend.primaryOrgId,
          nameEn: 'Imaging',
          prefix: 'M',
        );
        await tapKey(tester, const Key('queue_confirm_submit'));

        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_directory_limit_race')),
          findsOneWidget,
        );
        expect(find.textContaining('Nothing changed'), findsOneWidget);
        expect(find.text('5 of 5 active'), findsOneWidget);
        expect(find.text('Imaging'), findsOneWidget);
        expect(find.text('Dental'), findsNothing);
      },
    );
  });

  group(
    'Edit Queue rules, locking, capacity, offline, and unconfirmed check',
    () {
      testWidgets(
        'edit review shows only changed fields, warns when not Closed, allows capacity below counted tickets, and locks prefix',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          // Seed 12 counted tickets in primaryQueueId (which is Open).
          for (var i = 0; i < 12; i++) {
            backend.joinQueue('cust_$i', 'Visitor $i', FakeBackend.primaryCode);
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
            initialLocation: AppRoutes.adminQueueEdit(
              FakeBackend.primaryQueueId,
            ),
          );

          // Prefix is locked because Queue is Open.
          expect(
            find.byKey(const Key('queue_prefix_locked_note')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<TextField>(
                  find.descendant(
                    of: find.byKey(const Key('queue_field_prefix')),
                    matching: find.byType(TextField),
                  ),
                )
                .readOnly,
            isTrue,
          );

          // Nothing changed -> Review button disabled.
          expect(
            tester
                .widget<DawrPrimaryButton>(
                  find.byKey(const Key('queue_editor_review_button')),
                )
                .onPressed,
            isNull,
          );

          // Current session count shown (12).
          expect(
            find.byKey(const Key('queue_capacity_session_count')),
            findsOneWidget,
          );
          expect(find.textContaining('12 non-canceled'), findsOneWidget);

          // Lower capacity from 100 to 10 (< 12 counted tickets) and change grace to 4.
          await enterInField(tester, const Key('queue_field_capacity'), '10');
          await enterInField(tester, const Key('queue_field_grace'), '4');
          expect(
            find.byKey(const Key('queue_capacity_below_warning')),
            findsOneWidget,
          );

          await tapKey(tester, const Key('queue_editor_review_button'));
          expect(find.byKey(const Key('queue_review_view')), findsOneWidget);
          expect(
            find.byKey(const Key('queue_review_live_impact')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('queue_review_capacity_warning')),
            findsOneWidget,
          );
          // Only changed fields appear in review.
          expect(
            find.byKey(const Key('queue_review_change_graceTimerMinutes')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('queue_review_change_capacityCap')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('queue_review_change_prefix')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('queue_review_change_defaultServiceMinutes')),
            findsNothing,
          );

          await tapKey(tester, const Key('queue_confirm_submit'));
          expect(
            find.byKey(const Key('queue_directory_screen')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('queue_directory_saved_banner')),
            findsOneWidget,
          );
        },
      );

      testWidgets('prefix is editable when Closed and hides live-impact note', (
        tester,
      ) async {
        final backend = FakeBackend(clock: FixedClock(now));
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
        );

        expect(find.byKey(const Key('queue_prefix_locked_note')), findsNothing);
        await enterInField(tester, const Key('queue_field_prefix'), 'Z');
        // Clear English name while keeping Arabic name, and clear capacityCap to Unlimited.
        await enterInField(tester, const Key('queue_field_name_en'), '');
        await tapKey(tester, const Key('queue_capacity_unlimited'));
        await tapKey(tester, const Key('queue_editor_review_button'));

        expect(find.byKey(const Key('queue_review_live_impact')), findsNothing);
        expect(
          find.byKey(const Key('queue_review_change_prefix')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('queue_review_change_nameEn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('queue_review_change_capacityCap')),
          findsOneWidget,
        );

        await tapKey(tester, const Key('queue_confirm_submit'));
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
      });

      testWidgets(
        'prefix_locked_while_open server error maps to prefix field and shows nothing changed notice',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          backend.setQueueStatus(
            FakeBackend.primaryQueueId,
            QueueStatus.closed,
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
            initialLocation: AppRoutes.adminQueueEdit(
              FakeBackend.primaryQueueId,
            ),
          );

          await enterInField(tester, const Key('queue_field_prefix'), 'Z');
          await enterInField(
            tester,
            const Key('queue_field_name_en'),
            'Updated Name',
          );
          await tapKey(tester, const Key('queue_editor_review_button'));

          // Another device opens the Queue right before save.
          backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.open);
          await tapKey(tester, const Key('queue_confirm_submit'));

          expect(find.byKey(const Key('queue_editor_form')), findsOneWidget);
          expect(find.byKey(const Key('queue_editor_status')), findsOneWidget);
          expect(find.textContaining('Nothing was changed'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const Key('queue_field_prefix')),
              matching: find.text(
                'Close the queue before changing its prefix.',
              ),
            ),
            findsOneWidget,
          );
          // Prefix reverted to live locked value so Admin can still save name.
          expect(readFieldText(tester, const Key('queue_field_prefix')), 'A');
          await tapKey(tester, const Key('queue_editor_review_button'));
          expect(find.byKey(const Key('queue_review_view')), findsOneWidget);
          await tapKey(tester, const Key('queue_confirm_submit'));
          expect(
            find.byKey(const Key('queue_directory_screen')),
            findsOneWidget,
          );
          expect(find.text('Updated Name'), findsOneWidget);
        },
      );

      testWidgets(
        'deleting Organization while on Queue editor routes to onboarding',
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
            initialLocation: AppRoutes.adminQueueEdit(
              FakeBackend.primaryQueueId,
            ),
          );
          expect(find.byKey(const Key('queue_edit_screen')), findsOneWidget);

          backend.setQueueStatus(
            FakeBackend.primaryQueueId,
            QueueStatus.closed,
          );
          backend.setQueueStatus(
            FakeBackend.secondaryQueueId,
            QueueStatus.closed,
          );
          backend.deleteOrganization(
            makeAdminCaller(FakeBackend.primaryAdminUid, now),
            orgId: FakeBackend.primaryOrgId,
            confirmPhrase: 'DELETE',
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('queue_edit_screen')), findsNothing);
          expect(
            find.byKey(const Key('dawr_provider_onboarding')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'unconfirmed edit offers Check saved rules first and handles both not-landed and landed',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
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
            initialLocation: AppRoutes.adminQueueEdit(
              FakeBackend.primaryQueueId,
            ),
            organizationRepositoryFor: (ref) {
              final inner = FakeOrganizationRepository(
                backend: ref.watch(fakeBackendProvider),
                caller: ref.watch(providerCallerProvider)!,
              );
              return _InterceptingOrganizationRepository(
                inner,
                onUpdateQueue: (args) async {
                  if (commitBeforeThrow) {
                    await inner.updateQueueConfig(
                      orgId: args.orgId,
                      queueId: args.queueId,
                      graceTimerMinutes: args.graceTimerMinutes,
                    );
                  }
                  throw const ApiFailure(errorCode: 'service_unavailable');
                },
              );
            },
          );

          await enterInField(tester, const Key('queue_field_grace'), '6');
          await tapKey(tester, const Key('queue_editor_review_button'));
          await tapKey(tester, const Key('queue_confirm_submit'));

          // Shows uncertain warning and Check saved rules (never blind retry).
          expect(find.byKey(const Key('queue_edit_uncertain')), findsOneWidget);
          expect(
            find.byKey(const Key('queue_check_saved_rules')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('queue_try_again')), findsNothing);

          // Case 1: change had NOT landed on server.
          await tapKey(tester, const Key('queue_check_saved_rules'));
          expect(find.textContaining('haven’t been saved yet'), findsOneWidget);

          // Case 2: next save commits then drops reply -> check detects it landed.
          commitBeforeThrow = true;
          await tapKey(tester, const Key('queue_confirm_submit'));
          expect(find.byKey(const Key('queue_edit_uncertain')), findsOneWidget);
          await tapKey(tester, const Key('queue_check_saved_rules'));
          expect(
            find.byKey(const Key('queue_directory_screen')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('queue_directory_saved_banner')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'offline makes saved rules read-only while preserving typed edits',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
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
            connectivity: connectivity,
            authRepository: auth,
            initialLocation: AppRoutes.adminQueueEdit(
              FakeBackend.primaryQueueId,
            ),
          );

          await enterInField(
            tester,
            const Key('queue_field_name_en'),
            'Draft Name',
          );
          connectivity.online = false;
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('queue_editor_offline_banner')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<TextField>(
                  find.descendant(
                    of: find.byKey(const Key('queue_field_name_en')),
                    matching: find.byType(TextField),
                  ),
                )
                .readOnly,
            isTrue,
          );
          expect(
            readFieldText(tester, const Key('queue_field_name_en')),
            'Draft Name',
          );
          expect(
            tester
                .widget<DawrPrimaryButton>(
                  find.byKey(const Key('queue_editor_review_button')),
                )
                .onPressed,
            isNull,
          );

          // Reconnecting restores editability with typed text intact.
          connectivity.online = true;
          await tester.pumpAndSettle();
          expect(
            readFieldText(tester, const Key('queue_field_name_en')),
            'Draft Name',
          );
          expect(
            tester
                .widget<DawrPrimaryButton>(
                  find.byKey(const Key('queue_editor_review_button')),
                )
                .onPressed,
            isNotNull,
          );
        },
      );
    },
  );

  group('Role guards and unavailable states', () {
    testWidgets('Staff and Customer deep links redirect home', (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
      for (final route in [
        AppRoutes.adminQueues,
        AppRoutes.adminQueueNew,
        AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
      ]) {
        expect(
          resolveRoleRedirect(
            session: SessionStaff(makeUser('s1'), makeStaffProfile()),
            location: route,
          ),
          AppRoutes.staffDesk,
        );
        expect(
          resolveRoleRedirect(
            session: SessionCustomer(makeUser('c1'), makeCustomerProfile()),
            location: route,
          ),
          AppRoutes.customerHome,
        );
        expect(
          resolveRoleRedirect(
            session: SessionAdmin(
              makeUser(FakeBackend.primaryAdminUid),
              makeAdminProfile(),
            ),
            location: route,
          ),
          isNull,
        );
      }

      // Live redirect check via app router for Staff.
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.demoStaffUid),
        initialProfile: makeStaffProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminQueueNew,
      );
      expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
      expect(find.byKey(const Key('queue_new_screen')), findsNothing);
    });

    for (final (label, queueId, forbidden) in [
      ('unknown', 'que_unknown', 'que_unknown'),
      ('archived', FakeBackend.archivedQueueId, 'Legacy Desk'),
      ('other org', 'que_clinic', 'Reception'),
    ]) {
      testWidgets('$label edit route shows generic unavailable state', (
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
          initialLocation: AppRoutes.adminQueueEdit(queueId),
        );
        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );
        expect(find.textContaining(forbidden), findsNothing);
        expect(find.textContaining(queueId), findsNothing);
      });
    }
  });

  group('AI PR Review regression tests (Round 1)', () {
    testWidgets(
      'AIR-143-001: Queue opening while editing prefix reverts prefix and lets other edits save',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
        );

        await enterInField(tester, const Key('queue_field_prefix'), 'Z');
        await enterInField(
          tester,
          const Key('queue_field_name_en'),
          'Renamed Before Open',
        );

        // Queue opens on another device before Review is tapped.
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.open);
        await tester.pumpAndSettle();

        expect(readFieldText(tester, const Key('queue_field_prefix')), 'A');
        expect(find.byKey(const Key('queue_editor_status')), findsOneWidget);
        await tapKey(tester, const Key('queue_editor_review_button'));
        expect(find.byKey(const Key('queue_review_view')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_review_change_prefix')),
          findsNothing,
        );
        await tapKey(tester, const Key('queue_confirm_submit'));
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
        expect(find.text('Renamed Before Open'), findsOneWidget);
      },
    );

    testWidgets(
      'AIR-143-002: concurrent edit to untouched rule is preserved when saving unrelated edit',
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
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
        );

        // Another device changes graceTimerMinutes from 3 to 6.
        backend.updateQueueConfig(
          makeAdminCaller(FakeBackend.primaryAdminUid, now),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          graceTimerMinutes: 6,
        );
        await tester.pumpAndSettle();

        // Admin edits only the English name.
        await enterInField(
          tester,
          const Key('queue_field_name_en'),
          'Certificates Desk',
        );
        await tapKey(tester, const Key('queue_editor_review_button'));
        expect(find.byKey(const Key('queue_review_view')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_review_change_graceTimerMinutes')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('queue_review_change_nameEn')),
          findsOneWidget,
        );

        await tapKey(tester, const Key('queue_confirm_submit'));
        final updated =
            (await backend
                    .watchOrganizationAndQueues(
                      makeAdminCaller(FakeBackend.primaryAdminUid, now),
                      FakeBackend.primaryOrgId,
                    )
                    .first)
                .queues
                .firstWhere((q) => q.queueId == FakeBackend.primaryQueueId);
        expect(updated.nameEn, 'Certificates Desk');
        expect(updated.graceTimerMinutes, 6);
      },
    );

    testWidgets(
      'AIR-143-003: system Back on review returns to form and is blocked while saving',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final createGate = Completer<void>();
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueNew,
          organizationRepositoryFor: (ref) =>
              _InterceptingOrganizationRepository(
                FakeOrganizationRepository(
                  backend: ref.watch(fakeBackendProvider),
                  caller: ref.watch(providerCallerProvider)!,
                ),
                onCreateQueue: (_) async {
                  await createGate.future;
                  return null;
                },
              ),
        );

        await enterInField(tester, const Key('queue_field_name_en'), 'Optics');
        await tapKey(tester, const Key('queue_editor_review_button'));
        expect(find.byKey(const Key('queue_review_view')), findsOneWidget);

        // System Back from review returns to form keeping typed text.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue_editor_form')), findsOneWidget);
        expect(
          readFieldText(tester, const Key('queue_field_name_en')),
          'Optics',
        );

        // System Back while saving is blocked until the request completes.
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tester.ensureVisible(
          find.byKey(const Key('queue_confirm_submit')),
        );
        await tester.tap(find.byKey(const Key('queue_confirm_submit')));
        await tester.pump();
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byKey(const Key('queue_review_view')), findsOneWidget);

        createGate.complete();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
      },
    );

    testWidgets(
      'AIR-143-004: Back and system Back from edit return to Queue directory',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(tester, backend: backend, authRepository: auth);

        await tapKey(tester, const Key('admin_overview_manage_queues'));
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);

        await tapKey(
          tester,
          const Key('directory_queue_row_${FakeBackend.primaryQueueId}'),
        );
        expect(find.byKey(const Key('queue_edit_screen')), findsOneWidget);

        await tapKey(tester, const Key('queue_editor_back'));
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);

        await tapKey(
          tester,
          const Key('directory_queue_row_${FakeBackend.primaryQueueId}'),
        );
        expect(find.byKey(const Key('queue_edit_screen')), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
      },
    );

    testWidgets(
      'AIR-143-005: cross-script name changes isolate before and after names with FSI/PDI',
      (tester) async {
        for (final (locale, fieldKey, oldName, newName, arrow) in [
          (
            'en',
            const Key('queue_field_name_ar'),
            'شباك الشهادات',
            'مكتب الشهادات',
            '→',
          ),
          (
            'ar',
            const Key('queue_field_name_en'),
            'Certificates Window',
            'Certificates Desk',
            '←',
          ),
        ]) {
          final backend = FakeBackend(clock: FixedClock(now));
          final auth = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: makeUser(FakeBackend.primaryAdminUid),
            initialProfile: makeAdminProfile(language: locale),
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(locale)],
            backend: backend,
            authRepository: auth,
            initialLocation: AppRoutes.adminQueueEdit(
              FakeBackend.primaryQueueId,
            ),
          );

          await enterInField(tester, fieldKey, newName);
          await tapKey(tester, const Key('queue_editor_review_button'));
          expect(
            find.text('\u2068$oldName\u2069 $arrow \u2068$newName\u2069'),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      'AIR-143-006: failed Check saved rules keeps review and failure message visible',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        var failWatchAfterFirst = false;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingOrganizationRepository(
              inner,
              onUpdateQueue: (_) async =>
                  throw const ApiFailure(errorCode: 'service_unavailable'),
              onWatch: (orgId, includeArchived) {
                if (failWatchAfterFirst) {
                  return Stream.error(
                    const ApiFailure(errorCode: 'service_unavailable'),
                  );
                }
                return inner.watchOrganizationAndQueues(
                  orgId,
                  includeArchived: includeArchived,
                );
              },
            );
          },
        );

        await enterInField(tester, const Key('queue_field_grace'), '6');
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tapKey(tester, const Key('queue_confirm_submit'));
        expect(find.byKey(const Key('queue_edit_uncertain')), findsOneWidget);

        failWatchAfterFirst = true;
        await tapKey(tester, const Key('queue_check_saved_rules'));

        expect(find.byKey(const Key('queue_review_view')), findsOneWidget);
        expect(find.byKey(const Key('queue_editor_error')), findsNothing);
        expect(
          find.text(
            lookupAppLocalizations(const Locale('en'))
                .queueCheckSavedRulesFailed,
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AIR-143-007: prefix_locked_while_open exposes exactly one live region',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
        );

        await enterInField(tester, const Key('queue_field_prefix'), 'Z');
        await tapKey(tester, const Key('queue_editor_review_button'));

        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.open);
        await tapKey(tester, const Key('queue_confirm_submit'));

        final liveRegions = find.semantics
            .byPredicate((node) => node.flagsCollection.isLiveRegion)
            .evaluate()
            .toList();
        expect(liveRegions.length, 1);
      },
    );

    testWidgets(
      'AIR-143-004: header Back from Add queue respects directory vs Overview origin',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(tester, backend: backend, authRepository: auth);

        // From directory -> Back returns to directory.
        await tapKey(tester, const Key('admin_overview_manage_queues'));
        await tapKey(tester, const Key('queue_directory_add'));
        expect(find.byKey(const Key('queue_new_screen')), findsOneWidget);
        await tapKey(tester, const Key('queue_editor_back'));
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);

        // From Overview -> Back returns to Overview.
        await tapKey(tester, const Key('queue_directory_back'));
        await tapKey(tester, const Key('admin_overview_add_queue'));
        expect(find.byKey(const Key('queue_new_screen')), findsOneWidget);
        await tapKey(tester, const Key('queue_editor_back'));
        expect(find.byKey(const Key('admin_overview_screen')), findsOneWidget);
      },
    );

    testWidgets(
      'AIR-143-007: live prefix lock while prefix field has focus announces exactly once',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.closed);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
        );

        final prefixInput = find.descendant(
          of: find.byKey(const Key('queue_field_prefix')),
          matching: find.byType(TextField),
        );
        await tester.ensureVisible(prefixInput);
        await tester.tap(prefixInput);
        await tester.enterText(prefixInput, 'Z');
        await tester.pumpAndSettle();

        // Queue opens while the prefix field still holds focus.
        backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.open);
        await tester.pumpAndSettle();

        expect(readFieldText(tester, const Key('queue_field_prefix')), 'A');
        final liveRegions = find.semantics
            .byPredicate((node) => node.flagsCollection.isLiveRegion)
            .evaluate()
            .toList();
        expect(liveRegions.length, 1);
      },
    );

    testWidgets(
      'AIR-143-008: Check saved rules ignores cached snapshots and times out cleanly',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        var mode = 'normal';
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueEdit(FakeBackend.primaryQueueId),
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingOrganizationRepository(
              inner,
              onUpdateQueue: (args) async {
                if (mode == 'cached_then_server') {
                  // Commit server-side, then drop reply.
                  await inner.updateQueueConfig(
                    orgId: args.orgId,
                    queueId: args.queueId,
                    graceTimerMinutes: args.graceTimerMinutes,
                  );
                }
                throw const ApiFailure(errorCode: 'service_unavailable');
              },
              onWatch: (orgId, includeArchived) {
                if (mode == 'cached_then_server') {
                  return Stream.multi((controller) {
                    // Emit stale cached snapshot with grace = 3 first.
                    final staleOrg = backend
                        .watchOrganizationAndQueues(
                          makeAdminCaller(FakeBackend.primaryAdminUid, now),
                          orgId,
                        )
                        .first;
                    unawaited(
                      staleOrg.then((serverData) {
                        final staleQueues = [
                          for (final q in serverData.queues)
                            if (q.queueId == FakeBackend.primaryQueueId)
                              QueueConfig(
                                queueId: q.queueId,
                                orgId: q.orgId,
                                nameAr: q.nameAr,
                                nameEn: q.nameEn,
                                prefix: q.prefix,
                                fallbackCode: q.fallbackCode,
                                qrUrl: q.qrUrl,
                                status: q.status,
                                archived: q.archived,
                                defaultServiceMinutes: q.defaultServiceMinutes,
                                alertThreshold: q.alertThreshold,
                                graceTimerMinutes: 3, // stale cached value
                                capacityCap: q.capacityCap,
                                effectiveAvgServiceMinutes:
                                    q.effectiveAvgServiceMinutes,
                                currentSessionId: q.currentSessionId,
                                createdAt: q.createdAt,
                                updatedAt: q.updatedAt,
                              )
                            else
                              q,
                        ];
                        controller.add(
                          LiveSnapshot(
                            OrganizationAndQueues(
                              organization: serverData.organization,
                              queues: staleQueues,
                            ),
                            isFromCache: true,
                            serverAttempted: false,
                          ),
                        );
                        controller.add(LiveSnapshot.server(serverData));
                        unawaited(controller.close());
                      }),
                    );
                  });
                }
                if (mode == 'stall') {
                  return StreamController<LiveSnapshot<OrganizationAndQueues>>()
                      .stream;
                }
                return inner.watchOrganizationAndQueues(
                  orgId,
                  includeArchived: includeArchived,
                );
              },
            );
          },
        );

        // Case 1: stalled check times out cleanly and keeps review visible.
        await enterInField(tester, const Key('queue_field_grace'), '6');
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tapKey(tester, const Key('queue_confirm_submit'));
        expect(find.byKey(const Key('queue_edit_uncertain')), findsOneWidget);

        mode = 'stall';
        await tester.ensureVisible(
          find.byKey(const Key('queue_check_saved_rules')),
        );
        await tester.tap(find.byKey(const Key('queue_check_saved_rules')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('queue_review_view')), findsOneWidget);
        expect(
          find.text(
            lookupAppLocalizations(const Locale('en'))
                .queueCheckSavedRulesFailed,
          ),
          findsOneWidget,
        );

        // Case 2: cached stale snapshot is skipped in favor of server snapshot.
        mode = 'cached_then_server';
        backend.updateQueueConfig(
          makeAdminCaller(FakeBackend.primaryAdminUid, now),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          graceTimerMinutes: 6,
        );
        await tapKey(tester, const Key('queue_check_saved_rules'));
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_directory_saved_banner')),
          findsOneWidget,
        );
      },
    );
  });
}

CallerIdentity makeAdminCaller(String uid, DateTime now) => CallerIdentity(
  uid: uid,
  role: CallerRole.serviceProvider,
  displayName: 'Admin',
  emailVerified: true,
  lastAuthAt: now,
);

final class _SequenceRequestIds implements RequestIdGenerator {
  _SequenceRequestIds(this._next);

  final int Function() _next;

  @override
  String next() =>
      '00000000-0000-4000-8000-${_next().toString().padLeft(12, '0')}';
}

typedef _CreateArgs = ({
  String requestId,
  String orgId,
  String? nameAr,
  String? nameEn,
  String? prefix,
  int? defaultServiceMinutes,
  int? alertThreshold,
  int? graceTimerMinutes,
  int? capacityCap,
});

typedef _UpdateArgs = ({
  String orgId,
  String queueId,
  FieldPatch<String?> nameAr,
  FieldPatch<String?> nameEn,
  String? prefix,
  int? defaultServiceMinutes,
  int? alertThreshold,
  int? graceTimerMinutes,
  FieldPatch<int?> capacityCap,
});

final class _InterceptingOrganizationRepository
    implements OrganizationRepository {
  _InterceptingOrganizationRepository(
    this._inner, {
    this.onCreateQueue,
    this.onUpdateQueue,
    this.onWatch,
  });

  final OrganizationRepository _inner;
  final Future<QueueConfig?> Function(_CreateArgs args)? onCreateQueue;
  final Future<QueueConfig?> Function(_UpdateArgs args)? onUpdateQueue;
  final Stream<LiveSnapshot<OrganizationAndQueues>> Function(
    String orgId,
    bool includeArchived,
  )?
  onWatch;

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
  }) async {
    final override = await onCreateQueue?.call((
      requestId: requestId,
      orgId: orgId,
      nameAr: nameAr,
      nameEn: nameEn,
      prefix: prefix,
      defaultServiceMinutes: defaultServiceMinutes,
      alertThreshold: alertThreshold,
      graceTimerMinutes: graceTimerMinutes,
      capacityCap: capacityCap,
    ));
    if (override != null) return override;
    return _inner.createQueue(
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
  }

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
  }) async {
    final override = await onUpdateQueue?.call((
      orgId: orgId,
      queueId: queueId,
      nameAr: nameAr,
      nameEn: nameEn,
      prefix: prefix,
      defaultServiceMinutes: defaultServiceMinutes,
      alertThreshold: alertThreshold,
      graceTimerMinutes: graceTimerMinutes,
      capacityCap: capacityCap,
    ));
    if (override != null) return override;
    return _inner.updateQueueConfig(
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
  }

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
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => _inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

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
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => _inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      _inner.redeemStaffInvite(inviteCode);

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
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => _inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => _inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => _inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) =>
      onWatch?.call(orgId, includeArchived) ??
      _inner.watchOrganizationAndQueues(
        orgId,
        includeArchived: includeArchived,
      );

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      _inner.watchOrganizationTeam(orgId);
}
