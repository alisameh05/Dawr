import 'package:dawr/features/auth/domain/auth_models.dart';

/// Application session state derived exclusively from the Auth and own-profile
/// streams (API-22, AD-05, SPEC-3.1.4).
sealed class SessionState {
  const SessionState();

  /// The registered account's own profile, once there is one to read.
  UserAccount? get profile => null;
}

/// Auth state or own profile stream has not emitted yet.
final class SessionLoading extends SessionState {
  const SessionLoading();
}

/// No signed-in user.
final class SessionSignedOut extends SessionState {
  const SessionSignedOut();
}

/// Signed in via Auth, but the own-profile read failed, so whether the account
/// is registered is unknown.
final class SessionCheckFailed extends SessionState {
  const SessionCheckFailed(this.user);

  final AuthUser user;
}

/// Signed in via Auth, but no API-01 role registration profile exists yet.
final class SessionNeedsRole extends SessionState {
  const SessionNeedsRole(this.user);

  final AuthUser user;
}

/// Registered Customer account.
final class SessionCustomer extends SessionState {
  const SessionCustomer(this.user, this.profile);

  final AuthUser user;
  @override
  final UserAccount profile;
}

/// Registered Service Provider without an active Organization membership.
final class SessionProviderNeedsOrg extends SessionState {
  const SessionProviderNeedsOrg(this.user, this.profile);

  final AuthUser user;
  @override
  final UserAccount profile;
}

/// Registered Service Provider without an Organization who must verify their
/// email before creating or joining one (SC-01).
final class SessionProviderUnverified extends SessionState {
  const SessionProviderUnverified(this.user, this.profile);

  final AuthUser user;
  @override
  final UserAccount profile;
}

/// Service Provider currently assigned as Staff in an Organization.
final class SessionStaff extends SessionState {
  const SessionStaff(this.user, this.profile);

  final AuthUser user;
  @override
  final UserAccount profile;
}

/// Service Provider currently owning an Organization as Admin.
final class SessionAdmin extends SessionState {
  const SessionAdmin(this.user, this.profile);

  final AuthUser user;
  @override
  final UserAccount profile;
}

/// Derives the locked [SessionState] from the Auth and own-profile streams.
///
/// A mismatched profile `uid` is ignored safely rather than granting another
/// account's role or membership.
SessionState deriveSessionState({
  required bool authLoading,
  required AuthUser? user,
  required bool profileLoading,
  bool profileFailed = false,
  required UserAccount? profile,
}) {
  if (authLoading) return const SessionLoading();
  if (user == null) return const SessionSignedOut();
  if (profileLoading) return const SessionLoading();
  if (profileFailed) return SessionCheckFailed(user);
  if (profile == null || profile.uid != user.uid) {
    return SessionNeedsRole(user);
  }
  return switch (profile.role) {
    AccountRole.customer => SessionCustomer(user, profile),
    AccountRole.serviceProvider => switch ((
      profile.orgId,
      profile.memberRole,
    )) {
      (final String orgId, MemberRole.admin) when orgId.isNotEmpty =>
        SessionAdmin(user, profile),
      (final String orgId, MemberRole.staff) when orgId.isNotEmpty =>
        SessionStaff(user, profile),
      _ when user.needsEmailVerification => SessionProviderUnverified(
        user,
        profile,
      ),
      _ => SessionProviderNeedsOrg(user, profile),
    },
  };
}
