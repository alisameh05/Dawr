import 'package:dawr/features/auth/auth.dart';
import 'package:flutter_test/flutter_test.dart';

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
    displayName: 'Test User',
    language: 'en',
    orgId: orgId,
    memberRole: memberRole,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  group('deriveSessionState', () {
    test('returns loading while auth or profile stream has not resolved', () {
      expect(
        deriveSessionState(
          authLoading: true,
          user: null,
          profileLoading: false,
          profile: null,
        ),
        isA<SessionLoading>(),
      );
      expect(
        deriveSessionState(
          authLoading: false,
          user: makeUser('u1'),
          profileLoading: true,
          profile: null,
        ),
        isA<SessionLoading>(),
      );
    });

    test('a failed profile read is its own state, not loading or no role', () {
      SessionState derive({
        AuthUser? user,
        bool authLoading = false,
        bool profileLoading = false,
        UserAccount? profile,
      }) => deriveSessionState(
        authLoading: authLoading,
        user: user,
        profileLoading: profileLoading,
        profileFailed: true,
        profile: profile,
      );
      final user = makeUser('u1');

      final failed = derive(user: user);
      expect(failed, isA<SessionCheckFailed>());
      expect((failed as SessionCheckFailed).user, user);
      // A denied read must not keep granting the role it showed before.
      expect(
        derive(
          user: user,
          profile: makeProfile(uid: 'u1', role: AccountRole.customer),
        ),
        isA<SessionCheckFailed>(),
      );
      // Retry shows the check again instead of the previous failure.
      expect(derive(user: user, profileLoading: true), isA<SessionLoading>());
      expect(derive(), isA<SessionSignedOut>());
      expect(derive(authLoading: true), isA<SessionLoading>());
    });

    test('derives every settled session state with a readable profile', () {
      final user = makeUser('u1');

      expect(
        deriveSessionState(
          authLoading: false,
          user: null,
          profileLoading: false,
          profile: null,
        ),
        isA<SessionSignedOut>(),
      );

      expect(
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: null,
        ),
        isA<SessionNeedsRole>(),
      );

      // Mismatched profile uid must never grant another user's role.
      expect(
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: makeProfile(
            uid: 'other',
            role: AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.admin,
          ),
        ),
        isA<SessionNeedsRole>(),
      );

      expect(
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: makeProfile(uid: 'u1', role: AccountRole.customer),
        ),
        isA<SessionCustomer>(),
      );

      expect(
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: makeProfile(uid: 'u1', role: AccountRole.serviceProvider),
        ),
        isA<SessionProviderNeedsOrg>(),
      );

      // Partial membership without memberRole stays in onboarding.
      expect(
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: makeProfile(
            uid: 'u1',
            role: AccountRole.serviceProvider,
            orgId: 'org_1',
          ),
        ),
        isA<SessionProviderNeedsOrg>(),
      );

      expect(
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: makeProfile(
            uid: 'u1',
            role: AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.staff,
            assignedQueueIds: const ['q1'],
          ),
        ),
        isA<SessionStaff>(),
      );

      expect(
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: makeProfile(
            uid: 'u1',
            role: AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.admin,
          ),
        ),
        isA<SessionAdmin>(),
      );
    });
  });

  group('email verification gate', () {
    AuthUser account({bool password = true, bool verified = false}) => AuthUser(
      uid: 'u1',
      email: 'u1@example.com',
      emailVerified: verified,
      hasPasswordProvider: password,
      lastAuthAt: now,
    );
    SessionState derive(AuthUser user, UserAccount profile) =>
        deriveSessionState(
          authLoading: false,
          user: user,
          profileLoading: false,
          profile: profile,
        );
    final provider = makeProfile(uid: 'u1', role: AccountRole.serviceProvider);

    test('holds a provider without an Organization until their password '
        'account is verified', () {
      expect(derive(account(), provider), isA<SessionProviderUnverified>());
      expect(
        derive(account(verified: true), provider),
        isA<SessionProviderNeedsOrg>(),
      );
    });

    test('never holds Customers, Google accounts, Staff or Admins', () {
      expect(
        derive(account(), makeProfile(uid: 'u1', role: AccountRole.customer)),
        isA<SessionCustomer>(),
      );
      expect(
        derive(account(password: false), provider),
        isA<SessionProviderNeedsOrg>(),
      );
      for (final (memberRole, matches) in [
        (MemberRole.staff, isA<SessionStaff>()),
        (MemberRole.admin, isA<SessionAdmin>()),
      ]) {
        expect(
          derive(
            account(),
            makeProfile(
              uid: 'u1',
              role: AccountRole.serviceProvider,
              orgId: 'org_1',
              memberRole: memberRole,
            ),
          ),
          matches,
        );
      }
    });
  });

  group('resolveRoleRedirect', () {
    final user = makeUser('u1');
    final cases = <(String, SessionState, String, List<String>)>[
      (
        'signed out',
        const SessionSignedOut(),
        AppRoutes.welcome,
        [
          AppRoutes.welcome,
          AppRoutes.roleSelection,
          AppRoutes.register,
          AppRoutes.signIn,
          AppRoutes.passwordReset,
          AppRoutes.accountDeleted,
          AppRoutes.settings,
          AppRoutes.privacy,
        ],
      ),
      (
        'account check failed',
        SessionCheckFailed(user),
        AppRoutes.sessionError,
        [AppRoutes.sessionError, AppRoutes.settings, AppRoutes.privacy],
      ),
      (
        'needs role',
        SessionNeedsRole(user),
        AppRoutes.roleSelection,
        [AppRoutes.roleSelection, AppRoutes.settings, AppRoutes.privacy],
      ),
      (
        'customer',
        SessionCustomer(
          user,
          makeProfile(uid: 'u1', role: AccountRole.customer),
        ),
        AppRoutes.customerHome,
        [
          AppRoutes.customerHome,
          AppRoutes.customerScan,
          AppRoutes.customerTicket('ticket 1/2'),
          AppRoutes.customerHistory,
          AppRoutes.customerAccount,
          AppRoutes.customerAlerts,
          AppRoutes.settings,
          AppRoutes.privacy,
          AppRoutes.deleteAccount,
        ],
      ),
      (
        'provider needs org',
        SessionProviderNeedsOrg(
          user,
          makeProfile(uid: 'u1', role: AccountRole.serviceProvider),
        ),
        AppRoutes.providerOnboarding,
        [
          AppRoutes.providerOnboarding,
          AppRoutes.providerOrgDeleted,
          AppRoutes.settings,
          AppRoutes.privacy,
          AppRoutes.deleteAccount,
        ],
      ),
      (
        'provider with an unverified email',
        SessionProviderUnverified(
          user,
          makeProfile(uid: 'u1', role: AccountRole.serviceProvider),
        ),
        AppRoutes.emailVerification,
        [
          AppRoutes.emailVerification,
          AppRoutes.providerOrgDeleted,
          AppRoutes.settings,
          AppRoutes.privacy,
          AppRoutes.deleteAccount,
        ],
      ),
      (
        'staff',
        SessionStaff(
          user,
          makeProfile(
            uid: 'u1',
            role: AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.staff,
          ),
        ),
        AppRoutes.staffDesk,
        [
          AppRoutes.staffDesk,
          AppRoutes.settings,
          AppRoutes.privacy,
          AppRoutes.deleteAccount,
        ],
      ),
      (
        'admin',
        SessionAdmin(
          user,
          makeProfile(
            uid: 'u1',
            role: AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.admin,
          ),
        ),
        AppRoutes.adminOverview,
        [
          AppRoutes.adminOverview,
          AppRoutes.adminOrgEdit,
          AppRoutes.adminOrgDelete,
          AppRoutes.adminQueues,
          AppRoutes.adminQueueNew,
          AppRoutes.adminQueueEdit('que_certificates'),
          AppRoutes.adminQueueEdit('queue 1/2'),
          AppRoutes.adminQueueCodes('que_certificates'),
          AppRoutes.adminQueueCodes('queue 1/2'),
          AppRoutes.adminQueueDesk('que_certificates'),
          AppRoutes.adminQueueDesk('queue 1/2'),
          AppRoutes.adminTeam,
          AppRoutes.adminAnalytics,
          AppRoutes.adminReviews,
          AppRoutes.settings,
          AppRoutes.privacy,
          AppRoutes.deleteAccount,
        ],
      ),
    ];

    final allRoutes = [
      AppRoutes.launch,
      AppRoutes.welcome,
      AppRoutes.roleSelection,
      AppRoutes.register,
      AppRoutes.signIn,
      AppRoutes.passwordReset,
      AppRoutes.sessionError,
      AppRoutes.providerOnboarding,
      AppRoutes.providerOrgDeleted,
      AppRoutes.emailVerification,
      AppRoutes.customerHome,
      AppRoutes.customerScan,
      AppRoutes.customerTicket('ticket 1/2'),
      '/customer/home/ticket',
      '/customer/home/ticket/',
      '/customer/home/ticket/one/more',
      '/customer/home/ticket/one/',
      AppRoutes.customerHistory,
      AppRoutes.customerAccount,
      AppRoutes.customerAlerts,
      AppRoutes.staffDesk,
      AppRoutes.adminOverview,
      AppRoutes.adminOrgEdit,
      AppRoutes.adminOrgDelete,
      AppRoutes.adminQueues,
      AppRoutes.adminQueueNew,
      AppRoutes.adminQueueEdit('que_certificates'),
      AppRoutes.adminQueueEdit('queue 1/2'),
      AppRoutes.adminQueueCodes('que_certificates'),
      AppRoutes.adminQueueCodes('queue 1/2'),
      AppRoutes.adminQueueDesk('que_certificates'),
      AppRoutes.adminQueueDesk('queue 1/2'),
      '/admin/overview/queues/',
      '/admin/overview/queues/edit',
      '/admin/overview/queues//edit',
      '/admin/overview/queues/a/b/edit',
      '/admin/overview/queues/que_certificates/edit/',
      '/admin/overview/queues/codes',
      '/admin/overview/queues//codes',
      '/admin/overview/queues/a/b/codes',
      '/admin/overview/queues/que_certificates/codes/',
      '/admin/overview/queues/desk',
      '/admin/overview/queues//desk',
      '/admin/overview/queues/a/b/desk',
      '/admin/overview/queues/que_certificates',
      '/admin/overview/queues/que_certificates/desk/',
      '/admin/overview/detail',
      '/staff/desk/detail',
      AppRoutes.adminTeam,
      AppRoutes.adminAnalytics,
      AppRoutes.adminReviews,
      AppRoutes.settings,
      AppRoutes.privacy,
      AppRoutes.deleteAccount,
      AppRoutes.accountDeleted,
      '/unknown',
      '/customer-bypass',
      '/administer',
    ];

    test('holds loading session on /launch', () {
      expect(
        resolveRoleRedirect(
          session: const SessionLoading(),
          location: AppRoutes.launch,
        ),
        isNull,
      );
      expect(
        resolveRoleRedirect(
          session: const SessionLoading(),
          location: AppRoutes.privacy,
        ),
        AppRoutes.launch,
      );
      expect(
        resolveRoleRedirect(
          session: const SessionLoading(),
          location: AppRoutes.adminOverview,
        ),
        AppRoutes.launch,
      );
    });

    for (final (name, session, home, allowed) in cases) {
      test(
        '$name allows only its own routes and redirects everything else to $home',
        () {
          for (final route in allRoutes) {
            final redirect = resolveRoleRedirect(
              session: session,
              location: route,
            );
            if (allowed.contains(route)) {
              expect(redirect, isNull, reason: '$name should allow $route');
            } else {
              expect(
                redirect,
                home,
                reason: '$name should redirect $route to $home',
              );
            }
          }
        },
      );
    }
  });
}
