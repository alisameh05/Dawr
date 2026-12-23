import 'dart:async';

import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/features/auth/auth.dart';

typedef RegisterUserCall = ({
  AccountRole role,
  String displayName,
  String language,
});

/// Wraps a [FakeAuthRepository], records what it was asked to do, and holds or
/// fails chosen calls. A gate holds a call until the test completes it.
final class FlakyAuthRepository implements AuthRepository {
  FlakyAuthRepository(this.inner);

  final FakeAuthRepository inner;

  final signUpEmails = <String>[];
  final signInEmails = <String>[];
  final registrations = <RegisterUserCall>[];
  int signOuts = 0;

  /// Errors thrown, one per call, before the call is applied.
  final signUpErrors = <Object>[];
  final signInErrors = <Object>[];
  final registerErrors = <Object>[];
  final signOutErrors = <Object>[];

  /// Errors thrown, one per API-01 call, after it was applied, as when a reply
  /// never arrives.
  final lostRegisterResponses = <Object>[];

  /// Errors that end a profile read, one per subscription.
  final profileErrors = <Object>[];

  Completer<void>? signUpGate;
  Completer<void>? signInGate;
  Completer<void>? registerGate;

  /// Holds every profile snapshot, as on a slow network.
  Completer<void>? profileGate;

  /// Serves profile reads from the device cache, as before the server answers.
  bool profileFromCache = false;
  bool profileServerAttempted = false;

  @override
  AuthUser? get currentUser => inner.currentUser;

  @override
  Stream<AuthUser?> watchAuthState() => inner.watchAuthState();

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    signUpEmails.add(email);
    await signUpGate?.future;
    if (signUpErrors.isNotEmpty) throw signUpErrors.removeAt(0);
    return inner.signUpWithEmail(email: email, password: password);
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    signInEmails.add(email);
    await signInGate?.future;
    if (signInErrors.isNotEmpty) throw signInErrors.removeAt(0);
    return inner.signInWithEmail(email: email, password: password);
  }

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) async {
    registrations.add((
      role: role,
      displayName: displayName,
      language: language,
    ));
    await registerGate?.future;
    if (registerErrors.isNotEmpty) throw registerErrors.removeAt(0);
    final result = await inner.registerUser(
      role: role,
      displayName: displayName,
      language: language,
      fcmToken: fcmToken,
    );
    if (lostRegisterResponses.isNotEmpty) {
      throw lostRegisterResponses.removeAt(0);
    }
    return result;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    if (signOutErrors.isNotEmpty) throw signOutErrors.removeAt(0);
    await inner.signOut();
  }

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) {
    if (profileErrors.isNotEmpty) {
      return Stream.error(profileErrors.removeAt(0));
    }
    return inner.watchUserProfile(uid).asyncMap((snapshot) async {
      await profileGate?.future;
      return profileFromCache
          ? LiveSnapshot(
              snapshot.data,
              isFromCache: true,
              serverAttempted: profileServerAttempted,
            )
          : snapshot;
    });
  }

  @override
  Future<AuthUser> signInWithGoogle() => inner.signInWithGoogle();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      inner.sendPasswordResetEmail(email);

  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      inner.reauthenticateWithPassword(password: password);

  @override
  Future<void> reauthenticateWithGoogle() => inner.reauthenticateWithGoogle();

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => inner.updateUserProfile(
    displayName: displayName,
    language: language,
    fcmToken: fcmToken,
  );

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      inner.deleteAccount(confirmPhrase: confirmPhrase);
}
