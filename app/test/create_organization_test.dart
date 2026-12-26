import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;
import 'support/flaky_organization_repository.dart';

/// Auth wrapper that lets a test pause membership updates or override
/// subsequent server reads so lost-reply and stale-profile recovery scenarios
/// can be driven end-to-end on the Create Organization screen.
final class _PausedMembershipAuth implements AuthRepository {
  _PausedMembershipAuth(this._inner);

  final FakeAuthRepository _inner;
  bool holdProfile = false;
  int profileReadCalls = 0;
  Stream<LiveSnapshot<UserAccount?>> Function(String uid)? onNextRead;
  StreamController<LiveSnapshot<UserAccount?>>? _held;
  UserAccount? _latestProfile;

  void releaseProfile() {
    holdProfile = false;
    final held = _held;
    final profile = _latestProfile;
    if (held != null && !held.isClosed && profile != null) {
      held.add(LiveSnapshot.server(profile));
    }
  }

  void pushProfile(UserAccount profile) {
    _latestProfile = profile;
    _inner.updateMembership(
      profile.uid,
      orgId: profile.orgId,
      memberRole: profile.memberRole,
      assignedQueueIds: profile.assignedQueueIds,
    );
    final held = _held;
    if (held != null && !held.isClosed) {
      held.add(LiveSnapshot.server(profile));
    }
  }

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) {
    profileReadCalls++;
    final override = onNextRead;
    if (override != null && profileReadCalls > 1) {
      return override(uid);
    }
    return Stream.multi((controller) {
      _held = controller;
      final sub = _inner.watchUserProfile(uid).listen((snapshot) {
        _latestProfile = snapshot.data;
        if (!holdProfile || snapshot.data?.orgId == null) {
          controller.add(snapshot);
        }
      }, onError: controller.addError);
      controller.onCancel = sub.cancel;
    });
  }

  @override
  AuthUser? get currentUser => _inner.currentUser;
  @override
  Stream<AuthUser?> watchAuthState() => _inner.watchAuthState();
  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) => _inner.signUpWithEmail(email: email, password: password);
  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => _inner.signInWithEmail(email: email, password: password);
  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => _inner.signInWithGoogle();
  @override
  Future<void> sendPasswordResetEmail(String email) =>
      _inner.sendPasswordResetEmail(email);
  @override
  Future<void> sendEmailVerification() => _inner.sendEmailVerification();
  @override
  Future<AuthUser> refreshCurrentUser() => _inner.refreshCurrentUser();
  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      _inner.reauthenticateWithPassword(password: password);
  @override
  Future<void> reauthenticateWithGoogle() => _inner.reauthenticateWithGoogle();
  @override
  Future<void> signOut() => _inner.signOut();
  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) => _inner.registerUser(
    role: role,
    displayName: displayName,
    language: language,
    fcmToken: fcmToken,
  );
  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => _inner.updateUserProfile(
    displayName: displayName,
    language: language,
    fcmToken: fcmToken,
  );
  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      _inner.deleteAccount(confirmPhrase: confirmPhrase);
}

void main() {
  final now = DateTime.utc(2026, 12, 26, 12);
  const providerUid = 'prov_new_1';

  AuthUser providerUser({String uid = providerUid, bool verified = true}) =>
      AuthUser(
        uid: uid,
        email: '$uid@example.com',
        emailVerified: verified,
        lastAuthAt: now,
      );

  UserAccount providerProfile({
    String uid = providerUid,
    String language = 'en',
    String? orgId,
    MemberRole? memberRole,
    List<String> assignedQueueIds = const [],
  }) => UserAccount(
    uid: uid,
    role: AccountRole.serviceProvider,
    displayName: 'Tariq Provider',
    language: language,
    orgId: orgId,
    memberRole: memberRole,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  Future<void> enterName(
    WidgetTester tester,
    Key fieldKey,
    String value,
  ) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(fieldKey),
        matching: find.byType(TextField),
      ),
      value,
    );
    await tester.pumpAndSettle();
  }

  Future<void> selectCategory(
    WidgetTester tester,
    OrganizationCategory category,
  ) async {
    final field = find.byKey(const Key('create_org_category'));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    final option = find.byKey(Key('org_category_option_${category.wireValue}'));
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create_org_category_done')));
    await tester.pumpAndSettle();
  }

  Future<void> tapSubmit(WidgetTester tester) async {
    final button = find.byKey(const Key('create_org_submit'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
  }

  group('Create Organization and setup checklist', () {
    testWidgets(
      'validates names, character counts, and category next to each field',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('create_organization_screen')),
          findsOneWidget,
        );
        expect(find.text('0/80'), findsNWidgets(2));

        // Submit empty -> primary name + category errors next to their fields.
        await tapSubmit(tester);
        await tester.pumpAndSettle();
        expect(find.text('Enter an Arabic or English name.'), findsOneWidget);
        expect(find.text('Category is required.'), findsOneWidget);
        expect(hooks.createRequestIds, isEmpty);

        // One-character name shows live 1/80 counter and length error.
        await enterName(tester, const Key('create_org_name_en'), 'A');
        expect(find.text('1/80'), findsOneWidget);
        await enterName(tester, const Key('create_org_name_ar'), 'م' * 81);
        expect(find.text('81/80'), findsOneWidget);
        await tapSubmit(tester);
        await tester.pumpAndSettle();
        expect(
          find.text('Enter 2–80 characters or clear this field.'),
          findsNWidgets(2),
        );
        expect(find.text('Category is required.'), findsOneWidget);
        expect(hooks.createRequestIds, isEmpty);

        // Clear Arabic, fix English, pick category -> valid!
        await enterName(tester, const Key('create_org_name_ar'), '');
        await enterName(tester, const Key('create_org_name_en'), 'Nile Clinic');
        expect(find.text('11/80'), findsOneWidget);
        await selectCategory(tester, OrganizationCategory.clinic);
        expect(find.text('Category is required.'), findsNothing);
      },
    );

    testWidgets(
      'creates Organization, lands on setup checklist, and shows normal Queue list after first Queue',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(),
        );
        await pumpDawrApp(tester, backend: backend, authRepository: auth);

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        await enterName(tester, const Key('create_org_name_en'), 'Nile Clinic');
        await enterName(tester, const Key('create_org_name_ar'), 'عيادة النيل');
        await selectCategory(tester, OrganizationCategory.clinic);

        await tapSubmit(tester);
        await tester.pumpAndSettle();

        // Live profile moved Admin to Overview with the setup checklist.
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
        expect(find.byKey(const Key('admin_overview_empty')), findsOneWidget);
        expect(find.byKey(const Key('setup_checklist')), findsOneWidget);
        expect(find.text('You are now admin'), findsOneWidget);
        expect(find.text('Finish setting up Nile Clinic'), findsOneWidget);
        expect(find.text('Create venue'), findsOneWidget);
        expect(find.text('Create your first queue'), findsOneWidget);
        expect(find.text('QR and join code'), findsOneWidget);
        expect(find.text('Bilingual poster'), findsOneWidget);
        expect(find.text('Invite staff'), findsOneWidget);

        // Only one action button in the setup checklist (no Manage queues).
        expect(
          find.byKey(const Key('admin_overview_manage_queues')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('setup_checklist')),
            matching: find.byType(FilledButton),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('setup_checklist')),
            matching: find.byType(TextButton),
          ),
          findsNothing,
        );

        // First Queue button opens Queue editor.
        final firstQueueButton = find.byKey(
          const Key('admin_overview_add_queue'),
        );
        await tester.ensureVisible(firstQueueButton);
        await tester.pumpAndSettle();
        await tester.tap(firstQueueButton);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue_new_screen')), findsOneWidget);

        // Create the first Queue.
        await tester.enterText(
          find.descendant(
            of: find.byKey(const Key('queue_field_name_en')),
            matching: find.byType(TextField),
          ),
          'General Clinic',
        );
        await tester.pumpAndSettle();
        final reviewButton = find.text('Review queue');
        await tester.ensureVisible(reviewButton);
        await tester.pumpAndSettle();
        await tester.tap(reviewButton);
        await tester.pumpAndSettle();
        final confirmButton = find.text('Create queue');
        await tester.ensureVisible(confirmButton);
        await tester.pumpAndSettle();
        await tester.tap(confirmButton);
        await tester.pumpAndSettle();

        // First Queue creation opens its QR and join code screen (#125).
        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);

        // Return through the directory to Overview -> normal Queue list is shown.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('admin_overview_empty')), findsNothing);
        expect(find.byKey(const Key('setup_checklist')), findsNothing);
        expect(find.text('General Clinic'), findsOneWidget);
        expect(
          find.byKey(const Key('admin_overview_manage_queues')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'locks Create while working and prevents double-tap duplicate calls',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        final completer = Completer<Organization>();
        hooks.onCreateOrganization = ({
          required requestId,
          nameAr,
          nameEn,
          required category,
        }) => completer.future;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        await enterName(tester, const Key('create_org_name_en'), 'Nile Clinic');
        await selectCategory(tester, OrganizationCategory.clinic);

        await tapSubmit(tester);
        await tester.pump();
        expect(find.text('Creating…'), findsOneWidget);
        final submitButton = tester.widget<FilledButton>(
          find.descendant(
            of: find.byKey(const Key('create_org_submit')),
            matching: find.byType(FilledButton),
          ),
        );
        expect(submitButton.onPressed, isNull);
        final backButton = tester.widget<BackButton>(
          find.byKey(const Key('create_org_back')),
        );
        expect(backButton.onPressed, isNull);

        // Tap again while locked -> still only one request.
        await tester.tap(
          find.byKey(const Key('create_org_submit')),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(hooks.createRequestIds, hasLength(1));

        // Finish with the real backend call to leave cleanly.
        final created = backend.createOrganization(
          CallerIdentity(
            uid: providerUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Provider',
            emailVerified: true,
            lastAuthAt: now,
          ),
          requestId: hooks.createRequestIds.single,
          nameEn: 'Nile Clinic',
          category: OrganizationCategory.clinic,
        );
        completer.complete(created);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
      },
    );

    testWidgets(
      'lost reply: Try again reuses same requestId and returns original Organization',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final innerAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(),
        );
        final auth = _PausedMembershipAuth(innerAuth)..holdProfile = true;
        final hooks = FlakyOrganizationHooks();
        Organization? committedOrg;
        Organization? replayedOrg;
        var calls = 0;
        late OrganizationRepository realRepo;

        hooks.onCreateOrganization =
            ({required requestId, nameAr, nameEn, required category}) async {
              calls++;
              final result = await realRepo.createOrganization(
                requestId: requestId,
                nameAr: nameAr,
                nameEn: nameEn,
                category: category,
              );
              if (calls == 1) {
                committedOrg = result;
                // Simulate the reply getting lost after commit.
                throw const ApiFailure(errorCode: 'service_unavailable');
              }
              replayedOrg = result;
              return result;
            };

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          organizationRepositoryFor: (ref) {
            realRepo = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return FlakyOrganizationRepository(realRepo, hooks);
          },
        );

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        await enterName(
          tester,
          const Key('create_org_name_en'),
          'Lost Reply Lab',
        );
        await selectCategory(tester, OrganizationCategory.serviceCenter);

        await tapSubmit(tester);
        await tester.pumpAndSettle();

        expect(committedOrg, isNotNull);
        expect(
          find.byKey(const Key('create_org_unconfirmed_status')),
          findsOneWidget,
        );
        expect(find.text('Try again'), findsOneWidget);
        expect(find.text('Lost Reply Lab'), findsOneWidget);

        // Retry with "Try again" -> reuses the exact same requestId and gets
        // back the original Organization.
        await tapSubmit(tester);
        await tester.pumpAndSettle();

        expect(hooks.createRequestIds, hasLength(2));
        expect(hooks.createRequestIds[1], hooks.createRequestIds[0]);
        expect(replayedOrg, isNotNull);
        expect(replayedOrg!.orgId, committedOrg!.orgId);

        // Live profile arrives -> Admin lands on Overview for the original org.
        // Push the mirrored membership (real backend emits this via API-22).
        auth.pushProfile(
          providerProfile(
            orgId: replayedOrg!.orgId,
            memberRole: MemberRole.admin,
          ),
        );
        auth.releaseProfile();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
        expect(find.text('Finish setting up Lost Reply Lab'), findsOneWidget);
      },
    );

    testWidgets('changing input or leaving the form starts a new requestId', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final hooks = FlakyOrganizationHooks();
      hooks.onCreateOrganization =
          ({required requestId, nameAr, nameEn, required category}) async {
            throw const ApiFailure(errorCode: 'service_unavailable');
          };
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: providerUser(),
        initialProfile: providerProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );

      await tester.tap(find.byKey(const Key('provider_create_org_action')));
      await tester.pumpAndSettle();
      await enterName(tester, const Key('create_org_name_en'), 'Nile Clinic');
      await selectCategory(tester, OrganizationCategory.clinic);
      await tapSubmit(tester);
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);

      // Change name -> resets requestId and button label.
      await enterName(
        tester,
        const Key('create_org_name_en'),
        'Nile Clinic Cairo',
      );
      expect(find.text('Create organization'), findsWidgets);
      await tapSubmit(tester);
      await tester.pumpAndSettle();
      expect(hooks.createRequestIds, hasLength(2));
      expect(hooks.createRequestIds[1], isNot(hooks.createRequestIds[0]));

      // Leave form and reopen -> starts a fresh requestId.
      await tester.tap(find.byKey(const Key('create_org_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('provider_create_org_action')));
      await tester.pumpAndSettle();
      await enterName(tester, const Key('create_org_name_en'), 'Nile Clinic');
      await selectCategory(tester, OrganizationCategory.clinic);
      await tapSubmit(tester);
      await tester.pumpAndSettle();
      expect(hooks.createRequestIds, hasLength(3));
      expect(hooks.createRequestIds[2], isNot(hooks.createRequestIds[1]));
    });

    testWidgets(
      'already_in_organization: Return to workspace checks server while live profile is stale',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final innerAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(uid: FakeBackend.primaryAdminUid),
          initialProfile: providerProfile(uid: FakeBackend.primaryAdminUid),
        );
        final auth = _PausedMembershipAuth(innerAuth);
        final hooks = FlakyOrganizationHooks();
        hooks.onCreateOrganization =
            ({required requestId, nameAr, nameEn, required category}) async {
              throw const ApiFailure(errorCode: 'already_in_organization');
            };

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        await enterName(
          tester,
          const Key('create_org_name_en'),
          'Duplicate Org',
        );
        await selectCategory(tester, OrganizationCategory.other);
        await tapSubmit(tester);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('create_org_already_member')),
          findsOneWidget,
        );
        expect(find.text('Already a workspace member'), findsOneWidget);

        // Live profile stays stale (no orgId) while fresh server reads confirm
        // Admin membership — only tapping "Return to workspace" can navigate.
        final adminProfile = providerProfile(
          uid: FakeBackend.primaryAdminUid,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        );
        auth.onNextRead = (_) =>
            Stream.value(LiveSnapshot.server(adminProfile));

        final readsBeforeTap = auth.profileReadCalls;
        expect(
          find.byKey(const Key('create_org_already_member')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('dawr_admin_shell')), findsNothing);

        await tester.tap(find.byKey(const Key('create_org_return_workspace')));
        await tester.pumpAndSettle();

        expect(auth.profileReadCalls, greaterThan(readsBeforeTap));
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
      },
    );

    testWidgets(
      'already_in_organization: non-member, read failure, timeout, and mid-check offline recovery',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final innerAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(),
        );
        final auth = _PausedMembershipAuth(innerAuth);
        final hooks = FlakyOrganizationHooks();
        final enMessages = lookupAppLocalizations(const Locale('en'));
        hooks.onCreateOrganization =
            ({required requestId, nameAr, nameEn, required category}) async {
              throw const ApiFailure(errorCode: 'already_in_organization');
            };

        await pumpDawrApp(
          tester,
          backend: backend,
          connectivity: connectivity,
          authRepository: auth,
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        await enterName(
          tester,
          const Key('create_org_name_en'),
          'Kept Venue Name',
        );
        await selectCategory(tester, OrganizationCategory.clinic);
        await tapSubmit(tester);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('create_org_already_member')),
          findsOneWidget,
        );

        // 1. Read failure keeps member screen and re-enables Return button.
        auth.onNextRead = (_) =>
            Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
        await tester.tap(find.byKey(const Key('create_org_return_workspace')));
        await tester.pumpAndSettle();
        expect(
          find.text(enMessages.createOrgCheckMembershipFailed),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.descendant(
                  of: find.byKey(const Key('create_org_return_workspace')),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNotNull,
        );

        // 2. Unanswered read times out after 3 seconds and re-enables button.
        final hanging =
            StreamController<LiveSnapshot<UserAccount?>>.broadcast();
        addTearDown(hanging.close);
        auth.onNextRead = (_) => hanging.stream;
        await tester.tap(find.byKey(const Key('create_org_return_workspace')));
        await tester.pump();
        expect(
          find.text(enMessages.createOrgCheckingMembership),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(
          find.text(enMessages.createOrgCheckMembershipFailed),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.descendant(
                  of: find.byKey(const Key('create_org_return_workspace')),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNotNull,
        );

        // 3. Going offline mid-check cancels immediately (before 3s timeout).
        final hangingOffline =
            StreamController<LiveSnapshot<UserAccount?>>.broadcast();
        addTearDown(hangingOffline.close);
        auth.onNextRead = (_) => hangingOffline.stream;
        await tester.tap(find.byKey(const Key('create_org_return_workspace')));
        await tester.pump();
        connectivity.online = false;
        await tester.pumpAndSettle();
        expect(
          find.text(enMessages.createOrgCheckMembershipFailed),
          findsOneWidget,
        );
        expect(
          find.text(enMessages.createOrgMemberOfflineNote),
          findsOneWidget,
        );
        expect(find.text(enMessages.createOrgOfflineNote), findsNothing);
        expect(
          tester
              .widget<FilledButton>(
                find.descendant(
                  of: find.byKey(const Key('create_org_return_workspace')),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNull,
        );
        auth.onNextRead = (_) => Stream.multi(
          (controller) =>
              controller.add(LiveSnapshot.server(providerProfile())),
        );
        connectivity.online = true;
        await tester.pumpAndSettle();

        // 4. Confirmed non-member restores form with entries and status note.
        final returnButton = find.byKey(
          const Key('create_org_return_workspace'),
        );
        await tester.ensureVisible(returnButton);
        await tester.pumpAndSettle();
        await tester.tap(returnButton);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('create_org_already_member')),
          findsNothing,
        );
        expect(find.text('Kept Venue Name'), findsOneWidget);
        expect(find.text('Clinic'), findsOneWidget);
        expect(
          find.text(enMessages.createOrgNotMemberAfterCheck),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'maps server invalid_input field error back to its field, focuses and announces it, and handles non-string field safely',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final hooks = FlakyOrganizationHooks();
        var calls = 0;
        hooks.onCreateOrganization =
            ({required requestId, nameAr, nameEn, required category}) async {
              calls++;
              if (calls == 1) {
                throw const ApiFailure(
                  errorCode: 'invalid_input',
                  params: {'field': 'nameEn'},
                );
              }
              if (calls == 2) {
                throw const ApiFailure(
                  errorCode: 'invalid_input',
                  params: {'field': 'category'},
                );
              }
              throw const ApiFailure(
                errorCode: 'invalid_input',
                params: {'field': 123},
              );
            };
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );

        List<String> liveRegionLabels() => [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ];

        final enMessages = lookupAppLocalizations(const Locale('en'));
        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        await enterName(tester, const Key('create_org_name_en'), 'Valid Name');
        await selectCategory(tester, OrganizationCategory.clinic);

        // 1. Server rejects nameEn -> focuses English field and announces once.
        await tapSubmit(tester);
        await tester.pumpAndSettle();
        final expectedNameError = enMessages.errorInvalidInputField(
          const PaperPassFormat('en').identifier('nameEn'),
        );
        expect(find.text(expectedNameError), findsOneWidget);
        final nameField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('create_org_name_en')),
            matching: find.byType(TextField),
          ),
        );
        expect(nameField.focusNode!.hasFocus, isTrue);
        expect(liveRegionLabels(), [expectedNameError]);

        // 2. Server rejects category -> focuses category field and announces once.
        await tapSubmit(tester);
        await tester.pumpAndSettle();
        expect(
          find.text(enMessages.createOrgErrorCategoryRequired),
          findsOneWidget,
        );
        final categoryInkWell = tester.widget<InkWell>(
          find.descendant(
            of: find.byKey(const Key('create_org_category')),
            matching: find.byType(InkWell),
          ),
        );
        expect(categoryInkWell.focusNode!.hasFocus, isTrue);
        expect(liveRegionLabels(), [enMessages.createOrgErrorCategoryRequired]);

        // 3. Non-string params['field'] falls back cleanly without throwing.
        await tapSubmit(tester);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('create_org_status_banner')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'offline disables Create and preserves typed text across reconnect',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final hooks = FlakyOrganizationHooks();
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          connectivity: connectivity,
          authRepository: auth,
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        await enterName(tester, const Key('create_org_name_en'), 'Nile Clinic');
        await enterName(tester, const Key('create_org_name_ar'), 'عيادة النيل');
        await selectCategory(tester, OrganizationCategory.clinic);

        connectivity.online = false;
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('create_org_offline_note')),
          findsOneWidget,
        );
        final button = tester.widget<FilledButton>(
          find.descendant(
            of: find.byKey(const Key('create_org_submit')),
            matching: find.byType(FilledButton),
          ),
        );
        expect(button.onPressed, isNull);
        expect(find.text('Nile Clinic'), findsOneWidget);
        expect(find.text('عيادة النيل'), findsOneWidget);
        expect(find.text('Clinic'), findsOneWidget);
        expect(hooks.createRequestIds, isEmpty);

        // Reconnect -> text stays intact and button unlocks with no auto-send.
        connectivity.online = true;
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('create_org_offline_note')), findsNothing);
        expect(
          tester
              .widget<FilledButton>(
                find.descendant(
                  of: find.byKey(const Key('create_org_submit')),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNotNull,
        );
        expect(hooks.createRequestIds, isEmpty);
      },
    );

    testWidgets(
      'deep link to create Organization redirects existing members back to their home',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final adminAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(uid: FakeBackend.primaryAdminUid),
          initialProfile: providerProfile(
            uid: FakeBackend.primaryAdminUid,
            orgId: FakeBackend.primaryOrgId,
            memberRole: MemberRole.admin,
          ),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth,
          initialLocation: AppRoutes.providerCreateOrg,
        );
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
        expect(
          find.byKey(const Key('create_organization_screen')),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        final staffAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(uid: FakeBackend.demoStaffUid),
          initialProfile: providerProfile(
            uid: FakeBackend.demoStaffUid,
            orgId: FakeBackend.primaryOrgId,
            memberRole: MemberRole.staff,
            assignedQueueIds: const [FakeBackend.primaryQueueId],
          ),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: staffAuth,
          initialLocation: AppRoutes.providerCreateOrg,
        );
        expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
        expect(
          find.byKey(const Key('create_organization_screen')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Arabic locale formats character counts and setup step numbers with Arabic-Indic digits',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: providerUser(),
          initialProfile: providerProfile(language: 'ar'),
        );
        await pumpDawrApp(
          tester,
          locales: const [Locale('ar')],
          backend: backend,
          authRepository: auth,
        );
        final messages = lookupAppLocalizations(const Locale('ar'));

        await tester.tap(find.byKey(const Key('provider_create_org_action')));
        await tester.pumpAndSettle();
        expect(find.text('٠/٨٠'), findsNWidgets(2));

        await enterName(tester, const Key('create_org_name_ar'), 'عيادة النيل');
        expect(find.text('١١/٨٠'), findsOneWidget);

        await selectCategory(tester, OrganizationCategory.clinic);
        await tapSubmit(tester);
        await tester.pumpAndSettle();

        expect(find.text(messages.setupAdminBadge), findsOneWidget);
        expect(
          find.text(messages.setupVenueHeading('عيادة النيل')),
          findsOneWidget,
        );
        expect(find.text('٢'), findsOneWidget);
        expect(find.text('٣'), findsOneWidget);
        expect(find.text('٤'), findsOneWidget);
        expect(find.text('٥'), findsOneWidget);
      },
    );
  });
}
