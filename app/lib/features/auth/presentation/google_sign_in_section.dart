import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/features/auth/presentation/google_sign_in_button.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Continue with Google as Welcome, Register and Sign in offer it, under how
/// the attempt is going.
class GoogleSignInSection extends ConsumerStatefulWidget {
  const GoogleSignInSection({
    this.role,
    this.onStart,
    this.showsResult = true,
    this.onSignInWithEmail,
    super.key,
  });

  /// The permanent role the screen shows, under which a new account is
  /// registered. Without one, a new account is asked for it.
  final AccountRole? role;

  /// Lets the screen's own form drop what it was saying, so two results never
  /// show together.
  final VoidCallback? onStart;

  /// False once the screen's own form was submitted after the last attempt, so
  /// only the form's result shows.
  final bool showsResult;

  /// Offered after an unsuccessful attempt where the screen has no email form.
  final VoidCallback? onSignInWithEmail;

  @override
  ConsumerState<GoogleSignInSection> createState() =>
      _GoogleSignInSectionState();
}

class _GoogleSignInSectionState extends ConsumerState<GoogleSignInSection> {
  GoogleSignInOutcome? _outcome;

  Future<void> _continue() async {
    widget.onStart?.call();
    final outcome = await ref
        .read(accountEntryProvider.notifier)
        .continueWithGoogle(
          role: widget.role,
          language: Localizations.localeOf(context).languageCode,
        );
    if (mounted) setState(() => _outcome = outcome);
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final provider = PaperPassFormat(messages.localeName).identifier('Google');
    ref.listen(accountEntryProvider, (_, next) {
      if (next.isBusy && _outcome != null) setState(() => _outcome = null);
    });
    final status = ref.watch(accountEntryProvider);
    final canMutate = ref.watch(offlineGuardProvider).canMutate;
    final outcome = widget.showsResult ? _outcome : null;
    final note = status == AccountEntryStatus.connectingGoogle
        ? messages.googlePending(provider)
        : switch (outcome) {
            GoogleSignInOutcome.canceled => messages.googleCanceled(provider),
            GoogleSignInOutcome.declined => messages.googleDeclined(provider),
            GoogleSignInOutcome.failed => messages.googleFailed(provider),
            GoogleSignInOutcome.signedIn || null => null,
          };
    final isUnsuccessful =
        outcome != null && outcome != GoogleSignInOutcome.signedIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.sm,
      children: [
        if (note != null)
          InlineStatus(
            text: note,
            isAlert: outcome == GoogleSignInOutcome.failed,
          ),
        GoogleSignInButton(
          onPressed: status.isBusy || !canMutate ? null : _continue,
        ),
        if (widget.onSignInWithEmail case final onSignInWithEmail?
            when isUnsuccessful)
          DawrSecondaryButton(
            label: messages.signInWithEmailAction,
            onPressed: onSignInWithEmail,
          ),
      ],
    );
  }
}
