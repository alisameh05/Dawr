import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_validation.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/features/auth/presentation/account_form.dart';
import 'package:dawr/features/auth/presentation/auth_scaffold.dart';
import 'package:dawr/features/auth/presentation/google_sign_in_section.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({
    required this.onOpenSettings,
    required this.onCreateAccount,
    required this.onForgotPassword,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onCreateAccount;
  final VoidCallback onForgotPassword;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _showErrors = false;
  Object? _failure;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _showErrors = true;
      _failure = null;
    });
    if (!isValidEmail(_email.text)) return _emailFocus.requestFocus();
    if (!isValidPassword(_password.text)) return _passwordFocus.requestFocus();
    try {
      await ref
          .read(accountEntryProvider.notifier)
          .signIn(email: _email.text.trim(), password: _password.text);
    } catch (failure) {
      if (mounted) setState(() => _failure = failure);
    }
  }

  /// Says nothing about whether the email is registered.
  String? _failureCopy(AppLocalizations messages) => switch (_failure) {
    null => null,
    ApiFailure(errorCode: 'unauthenticated' || 'invalid_input') =>
      messages.signInFailed,
    final failure => failureCopy(messages, failure),
  };

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final isBusy = ref.watch(accountEntryProvider).isBusy;
    void changed(String _) => setState(() {});
    return AuthScaffold(
      key: const Key('dawr_sign_in'),
      title: messages.signInTitle,
      body: messages.signInBody,
      onOpenSettings: widget.onOpenSettings,
      busy: isBusy,
      children: [
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              EmailField(
                controller: _email,
                focusNode: _emailFocus,
                error: _showErrors && !isValidEmail(_email.text)
                    ? messages.emailInvalid
                    : null,
                enabled: !isBusy,
                onChanged: changed,
              ),
              PasswordField(
                controller: _password,
                focusNode: _passwordFocus,
                error: _showErrors && !isValidPassword(_password.text)
                    ? messages.passwordError
                    : null,
                enabled: !isBusy,
                onChanged: changed,
                onSubmitted: _submit,
              ),
            ],
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: AccountLink(
            label: messages.forgotPasswordAction,
            onPressed: isBusy ? null : widget.onForgotPassword,
          ),
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        AccountSubmit(
          label: messages.signInAction,
          pendingLabel: messages.signInPending,
          offlineReason: messages.signInOffline,
          failure: _failureCopy(messages),
          onSubmit: _submit,
        ),
        const SizedBox(height: PaperPassMetrics.md),
        GoogleSignInSection(
          showsResult: !_showErrors,
          onStart: () => setState(() {
            _showErrors = false;
            _failure = null;
          }),
        ),
        const SizedBox(height: PaperPassMetrics.md),
        AccountPrompt(
          question: messages.noAccountPrompt,
          action: messages.createAccountAction,
          onPressed: isBusy ? null : widget.onCreateAccount,
        ),
      ],
    );
  }
}
