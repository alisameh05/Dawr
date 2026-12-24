import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether [failure] is the server refusing the value of [field].
bool isRejectedField(Object? failure, String field) =>
    failure is ApiFailure &&
    failure.errorCode == 'invalid_input' &&
    failure.params['field'] == field;

/// The submit button of an account form, under whatever stands in its way:
/// the pending state, the last failure or being offline.
class AccountSubmit extends ConsumerWidget {
  const AccountSubmit({
    required this.label,
    required this.pendingLabel,
    required this.offlineReason,
    required this.onSubmit,
    this.failure,
    this.failureAction,
    super.key,
  });

  final String label;
  final String pendingLabel;
  final String offlineReason;

  /// Null while the form can't be submitted for a reason of its own.
  final VoidCallback? onSubmit;
  final String? failure;
  final Widget? failureAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(accountEntryProvider);
    final isBusy = status.isBusy;
    // Google says its own pending state, next to its button.
    final isSubmitting =
        isBusy && status != AccountEntryStatus.connectingGoogle;
    final connection = ref.watch(offlineGuardProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        if (isSubmitting)
          InlineStatus(text: pendingLabel, isAlert: false)
        else if (!isBusy) ...[
          if (failure case final failure?)
            InlineStatus(text: failure, isAlert: true),
          ?failureAction,
          // The app's offline banner already announces the change.
          if (connection.isOffline)
            InfoNote(icon: Icons.cloud_off_outlined, text: offlineReason),
        ],
        DawrPrimaryButton(
          label: isSubmitting ? pendingLabel : label,
          onPressed: isBusy || !connection.canMutate ? null : onSubmit,
        ),
      ],
    );
  }
}

/// A question and the link that answers it, such as moving to sign-in.
class AccountPrompt extends StatelessWidget {
  const AccountPrompt({
    required this.question,
    required this.action,
    required this.onPressed,
    super.key,
  });

  final String question;
  final String action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          question,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        AccountLink(label: action, onPressed: onPressed),
      ],
    );
  }
}

/// An underlined link that leads away from an account form.
class AccountLink extends StatelessWidget {
  const AccountLink({required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurface,
        textStyle: theme.textTheme.labelLarge?.copyWith(
          decoration: TextDecoration.underline,
        ),
      ),
      child: Text(label),
    );
  }
}

class EmailField extends StatelessWidget {
  const EmailField({
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.enabled,
    required this.onChanged,
    this.hint,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String? hint;
  final String? error;
  final bool enabled;
  final ValueChanged<String> onChanged;

  /// Set where the email is the last field of its form.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => DawrTextField(
    controller: controller,
    focusNode: focusNode,
    label: AppLocalizations.of(context)!.emailLabel,
    hint: hint,
    error: error,
    enabled: enabled,
    keyboardType: TextInputType.emailAddress,
    textInputAction: onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    autofillHints: const [AutofillHints.email],
    textDirection: TextDirection.ltr,
    onChanged: onChanged,
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
  );
}

/// Sits last in its form, so the keyboard's action submits.
class PasswordField extends StatelessWidget {
  const PasswordField({
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.enabled,
    required this.onChanged,
    required this.onSubmitted,
    this.isNew = false,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String? error;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  /// Whether the person is choosing a password rather than recalling one.
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return DawrTextField(
      controller: controller,
      focusNode: focusNode,
      label: messages.passwordLabel,
      hint: isNew
          ? messages.passwordHint(
              PaperPassFormat(messages.localeName)
                  .count(AuthContractLimits.minPasswordLength),
            )
          : null,
      error: error,
      enabled: enabled,
      obscureText: true,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      autofillHints: [
        isNew ? AutofillHints.newPassword : AutofillHints.password,
      ],
      textDirection: TextDirection.ltr,
      onChanged: onChanged,
      onSubmitted: (_) => onSubmitted(),
    );
  }
}

class DisplayNameField extends StatelessWidget {
  const DisplayNameField({
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.enabled,
    required this.onChanged,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String? error;
  final bool enabled;
  final ValueChanged<String> onChanged;

  /// Set where the name is the last field of its form.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    return DawrTextField(
      controller: controller,
      focusNode: focusNode,
      label: messages.nameLabel,
      hint: messages.nameHint(
        format.count(AuthContractLimits.minDisplayNameLength),
        format.count(AuthContractLimits.maxDisplayNameLength),
      ),
      error: error,
      enabled: enabled,
      keyboardType: TextInputType.name,
      textCapitalization: TextCapitalization.words,
      textInputAction: onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      autofillHints: const [AutofillHints.name],
      onChanged: onChanged,
      onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    );
  }
}

/// The three field errors, with their limits in the reader's digits.
extension AccountFieldErrors on AppLocalizations {
  String get nameError {
    final format = PaperPassFormat(localeName);
    return nameInvalid(
      format.count(AuthContractLimits.minDisplayNameLength),
      format.count(AuthContractLimits.maxDisplayNameLength),
    );
  }

  String get passwordError => passwordInvalid(
    PaperPassFormat(localeName).count(AuthContractLimits.minPasswordLength),
  );
}
