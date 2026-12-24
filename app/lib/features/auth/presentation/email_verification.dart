import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum VerificationStep {
  idle,
  sending,
  sent,
  unsent,
  checking,
  stillUnverified,
  checkFailed;

  /// Whether an operation is in flight, so both actions lock.
  bool get isBusy => this == sending || this == checking;
}

typedef EmailVerificationState = ({VerificationStep step, Object? failure});

final emailVerificationProvider =
    NotifierProvider<EmailVerification, EmailVerificationState>(
      EmailVerification.new,
    );

/// What the verification notice last did for the signed-in account. It lives
/// outside the screen because registration sends the first link before the
/// notice opens.
final class EmailVerification extends Notifier<EmailVerificationState> {
  @override
  EmailVerificationState build() {
    // Another account starts clean.
    ref.watch(authStateProvider.select((auth) => auth.value?.uid));
    return (step: VerificationStep.idle, failure: null);
  }

  /// Reads the account again. Once verified, the session change moves the
  /// person on.
  Future<void> check() async {
    // A completion that outlives its account must not speak for the next one.
    final ref = this.ref;
    if (state.step.isBusy || !ref.read(offlineGuardProvider).canMutate) return;
    state = (step: VerificationStep.checking, failure: null);
    try {
      final user = await ref.read(authRepositoryProvider).refreshCurrentUser();
      if (!ref.mounted) return;
      state = (
        step: user.needsEmailVerification
            ? VerificationStep.stillUnverified
            : VerificationStep.idle,
        failure: null,
      );
    } catch (failure) {
      if (ref.mounted) {
        state = (step: VerificationStep.checkFailed, failure: failure);
      }
    }
  }

  /// Records that a link which should have gone out didn't, so the notice
  /// says so and offers to send it.
  void reportUnsent() => state = (step: VerificationStep.unsent, failure: null);

  Future<void> sendLink() async {
    final ref = this.ref;
    if (state.step.isBusy) return;
    if (!ref.read(offlineGuardProvider).canMutate) return reportUnsent();
    state = (step: VerificationStep.sending, failure: null);
    try {
      await ref.read(authRepositoryProvider).sendEmailVerification();
    } catch (failure) {
      if (ref.mounted) {
        state = (step: VerificationStep.unsent, failure: failure);
      }
      return;
    }
    if (ref.mounted) state = (step: VerificationStep.sent, failure: null);
  }
}
