import 'dart:async';

import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_validation.dart';
import 'package:dawr/features/auth/domain/recent_sign_in.dart';

/// Stateful in-memory [AuthRepository] for isolated frontend development,
/// contract tests, and app-seam widget tests (AD-11, SPEC-3.1.4).
final class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    Clock? clock,
    AuthUser? initialUser,
    UserAccount? initialProfile,
    this._backend,
  }) : _clock = clock ?? const _UtcClock() {
    if (initialUser != null) {
      _currentUser = initialUser;
      _usersByUid[initialUser.uid] = initialUser;
      if (initialUser.email != null) {
        _uidByEmail[initialUser.email!.toLowerCase()] = initialUser.uid;
      }
    }
    if (initialProfile != null) {
      _profiles[initialProfile.uid] = initialProfile;
    }
  }

  final Clock _clock;

  /// The Queues and Organizations that API-03 also changes. Only asked for by a
  /// deletion, because the app's backend starts a timer once it is read.
  final FakeBackend Function()? _backend;
  final Map<String, AuthUser> _usersByUid = {};
  final Map<String, String> _uidByEmail = {};
  final Map<String, String> _passwordsByUid = {};
  final Map<String, UserAccount> _profiles = {};
  final List<String> _passwordResetRecipients = [];
  final List<String> _verificationRecipients = [];

  final _authController = StreamController<AuthUser?>.broadcast();
  final _profileController =
      StreamController<({String uid, UserAccount? profile})>.broadcast();

  AuthUser? _currentUser;
  int _nextUid = 1;
  bool _disposed = false;

  /// How the next Google sign-in ends. Only that one: the one after it signs in
  /// again.
  GoogleSignInOutcome nextGoogleOutcome = GoogleSignInOutcome.signedIn;

  /// Whether the person picks the synthetic Google account that shares a name.
  /// Without it they pick a second account that has none.
  bool googleSharesName = true;

  List<String> get passwordResetRecipients =>
      List.unmodifiable(_passwordResetRecipients);

  List<String> get verificationRecipients =>
      List.unmodifiable(_verificationRecipients);

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> watchAuthState() => Stream<AuthUser?>.multi((controller) {
    final subscription = _authController.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = subscription.cancel;
    controller.add(_currentUser);
  });

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = _validateEmail(email);
    if (!isValidPassword(password)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'password'},
      );
    }
    if (_uidByEmail.containsKey(normalizedEmail)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'email'},
      );
    }

    final uid = _allocateUid('usr_email');
    final user = AuthUser(
      uid: uid,
      email: normalizedEmail,
      emailVerified: false,
      lastAuthAt: _clock.now(),
      hasPasswordProvider: true,
    );
    _usersByUid[uid] = user;
    _uidByEmail[normalizedEmail] = uid;
    _passwordsByUid[uid] = password;
    _setCurrentUser(user);
    return user;
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = _validateEmail(email);
    final uid = _uidByEmail[normalizedEmail];
    if (uid == null || _passwordsByUid[uid] != password) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    final refreshed = _usersByUid[uid]!.copyWith(lastAuthAt: _clock.now());
    _usersByUid[uid] = refreshed;
    _setCurrentUser(refreshed);
    return refreshed;
  }

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() async {
    final outcome = nextGoogleOutcome;
    nextGoogleOutcome = GoogleSignInOutcome.signedIn;
    if (outcome != GoogleSignInOutcome.signedIn) return outcome;

    final email = googleSharesName
        ? 'google.user@example.com'
        : 'google.unnamed@example.com';
    final existingUid = _uidByEmail[email];
    if (existingUid != null && _usersByUid.containsKey(existingUid)) {
      final refreshed = _usersByUid[existingUid]!.copyWith(
        emailVerified: true,
        lastAuthAt: _clock.now(),
      );
      _usersByUid[existingUid] = refreshed;
      _setCurrentUser(refreshed);
      return outcome;
    }

    final uid = _allocateUid('usr_google');
    final user = AuthUser(
      uid: uid,
      email: email,
      emailVerified: true,
      displayName: googleSharesName ? 'Dawr User' : null,
      lastAuthAt: _clock.now(),
      hasPasswordProvider: false,
    );
    _usersByUid[uid] = user;
    _uidByEmail[email] = uid;
    _setCurrentUser(user);
    return outcome;
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    final normalized = _validateEmail(email);
    _passwordResetRecipients.add(normalized);
  }

  @override
  Future<void> sendEmailVerification() async {
    final email = _requireSignedIn().email;
    if (email == null) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'email'},
      );
    }
    _verificationRecipients.add(email);
  }

  @override
  Future<AuthUser> refreshCurrentUser() async {
    // A new snapshot each time, as a read from the server gives.
    final user = _storedUser().copyWith();
    _setCurrentUser(user);
    return user;
  }

  @override
  Future<void> reauthenticateWithPassword({required String password}) async {
    final user = _storedUser();
    if (_passwordsByUid[user.uid] != password) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    final refreshed = user.copyWith(lastAuthAt: _clock.now());
    _usersByUid[user.uid] = refreshed;
    _setCurrentUser(refreshed);
  }

  @override
  Future<void> reauthenticateWithGoogle() async {
    final user = _storedUser();
    if (user.hasPasswordProvider) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    final refreshed = user.copyWith(lastAuthAt: _clock.now());
    _usersByUid[user.uid] = refreshed;
    _setCurrentUser(refreshed);
  }

  @override
  Future<void> signOut() async {
    _setCurrentUser(null);
  }

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) async {
    final user = _requireSignedIn();
    final existing = _profiles[user.uid];
    if (existing != null) {
      if (existing.role != role) {
        throw const ApiFailure(errorCode: 'role_immutable');
      }
      return RegisterUserResult(user: existing, requiresTokenRefresh: false);
    }

    final trimmedName = _validateDisplayName(displayName);
    final normalizedLanguage = _validateLanguage(language);
    final now = _clock.now();
    final account = UserAccount(
      uid: user.uid,
      role: role,
      displayName: trimmedName,
      language: normalizedLanguage,
      orgId: null,
      memberRole: null,
      assignedQueueIds: const [],
      hasFcmToken: fcmToken != null && fcmToken.isNotEmpty,
      createdAt: now,
      updatedAt: now,
    );
    _setProfile(user.uid, account);
    return RegisterUserResult(user: account, requiresTokenRefresh: true);
  }

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) async {
    final user = _requireSignedIn();
    final existing = _profiles[user.uid];
    if (existing == null) {
      throw const ApiFailure(errorCode: 'not_found');
    }
    if (displayName == null &&
        language == null &&
        fcmToken is ProfileFieldUnchanged<String?>) {
      throw const ApiFailure(errorCode: 'invalid_input');
    }

    final nextName = displayName == null
        ? null
        : _validateDisplayName(displayName);
    final nextLanguage = language != null ? _validateLanguage(language) : null;
    final nextHasFcm = switch (fcmToken) {
      ProfileFieldUnchanged<String?>() => existing.hasFcmToken,
      ProfileFieldSet<String?>(value: final token) =>
        token != null && token.isNotEmpty,
    };

    final updated = existing.copyWith(
      displayName: nextName,
      language: nextLanguage,
      hasFcmToken: nextHasFcm,
      updatedAt: _clock.now(),
    );
    _setProfile(user.uid, updated);
    return updated;
  }

  @override
  Future<DeleteAccountResult> deleteAccount({
    required String confirmPhrase,
  }) async {
    final user = _requireSignedIn();
    if (confirmPhrase != AuthContractLimits.deleteConfirmPhrase) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'confirmPhrase'},
      );
    }

    final profile = _profiles[user.uid];
    if (profile != null &&
        profile.memberRole == MemberRole.admin &&
        profile.orgId != null &&
        profile.orgId!.isNotEmpty) {
      throw const ApiFailure(errorCode: 'org_must_be_deleted');
    }

    if (!isRecentSignIn(user.lastAuthAt, _clock.now())) {
      throw const ApiFailure(errorCode: 'reauth_required');
    }

    // The last check, which changes nothing if it fails.
    final canceledTicketIds = _backend?.call().eraseAccount(user.uid);

    _profiles.remove(user.uid);
    _emitProfile(user.uid, null);
    _usersByUid.remove(user.uid);
    _passwordsByUid.remove(user.uid);
    if (user.email != null) {
      _uidByEmail.remove(user.email!.toLowerCase());
    }
    _setCurrentUser(null);

    return DeleteAccountResult(
      deleted: true,
      canceledTicketIds: canceledTicketIds ?? const [],
    );
  }

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      Stream<LiveSnapshot<UserAccount?>>.multi((controller) {
        final user = _currentUser;
        if (user == null) {
          controller.addError(const ApiFailure(errorCode: 'unauthenticated'));
          unawaited(controller.close());
          return;
        }
        if (user.uid != uid) {
          controller.addError(const ApiFailure(errorCode: 'forbidden_role'));
          unawaited(controller.close());
          return;
        }

        final subscription = _profileController.stream
            .where((event) => event.uid == uid)
            .map((event) => LiveSnapshot.server(event.profile))
            .listen(
              controller.add,
              onError: controller.addError,
              onDone: controller.close,
            );
        controller.onCancel = subscription.cancel;
        controller.add(LiveSnapshot.server(_profiles[uid]));
      });

  /// Replaces or clears the stored profile and notifies live listeners.
  void setUserProfile(String uid, UserAccount? profile) {
    if (profile == null) {
      _profiles.remove(uid);
      _emitProfile(uid, null);
      return;
    }
    _setProfile(uid, profile);
  }

  /// Simulates live membership changes (including Staff removal, assignment
  /// updates, or Organization deletion) so the app re-routes immediately.
  void updateMembership(
    String uid, {
    String? orgId,
    MemberRole? memberRole,
    List<String> assignedQueueIds = const [],
  }) {
    final existing = _profiles[uid];
    if (existing == null) return;
    _setProfile(
      uid,
      existing.copyWith(
        orgId: orgId,
        memberRole: memberRole,
        assignedQueueIds: assignedQueueIds,
        updatedAt: _clock.now(),
      ),
    );
  }

  /// Simulates the verification link being opened elsewhere: only the stored
  /// account changes, so the app notices once it reads the user again.
  void markEmailVerified(String email) {
    final uid = _uidByEmail[email.trim().toLowerCase()];
    final user = _usersByUid[uid];
    if (user != null) {
      _usersByUid[user.uid] = user.copyWith(emailVerified: true);
    }
  }

  /// Whether the stored account behind [email] is verified.
  bool isEmailVerified(String email) =>
      _usersByUid[_uidByEmail[email.trim().toLowerCase()]]?.emailVerified ??
      false;

  /// Signs in an existing or synthetic user immediately for tests / demos.
  void setActiveSession({AuthUser? user, UserAccount? profile}) {
    if (user != null) {
      _usersByUid[user.uid] = user;
      if (user.email != null) {
        _uidByEmail[user.email!.toLowerCase()] = user.uid;
      }
    }
    if (profile != null) {
      _setProfile(profile.uid, profile);
    }
    _setCurrentUser(user);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _authController.close();
    await _profileController.close();
  }

  /// The signed-in account as stored, which can be ahead of [currentUser].
  AuthUser _storedUser() {
    final user = _requireSignedIn();
    return _usersByUid[user.uid] ?? user;
  }

  AuthUser _requireSignedIn() {
    final user = _currentUser;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    return user;
  }

  String _allocateUid(String prefix) => '${prefix}_${_nextUid++}';

  String _validateEmail(String email) {
    if (!isValidEmail(email)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'email'},
      );
    }
    return email.trim().toLowerCase();
  }

  String _validateDisplayName(String displayName) {
    if (!isValidDisplayName(displayName)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'displayName'},
      );
    }
    return displayName.trim();
  }

  String _validateLanguage(String language) {
    if (language != 'ar' && language != 'en') {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'language'},
      );
    }
    return language;
  }

  void _setCurrentUser(AuthUser? user) {
    _currentUser = user;
    if (!_disposed) {
      _authController.add(user);
    }
  }

  void _setProfile(String uid, UserAccount profile) {
    _profiles[uid] = profile;
    _emitProfile(uid, profile);
  }

  void _emitProfile(String uid, UserAccount? profile) {
    if (!_disposed) {
      _profileController.add((uid: uid, profile: profile));
    }
  }
}

final class _UtcClock implements Clock {
  const _UtcClock();

  @override
  DateTime now() => DateTime.now().toUtc();
}
