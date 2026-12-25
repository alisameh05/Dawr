import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/session_state.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How far deleting the signed-in account has come.
sealed class AccountDeletionState {
  const AccountDeletionState();

  /// The session the app keeps showing, exactly as it was when the deletion was
  /// sent, until it is known whether the account still exists.
  SessionState? get heldSession => null;
}

/// Nothing is under way. It carries how the last deletion ended, if that left
/// the account in place, because the screen that sent it may have been replaced
/// since.
final class DeletionIdle extends AccountDeletionState {
  const DeletionIdle({this.refusal, this.stillExists = false});

  /// Why the server refused, which changed nothing.
  final Object? refusal;

  /// Whether a check found the account after an unconfirmed deletion.
  final bool stillExists;
}

/// Sent, with no reply yet.
final class DeletionPending extends AccountDeletionState {
  const DeletionPending(this.heldSession);

  @override
  final SessionState heldSession;
}

/// What the last account check of a [DeletionUnconfirmed] found.
enum DeletionCheck {
  none,
  running,
  failed,

  /// The profile is gone but the sign-in isn't. The server may still be at it.
  unfinished,
}

/// Sent, but the reply never said whether it took effect.
final class DeletionUnconfirmed extends AccountDeletionState {
  const DeletionUnconfirmed(
    this.heldSession, {
    this.check = DeletionCheck.none,
  });

  @override
  final SessionState heldSession;
  final DeletionCheck check;
}

/// The account is gone and nobody is signed in.
final class DeletionReceipt extends AccountDeletionState {
  const DeletionReceipt({required this.role, required this.canceledTickets});

  final AccountRole role;

  /// Null when the reply that says it was lost.
  final int? canceledTickets;
}

final accountDeletionProvider =
    NotifierProvider<AccountDeletion, AccountDeletionState>(
      AccountDeletion.new,
    );

/// Deletes the signed-in account (API-03) and keeps its receipt, in memory
/// only, until the person leaves it.
///
/// A deletion is only ever sent by [submit]. When its outcome is unknown,
/// [checkStatus] reads the account instead of sending it again.
final class AccountDeletion extends Notifier<AccountDeletionState> {
  @override
  AccountDeletionState build() {
    ref.listen(authStateProvider.select((auth) => auth.value?.uid), (_, uid) {
      // Nothing here is about whoever signs in next.
      if (uid == null || uid == state.heldSession?.profile?.uid) return;
      // This can run while another provider builds, when Riverpod forbids
      // changing this one.
      scheduleMicrotask(() {
        if (ref.mounted) state = const DeletionIdle();
      });
    });
    return const DeletionIdle();
  }

  /// Sends the deletion once. Does nothing while one is under way or the app
  /// can't mutate.
  Future<void> submit(String confirmPhrase) async {
    final session = ref.read(accountSessionProvider);
    final profile = session.profile;
    if (state is! DeletionIdle ||
        profile == null ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    state = DeletionPending(session);
    final DeleteAccountResult result;
    try {
      result = await ref
          .read(authRepositoryProvider)
          .deleteAccount(confirmPhrase: confirmPhrase);
    } catch (failure) {
      if (!_isUnderWay) return;
      state = isUnconfirmed(failure)
          ? DeletionUnconfirmed(session)
          : DeletionIdle(refusal: failure);
      return;
    }
    await _showReceipt(profile.role, result.canceledTicketIds.length);
  }

  /// Reads whether the account still exists. A clear answer ends the deletion.
  ///
  /// Only being offline rules it out: a deleted Staff member's refused
  /// Organization read makes `canMutate` false for good.
  Future<void> checkStatus() async {
    final unconfirmed = state;
    if (unconfirmed is! DeletionUnconfirmed ||
        unconfirmed.check == DeletionCheck.running ||
        ref.read(offlineGuardProvider).isOffline) {
      return;
    }
    final session = unconfirmed.heldSession;
    final profile = session.profile!;
    void show(DeletionCheck check) =>
        state = DeletionUnconfirmed(session, check: check);
    show(DeletionCheck.running);
    final _Account account;
    try {
      account = await _whileOnline(_readAccount(profile.uid));
    } catch (_) {
      if (_isUnderWay) show(DeletionCheck.failed);
      return;
    }
    if (!_isUnderWay) return;
    switch (account) {
      case _Account.exists:
        state = const DeletionIdle(stillExists: true);
      case _Account.halfDeleted:
        show(DeletionCheck.unfinished);
      case _Account.gone:
        await _showReceipt(profile.role, null);
    }
  }

  /// Leaves an account whose deletion nothing has confirmed, so there is no
  /// receipt.
  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).signOut();
    await _signedOut();
    if (ref.mounted) state = const DeletionIdle();
  }

  /// Forgets the receipt once the person leaves it, so nothing reopens it.
  void dismissReceipt() {
    if (state is DeletionReceipt) state = const DeletionIdle();
  }

  /// Waits for the session to end first. Letting go of the held one any sooner
  /// would show the role step, which an account without a profile gets.
  Future<void> _showReceipt(AccountRole role, int? canceledTickets) async {
    await _signedOut();
    if (!_isUnderWay) return;
    state = DeletionReceipt(role: role, canceledTickets: canceledTickets);
  }

  /// False once someone else has signed in, whom the outcome is not about.
  bool get _isUnderWay => ref.mounted && state.heldSession != null;

  Future<void> _signedOut() =>
      accountSessionAfter(ref, (session) => session is SessionSignedOut);

  Future<_Account> _readAccount(String uid) async {
    final repository = ref.read(authRepositoryProvider);
    try {
      await repository.refreshCurrentUser();
    } on ApiFailure catch (failure) {
      if (failure.errorCode != 'unauthenticated') rethrow;
      // The server no longer knows this sign-in, but the device may.
      if (repository.currentUser != null) await repository.signOut();
      return _Account.gone;
    }
    final profile = await _askServer(repository.watchUserProfile(uid));
    if (profile == null) return _Account.halfDeleted;
    // The app moves on from the held session to this one.
    await accountSessionAfter(
      ref,
      (session) => session.profile != null || session is SessionCheckFailed,
    );
    return _Account.exists;
  }

  /// The server's answer to one read. The app's own profile stream won't do,
  /// because it accepts the device's copy, which can outlive the account.
  Future<UserAccount?> _askServer(
    Stream<LiveSnapshot<UserAccount?>> read,
  ) async {
    const failed = ApiFailure(errorCode: 'service_unavailable');
    final answer = Completer<UserAccount?>();
    void fail(Object error) {
      if (!answer.isCompleted) answer.completeError(error);
    }

    final subscription = read.listen(
      (snapshot) {
        if (answer.isCompleted) return;
        if (!snapshot.isFromCache) return answer.complete(snapshot.data);
        if (snapshot.serverAttempted) fail(failed);
      },
      onError: fail,
      onDone: () => fail(failed),
    );
    try {
      return await answer.future;
    } finally {
      unawaited(subscription.cancel());
    }
  }

  /// Ends as failed when the connection drops, because the reads may then wait
  /// for as long as it stays away.
  Future<T> _whileOnline<T>(Future<T> work) async {
    final dropped = Completer<T>();
    final connection = ref.listen(offlineGuardProvider, (_, next) {
      if (!next.isOffline || dropped.isCompleted) return;
      dropped.completeError(const ApiFailure(errorCode: 'service_unavailable'));
    });
    try {
      return await Future.any([work, dropped.future]);
    } finally {
      connection.close();
    }
  }
}

enum _Account { exists, halfDeleted, gone }
