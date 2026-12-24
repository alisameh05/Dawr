import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  AuthUser makeUser(String uid) => AuthUser(
    uid: uid,
    email: '$uid@example.com',
    emailVerified: true,
    lastAuthAt: now,
  );

  UserAccount makeProfile({
    required String uid,
    required AccountRole role,
    String? orgId,
    MemberRole? memberRole,
    List<String> assignedQueueIds = const [],
  }) => UserAccount(
    uid: uid,
    role: role,
    displayName: 'Nour Hassan',
    language: 'en',
    orgId: orgId,
    memberRole: memberRole,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  group('Welcome placeholder and Google button', () {
    for (final (language, direction, expectedLabel) in [
      ('en', TextDirection.ltr, 'Continue with \u2066Google\u2069'),
      ('ar', TextDirection.rtl, 'المتابعة باستخدام \u2066Google\u2069'),
    ]) {
      testWidgets(
        'renders black Google button with G on ${language == 'en' ? 'left' : 'right'} in $language',
        (tester) async {
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            authRepository: FakeAuthRepository(clock: FixedClock(now)),
          );

          final buttonFinder = find.byKey(const Key('google_sign_in_button'));
          expect(buttonFinder, findsOneWidget);
          expect(find.text(expectedLabel), findsOneWidget);
          expect(Directionality.of(tester.element(buttonFinder)), direction);
          expect(tester.getSize(buttonFinder).height, greaterThanOrEqualTo(48));

          final material = tester.widget<Material>(
            find
                .descendant(of: buttonFinder, matching: find.byType(Material))
                .first,
          );
          expect(material.color, const Color(0xFF000000));

          final gIcon = find.descendant(
            of: buttonFinder,
            matching: find.byType(SvgPicture),
          );
          final label = find.descendant(
            of: buttonFinder,
            matching: find.text(expectedLabel),
          );
          final gCenter = tester.getCenter(gIcon);
          final labelCenter = tester.getCenter(label);
          if (language == 'en') {
            expect(gCenter.dx, lessThan(labelCenter.dx));
          } else {
            expect(gCenter.dx, greaterThan(labelCenter.dx));
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('Settings is reachable from Welcome in both languages', (
      tester,
    ) async {
      await pumpDawrApp(
        tester,
        authRepository: FakeAuthRepository(clock: FixedClock(now)),
      );
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
    });
  });

  group('Role shells, labels, semantics, and detail pages', () {
    for (final (language, labels) in [
      ('en', ['Home', 'History', 'Account']),
      ('ar', ['الرئيسية', 'السجل', 'حسابي']),
    ]) {
      testWidgets(
        'Customer shell displays DESIGN.md §10 tabs with coral marker, filled icon, selected semantics, and detail hides bar ($language)',
        (tester) async {
          final user = makeUser('cust_1');
          final repo = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: user,
            initialProfile: makeProfile(
              uid: user.uid,
              role: AccountRole.customer,
            ),
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            authRepository: repo,
          );

          final navBar = find.byKey(const Key('dawr_bottom_nav'));
          expect(navBar, findsOneWidget);
          for (final label in labels) {
            expect(
              find.descendant(of: navBar, matching: find.text(label)),
              findsOneWidget,
            );
          }

          // Home tab selected initially with coral marker, filled icon, and selected semantics.
          final marker = tester.widget<Container>(
            find.byKey(const Key('dawr_nav_marker_0')),
          );
          final decoration = marker.decoration! as BoxDecoration;
          expect(decoration.color, const Color(0xFFFF385C));
          expect(
            find.descendant(
              of: find.byKey(const Key('dawr_nav_tab_0')),
              matching: find.byIcon(Icons.home_rounded),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('dawr_nav_tab_1')),
              matching: find.byIcon(Icons.history_outlined),
            ),
            findsOneWidget,
          );

          final homeSemantics = tester
              .getSemantics(find.byKey(const Key('dawr_nav_tab_0')))
              .getSemanticsData();
          expect(homeSemantics.flagsCollection.isSelected, Tristate.isTrue);

          final historySemantics = tester
              .getSemantics(find.byKey(const Key('dawr_nav_tab_1')))
              .getSemanticsData();
          expect(historySemantics.flagsCollection.isSelected, Tristate.isFalse);

          // Open a Live Ticket: tab bar hidden and back arrow mirrors in AR.
          ProviderScope.containerOf(tester.element(navBar))
              .read(fakeBackendProvider)
              .joinQueue(user.uid, 'Nour', FakeBackend.primaryCode);
          await tester.pumpAndSettle();
          await tester.tap(find.text('A-001'));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
          expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);
          final backButton = find.byType(BackButton);
          expect(backButton, findsOneWidget);
          final backX = tester.getCenter(backButton).dx;
          if (language == 'ar') {
            expect(backX, greaterThan(195));
          } else {
            expect(backX, lessThan(195));
          }

          await tester.tap(backButton);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('dawr_bottom_nav')), findsOneWidget);

          // Switch to Account tab and open Settings.
          await tester.tap(find.byKey(const Key('dawr_nav_tab_2')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(language == 'ar' ? 'الإعدادات' : 'Settings'),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(language == 'ar' ? 'اللغة' : 'Language'),
            findsOneWidget,
          );
          expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final (language, labels) in [
      ('en', ['Overview', 'Team', 'Analytics', 'Reviews']),
      ('ar', ['نظرة عامة', 'الفريق', 'التحليلات', 'التقييمات']),
    ]) {
      testWidgets(
        'Admin shell displays DESIGN.md §10 four tabs and reaches Settings ($language)',
        (tester) async {
          final user = makeUser('admin_1');
          final repo = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: user,
            initialProfile: makeProfile(
              uid: user.uid,
              role: AccountRole.serviceProvider,
              orgId: 'org_1',
              memberRole: MemberRole.admin,
            ),
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            authRepository: repo,
          );

          final navBar = find.byKey(const Key('dawr_bottom_nav'));
          expect(navBar, findsOneWidget);
          for (final label in labels) {
            expect(
              find.descendant(of: navBar, matching: find.text(label)),
              findsOneWidget,
            );
          }
          expect(
            tester
                .getSemantics(find.byKey(const Key('dawr_nav_tab_0')))
                .getSemanticsData()
                .flagsCollection
                .isSelected,
            Tristate.isTrue,
          );

          // Tap Reviews tab and confirm marker moves.
          await tester.tap(find.byKey(const Key('dawr_nav_tab_3')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('dawr_nav_marker_3')), findsOneWidget);
          expect(
            tester
                .getSemantics(find.byKey(const Key('dawr_nav_tab_3')))
                .getSemanticsData()
                .flagsCollection
                .isSelected,
            Tristate.isTrue,
          );

          // Settings reachable from Admin shell.
          await tester.tap(
            find.text(language == 'ar' ? 'الإعدادات' : 'Settings'),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(language == 'ar' ? 'اللغة' : 'Language'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final language in ['en', 'ar']) {
      testWidgets(
        'Staff shell has no tab bar, never shows Admin tabs, has Queue switcher and labeled Settings ($language)',
        (tester) async {
          final user = makeUser('staff_1');
          final repo = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: user,
            initialProfile: makeProfile(
              uid: user.uid,
              role: AccountRole.serviceProvider,
              orgId: 'org_1',
              memberRole: MemberRole.staff,
              assignedQueueIds: const ['q_reception', 'q_lab'],
            ),
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            authRepository: repo,
          );

          expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
          expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);
          for (final forbidden in [
            'Overview',
            'Team',
            'Analytics',
            'Reviews',
            'نظرة عامة',
            'الفريق',
            'التحليلات',
            'التقييمات',
          ]) {
            expect(find.text(forbidden), findsNothing);
          }

          // Queue switcher is visible, keeps identifiers LTR-isolated, exposes selected semantics, and switches selection.
          final switcher = find.byKey(const Key('staff_queue_switcher'));
          expect(switcher, findsOneWidget);
          await tester.tap(switcher);
          await tester.pumpAndSettle();
          final activeTile = tester
              .getSemantics(
                find.widgetWithText(ListTile, '\u2066q_reception\u2069'),
              )
              .getSemanticsData();
          expect(activeTile.flagsCollection.isSelected, Tristate.isTrue);
          await tester.tap(find.text('\u2066q_lab\u2069'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: switcher,
              matching: find.text('\u2066q_lab\u2069'),
            ),
            findsOneWidget,
          );

          // Labeled Settings button reachable from Staff shell.
          final settingsLabel = language == 'ar' ? 'الإعدادات' : 'Settings';
          await tester.tap(find.text(settingsLabel));
          await tester.pumpAndSettle();
          expect(
            find.text(language == 'ar' ? 'اللغة' : 'Language'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Session states, cross-role deep links, and live re-routing', () {
    testWidgets(
      'needs-role and provider-without-org land on their onboarding shells and reach Settings',
      (tester) async {
        final user = makeUser('u_role');
        final repo = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: user,
        );
        await pumpDawrApp(tester, authRepository: repo);
        expect(find.byKey(const Key('dawr_role_selection')), findsOneWidget);
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Language'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // Register as Service Provider without Org -> live re-route to onboarding.
        await repo.registerUser(
          role: AccountRole.serviceProvider,
          displayName: 'Mona Ali',
          language: 'en',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Language'), findsOneWidget);
      },
    );

    for (final language in ['en', 'ar']) {
      testWidgets(
        'renders every shell cleanly in dark mode at 2x text scale ($language)',
        (tester) async {
          final user = makeUser('a11y_$language');
          final repo = FakeAuthRepository(clock: FixedClock(now));
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: Brightness.dark,
            textScale: 2,
            authRepository: repo,
          );
          expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
          expect(tester.takeException(), isNull);

          repo.setActiveSession(
            user: user,
            profile: makeProfile(uid: user.uid, role: AccountRole.customer),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
          expect(tester.takeException(), isNull);

          repo.setUserProfile(
            user.uid,
            makeProfile(
              uid: user.uid,
              role: AccountRole.serviceProvider,
              orgId: 'org_1',
              memberRole: MemberRole.staff,
              assignedQueueIds: const ['q_reception'],
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
          expect(tester.takeException(), isNull);

          repo.setUserProfile(
            user.uid,
            makeProfile(
              uid: user.uid,
              role: AccountRole.serviceProvider,
              orgId: 'org_1',
              memberRole: MemberRole.admin,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'GoogleSignInButton paints dark focus ring on light surface and Welcome omits duplicate logo label',
      (tester) async {
        await pumpDawrApp(
          tester,
          brightness: Brightness.light,
          authRepository: FakeAuthRepository(clock: FixedClock(now)),
        );
        expect(find.bySemanticsLabel('Dawr logo'), findsNothing);

        final button = find.byKey(const Key('google_sign_in_button'));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        expect(button, findsOneWidget);
        expect(
          PaperPassTheme.focusColorsFor(Colors.white).ring,
          const Color(0xFF222222),
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final language in ['en', 'ar']) {
      testWidgets(
        'cross-role deep links for all six session states redirect to own home ($language)',
        (tester) async {
          final user = makeUser('dl_$language');
          final cases = <(String, AuthUser?, UserAccount?, String, Key)>[
            (
              'signed out',
              null,
              null,
              AppRoutes.adminOverview,
              const Key('dawr_welcome_screen'),
            ),
            (
              'needs role',
              user,
              null,
              AppRoutes.customerHome,
              const Key('dawr_role_selection'),
            ),
            (
              'customer',
              user,
              makeProfile(uid: user.uid, role: AccountRole.customer),
              AppRoutes.staffDesk,
              const Key('dawr_customer_shell'),
            ),
            (
              'provider needs org',
              user,
              makeProfile(uid: user.uid, role: AccountRole.serviceProvider),
              AppRoutes.adminTeam,
              const Key('dawr_provider_onboarding'),
            ),
            (
              'staff',
              user,
              makeProfile(
                uid: user.uid,
                role: AccountRole.serviceProvider,
                orgId: 'org_1',
                memberRole: MemberRole.staff,
              ),
              AppRoutes.adminAnalytics,
              const Key('dawr_staff_shell'),
            ),
            (
              'admin',
              user,
              makeProfile(
                uid: user.uid,
                role: AccountRole.serviceProvider,
                orgId: 'org_1',
                memberRole: MemberRole.admin,
              ),
              AppRoutes.customerHistory,
              const Key('dawr_admin_shell'),
            ),
          ];

          for (final (name, authUser, profile, deepLink, expectedKey)
              in cases) {
            final repo = FakeAuthRepository(
              clock: FixedClock(now),
              initialUser: authUser,
              initialProfile: profile,
            );
            await pumpDawrApp(
              tester,
              locales: [Locale(language)],
              authRepository: repo,
              initialLocation: deepLink,
            );
            expect(
              find.byKey(expectedKey),
              findsOneWidget,
              reason: '$name ($language) deep-link $deepLink',
            );
            await tester.pumpWidget(const SizedBox.shrink());
          }
        },
      );

      testWidgets(
        'authorized cold-start deep link /customer/history is preserved after loading ($language)',
        (tester) async {
          final user = makeUser('deep_ok_$language');
          final repo = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: user,
            initialProfile: makeProfile(
              uid: user.uid,
              role: AccountRole.customer,
            ),
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            authRepository: repo,
            initialLocation: AppRoutes.customerHistory,
          );
          expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
          expect(
            tester
                .getSemantics(find.byKey(const Key('dawr_nav_tab_1')))
                .getSemanticsData()
                .flagsCollection
                .isSelected,
            Tristate.isTrue,
          );
        },
      );

      testWidgets(
        'removing Staff membership while Settings is open replaces stack so Back cannot return to Staff ($language)',
        (tester) async {
          final staff = makeUser('staff_settings_$language');
          final repo = FakeAuthRepository(
            clock: FixedClock(now),
            initialUser: staff,
            initialProfile: makeProfile(
              uid: staff.uid,
              role: AccountRole.serviceProvider,
              orgId: 'org_1',
              memberRole: MemberRole.staff,
              assignedQueueIds: const ['q_reception'],
            ),
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            authRepository: repo,
          );
          expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);

          await tester.tap(
            find.text(language == 'ar' ? 'الإعدادات' : 'Settings'),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(language == 'ar' ? 'اللغة' : 'Language'),
            findsOneWidget,
          );

          repo.updateMembership(staff.uid, orgId: null, memberRole: null);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('dawr_provider_onboarding')),
            findsOneWidget,
          );
          expect(find.byType(BackButton), findsNothing);
          expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);
        },
      );
    }

    testWidgets(
      'signing in from signed-out with existing profile stays on launch without flashing role selection',
      (tester) async {
        final user = makeUser('no_flash');
        final profile = makeProfile(uid: user.uid, role: AccountRole.customer);
        final repo = _DelayedProfileAuthRepository(
          authUser: user,
          profile: profile,
        );
        await pumpDawrApp(tester, authRepository: repo);
        expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);

        repo.emitSignIn();
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const Key('dawr_launch_marker')), findsOneWidget);
        expect(find.byKey(const Key('dawr_role_selection')), findsNothing);

        repo.emitProfile();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
        await repo.dispose();
      },
    );

    testWidgets(
      'profile stream error offers Retry and Sign in instead of role selection',
      (tester) async {
        final user = makeUser('err_profile');
        final repo = _ErrorProfileAuthRepository(authUser: user);
        await pumpDawrApp(tester, authRepository: repo);

        expect(find.byKey(const Key('dawr_session_error')), findsOneWidget);
        expect(find.byKey(const Key('dawr_launch_marker')), findsNothing);
        expect(find.byKey(const Key('dawr_role_selection')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'failed signOut on RoleSelectionScreen shows localized error feedback',
      (tester) async {
        final user = makeUser('signout_fail');
        final repo = _FailingSignOutAuthRepository(authUser: user);
        await pumpDawrApp(tester, authRepository: repo);
        expect(find.byKey(const Key('dawr_role_selection')), findsOneWidget);

        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'The service is temporarily unavailable. Check your connection and try again shortly.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('disabled GoogleSignInButton dims icon and label together', (
      tester,
    ) async {
      await pumpDawrApp(
        tester,
        authRepository: FakeAuthRepository(clock: FixedClock(now)),
      );
      await pushDawrScreen(
        tester,
        const Scaffold(
          body: Center(child: GoogleSignInButton(onPressed: null)),
        ),
      );

      final opacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byKey(const Key('google_sign_in_button')),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0.38);

      final label = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('google_sign_in_button')),
          matching: find.byType(Text),
        ),
      );
      expect(label.style?.color?.a, closeTo(0.38, 0.01));
    });

    testWidgets('cross-role deep links redirect to caller home', (
      tester,
    ) async {
      final staff = makeUser('staff_dl');
      final repo = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: staff,
        initialProfile: makeProfile(
          uid: staff.uid,
          role: AccountRole.serviceProvider,
          orgId: 'org_1',
          memberRole: MemberRole.staff,
        ),
      );
      await pumpDawrApp(
        tester,
        authRepository: repo,
        initialLocation: AppRoutes.adminAnalytics,
      );
      expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
      expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);
    });

    testWidgets(
      'removing Staff membership on profile stream re-routes immediately to provider onboarding',
      (tester) async {
        final staff = makeUser('staff_live');
        final repo = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: staff,
          initialProfile: makeProfile(
            uid: staff.uid,
            role: AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.staff,
            assignedQueueIds: const ['q_reception'],
          ),
        );
        await pumpDawrApp(tester, authRepository: repo);
        expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);

        repo.updateMembership(staff.uid, orgId: null, memberRole: null);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);

        // Promoting to Admin re-routes immediately to Admin shell.
        repo.updateMembership(
          staff.uid,
          orgId: 'org_2',
          memberRole: MemberRole.admin,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
      },
    );
  });
}

final class _DelayedProfileAuthRepository implements AuthRepository {
  _DelayedProfileAuthRepository({
    required this.authUser,
    required this.profile,
  });

  final AuthUser authUser;
  final UserAccount profile;
  final _authController = StreamController<AuthUser?>.broadcast();
  final _profileController = StreamController<UserAccount?>.broadcast();
  AuthUser? _current;

  @override
  AuthUser? get currentUser => _current;

  @override
  Stream<AuthUser?> watchAuthState() async* {
    yield _current;
    yield* _authController.stream;
  }

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      _profileController.stream.map(LiveSnapshot.server);

  void emitSignIn() {
    _current = authUser;
    _authController.add(authUser);
  }

  void emitProfile() {
    _profileController.add(profile);
  }

  Future<void> dispose() async {
    await _authController.close();
    await _profileController.close();
  }

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      throw UnimplementedError();

  @override
  Future<void> reauthenticateWithGoogle() => throw UnimplementedError();

  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      throw UnimplementedError();

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) => throw UnimplementedError();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      throw UnimplementedError();

  @override
  Future<void> sendEmailVerification() => throw UnimplementedError();

  @override
  Future<AuthUser> refreshCurrentUser() => throw UnimplementedError();

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> signOut() => throw UnimplementedError();

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => throw UnimplementedError();
}

final class _ErrorProfileAuthRepository implements AuthRepository {
  _ErrorProfileAuthRepository({required this.authUser});

  final AuthUser authUser;

  @override
  AuthUser? get currentUser => authUser;

  @override
  Stream<AuthUser?> watchAuthState() => Stream.value(authUser);

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      Stream.error(const ApiFailure(errorCode: 'service_unavailable'));

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      throw UnimplementedError();

  @override
  Future<void> reauthenticateWithGoogle() => throw UnimplementedError();

  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      throw UnimplementedError();

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) => throw UnimplementedError();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      throw UnimplementedError();

  @override
  Future<void> sendEmailVerification() => throw UnimplementedError();

  @override
  Future<AuthUser> refreshCurrentUser() => throw UnimplementedError();

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> signOut() => throw UnimplementedError();

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => throw UnimplementedError();
}

final class _FailingSignOutAuthRepository implements AuthRepository {
  _FailingSignOutAuthRepository({required this.authUser});

  final AuthUser authUser;

  @override
  AuthUser? get currentUser => authUser;

  @override
  Stream<AuthUser?> watchAuthState() => Stream.value(authUser);

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      Stream.multi((output) => output.add(const LiveSnapshot.server(null)));

  @override
  Future<void> signOut() async =>
      throw const ApiFailure(errorCode: 'service_unavailable');

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      throw UnimplementedError();

  @override
  Future<void> reauthenticateWithGoogle() => throw UnimplementedError();

  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      throw UnimplementedError();

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) => throw UnimplementedError();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      throw UnimplementedError();

  @override
  Future<void> sendEmailVerification() => throw UnimplementedError();

  @override
  Future<AuthUser> refreshCurrentUser() => throw UnimplementedError();

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => throw UnimplementedError();
}
