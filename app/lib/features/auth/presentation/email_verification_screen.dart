import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/features/auth/presentation/auth_scaffold.dart';
import 'package:dawr/features/auth/presentation/email_verification.dart';
import 'package:dawr/features/auth/presentation/role_presentation.dart';
import 'package:dawr/features/auth/presentation/sign_out_button.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds a Service Provider without an Organization until their email is
/// verified (SC-01).
class EmailVerificationScreen extends ConsumerWidget {
  const EmailVerificationScreen({required this.onOpenSettings, super.key});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final verification = ref.watch(emailVerificationProvider);
    final notifier = ref.read(emailVerificationProvider.notifier);
    final connection = ref.watch(offlineGuardProvider);
    final canAct = !verification.step.isBusy && connection.canMutate;
    final email = ref.watch(authStateProvider).value?.email ?? '';
    final status = switch (verification.step) {
      VerificationStep.sending => (messages.verifySending, false),
      VerificationStep.sent => (messages.verifySent, false),
      VerificationStep.unsent => (
        switch (verification.failure) {
          // Only this one says something the person can act on: how long.
          final ApiFailure failure when failure.errorCode == 'rate_limited' =>
            failureCopy(messages, failure),
          _ => messages.verifySendFailed,
        },
        true,
      ),
      VerificationStep.checking => (messages.verifyChecking, false),
      VerificationStep.stillUnverified => (messages.verifyNotYet, false),
      VerificationStep.checkFailed => (
        failureCopy(messages, verification.failure!),
        true,
      ),
      VerificationStep.idle => null,
    };
    return AuthScaffold(
      key: const Key('dawr_email_verification'),
      title: messages.verifyTitle,
      body: messages.verifyBody(
        PaperPassFormat(messages.localeName).identifier(email),
      ),
      onOpenSettings: onOpenSettings,
      children: [
        const ChosenRoleCard(role: AccountRole.serviceProvider),
        const SizedBox(height: PaperPassMetrics.md),
        InfoNote(icon: Icons.lock_outline_rounded, text: messages.verifyLocked),
        const SizedBox(height: PaperPassMetrics.lg),
        if (status case (final text, final isAlert)) ...[
          InlineStatus(text: text, isAlert: isAlert),
          const SizedBox(height: PaperPassMetrics.md),
        ],
        // The app's offline banner already announces the change.
        if (connection.isOffline) ...[
          InfoNote(
            icon: Icons.cloud_off_outlined,
            text: messages.verifyOffline,
          ),
          const SizedBox(height: PaperPassMetrics.md),
        ],
        DawrPrimaryButton(
          label: messages.verifyCheckAction,
          onPressed: canAct ? notifier.check : null,
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        DawrSecondaryButton(
          label: messages.verifyResendAction,
          onPressed: canAct ? notifier.sendLink : null,
        ),
        const SizedBox(height: PaperPassMetrics.lg),
        const SignOutButton(),
      ],
    );
  }
}
