/// Immutable account type of the signed-in caller (API.md `UserAccount.role`).
enum CallerRole { customer, serviceProvider }

/// The authenticated caller behind a fake repository.
///
/// A Firebase-backed repository derives the same facts from the verified ID
/// token; fakes receive them explicitly so role, verification and
/// re-authentication checks can be exercised (SC-01, SC-03, AD-05).
final class CallerIdentity {
  CallerIdentity({
    required this.uid,
    required this.role,
    required this.displayName,
    this.emailVerified = true,
    required DateTime lastAuthAt,
  }) : lastAuthAt = lastAuthAt.toUtc();

  final String uid;
  final CallerRole role;
  final String displayName;
  final bool emailVerified;
  final DateTime lastAuthAt;
}
