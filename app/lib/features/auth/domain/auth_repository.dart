import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';

/// Replaceable authentication and account lifecycle boundary (EXT-01, API-01,
/// API-02, API-03, API-22).
///
/// SPEC-3.1 runs against `FakeAuthRepository`; SPEC-4.1 plugs in Firebase Auth
/// and Callable Cloud Functions behind this same interface.
abstract interface class AuthRepository {
  AuthUser? get currentUser;

  /// Emits the current [AuthUser] (or `null`) immediately and on every auth
  /// state transition.
  Stream<AuthUser?> watchAuthState();

  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  });

  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  });

  /// Reports how the attempt ended instead of throwing. Every outcome except
  /// [GoogleSignInOutcome.signedIn], which sets [currentUser], leaves no
  /// session.
  Future<GoogleSignInOutcome> signInWithGoogle();

  /// Completes the same way whether or not [email] has an account, and an
  /// implementation must not surface the difference.
  Future<void> sendPasswordResetEmail(String email);

  /// Sends the signed-in account a verification link (SC-01). Throws
  /// `unauthenticated` when signed out and `invalid_input` when the account has
  /// no email.
  Future<void> sendEmailVerification();

  /// Reads the signed-in user again, so a verification finished elsewhere is
  /// noticed, and reports it through [currentUser] and [watchAuthState].
  ///
  /// The implementation also refreshes the ID token, so later API-04 and
  /// API-09 calls carry the verified claim. This is not a re-authentication:
  /// [AuthUser.lastAuthAt] stays.
  ///
  /// Throws `unauthenticated` when signed out or when the account no longer
  /// exists, and `reauth_required` when only the sign-in has ended, as after a
  /// password reset elsewhere. The account may still exist then. Keep the two
  /// apart: an unconfirmed deletion takes the first to mean it went through.
  Future<AuthUser> refreshCurrentUser();

  Future<void> reauthenticateWithPassword({required String password});

  Future<void> reauthenticateWithGoogle();

  Future<void> signOut();

  /// API-01 `registerUser`: writes the immutable role claim and profile.
  ///
  /// When the response has `requiresTokenRefresh`, the implementation refreshes
  /// the ID token before this completes, so every later call already carries
  /// the role claim (SC-02). Callers don't refresh it themselves.
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  });

  /// API-02 `updateUserProfile`: partial update; explicit `ProfileFieldSet(null)`
  /// clears `fcmToken`, while omitted fields stay unchanged.
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  });

  /// API-03 `deleteAccount`: requires recent re-authentication and `"DELETE"`.
  /// The session has ended once this completes.
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase});

  /// API-22 `watchUserProfile`: streams the signed-in caller's own profile.
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid);
}
