/// Immutable account role assigned once during API-01 registration (R-01).
enum AccountRole {
  customer('customer'),
  serviceProvider('service_provider');

  const AccountRole(this.wireValue);

  final String wireValue;

  static AccountRole? fromWireValue(String? value) {
    for (final role in AccountRole.values) {
      if (role.wireValue == value) return role;
    }
    return null;
  }
}

/// Live Organization membership sub-role (AD-05, API.md UserAccount).
enum MemberRole {
  admin('admin'),
  staff('staff');

  const MemberRole(this.wireValue);

  final String wireValue;

  static MemberRole? fromWireValue(String? value) {
    for (final role in MemberRole.values) {
      if (role.wireValue == value) return role;
    }
    return null;
  }
}

/// How one Google sign-in attempt ended (EXT-01).
///
/// These are results the app sees on the device, not API.md error codes, so
/// they are not `ApiFailure`s. SPEC-4.1 maps the Google SDK onto them.
enum GoogleSignInOutcome {
  signedIn,

  /// The person closed the Google sheet.
  canceled,

  /// The person did not grant the permission Google asked for.
  declined,
  failed,
}

/// Authenticated identity snapshot from the Auth provider (EXT-01).
final class AuthUser {
  const AuthUser({
    required this.uid,
    required this.lastAuthAt,
    this.email,
    this.emailVerified = false,
    this.displayName,
    this.hasPasswordProvider = false,
  });

  final String uid;
  final String? email;
  final bool emailVerified;
  final String? displayName;
  final DateTime lastAuthAt;
  final bool hasPasswordProvider;

  /// Only a password account can hold an unproven address (SC-01); Google
  /// proves its own.
  bool get needsEmailVerification => hasPasswordProvider && !emailVerified;

  AuthUser copyWith({
    String? email,
    bool? emailVerified,
    String? displayName,
    DateTime? lastAuthAt,
    bool? hasPasswordProvider,
  }) => AuthUser(
    uid: uid,
    email: email ?? this.email,
    emailVerified: emailVerified ?? this.emailVerified,
    displayName: displayName ?? this.displayName,
    lastAuthAt: lastAuthAt ?? this.lastAuthAt,
    hasPasswordProvider: hasPasswordProvider ?? this.hasPasswordProvider,
  );
}

/// Domain representation of the API.md `UserAccount` shared object (API-22).
final class UserAccount {
  UserAccount({
    required this.uid,
    required this.role,
    required this.displayName,
    required this.language,
    required this.orgId,
    required this.memberRole,
    required List<String> assignedQueueIds,
    required this.hasFcmToken,
    required this.createdAt,
    required this.updatedAt,
  }) : assignedQueueIds = List.unmodifiable(assignedQueueIds);

  final String uid;
  final AccountRole role;
  final String displayName;
  final String language;
  final String? orgId;
  final MemberRole? memberRole;
  final List<String> assignedQueueIds;
  final bool hasFcmToken;
  final DateTime createdAt;
  final DateTime updatedAt;

  UserAccount copyWith({
    String? displayName,
    String? language,
    Object? orgId = _unset,
    Object? memberRole = _unset,
    List<String>? assignedQueueIds,
    bool? hasFcmToken,
    DateTime? updatedAt,
  }) => UserAccount(
    uid: uid,
    role: role,
    displayName: displayName ?? this.displayName,
    language: language ?? this.language,
    orgId: identical(orgId, _unset) ? this.orgId : orgId as String?,
    memberRole: identical(memberRole, _unset)
        ? this.memberRole
        : memberRole as MemberRole?,
    assignedQueueIds: assignedQueueIds ?? this.assignedQueueIds,
    hasFcmToken: hasFcmToken ?? this.hasFcmToken,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  static const _unset = Object();
}

/// Response payload of API-01 `registerUser`.
final class RegisterUserResult {
  const RegisterUserResult({
    required this.user,
    required this.requiresTokenRefresh,
  });

  final UserAccount user;
  final bool requiresTokenRefresh;
}

/// Response payload of API-03 `deleteAccount`.
final class DeleteAccountResult {
  DeleteAccountResult({
    required this.deleted,
    required List<String> canceledTicketIds,
  }) : canceledTicketIds = List.unmodifiable(canceledTicketIds);

  final bool deleted;
  final List<String> canceledTicketIds;
}

/// Distinguishes an omitted optional field from an explicit `null` clear on
/// partial-update Callables such as API-02 `updateUserProfile`.
sealed class ProfileFieldUpdate<T> {
  const ProfileFieldUpdate();
}

final class ProfileFieldUnchanged<T> extends ProfileFieldUpdate<T> {
  const ProfileFieldUnchanged();
}

final class ProfileFieldSet<T> extends ProfileFieldUpdate<T> {
  const ProfileFieldSet(this.value);

  final T value;
}

/// Contract constants shared between fakes and future Firebase adapters.
abstract final class AuthContractLimits {
  static const int minPasswordLength = 8;
  static const int minDisplayNameLength = 2;
  static const int maxDisplayNameLength = 50;
  static const int maxReauthAgeSeconds = 300;
  static const String deleteConfirmPhrase = 'DELETE';
}

/// Deleting an account erases its personal data within this long (R-02).
const accountErasureWindow = Duration(hours: 24);
