import 'package:dawr/features/auth/domain/session_state.dart';

/// Canonical route paths for the locked role-separated navigation graph.
abstract final class AppRoutes {
  static const String launch = '/launch';
  static const String welcome = '/welcome';
  static const String settings = '/settings';
  static const String roleSelection = '/onboarding/role';
  static const String providerOnboarding = '/provider/onboarding';

  static const String customerHome = '/customer/home';
  static const String customerDetail = '/customer/home/detail';
  static const String customerHistory = '/customer/history';
  static const String customerAccount = '/customer/account';

  static const String staffDesk = '/staff/desk';
  static const String staffDetail = '/staff/desk/detail';

  static const String adminOverview = '/admin/overview';
  static const String adminDetail = '/admin/overview/detail';
  static const String adminTeam = '/admin/team';
  static const String adminAnalytics = '/admin/analytics';
  static const String adminReviews = '/admin/reviews';

  static const String _customerPrefix = '/customer/';
  static const String _staffPrefix = '/staff/';
  static const String _adminPrefix = '/admin/';
}

/// Returns the home destination for [session].
String homeRouteForSession(SessionState session) => switch (session) {
  SessionLoading() => AppRoutes.launch,
  SessionSignedOut() => AppRoutes.welcome,
  SessionNeedsRole() => AppRoutes.roleSelection,
  SessionCustomer() => AppRoutes.customerHome,
  SessionProviderNeedsOrg() => AppRoutes.providerOnboarding,
  SessionStaff() => AppRoutes.staffDesk,
  SessionAdmin() => AppRoutes.adminOverview,
};

/// Enforces role isolation at the router redirect seam (SPEC-3.1.4).
///
/// Returns `null` when [location] is permitted for [session], otherwise the
/// caller's own home route. [AppRoutes.settings] is reachable from every
/// settled shell while [SessionLoading] stays on [AppRoutes.launch].
String? resolveRoleRedirect({
  required SessionState session,
  required String location,
}) {
  if (session is SessionLoading) {
    return location == AppRoutes.launch ? null : AppRoutes.launch;
  }

  if (location == AppRoutes.settings) return null;

  final home = homeRouteForSession(session);
  final allowed = switch (session) {
    SessionLoading() => false,
    SessionSignedOut() => location == AppRoutes.welcome,
    SessionNeedsRole() => location == AppRoutes.roleSelection,
    SessionCustomer() => _isKnownCustomerRoute(location),
    SessionProviderNeedsOrg() => location == AppRoutes.providerOnboarding,
    SessionStaff() => _isKnownStaffRoute(location),
    SessionAdmin() => _isKnownAdminRoute(location),
  };
  return allowed ? null : home;
}

bool _isKnownCustomerRoute(String location) =>
    location.startsWith(AppRoutes._customerPrefix) &&
    (location == AppRoutes.customerHome ||
        location == AppRoutes.customerDetail ||
        location == AppRoutes.customerHistory ||
        location == AppRoutes.customerAccount);

bool _isKnownStaffRoute(String location) =>
    location.startsWith(AppRoutes._staffPrefix) &&
    (location == AppRoutes.staffDesk || location == AppRoutes.staffDetail);

bool _isKnownAdminRoute(String location) =>
    location.startsWith(AppRoutes._adminPrefix) &&
    (location == AppRoutes.adminOverview ||
        location == AppRoutes.adminDetail ||
        location == AppRoutes.adminTeam ||
        location == AppRoutes.adminAnalytics ||
        location == AppRoutes.adminReviews);
