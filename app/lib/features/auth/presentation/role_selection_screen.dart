import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/auth_validation.dart';
import 'package:dawr/features/auth/domain/session_state.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/features/auth/presentation/account_form.dart';
import 'package:dawr/features/auth/presentation/auth_scaffold.dart';
import 'package:dawr/features/auth/presentation/role_presentation.dart';
import 'package:dawr/features/auth/presentation/sign_out_button.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The permanent role choice. Signed out it leads to registration. Signed in
/// without a profile it is the step that finishes one.
class RoleSelectionScreen extends ConsumerStatefulWidget {
  const RoleSelectionScreen({
    required this.onOpenSettings,
    required this.onContinue,
    required this.onSignIn,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onContinue;
  final VoidCallback onSignIn;

  @override
  ConsumerState<RoleSelectionScreen> createState() =>
      _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends ConsumerState<RoleSelectionScreen> {
  // Kept once seen, so the step doesn't turn into the signed-out choice while
  // it slides away after finishing or signing out.
  AuthUser? _registering;

  @override
  Widget build(BuildContext context) {
    if (ref.watch(sessionStateProvider) case SessionNeedsRole(:final user)) {
      _registering = user;
    }
    return KeyedSubtree(
      key: const Key('dawr_role_selection'),
      child: switch (_registering) {
        final user? => _FinishRegistration(
          user: user,
          onOpenSettings: widget.onOpenSettings,
        ),
        null => _RoleChoice(
          onOpenSettings: widget.onOpenSettings,
          onContinue: widget.onContinue,
          onSignIn: widget.onSignIn,
        ),
      },
    );
  }
}

class _RoleChoice extends ConsumerWidget {
  const _RoleChoice({
    required this.onOpenSettings,
    required this.onContinue,
    required this.onSignIn,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onContinue;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final role = ref.watch(
      registrationDraftProvider.select((draft) => draft.role),
    );
    return AuthScaffold(
      title: messages.roleSelectionTitle,
      body: messages.roleSelectionBody,
      onOpenSettings: onOpenSettings,
      children: [
        const _RoleCards(enabled: true),
        const SizedBox(height: PaperPassMetrics.lg),
        DawrPrimaryButton(
          label: messages.continueAction,
          onPressed: role == null ? null : onContinue,
        ),
        const SizedBox(height: PaperPassMetrics.md),
        AccountPrompt(
          question: messages.haveAccountPrompt,
          action: messages.signInAction,
          onPressed: onSignIn,
        ),
      ],
    );
  }
}

/// Signed in without a profile, as when API-01 never finished or a new Google
/// account shared no name: asks only for what is missing.
class _FinishRegistration extends ConsumerStatefulWidget {
  const _FinishRegistration({required this.user, required this.onOpenSettings});

  final AuthUser user;
  final VoidCallback onOpenSettings;

  @override
  ConsumerState<_FinishRegistration> createState() =>
      _FinishRegistrationState();
}

class _FinishRegistrationState extends ConsumerState<_FinishRegistration> {
  late final TextEditingController _name;
  final _nameFocus = FocusNode();
  bool _showErrors = false;

  // Read once, because the draft is cleared while this step slides away. Set
  // when only the name is missing.
  late final AccountRole? _settledRole;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(registrationDraftProvider);
    _settledRole = draft.nameOnly ? draft.role : null;
    final drafted = draft.displayName;
    _name = TextEditingController(
      text: drafted.isEmpty ? widget.user.displayName : drafted,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _submit(AccountRole role) async {
    setState(() => _showErrors = true);
    if (!isValidDisplayName(_name.text)) return _nameFocus.requestFocus();
    await ref
        .read(accountEntryProvider.notifier)
        .complete(
          role: role,
          displayName: _name.text.trim(),
          language: Localizations.localeOf(context).languageCode,
        );
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final isBusy = ref.watch(accountEntryProvider).isBusy;
    final draft = ref.watch(registrationDraftProvider);
    final settledRole = _settledRole;
    final role = settledRole ?? draft.role;
    final failure = draft.failure;
    final nameRejected = isRejectedField(failure, 'displayName');
    final submit = role == null ? null : () => _submit(role);
    return AuthScaffold(
      title: settledRole == null
          ? messages.resumeTitle
          : messages.nameStepTitle,
      body: settledRole == null
          ? messages.resumeBody
          : messages.nameStepBody(
              PaperPassFormat(messages.localeName).identifier('Google'),
            ),
      onOpenSettings: widget.onOpenSettings,
      busy: isBusy,
      children: [
        if (settledRole == null)
          _RoleCards(enabled: !isBusy)
        else
          ChosenRoleCard(role: settledRole),
        const SizedBox(height: PaperPassMetrics.lg),
        DisplayNameField(
          controller: _name,
          focusNode: _nameFocus,
          error: nameRejected || _showErrors && !isValidDisplayName(_name.text)
              ? messages.nameError
              : null,
          enabled: !isBusy,
          onChanged: (name) {
            final notifier = ref.read(registrationDraftProvider.notifier);
            notifier.rename(name);
            if (nameRejected) notifier.reportFailure(null);
            setState(() {});
          },
          onSubmitted: submit,
        ),
        const SizedBox(height: PaperPassMetrics.lg),
        AccountSubmit(
          label: messages.resumeAction,
          pendingLabel: messages.registerPending,
          offlineReason: messages.resumeOffline,
          failure: failure == null || nameRejected
              ? null
              : failureCopy(messages, failure),
          onSubmit: submit,
        ),
        const SizedBox(height: PaperPassMetrics.lg),
        if (settledRole == null)
          SignOutButton(enabled: !isBusy)
        else
          SignOutButton.cancel(enabled: !isBusy),
      ],
    );
  }
}

/// The two account types, chosen into the registration draft.
class _RoleCards extends ConsumerWidget {
  const _RoleCards({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final chosen = ref.watch(
      registrationDraftProvider.select((draft) => draft.role),
    );
    return RadioGroup<AccountRole>(
      groupValue: chosen,
      onChanged: (role) {
        if (role == null) return;
        ref.read(registrationDraftProvider.notifier).chooseRole(role);
      },
      child: Semantics(
        label: messages.roleGroupLabel,
        child: Column(
          spacing: PaperPassMetrics.md,
          children: [
            for (final role in AccountRole.values)
              DawrRadioTile(
                value: role,
                icon: role.icon,
                label: role.label(messages),
                body: role.description(messages),
                enabled: enabled,
                chosen: role == chosen,
              ),
          ],
        ),
      ),
    );
  }
}
