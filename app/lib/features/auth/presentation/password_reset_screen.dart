import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_validation.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/features/auth/presentation/account_form.dart';
import 'package:dawr/features/auth/presentation/auth_scaffold.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asks for a password reset link. Nothing it shows tells whether the email
/// has an account.
class PasswordResetScreen extends ConsumerStatefulWidget {
  const PasswordResetScreen({
    required this.onOpenSettings,
    required this.onBackToSignIn,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onBackToSignIn;

  @override
  ConsumerState<PasswordResetScreen> createState() =>
      _PasswordResetScreenState();
}

class _PasswordResetScreenState extends ConsumerState<PasswordResetScreen> {
  final _email = TextEditingController();
  final _emailFocus = FocusNode();
  bool _showErrors = false;
  bool _sent = false;
  Object? _failure;

  @override
  void dispose() {
    _email.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _showErrors = true;
      _failure = null;
    });
    if (!isValidEmail(_email.text)) return _emailFocus.requestFocus();
    try {
      final sent = await ref
          .read(accountEntryProvider.notifier)
          .requestPasswordReset(_email.text.trim());
      if (sent && mounted) setState(() => _sent = true);
    } catch (failure) {
      if (!mounted) return;
      setState(() => _failure = failure);
      if (isRejectedField(failure, 'email')) {
        // The field takes focus again once it is rebuilt as enabled.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _emailFocus.requestFocus();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: const Key('dawr_password_reset'),
    child: _buildStep(context),
  );

  Widget _buildStep(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    // A page of its own, so the confirmation starts at its title instead of
    // where the form was scrolled to.
    final key = ValueKey(_sent);
    if (_sent) {
      final scheme = Theme.of(context).colorScheme;
      return AuthScaffold(
        key: key,
        title: messages.resetSentTitle,
        body: messages.resetSentBody,
        announcesBody: true,
        onOpenSettings: widget.onOpenSettings,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconBadge(
              Icons.mark_email_read_outlined,
              fill: scheme.surfaceContainer,
              foreground: scheme.onSurface,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.lg),
          DawrPrimaryButton(
            label: messages.backToSignInAction,
            onPressed: widget.onBackToSignIn,
          ),
        ],
      );
    }

    final isBusy = ref.watch(accountEntryProvider).isBusy;
    final emailRejected = isRejectedField(_failure, 'email');
    // One message for every other failure: an adapter's code could tell an
    // unknown email apart.
    final failed = _failure != null && !emailRejected;
    return AuthScaffold(
      key: key,
      title: messages.resetTitle,
      body: messages.resetBody,
      onOpenSettings: widget.onOpenSettings,
      busy: isBusy,
      children: [
        EmailField(
          controller: _email,
          focusNode: _emailFocus,
          hint: messages.resetHint,
          error: emailRejected || (_showErrors && !isValidEmail(_email.text))
              ? messages.emailInvalid
              : null,
          enabled: !isBusy,
          onChanged: (_) => setState(() {
            if (emailRejected) _failure = null;
          }),
          onSubmitted: _submit,
        ),
        const SizedBox(height: PaperPassMetrics.lg),
        AccountSubmit(
          label: failed ? messages.retryAction : messages.resetAction,
          pendingLabel: messages.resetPending,
          offlineReason: messages.resetOffline,
          failure: failed ? messages.resetFailed : null,
          onSubmit: _submit,
        ),
        const SizedBox(height: PaperPassMetrics.md),
        Center(
          child: AccountLink(
            label: messages.backToSignInAction,
            onPressed: isBusy ? null : widget.onBackToSignIn,
          ),
        ),
      ],
    );
  }
}
