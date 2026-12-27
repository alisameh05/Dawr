import 'package:dawr/features/auth/domain/session_state.dart';

/// Canonical route paths for the locked role-separated navigation graph.
abstract final class AppRoutes {
  static const String launch = '/launch';
  static const String welcome = '/welcome';
  static const String settings = '/settings';
  static const String privacy = '/privacy';
  static const String deleteAccount = '/delete-account';

  /// The receipt of a deletion. The router shows it only while there is one.
  static const String accountDeleted = '/account-deleted';
  static const String roleSelection = '/onboarding/role';
  static const String register = '/register';
  static const String signIn = '/sign-in';
  static const String passwordReset = '/reset-password';
  static const String sessionError = '/session-error';
  static const String providerOnboarding = '/provider/onboarding';
  static const String providerCreateOrg = '/provider/onboarding/create';
  static const String providerJoinInvite = '/provider/onboarding/join';
  static const String providerOrgDeleted = '/provider/organization-deleted';
  static const String emailVerification = '/provider/verify-email';

  static const String customerHome = '/customer/home';
  static const String _ticketSegment = 'ticket';
  static const String customerTicketPattern = '$_ticketSegment/:ticketId';
  static const String _customerTicketPrefix = '$customerHome/$_ticketSegment/';

  /// The Live Ticket of one Ticket, by ID.
  static String customerTicket(String ticketId) =>
      '$_customerTicketPrefix${Uri.encodeComponent(ticketId)}';

  /// Code entry, with the preview of one code beneath it.
  static const String customerJoin = '$customerHome/$customerJoinPattern';
  static const String customerJoinPattern = 'join';
  static const String customerJoinPreviewPattern = ':codeOrUrl';

  /// Camera QR scanner for desk signs (R-06, R-08).
  static const String customerScan = '$customerHome/$customerScanPattern';
  static const String customerScanPattern = 'scan';

  /// The preview for a Fallback Queue Code or a desk QR URL.
  static String customerJoinPreview(String codeOrUrl, {bool fromScan = false}) {
    final base = '$customerJoin/${Uri.encodeComponent(codeOrUrl)}';
    return fromScan ? '$base?from=scan' : base;
  }

  static bool _isCustomerTicket(String location) =>
      _isOneSegmentBelow(location, _customerTicketPrefix);

  static bool _isCustomerJoin(String location) =>
      location == customerJoin ||
      _isOneSegmentBelow(location, '$customerJoin/');

  static bool _isOneSegmentBelow(String location, String prefix) {
    if (!location.startsWith(prefix)) return false;
    final segment = location.substring(prefix.length);
    return segment.isNotEmpty && !segment.contains('/');
  }

  static const String customerHistory = '/customer/history';
  static const String customerHistoryVisitPattern = ':ticketId';

  /// Visit details for one finalized Ticket in History.
  static String customerHistoryVisit(String ticketId) =>
      '$customerHistory/${Uri.encodeComponent(ticketId)}';

  static bool _isCustomerHistoryVisit(String location) =>
      _isOneSegmentBelow(location, '$customerHistory/');

  static const String customerReviewPattern = '/customer/review/:ticketId';
  static const String _customerReviewPrefix = '/customer/review/';

  /// Dedicated private Review screen for one Completed Ticket.
  static String customerReview(String ticketId, {String? from}) {
    final base = '$_customerReviewPrefix${Uri.encodeComponent(ticketId)}';
    return from == null ? base : '$base?from=$from';
  }

  static bool _isCustomerReview(String location) =>
      _isOneSegmentBelow(location, _customerReviewPrefix);

  static const String customerAccount = '/customer/account';

  /// Why alerts help, before Android asks.
  static const String customerAlerts = '/customer/alerts';

  static const String staffDesk = '/staff/desk';
  static const String staffQueuePosterPattern = ':queueId/poster';
  static const String _staffDeskPrefix = '$staffDesk/';
  static const String staffInviteReceipt = '/staff/joined';

  /// The bilingual door poster screen for one assigned Queue (Staff).
  static String staffQueuePoster(String queueId) =>
      '$_staffDeskPrefix${Uri.encodeComponent(queueId)}/poster';

  static bool _isStaffQueuePoster(String location) =>
      _isQueueDetailRoute(location, _staffDeskPrefix, '/poster');

  static const String adminOverview = '/admin/overview';
  static const String adminOrgEditPattern = 'edit';
  static const String adminOrgEdit = '$adminOverview/$adminOrgEditPattern';
  static const String adminOrgDeletePattern = 'delete';
  static const String adminOrgDelete = '$adminOverview/$adminOrgDeletePattern';
  static const String adminQueuesPattern = 'queues';
  static const String adminQueues = '$adminOverview/$adminQueuesPattern';
  static const String adminQueueNewPattern = 'new';
  static const String adminQueueNew = '$adminQueues/$adminQueueNewPattern';
  static const String adminQueueEditPattern = ':queueId/edit';
  static const String adminQueueCodesPattern = ':queueId/codes';
  static const String adminQueuePosterPattern = ':queueId/poster';
  static const String adminQueueArchivePattern = ':queueId/archive';
  static const String adminQueueArchivedPattern = ':queueId/archived';
  static const String adminQueueDeskPattern = 'queues/:queueId/desk';
  static const String _adminQueuesPrefix = '$adminOverview/queues/';

  /// The edit-rules screen for one Queue, opened from the directory.
  static String adminQueueEdit(String queueId) =>
      '$_adminQueuesPrefix${Uri.encodeComponent(queueId)}/edit';

  /// The QR and Fallback Queue Code screen for one Queue.
  static String adminQueueCodes(String queueId) =>
      '$_adminQueuesPrefix${Uri.encodeComponent(queueId)}/codes';

  /// The bilingual door poster screen for one Queue (Admin).
  static String adminQueuePoster(String queueId) =>
      '$_adminQueuesPrefix${Uri.encodeComponent(queueId)}/poster';

  /// The archive confirmation screen for one active Queue.
  static String adminQueueArchive(String queueId) =>
      '$_adminQueuesPrefix${Uri.encodeComponent(queueId)}/archive';

  /// The read-only summary screen for one archived Queue.
  static String adminQueueArchived(String queueId) =>
      '$_adminQueuesPrefix${Uri.encodeComponent(queueId)}/archived';

  /// The shared live desk for one Queue, opened from Admin Overview.
  static String adminQueueDesk(String queueId) =>
      '$_adminQueuesPrefix${Uri.encodeComponent(queueId)}/desk';

  static bool _isAdminQueueEdit(String location) =>
      _isQueueDetailRoute(location, _adminQueuesPrefix, '/edit');

  static bool _isAdminQueueCodes(String location) =>
      _isQueueDetailRoute(location, _adminQueuesPrefix, '/codes');

  static bool _isAdminQueuePoster(String location) =>
      _isQueueDetailRoute(location, _adminQueuesPrefix, '/poster');

  static bool _isAdminQueueArchive(String location) =>
      _isQueueDetailRoute(location, _adminQueuesPrefix, '/archive');

  static bool _isAdminQueueArchived(String location) =>
      _isQueueDetailRoute(location, _adminQueuesPrefix, '/archived');

  static bool _isAdminQueueDesk(String location) =>
      _isQueueDetailRoute(location, _adminQueuesPrefix, '/desk');

  /// Matches `<prefix><single-non-empty-segment><suffix>` so future Queue
  /// detail routes (edit, codes, poster, etc.) share one strict rule.
  static bool _isQueueDetailRoute(
    String location,
    String prefix,
    String suffix,
  ) {
    if (location.length <= prefix.length + suffix.length ||
        !location.startsWith(prefix) ||
        !location.endsWith(suffix)) {
      return false;
    }
    final segment = location.substring(
      prefix.length,
      location.length - suffix.length,
    );
    return segment.isNotEmpty && !segment.contains('/');
  }

  static const String adminTeam = '/admin/team';
  static const String adminTeamInvitePattern = 'invite';
  static const String adminTeamInvite = '$adminTeam/$adminTeamInvitePattern';
  static const String adminAnalytics = '/admin/analytics';
  static const String adminReviews = '/admin/reviews';

  static const Set<String> _signedOutRoutes = {
    welcome,
    roleSelection,
    register,
    signIn,
    passwordReset,
    accountDeleted,
  };
  static const Set<String> _customerRoutes = {
    customerHome,
    customerScan,
    customerHistory,
    customerAccount,
    customerAlerts,
  };
  static const Set<String> _staffRoutes = {staffDesk, staffInviteReceipt};
  static const Set<String> _adminRoutes = {
    adminOverview,
    adminOrgEdit,
    adminOrgDelete,
    adminQueues,
    adminQueueNew,
    adminTeam,
    adminTeamInvite,
    adminAnalytics,
    adminReviews,
  };
}

/// Returns the home destination for [session].
String homeRouteForSession(SessionState session) => switch (session) {
  SessionLoading() => AppRoutes.launch,
  SessionSignedOut() => AppRoutes.welcome,
  SessionCheckFailed() => AppRoutes.sessionError,
  SessionNeedsRole() => AppRoutes.roleSelection,
  SessionCustomer() => AppRoutes.customerHome,
  SessionProviderNeedsOrg() => AppRoutes.providerOnboarding,
  SessionProviderUnverified() => AppRoutes.emailVerification,
  SessionStaff() => AppRoutes.staffDesk,
  SessionAdmin() => AppRoutes.adminOverview,
};

/// Enforces role isolation at the router redirect seam (SPEC-3.1.4).
///
/// Returns `null` when [location] is permitted for [session], otherwise the
/// caller's own home route. [AppRoutes.settings] and [AppRoutes.privacy] are
/// reachable from every settled shell while [SessionLoading] stays on
/// [AppRoutes.launch]. [AppRoutes.deleteAccount] needs a registered account.
String? resolveRoleRedirect({
  required SessionState session,
  required String location,
}) {
  if (session is SessionLoading) {
    return location == AppRoutes.launch ? null : AppRoutes.launch;
  }

  if (location == AppRoutes.settings || location == AppRoutes.privacy) {
    return null;
  }

  if (location == AppRoutes.deleteAccount && session.profile != null) {
    return null;
  }

  final home = homeRouteForSession(session);
  return switch (session) {
    SessionSignedOut() when AppRoutes._signedOutRoutes.contains(location) =>
      null,
    SessionCheckFailed() when location == AppRoutes.sessionError => null,
    SessionNeedsRole() when location == AppRoutes.roleSelection => null,
    SessionCustomer()
        when AppRoutes._customerRoutes.contains(location) ||
            AppRoutes._isCustomerTicket(location) ||
            AppRoutes._isCustomerJoin(location) ||
            AppRoutes._isCustomerHistoryVisit(location) ||
            AppRoutes._isCustomerReview(location) =>
      null,
    SessionProviderNeedsOrg()
        when location == AppRoutes.providerOnboarding ||
            location == AppRoutes.providerCreateOrg ||
            location == AppRoutes.providerJoinInvite ||
            location == AppRoutes.providerOrgDeleted =>
      null,
    SessionProviderUnverified()
        when location == AppRoutes.emailVerification ||
            location == AppRoutes.providerOrgDeleted =>
      null,
    SessionStaff()
        when AppRoutes._staffRoutes.contains(location) ||
            AppRoutes._isStaffQueuePoster(location) =>
      null,
    SessionAdmin()
        when AppRoutes._adminRoutes.contains(location) ||
            AppRoutes._isAdminQueueEdit(location) ||
            AppRoutes._isAdminQueueCodes(location) ||
            AppRoutes._isAdminQueuePoster(location) ||
            AppRoutes._isAdminQueueArchive(location) ||
            AppRoutes._isAdminQueueArchived(location) ||
            AppRoutes._isAdminQueueDesk(location) =>
      null,
    _ => home,
  };
}
