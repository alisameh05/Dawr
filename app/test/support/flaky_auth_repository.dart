import 'dart:async';

import 'package:dawr/core/domain/device_services.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/features/auth/auth.dart';

typedef RegisterUserCall = ({
  AccountRole role,
  String displayName,
  String language,
});

typedef UpdateProfileCall = ({String? displayName, String? language});

/// Wraps a [FakeAuthRepository], records what it was asked to do, and holds or
/// fails chosen calls. A gate holds a call until the test completes it.
final class FlakyAuthRepository implements AuthRepository {
  FlakyAuthRepository(this.inner);

  final FakeAuthRepository inner;

  final signUpEmails = <String>[];
  final signInEmails = <String>[];
  final registrations = <RegisterUserCall>[];
  int googleSignIns = 0;
  final profileUpdates = <UpdateProfileCall>[];
  int signOuts = 0;
  final resetEmails = <String>[];
  int verificationSends = 0;
  int refreshes = 0;
  int passwordReauths = 0;
  int googleReauths = 0;
  int deletions = 0;

  /// Errors thrown, one per call, before the call is applied.
  final signUpErrors = <Object>[];
  final signInErrors = <Object>[];
  final googleErrors = <Object>[];
  final registerErrors = <Object>[];
  final updateErrors = <Object>[];
  final signOutErrors = <Object>[];
  final resetErrors = <Object>[];
  final verificationErrors = <Object>[];
  final refreshErrors = <Object>[];
  final reauthErrors = <Object>[];
  final deleteErrors = <Object>[];

  /// Errors thrown, one per API-01 call, after it was applied, as when a reply
  /// never arrives.
  final lostRegisterResponses = <Object>[];

  /// The same for API-02 calls.
  final lostUpdateResponses = <Object>[];

  /// The same for API-03 calls.
  final lostDeleteResponses = <Object>[];

  /// Makes sign-up land on the account that already uses the email, as when
  /// another device registered it in between.
  bool signUpFindsAccount = false;

  /// Errors that end a profile read, one per subscription.
  final profileErrors = <Object>[];

  Completer<void>? signUpGate;
  Completer<void>? signInGate;
  Completer<void>? googleGate;
  Completer<void>? registerGate;
  Completer<void>? updateGate;
  Completer<void>? signOutGate;

  /// Holds the reply of an API-02 call that was already applied.
  Completer<void>? updateReplyGate;

  /// Holds the reply of an API-01 call that was already applied.
  Completer<void>? registerReplyGate;
  Completer<void>? resetGate;
  Completer<void>? verificationGate;
  Completer<void>? refreshGate;
  Completer<void>? reauthGate;
  Completer<void>? deleteGate;

  /// Holds the reply of an API-03 call that was already applied.
  Completer<void>? deleteReplyGate;

  /// Holds every profile snapshot, as on a slow network.
  Completer<void>? profileGate;

  /// Serves profile reads from the device cache, as before the server answers.
  bool profileFromCache = false;
  bool profileServerAttempted = false;

  /// Answers each new profile read from an empty device cache first, before
  /// the server snapshot that [profileGate] can hold.
  bool emptyCacheFirst = false;

  /// Profile reads started so far, the app's own included.
  int profileReads = 0;

  /// Those that nothing has canceled or ended yet.
  int get openProfileReads => _profileReads.length;

  final _profileReads = <MultiStreamController<LiveSnapshot<UserAccount?>>>{};

  /// Ends the profile reads that are open now, as when access is refused. Only
  /// a new subscription reads the profile again.
  void failOpenProfileReads(Object error) {
    for (final read in _profileReads.toList()) {
      read
        ..addError(error)
        ..close();
    }
    _profileReads.clear();
  }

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
    return signUpFindsAccount
        ? inner.signInWithEmail(email: email, password: password)
        : inner.signUpWithEmail(email: email, password: password);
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
    await registerReplyGate?.future;
    if (lostRegisterResponses.isNotEmpty) {
      throw lostRegisterResponses.removeAt(0);
    }
    return result;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    await signOutGate?.future;
    if (signOutErrors.isNotEmpty) throw signOutErrors.removeAt(0);
    await inner.signOut();
  }

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) {
    profileReads++;
    if (profileErrors.isNotEmpty) {
      return Stream.error(profileErrors.removeAt(0));
    }
    final snapshots = inner.watchUserProfile(uid).asyncMap((snapshot) async {
      await profileGate?.future;
      return profileFromCache
          ? LiveSnapshot(
              snapshot.data,
              isFromCache: true,
              serverAttempted: profileServerAttempted,
            )
          : snapshot;
    });
    return Stream.multi((read) {
      if (emptyCacheFirst) {
        read.add(
          const LiveSnapshot(null, isFromCache: true, serverAttempted: false),
        );
      }
      final subscription = snapshots.listen(
        read.add,
        onError: read.addError,
        onDone: read.close,
      );
      _profileReads.add(read);
      read.onCancel = () {
        _profileReads.remove(read);
        return subscription.cancel();
      };
    });
  }

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() async {
    googleSignIns++;
    await googleGate?.future;
    if (googleErrors.isNotEmpty) throw googleErrors.removeAt(0);
    return inner.signInWithGoogle();
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    resetEmails.add(email);
    await resetGate?.future;
    if (resetErrors.isNotEmpty) throw resetErrors.removeAt(0);
    await inner.sendPasswordResetEmail(email);
  }

  @override
  Future<void> sendEmailVerification() async {
    verificationSends++;
    await verificationGate?.future;
    if (verificationErrors.isNotEmpty) throw verificationErrors.removeAt(0);
    await inner.sendEmailVerification();
  }

  @override
  Future<AuthUser> refreshCurrentUser() async {
    refreshes++;
    await refreshGate?.future;
    if (refreshErrors.isNotEmpty) throw refreshErrors.removeAt(0);
    return inner.refreshCurrentUser();
  }

  @override
  Future<void> reauthenticateWithPassword({required String password}) async {
    passwordReauths++;
    await reauthGate?.future;
    if (reauthErrors.isNotEmpty) throw reauthErrors.removeAt(0);
    await inner.reauthenticateWithPassword(password: password);
  }

  @override
  Future<void> reauthenticateWithGoogle() async {
    googleReauths++;
    await reauthGate?.future;
    if (reauthErrors.isNotEmpty) throw reauthErrors.removeAt(0);
    await inner.reauthenticateWithGoogle();
  }

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) async {
    profileUpdates.add((displayName: displayName, language: language));
    await updateGate?.future;
    if (updateErrors.isNotEmpty) throw updateErrors.removeAt(0);
    final updated = await inner.updateUserProfile(
      displayName: displayName,
      language: language,
      fcmToken: fcmToken,
    );
    await updateReplyGate?.future;
    if (lostUpdateResponses.isNotEmpty) throw lostUpdateResponses.removeAt(0);
    return updated;
  }

  @override
  Future<DeleteAccountResult> deleteAccount({
    required String confirmPhrase,
  }) async {
    deletions++;
    await deleteGate?.future;
    if (deleteErrors.isNotEmpty) throw deleteErrors.removeAt(0);
    final result = await inner.deleteAccount(confirmPhrase: confirmPhrase);
    await deleteReplyGate?.future;
    if (lostDeleteResponses.isNotEmpty) throw lostDeleteResponses.removeAt(0);
    return result;
  }
}

/// Connectivity a test can switch while the app runs.
final class SwitchableConnectivity implements ConnectivitySource {
  final _changes = StreamController<bool>.broadcast();
  bool _online = true;

  set online(bool value) {
    _online = value;
    _changes.add(value);
  }

  @override
  Stream<bool> watchOnline() => Stream.multi((controller) {
    final subscription = _changes.stream.listen(controller.add);
    controller.onCancel = subscription.cancel;
    controller.add(_online);
  });

  Future<void> close() => _changes.close();
}
