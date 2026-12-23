import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/auth_validation.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/features/auth/presentation/account_form.dart';
import 'package:dawr/features/auth/presentation/auth_scaffold.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Creates an email account under the role held in the registration draft.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({
    required this.onOpenSettings,
    required this.onSignIn,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onSignIn;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  // The draft is cleared as soon as the account exists, while this screen is
  // still on its way out, so the form keeps the role it was opened with.
  late final AccountRole _role;
  late final TextEditingController _name;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _showErrors = false;
  Object? _failure;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(registrationDraftProvider);
    _role = draft.role!;
    _name = TextEditingController(text: draft.displayName);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _showErrors = true;
      _failure = null;
    });
    if (!isValidDisplayName(_name.text)) return _nameFocus.requestFocus();
    if (!isValidEmail(_email.text)) return _emailFocus.requestFocus();
    if (!isValidPassword(_password.text)) return _passwordFocus.requestFocus();
    try {
      await ref
          .read(accountEntryProvider.notifier)
          .register(
            role: _role,
            displayName: _name.text.trim(),
            email: _email.text.trim(),
            password: _password.text,
            language: Localizations.localeOf(context).languageCode,
          );
    } catch (failure) {
      if (!mounted) return;
      setState(() => _failure = failure);
      if (isRejectedField(failure, 'password')) {
        // The field takes focus again once it is rebuilt as enabled.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _passwordFocus.requestFocus();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final isBusy = ref.watch(accountEntryProvider) != AccountEntryStatus.idle;
    final passwordRejected = isRejectedField(_failure, 'password');
    final emailRejected = isRejectedField(_failure, 'email');
    void changed(String _) => setState(() {});
    return AuthScaffold(
      key: const Key('dawr_register'),
      title: messages.registerTitle,
      body: messages.registerBody,
      onOpenSettings: widget.onOpenSettings,
      busy: isBusy,
      children: [
        _ChosenRole(role: _role),
        const SizedBox(height: PaperPassMetrics.lg),
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              DisplayNameField(
                controller: _name,
                focusNode: _nameFocus,
                error: _showErrors && !isValidDisplayName(_name.text)
                    ? messages.nameError
                    : null,
                enabled: !isBusy,
                onChanged: (name) {
                  ref.read(registrationDraftProvider.notifier).rename(name);
                  changed(name);
                },
              ),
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
                isNew: true,
                error: _showErrors && !isValidPassword(_password.text)
                    ? messages.passwordError
                    : passwordRejected
                    ? messages.passwordRejected
                    : null,
                enabled: !isBusy,
                onChanged: (_) => setState(() {
                  if (passwordRejected) _failure = null;
                }),
                onSubmitted: _submit,
              ),
            ],
          ),
        ),
        const SizedBox(height: PaperPassMetrics.lg),
        AccountSubmit(
          label: switch (_role) {
            AccountRole.customer => messages.registerCustomerAction,
            AccountRole.serviceProvider => messages.registerProviderAction,
          },
          pendingLabel: messages.registerPending,
          offlineReason: messages.registerOffline,
          failure: switch (_failure) {
            null => null,
            _ when passwordRejected => null,
            _ when emailRejected => messages.registerEmailRejected,
            final failure => failureCopy(messages, failure),
          },
          failureAction: emailRejected
              ? DawrSecondaryButton(
                  label: messages.signInInsteadAction,
                  onPressed: widget.onSignIn,
                )
              : null,
          onSubmit: _submit,
        ),
        const SizedBox(height: PaperPassMetrics.md),
        AccountPrompt(
          question: messages.haveAccountPrompt,
          action: messages.signInAction,
          onPressed: isBusy ? null : widget.onSignIn,
        ),
      ],
    );
  }
}

class _ChosenRole extends StatelessWidget {
  const _ChosenRole({required this.role});

  final AccountRole role;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (icon, label) = switch (role) {
      AccountRole.customer => (
        Icons.confirmation_number_outlined,
        messages.roleCustomerLabel,
      ),
      AccountRole.serviceProvider => (
        Icons.storefront_outlined,
        messages.roleProviderLabel,
      ),
    };
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.md),
          child: Row(
            spacing: PaperPassMetrics.md,
            children: [
              IconBadge(
                icon,
                fill: scheme.surface,
                foreground: scheme.onSurface,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.labelLarge),
                    Text(
                      messages.rolePermanentNote,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
