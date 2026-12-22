import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> _signOutWithFeedback(BuildContext context, WidgetRef ref) async {
  if (!ref.read(offlineGuardProvider).canMutate) return;
  try {
    await ref.read(authRepositoryProvider).signOut();
  } on ApiFailure catch (failure) {
    if (!context.mounted) return;
    final copy = errorPresenterFor(AppLocalizations.of(context)!)
        .present(failure);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(copy)));
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.errorGeneric)),
    );
  }
}

/// Placeholder shown after sign-in until API-01 role registration completes
/// (replaced by full flow in SPEC-3.2).
class RoleSelectionScreen extends ConsumerWidget {
  const RoleSelectionScreen({required this.onOpenSettings, super.key});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final canMutate = ref.watch(offlineGuardProvider).canMutate;
    return _OnboardingScaffold(
      screenKey: const Key('dawr_role_selection'),
      title: messages.roleSelectionTitle,
      body: messages.roleSelectionBody,
      onOpenSettings: onOpenSettings,
      onSignOut: canMutate ? () => _signOutWithFeedback(context, ref) : null,
      actions: [
        DawrPrimaryButton(
          label: messages.roleCustomerLabel,
          onPressed: !canMutate
              ? null
              : () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(messages.authPlaceholderAction)),
                ),
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        DawrSecondaryButton(
          label: messages.roleProviderLabel,
          onPressed: !canMutate
              ? null
              : () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(messages.authPlaceholderAction)),
                ),
        ),
      ],
    );
  }
}

/// Placeholder shown to Service Providers who have not joined or created an
/// Organization yet (replaced by SPEC-3.3 onboarding).
class ProviderOnboardingScreen extends ConsumerWidget {
  const ProviderOnboardingScreen({required this.onOpenSettings, super.key});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final canMutate = ref.watch(offlineGuardProvider).canMutate;
    return _OnboardingScaffold(
      screenKey: const Key('dawr_provider_onboarding'),
      title: messages.providerOnboardingTitle,
      body: messages.providerOnboardingBody,
      onOpenSettings: onOpenSettings,
      onSignOut: canMutate ? () => _signOutWithFeedback(context, ref) : null,
      actions: [
        DawrPrimaryButton(
          label: messages.createOrganizationAction,
          onPressed: !canMutate
              ? null
              : () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(messages.authPlaceholderAction)),
                ),
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        DawrSecondaryButton(
          label: messages.redeemInviteAction,
          onPressed: !canMutate
              ? null
              : () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(messages.authPlaceholderAction)),
                ),
        ),
      ],
    );
  }
}

class _OnboardingScaffold extends StatelessWidget {
  const _OnboardingScaffold({
    required this.screenKey,
    required this.title,
    required this.body,
    required this.onOpenSettings,
    required this.onSignOut,
    required this.actions,
  });

  final Key screenKey;
  final String title;
  final String body;
  final VoidCallback onOpenSettings;
  final VoidCallback? onSignOut;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      key: screenKey,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DawrLogo(size: 32),
            const SizedBox(width: PaperPassMetrics.sm),
            Flexible(child: Text(messages.appName)),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: PaperPassMetrics.sm),
            child: TextButton.icon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.settings_outlined, size: 20),
              label: Text(messages.settingsTitle),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurface,
                minimumSize: const Size(
                  PaperPassMetrics.minimumTarget,
                  PaperPassMetrics.minimumTarget,
                ),
                textStyle: theme.textTheme.labelLarge,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: PaperPassMetrics.lg),
              Semantics(
                header: true,
                child: Text(title, style: theme.textTheme.headlineLarge),
              ),
              const SizedBox(height: PaperPassMetrics.sm),
              Text(
                body,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.xl),
              ...actions,
              const SizedBox(height: PaperPassMetrics.lg),
              DawrDestructiveButton(
                label: messages.signOutAction,
                onPressed: onSignOut,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
