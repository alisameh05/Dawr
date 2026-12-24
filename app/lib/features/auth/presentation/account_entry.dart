import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/auth_validation.dart';
import 'package:dawr/features/auth/domain/session_state.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/features/auth/presentation/email_verification.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Session state used by `go_router` guards and every signed-in feature.
///
/// Creating credentials signs the person in before their profile exists, and a
/// profile read can fail while API-01 is still on its way. While a form's own
/// submission is in flight, the session it started from is held so the form
/// stays up and pending. The profile can also arrive before API-01 answers, and
/// a provider's verification notice must not open before their link is dealt
/// with. Whatever the account's session is by then shows once the submission
/// ends.
final sessionStateProvider = Provider<SessionState>((ref) {
  final session = ref.watch(accountSessionProvider);
  return switch ((ref.watch(accountEntryProvider), session)) {
    (AccountEntryStatus.signingIn, SessionLoading()) ||
    (
      AccountEntryStatus.registering || AccountEntryStatus.connectingGoogle,
      SessionLoading() ||
          SessionNeedsRole() ||
          SessionCheckFailed() ||
          SessionProviderUnverified(),
    ) => const SessionSignedOut(),
    (
      AccountEntryStatus.completing,
      SessionCheckFailed(:final user) || SessionProviderUnverified(:final user),
    ) =>
      SessionNeedsRole(user),
    _ => session,
  };
});

/// What a person has chosen on the way to an account. It lives in memory only
/// and never holds an email or password.
typedef RegistrationDraft = ({
  AccountRole? role,
  String displayName,

  /// Why the last API-01 call failed, for the step that resumes it.
  Object? failure,

  /// The role is settled for an account that shared no usable name, so only
  /// the name is asked for.
  bool nameOnly,
});

final registrationDraftProvider =
    NotifierProvider<RegistrationDraftNotifier, RegistrationDraft>(
      RegistrationDraftNotifier.new,
    );

final class RegistrationDraftNotifier extends Notifier<RegistrationDraft> {
  static const RegistrationDraft _empty = (
    role: null,
    displayName: '',
    failure: null,
    nameOnly: false,
  );

  @override
  RegistrationDraft build() => _empty;

  void chooseRole(AccountRole role) => state = (
    role: role,
    displayName: state.displayName,
    failure: state.failure,
    nameOnly: state.nameOnly,
  );

  void rename(String displayName) => state = (
    role: state.role,
    displayName: displayName,
    failure: state.failure,
    nameOnly: state.nameOnly,
  );

  void reportFailure(Object? failure) => state = (
    role: state.role,
    displayName: state.displayName,
    failure: failure,
    nameOnly: state.nameOnly,
  );

  void requireName(AccountRole role) => state = (
    role: role,
    displayName: state.displayName,
    failure: state.failure,
    nameOnly: true,
  );

  void clear() => state = _empty;
}

enum AccountEntryStatus {
  idle,
  signingIn,
  registering,
  completing,
  connectingGoogle,
  requestingReset;

  /// Whether a submission is in flight, so forms lock.
  bool get isBusy => this != idle;
}

final accountEntryProvider = NotifierProvider<AccountEntry, AccountEntryStatus>(
  AccountEntry.new,
);

/// Runs one sign-in, registration or password reset request at a time and
/// stays busy until the session it leads to is known, so its form can't be
/// submitted twice.
///
/// Every method does nothing while another submission runs or the app can't
/// mutate, and nothing is sent later on the person's behalf.
final class AccountEntry extends Notifier<AccountEntryStatus> {
  @override
  AccountEntryStatus build() {
    ref.listen(accountSessionProvider, (previous, next) {
      final signedOut =
          next is SessionSignedOut && previous is! SessionSignedOut;
      // A submission in flight still shows its draft, and clears it at its end.
      final arrived = _isRegistered(next) && !state.isBusy;
      if (!arrived && !signedOut) return;
      // This can run while another provider builds, when Riverpod forbids
      // changing a third one.
      scheduleMicrotask(() {
        if (ref.mounted) ref.read(registrationDraftProvider.notifier).clear();
      });
    });
    return AccountEntryStatus.idle;
  }

  /// Signs in, then waits for the account's saved role. Throws the repository's
  /// failure for the form to explain.
  Future<void> signIn({required String email, required String password}) =>
      _submit(AccountEntryStatus.signingIn, (_) async {
        await ref
            .read(authRepositoryProvider)
            .signInWithEmail(email: email, password: password);
        await _sessionAfter((session) => session is! SessionLoading);
      });

  /// Asks for a password reset link. Returns whether the request was sent,
  /// which says nothing about whether the email has an account. Throws the
  /// repository's failure for the form to explain.
  Future<bool> requestPasswordReset(String email) async {
    var sent = false;
    await _submit(AccountEntryStatus.requestingReset, (_) async {
      await ref.read(authRepositoryProvider).sendPasswordResetEmail(email);
      sent = true;
    });
    return sent;
  }

  /// Creates credentials, then registers [role] with API-01 unless the account
  /// already has a profile, which always wins.
  ///
  /// Throws only when no credentials were created. Later failures are reported
  /// in the draft, because the person continues from the missing step.
  Future<void> register({
    required AccountRole role,
    required String displayName,
    required String email,
    required String password,
    required String language,
  }) => _submit(AccountEntryStatus.registering, (connection) async {
    await ref
        .read(authRepositoryProvider)
        .signUpWithEmail(email: email, password: password);
    final session = await _sessionAfter(
      (session) => session is! SessionLoading,
    );
    // The account may be registered already, and nothing more is sent now.
    if (connection.wasLost && _needsLink(role)) {
      ref.read(emailVerificationProvider.notifier).reportUnsent();
    }
    // Sending API-01 after a dropped connection would replay the submission.
    if (session is! SessionNeedsRole || connection.wasLost) return;
    await _registerProfile(role, displayName, language, connection);
  });

  /// Signs in with Google. A new account is registered under [role], the role
  /// the calling screen shows; an existing profile always wins.
  ///
  /// Returns null when nothing was sent. Failures after sign-in are reported
  /// in the draft.
  Future<GoogleSignInOutcome?> continueWithGoogle({
    required String language,
    AccountRole? role,
  }) async {
    GoogleSignInOutcome? outcome;
    await _submit(AccountEntryStatus.connectingGoogle, (connection) async {
      try {
        outcome = await ref.read(authRepositoryProvider).signInWithGoogle();
      } catch (_) {
        outcome = GoogleSignInOutcome.failed;
      }
      if (outcome != GoogleSignInOutcome.signedIn) return;
      final session = await _sessionAfter(
        (session) => session is! SessionLoading,
      );
      if (session is! SessionNeedsRole || role == null) return;
      final name = session.user.displayName;
      final draft = ref.read(registrationDraftProvider.notifier);
      if (name == null || !isValidDisplayName(name)) {
        return draft.requireName(role);
      }
      // Sending API-01 after a dropped connection would replay the submission.
      if (connection.wasLost) return;
      // The resume step offers the name API-01 was sent.
      draft.rename(name);
      await _registerProfile(role, name.trim(), language, connection);
    });
    return outcome;
  }

  /// Registers the missing role and name of a signed-in account. Failures are
  /// reported in the draft.
  Future<void> complete({
    required AccountRole role,
    required String displayName,
    required String language,
  }) => _submit(AccountEntryStatus.completing, (connection) async {
    if (ref.read(accountSessionProvider) is! SessionNeedsRole) return;
    await _registerProfile(role, displayName, language, connection);
  });

  Future<void> _submit(
    AccountEntryStatus status,
    Future<void> Function(_Connection connection) send,
  ) async {
    if (state.isBusy || !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    state = status;
    final connection = _Connection(ref);
    ref.read(registrationDraftProvider.notifier).reportFailure(null);
    try {
      await send(connection);
    } finally {
      connection.close();
      if (ref.mounted) {
        state = AccountEntryStatus.idle;
        if (_isRegistered(ref.read(accountSessionProvider))) {
          ref.read(registrationDraftProvider.notifier).clear();
        }
      }
    }
  }

  static bool _isRegistered(SessionState session) => switch (session) {
    SessionCustomer() ||
    SessionProviderUnverified() ||
    SessionProviderNeedsOrg() ||
    SessionStaff() ||
    SessionAdmin() => true,
    SessionLoading() ||
    SessionSignedOut() ||
    SessionCheckFailed() ||
    SessionNeedsRole() => false,
  };

  Future<void> _registerProfile(
    AccountRole role,
    String displayName,
    String language,
    _Connection connection,
  ) async {
    final needsLink = _needsLink(role);
    EmailVerification verification() =>
        ref.read(emailVerificationProvider.notifier);
    try {
      await ref
          .read(authRepositoryProvider)
          .registerUser(
            role: role,
            displayName: displayName,
            language: language,
          );
    } catch (failure) {
      if (!ref.mounted) return;
      // Its reply may be all that was lost, leaving the account registered.
      if (needsLink) verification().reportUnsent();
      ref.read(registrationDraftProvider.notifier).reportFailure(failure);
      return;
    }
    // Only now is the role saved: a failed API-01 can be resumed as a
    // Customer. The form doesn't wait, as the notice shows the send itself.
    if (needsLink && ref.mounted) {
      // As with API-01, nothing more is sent after a dropped connection.
      if (connection.wasLost) {
        verification().reportUnsent();
      } else {
        unawaited(verification().sendLink());
      }
    }
    // The profile arrives on its own stream. Going idle before it does would
    // show the role step for a moment.
    await _sessionAfter(
      (session) => session is! SessionLoading && session is! SessionNeedsRole,
    );
  }

  /// Whether registering [role] owes the signed-in account a verification link:
  /// only a Service Provider's unproven address is sent one (SC-01).
  bool _needsLink(AccountRole role) =>
      role == AccountRole.serviceProvider &&
      (ref.read(authRepositoryProvider).currentUser?.needsEmailVerification ??
          false);

  /// Waits until the signed-in account's session is [settled] or the person is
  /// signed out from elsewhere.
  Future<SessionState> _sessionAfter(
    bool Function(SessionState session) settled,
  ) async {
    final result = Completer<SessionState>();
    void check() {
      final session = ref.read(accountSessionProvider);
      // Reading it can recompute it and run this check again first.
      if (result.isCompleted) return;
      // The Auth stream reports new credentials just after the call returns, so
      // a signed-out session only counts when nobody is signed in.
      final done = session is SessionSignedOut
          ? ref.read(authRepositoryProvider).currentUser == null
          : settled(session);
      if (done) result.complete(session);
    }

    final subscriptions = [
      ref.listen(accountSessionProvider, (_, _) => check()),
      ref.listen(authStateProvider, (_, _) => check()),
    ];
    check();
    try {
      return await result.future;
    } finally {
      for (final subscription in subscriptions) {
        subscription.close();
      }
    }
  }
}

/// Remembers whether the connection dropped at any point of one submission.
final class _Connection {
  _Connection(Ref ref) {
    _subscription = ref.listen(offlineGuardProvider, (_, next) {
      wasLost |= next.isOffline;
    });
  }

  late final ProviderSubscription<OfflineState> _subscription;
  bool wasLost = false;

  void close() => _subscription.close();
}
