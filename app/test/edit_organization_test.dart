import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;
import 'support/flaky_organization_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 12);

  FakeAuthRepository adminAuth({
    String uid = FakeBackend.primaryAdminUid,
    String orgId = FakeBackend.primaryOrgId,
    String language = 'en',
  }) => FakeAuthRepository(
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

  FakeAuthRepository staffAuth({
    String uid = FakeBackend.demoStaffUid,
    String orgId = FakeBackend.primaryOrgId,
    String language = 'en',
  }) => FakeAuthRepository(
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
      displayName: 'Mona Staff',
      language: language,
      orgId: orgId,
      memberRole: MemberRole.staff,
      assignedQueueIds: const [FakeBackend.primaryQueueId],
      hasFcmToken: false,
      createdAt: now,
      updatedAt: now,
    ),
  );

  Future<void> tapKey(WidgetTester tester, Key key) async {
    final target = find.byKey(key);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> enterField(WidgetTester tester, Key key, String text) async {
    final field = find.descendant(
      of: find.byKey(key),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  bool isButtonEnabled(WidgetTester tester, Key key) {
    final button = tester.widget<FilledButton>(
      find.descendant(of: find.byKey(key), matching: find.byType(FilledButton)),
    );
    return button.onPressed != null;
  }

  Future<void> openEditVenue(WidgetTester tester) async {
    await tapKey(tester, const Key('admin_overview_edit_venue'));
    expect(find.byKey(const Key('edit_organization_screen')), findsOneWidget);
  }

  group('Edit Organization flow (R-03, API-05)', () {
    testWidgets(
      'opens from Overview, shows char counts, disables Review when unchanged',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
        );

        await openEditVenue(tester);
        // Bottom tab bar is hidden on the Edit venue detail screen.
        expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);

        final initialEn = 'Engineering Student Affairs Office';
        final initialAr = 'شؤون الطلاب - كلية الهندسة';
        expect(find.text('${initialEn.length}/80'), findsOneWidget);
        expect(find.text('${initialAr.length}/80'), findsOneWidget);
        expect(find.text(m.editOrgNoChangesNote), findsOneWidget);
        expect(isButtonEnabled(tester, const Key('edit_org_review')), isFalse);

        // Trailing whitespace alone does not count as a change.
        await enterField(
          tester,
          const Key('edit_org_name_en'),
          '  $initialEn  ',
        );
        expect(isButtonEnabled(tester, const Key('edit_org_review')), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'validates R-03 limits inline for empty both names, length 1, 81, and control chars',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        // Both empty -> error on primary (English) field.
        await enterField(tester, const Key('edit_org_name_en'), '');
        await enterField(tester, const Key('edit_org_name_ar'), '   ');
        expect(isButtonEnabled(tester, const Key('edit_org_review')), isTrue);
        await tapKey(tester, const Key('edit_org_review'));
        expect(find.text(m.createOrgErrorBothNamesEmpty), findsOneWidget);
        expect(hooks.updateCalls, isEmpty);

        // Length 1 and length 81 -> length errors next to each field.
        await enterField(tester, const Key('edit_org_name_en'), 'A');
        await enterField(tester, const Key('edit_org_name_ar'), 'س' * 81);
        await tapKey(tester, const Key('edit_org_review'));
        expect(find.text(m.createOrgErrorNameLength), findsNWidgets(2));
        expect(hooks.updateCalls, isEmpty);

        // Control char -> control char error.
        await enterField(tester, const Key('edit_org_name_en'), 'Nile\tClinic');
        await enterField(tester, const Key('edit_org_name_ar'), 'عيادة النيل');
        await tapKey(tester, const Key('edit_org_review'));
        expect(find.text(m.createOrgErrorNameControlChars), findsOneWidget);
        expect(hooks.updateCalls, isEmpty);
      },
    );

    testWidgets(
      'lists only changed fields, sends only changed fields, and propagates to Overview, desk, and Customer preview',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        await enterField(
          tester,
          const Key('edit_org_name_en'),
          'New Engineering Affairs',
        );
        await tapKey(tester, const Key('edit_org_review'));

        // Before-and-after summary lists only English name.
        expect(find.byKey(const Key('edit_org_review_view')), findsOneWidget);
        expect(find.byKey(const Key('edit_org_change_nameEn')), findsOneWidget);
        expect(find.byKey(const Key('edit_org_change_nameAr')), findsNothing);
        expect(find.byKey(const Key('edit_org_change_category')), findsNothing);
        expect(
          find.text('\u2068Engineering Student Affairs Office\u2069'),
          findsOneWidget,
        );
        expect(
          find.text('\u2068New Engineering Affairs\u2069'),
          findsOneWidget,
        );

        await tapKey(tester, const Key('edit_org_save'));

        // Only nameEn was sent; nameAr kept and category null.
        expect(hooks.updateCalls, hasLength(1));
        final call = hooks.updateCalls.single;
        expect(call.nameEn, isA<FieldSet<String?>>());
        expect(
          (call.nameEn as FieldSet<String?>).value,
          'New Engineering Affairs',
        );
        expect(call.nameAr, isA<FieldKept<String?>>());
        expect(call.category, isNull);

        // Overview reflects the updated name and notice.
        expect(find.byKey(const Key('admin_overview_screen')), findsOneWidget);
        expect(find.text('New Engineering Affairs'), findsOneWidget);
        expect(find.text(m.editOrgSavedNotice), findsOneWidget);

        // Shared desk shows the new name.
        await tapKey(
          tester,
          const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
        );
        expect(find.text('New Engineering Affairs'), findsOneWidget);

        // Customer join preview screen on the shared fake renders the new name.
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpDawrApp(
          tester,
          initialLocation: AppRoutes.customerJoinPreview(
            FakeBackend.primaryCode,
          ),
          backend: backend,
          authRepository: FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: AuthUser(
              uid: 'cust_check_1',
              email: 'cust_check_1@example.com',
              emailVerified: true,
              lastAuthAt: now,
            ),
            initialProfile: UserAccount(
              uid: 'cust_check_1',
              role: AccountRole.customer,
              displayName: 'Salma',
              language: 'en',
              orgId: null,
              memberRole: null,
              assignedQueueIds: const [],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            ),
          ),
        );
        expect(find.text('New Engineering Affairs'), findsOneWidget);
      },
    );

    testWidgets(
      'clearing one language name sends explicit null while keeping the other',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        // Clear Arabic name while English remains filled.
        await enterField(tester, const Key('edit_org_name_ar'), '');
        await tapKey(tester, const Key('edit_org_review'));

        expect(find.byKey(const Key('edit_org_change_nameAr')), findsOneWidget);
        expect(find.byKey(const Key('edit_org_change_nameEn')), findsNothing);
        expect(find.byKey(const Key('edit_org_change_category')), findsNothing);
        expect(find.text(m.editOrgNoValue), findsOneWidget);

        await tapKey(tester, const Key('edit_org_save'));

        expect(hooks.updateCalls, hasLength(1));
        final call = hooks.updateCalls.single;
        expect(call.nameAr, isA<FieldSet<String?>>());
        expect((call.nameAr as FieldSet<String?>).value, isNull);
        expect(call.nameEn, isA<FieldKept<String?>>());
        expect(call.category, isNull);

        // Customer preview shows cleared Arabic name and kept English name.
        final customerRepo = FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'cust_check_2',
          displayLabel: () => 'Omar',
        );
        final preview = await customerRepo.lookupQueue(FakeBackend.primaryCode);
        expect(preview.orgNameAr, isNull);
        expect(preview.orgNameEn, 'Engineering Student Affairs Office');
      },
    );

    testWidgets('clearing English name in Arabic UI sends explicit null', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final hooks = FlakyOrganizationHooks();

      await pumpDawrApp(
        tester,
        locales: const [Locale('ar')],
        backend: backend,
        authRepository: adminAuth(language: 'ar'),
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );
      await openEditVenue(tester);

      await enterField(tester, const Key('edit_org_name_en'), '');
      await tapKey(tester, const Key('edit_org_review'));
      await tapKey(tester, const Key('edit_org_save'));

      expect(hooks.updateCalls, hasLength(1));
      final call = hooks.updateCalls.single;
      expect(call.nameEn, isA<FieldSet<String?>>());
      expect((call.nameEn as FieldSet<String?>).value, isNull);
      expect(call.nameAr, isA<FieldKept<String?>>());
      expect(call.category, isNull);

      expect(find.text('شؤون الطلاب - كلية الهندسة'), findsOneWidget);
    });

    testWidgets('changes category only without sending unchanged names', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final hooks = FlakyOrganizationHooks();

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: adminAuth(),
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );
      await openEditVenue(tester);

      await tapKey(tester, const Key('edit_org_category'));
      await tapKey(tester, const Key('org_category_option_clinic'));
      await tapKey(tester, const Key('create_org_category_done'));

      await tapKey(tester, const Key('edit_org_review'));
      expect(find.byKey(const Key('edit_org_change_category')), findsOneWidget);
      expect(find.byKey(const Key('edit_org_change_nameAr')), findsNothing);
      expect(find.byKey(const Key('edit_org_change_nameEn')), findsNothing);

      await tapKey(tester, const Key('edit_org_save'));

      expect(hooks.updateCalls, hasLength(1));
      final call = hooks.updateCalls.single;
      expect(call.category, OrganizationCategory.clinic);
      expect(call.nameAr, isA<FieldKept<String?>>());
      expect(call.nameEn, isA<FieldKept<String?>>());
    });

    testWidgets(
      'unconfirmed save offers live Organization check first and keeps typed text',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        hooks.onUpdateOrganization = ({
          required orgId,
          nameAr = const FieldPatch.keep(),
          nameEn = const FieldPatch.keep(),
          category,
        }) async => throw const ApiFailure(errorCode: 'service_unavailable');

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        await enterField(tester, const Key('edit_org_name_en'), 'Nile Annex');
        await tapKey(tester, const Key('edit_org_review'));
        await tapKey(tester, const Key('edit_org_save'));

        // Shows uncertain warning and live-check action; never auto-retries.
        expect(find.byKey(const Key('edit_org_uncertain')), findsOneWidget);
        expect(find.text(m.editOrgUncertainTitle), findsOneWidget);
        expect(find.byKey(const Key('edit_org_check_live')), findsOneWidget);
        expect(find.byKey(const Key('edit_org_save')), findsNothing);
        expect(hooks.updateCalls, hasLength(1));

        // Checking live org when NOT saved clears uncertain state and lets Admin save.
        await tapKey(tester, const Key('edit_org_check_live'));
        expect(hooks.updateCalls, hasLength(1));
        expect(find.text(m.editOrgCheckNotSaved), findsOneWidget);
        expect(find.byKey(const Key('edit_org_save')), findsOneWidget);

        // Going back to edit keeps typed text.
        await tapKey(tester, const Key('edit_org_back_to_edit'));
        final enField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('edit_org_name_en')),
            matching: find.byType(TextField),
          ),
        );
        expect(enField.controller?.text, 'Nile Annex');
      },
    );

    testWidgets(
      'unconfirmed save whose reply was lost finishes cleanly after live check',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();

        hooks.onUpdateOrganization =
            ({
              required orgId,
              nameAr = const FieldPatch.keep(),
              nameEn = const FieldPatch.keep(),
              category,
            }) async {
              // Mutate backend first, then simulate dropped reply.
              backend.updateOrganization(
                CallerIdentity(
                  uid: FakeBackend.primaryAdminUid,
                  role: CallerRole.serviceProvider,
                  displayName: 'Tariq Admin',
                  emailVerified: true,
                  lastAuthAt: now,
                ),
                orgId: orgId,
                nameAr: nameAr,
                nameEn: nameEn,
                category: category,
              );
              throw const ApiFailure(errorCode: 'service_unavailable');
            };

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        await enterField(tester, const Key('edit_org_name_en'), 'Applied Name');
        await tapKey(tester, const Key('edit_org_review'));
        await tapKey(tester, const Key('edit_org_save'));
        expect(find.byKey(const Key('edit_org_uncertain')), findsOneWidget);

        // Before checking, the card keeps the original Before and submitted After.
        final card = find.byKey(const Key('edit_org_change_nameEn'));
        expect(
          find.descendant(
            of: card,
            matching: find.text(
              '\u2068Engineering Student Affairs Office\u2069',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text('\u2068Applied Name\u2069'),
          ),
          findsOneWidget,
        );

        // Live check detects the edit already applied and returns to Overview.
        await tapKey(tester, const Key('edit_org_check_live'));
        expect(find.byKey(const Key('admin_overview_screen')), findsOneWidget);
        expect(find.text('Applied Name'), findsOneWidget);
        expect(hooks.updateCalls, hasLength(1));
      },
    );

    testWidgets('maps server invalid_input error back to the named field', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final hooks = FlakyOrganizationHooks();
      final m = lookupAppLocalizations(const Locale('en'));

      hooks.onUpdateOrganization =
          ({
            required orgId,
            nameAr = const FieldPatch.keep(),
            nameEn = const FieldPatch.keep(),
            category,
          }) async => throw const ApiFailure(
            errorCode: 'invalid_input',
            params: {'field': 'nameEn'},
          );

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: adminAuth(),
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );
      await openEditVenue(tester);

      await enterField(tester, const Key('edit_org_name_en'), 'Valid Name');
      await tapKey(tester, const Key('edit_org_review'));
      await tapKey(tester, const Key('edit_org_save'));

      // Returns to the form with typed text preserved and server error mapped.
      expect(find.byKey(const Key('edit_org_form')), findsOneWidget);
      const format = PaperPassFormat('en');
      expect(
        find.text(m.errorInvalidInputField(format.identifier('nameEn'))),
        findsOneWidget,
      );
    });

    testWidgets(
      'disables saving offline on both form and review steps while keeping typed text',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(
          tester,
          backend: backend,
          connectivity: connectivity,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        await enterField(tester, const Key('edit_org_name_en'), 'Offline Name');
        expect(isButtonEnabled(tester, const Key('edit_org_review')), isTrue);

        // Drop offline on form -> Review disabled, text kept.
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(find.text(m.editOrgOfflineNote), findsOneWidget);
        expect(isButtonEnabled(tester, const Key('edit_org_review')), isFalse);

        // Reconnect -> text still there, advance to review.
        connectivity.online = true;
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('edit_org_review'));
        expect(find.byKey(const Key('edit_org_review_view')), findsOneWidget);
        expect(isButtonEnabled(tester, const Key('edit_org_save')), isTrue);

        // Drop offline on review -> Save disabled, nothing sent.
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(isButtonEnabled(tester, const Key('edit_org_save')), isFalse);
        expect(hooks.updateCalls, isEmpty);
      },
    );

    testWidgets(
      'Staff deep-linking to Edit venue is redirected to Staff desk',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        await pumpDawrApp(
          tester,
          initialLocation: AppRoutes.adminOrgEdit,
          clock: FixedClock(now),
          backend: backend,
          authRepository: staffAuth(),
        );
        expect(find.byKey(const Key('staff_desk_list')), findsOneWidget);
        expect(find.byKey(const Key('edit_organization_screen')), findsNothing);
      },
    );

    testWidgets(
      'keeps concurrent edits to untouched fields when live Organization changes',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        // Admin edits only English name.
        await enterField(tester, const Key('edit_org_name_en'), 'My New EN');

        // Another device changes the Arabic name and category concurrently.
        backend.updateOrganization(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Admin',
            emailVerified: true,
            lastAuthAt: now,
          ),
          orgId: FakeBackend.primaryOrgId,
          nameAr: const FieldPatch.set('اسم عربي محدث'),
          category: OrganizationCategory.clinic,
        );
        await tester.pumpAndSettle();

        // Untouched form fields reflect the live update immediately.
        expect(find.text('Clinic'), findsOneWidget);
        expect(find.text('${'اسم عربي محدث'.length}/80'), findsOneWidget);

        await tapKey(tester, const Key('edit_org_review'));
        expect(find.byKey(const Key('edit_org_change_nameEn')), findsOneWidget);
        expect(find.byKey(const Key('edit_org_change_nameAr')), findsNothing);
        await tapKey(tester, const Key('edit_org_save'));

        // Only nameEn sent; the concurrent Arabic name stays intact.
        expect(hooks.updateCalls, hasLength(1));
        expect(hooks.updateCalls.single.nameAr, isA<FieldKept<String?>>());
        final snap = await backend
            .watchOrganizationAndQueues(
              CallerIdentity(
                uid: FakeBackend.primaryAdminUid,
                role: CallerRole.serviceProvider,
                displayName: 'Tariq Admin',
                emailVerified: true,
                lastAuthAt: now,
              ),
              FakeBackend.primaryOrgId,
            )
            .first;
        expect(snap.organization.nameAr, 'اسم عربي محدث');
        expect(snap.organization.nameEn, 'My New EN');
      },
    );

    testWidgets('locks back navigation while saving and ignores double tap', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final hooks = FlakyOrganizationHooks();
      final reply = Completer<Organization>();

      hooks.onUpdateOrganization = ({
        required orgId,
        nameAr = const FieldPatch.keep(),
        nameEn = const FieldPatch.keep(),
        category,
      }) => reply.future;

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: adminAuth(),
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );
      await openEditVenue(tester);

      await enterField(tester, const Key('edit_org_name_en'), 'Locked Name');
      await tapKey(tester, const Key('edit_org_review'));

      final save = find.byKey(const Key('edit_org_save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pump();
      await tester.tap(save, warnIfMissed: false);
      await tester.pump();

      expect(hooks.updateCalls, hasLength(1));
      final back = tester.widget<BackButton>(
        find.byKey(const Key('edit_org_back')),
      );
      expect(back.onPressed, isNull);

      final updated = backend.updateOrganization(
        CallerIdentity(
          uid: FakeBackend.primaryAdminUid,
          role: CallerRole.serviceProvider,
          displayName: 'Tariq Admin',
          emailVerified: true,
          lastAuthAt: now,
        ),
        orgId: FakeBackend.primaryOrgId,
        nameEn: const FieldPatch.set('Locked Name'),
      );
      reply.complete(updated);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin_overview_screen')), findsOneWidget);
    });

    testWidgets(
      'concurrently clearing the other language during review returns to form with error',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        // Admin clears Arabic name and enters Review (English is still set).
        await enterField(tester, const Key('edit_org_name_ar'), '');
        await tapKey(tester, const Key('edit_org_review'));
        expect(find.byKey(const Key('edit_org_review_view')), findsOneWidget);

        // Another device concurrently clears the English name.
        backend.updateOrganization(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Admin',
            emailVerified: true,
            lastAuthAt: now,
          ),
          orgId: FakeBackend.primaryOrgId,
          nameEn: const FieldPatch.set(null),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('edit_org_form')), findsOneWidget);
        expect(find.text(m.createOrgErrorBothNamesEmpty), findsOneWidget);
        expect(hooks.updateCalls, isEmpty);
      },
    );

    testWidgets(
      'only one live region is active during failed live check and announcements settle cleanly',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        hooks.onUpdateOrganization = ({
          required orgId,
          nameAr = const FieldPatch.keep(),
          nameEn = const FieldPatch.keep(),
          category,
        }) async => throw const ApiFailure(errorCode: 'service_unavailable');

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);
        await enterField(tester, const Key('edit_org_name_en'), 'Check Fail');
        await tapKey(tester, const Key('edit_org_review'));
        await tapKey(tester, const Key('edit_org_save'));

        expect(find.byKey(const Key('edit_org_uncertain')), findsOneWidget);
        // After a failed live check, only the failure message is a live region.
        hooks.failNextQueuesStream = true;
        await tapKey(tester, const Key('edit_org_check_live'));
        expect(find.text(m.editOrgCheckFailed), findsOneWidget);
        final liveLabels = [
          for (final node
              in find.semantics
                  .byPredicate((n) => n.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ];
        expect(liveLabels, [m.editOrgCheckFailed]);
      },
    );

    testWidgets(
      'already-saved message appears once and Save is disabled when live venue matches Review',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth(),
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await openEditVenue(tester);

        await enterField(tester, const Key('edit_org_name_en'), 'Synced Name');
        await tapKey(tester, const Key('edit_org_review'));
        expect(find.byKey(const Key('edit_org_review_view')), findsOneWidget);

        // Another device applies the exact same English name.
        backend.updateOrganization(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Admin',
            emailVerified: true,
            lastAuthAt: now,
          ),
          orgId: FakeBackend.primaryOrgId,
          nameEn: const FieldPatch.set('Synced Name'),
        );
        await tester.pumpAndSettle();

        expect(find.text(m.editOrgAlreadyUpToDate), findsOneWidget);
        expect(isButtonEnabled(tester, const Key('edit_org_save')), isFalse);
      },
    );

    testWidgets(
      'Venue updated notice clears when signing out and signing back in',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(clock: FixedClock(now));
        final adminUser = await auth.signUpWithEmail(
          email: 'admin_notice@example.com',
          password: 'Password1!',
        );
        auth.markEmailVerified('admin_notice@example.com');
        await auth.signInWithEmail(
          email: 'admin_notice@example.com',
          password: 'Password1!',
        );
        await auth.registerUser(
          role: AccountRole.serviceProvider,
          displayName: 'Tariq Admin',
          language: 'en',
        );
        auth.updateMembership(
          adminUser.uid,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
          assignedQueueIds: const [],
        );
        final m = lookupAppLocalizations(const Locale('en'));

        await pumpDawrApp(tester, backend: backend, authRepository: auth);
        await openEditVenue(tester);
        await enterField(tester, const Key('edit_org_name_en'), 'Updated Name');
        await tapKey(tester, const Key('edit_org_review'));
        await tapKey(tester, const Key('edit_org_save'));
        expect(
          find.byKey(const Key('admin_overview_venue_updated')),
          findsOneWidget,
        );
        expect(find.text(m.editOrgSavedNotice), findsOneWidget);

        // Sign out and sign back in as an Admin on the same device.
        await auth.signOut();
        await tester.pumpAndSettle();
        await auth.signInWithEmail(
          email: 'admin_notice@example.com',
          password: 'Password1!',
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('admin_overview_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('admin_overview_venue_updated')),
          findsNothing,
        );
      },
    );
  });
}
