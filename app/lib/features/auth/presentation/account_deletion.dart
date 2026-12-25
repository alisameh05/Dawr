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
    this.isSigningOut = false,
  });

  @override
  final SessionState heldSession;
  final DeletionCheck check;

  /// The person is leaving instead, so no check may start.
  final bool isSigningOut;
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
      if (!_holds(session)) return;
      state = isUnconfirmed(failure)
          ? DeletionUnconfirmed(session)
          : DeletionIdle(refusal: failure);
      return;
    }
    await _showReceipt(session, result.canceledTicketIds.length);
  }

  /// Reads whether the account still exists. A clear answer ends the deletion.
  ///
  /// Only being offline rules it out: a deleted Staff member's refused
  /// Organization read makes `canMutate` false for good.
  Future<void> checkStatus() async {
    final unconfirmed = state;
    if (unconfirmed is! DeletionUnconfirmed ||
        unconfirmed.check == DeletionCheck.running ||
        unconfirmed.isSigningOut ||
        ref.read(offlineGuardProvider).isOffline) {
      return;
    }
    final session = unconfirmed.heldSession;
    void show(DeletionCheck check) =>
        state = DeletionUnconfirmed(session, check: check);
    show(DeletionCheck.running);
    final _Account account;
    try {
      account = await _untilCutOff(
        (cutOff) => _readAccount(session.profile!.uid, cutOff),
      );
    } catch (_) {
      if (_holds(session)) show(DeletionCheck.failed);
      return;
    }
    if (!_holds(session)) return;
    switch (account) {
      case _Account.exists:
        state = const DeletionIdle(stillExists: true);
      case _Account.halfDeleted:
        show(DeletionCheck.unfinished);
      case _Account.gone:
        await _showReceipt(session, null);
    }
  }

  /// Leaves an account whose deletion nothing has confirmed, so there is no
  /// receipt. Does nothing while a check or another sign-out is under way.
  Future<void> signOut() async {
    final unconfirmed = state;
    if (unconfirmed is! DeletionUnconfirmed ||
        unconfirmed.check == DeletionCheck.running ||
        unconfirmed.isSigningOut) {
      return;
    }
    final session = unconfirmed.heldSession;
    state = DeletionUnconfirmed(
      session,
      check: unconfirmed.check,
      isSigningOut: true,
    );
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (_) {
      if (_holds(session)) state = unconfirmed;
      rethrow;
    }
    if (!_holds(session)) return;
    await _signedOut();
    if (_holds(session)) state = const DeletionIdle();
  }

  /// Forgets the receipt once the person leaves it, so nothing reopens it.
  void dismissReceipt() {
    if (state is DeletionReceipt) state = const DeletionIdle();
  }

  /// Waits for the session to end first. Letting go of the held one any sooner
  /// would show the role step, which an account without a profile gets.
  Future<void> _showReceipt(SessionState session, int? canceledTickets) async {
    await _signedOut();
    if (!_holds(session)) return;
    state = DeletionReceipt(
      role: session.profile!.role,
      canceledTickets: canceledTickets,
    );
  }

  /// False once someone else has signed in, whom the outcome is not about, even
  /// if they are deleting their own account by then.
  bool _holds(SessionState session) =>
      ref.mounted && identical(state.heldSession, session);

  Future<void> _signedOut() =>
      accountSessionAfter(ref, (session) => session is SessionSignedOut);

  /// Every wait ends with [cutOff], so nothing after it is done any more.
  Future<_Account> _readAccount(String uid, Future<Never> cutOff) async {
    final repository = ref.read(authRepositoryProvider);
    try {
      await Future.any([repository.refreshCurrentUser(), cutOff]);
    } on ApiFailure catch (failure) {
      if (failure.errorCode != 'unauthenticated') rethrow;
      // The server no longer knows this sign-in, but the device may. Someone
      // else's is not to be ended.
      if (repository.currentUser?.uid == uid) {
        await Future.any([repository.signOut(), cutOff]);
      }
      return _Account.gone;
    }
    final profile = await _askServer(repository.watchUserProfile(uid), cutOff);
    if (profile == null) return _Account.halfDeleted;
    // The app moves on from the held session to this one.
    await Future.any([
      accountSessionAfter(
        ref,
        (session) => session.profile != null || session is SessionCheckFailed,
      ),
      cutOff,
    ]);
    return _Account.exists;
  }

  /// The server's answer to one read. The app's own profile stream won't do,
  /// because it accepts the device's copy, which can outlive the account.
  Future<UserAccount?> _askServer(
    Stream<LiveSnapshot<UserAccount?>> read,
    Future<Never> cutOff,
  ) async {
    final answer = Completer<UserAccount?>();
    void fail(Object error) {
      if (!answer.isCompleted) answer.completeError(error);
    }

    final subscription = read.listen(
      (snapshot) {
        if (answer.isCompleted) return;
        if (!snapshot.isFromCache) return answer.complete(snapshot.data);
        if (snapshot.serverAttempted) fail(_unavailable);
      },
      onError: fail,
      onDone: () => fail(_unavailable),
    );
    try {
      return await Future.any([answer.future, cutOff]);
    } finally {
      unawaited(subscription.cancel());
    }
  }

  /// Cuts [check] off when the connection drops, because its reads may then wait
  /// for as long as it stays away, and once the state it runs for is gone.
  Future<T> _untilCutOff<T>(
    Future<T> Function(Future<Never> cutOff) check,
  ) async {
    final cutOff = Completer<Never>();
    void end() {
      if (!cutOff.isCompleted) cutOff.completeError(_unavailable);
    }

    // It can fail between two waits, when nothing listens to it.
    cutOff.future.ignore();
    final stops = [
      ref.listen(offlineGuardProvider, (_, next) {
        if (next.isOffline) end();
      }).close,
      listenSelf((_, _) => end()),
      ref.onDispose(end),
    ];
    try {
      return await check(cutOff.future);
    } finally {
      for (final stop in stops) {
        stop();
      }
    }
  }
}

const _unavailable = ApiFailure(errorCode: 'service_unavailable');

enum _Account { exists, halfDeleted, gone }
