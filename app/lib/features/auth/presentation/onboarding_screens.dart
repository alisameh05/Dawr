import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_app_bar.dart';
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
        _RoleCard(
          icon: Icons.confirmation_number_outlined,
          label: messages.roleCustomerLabel,
          body: messages.roleCustomerBody,
          emphasized: true,
          onPressed: !canMutate
              ? null
              : () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(messages.authPlaceholderAction)),
                ),
        ),
        const SizedBox(height: PaperPassMetrics.md),
        _RoleCard(
          icon: Icons.storefront_outlined,
          label: messages.roleProviderLabel,
          body: messages.roleProviderBody,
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
        _WorkspaceCard(
          icon: Icons.domain_add_outlined,
          title: messages.createOrganizationTitle,
          body: messages.createOrganizationBody,
          action: DawrPrimaryButton(
            label: messages.createOrganizationAction,
            onPressed: !canMutate
                ? null
                : () => ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(messages.authPlaceholderAction)),
                  ),
          ),
        ),
        const SizedBox(height: PaperPassMetrics.md),
        _WorkspaceCard(
          icon: Icons.mail_outline_rounded,
          title: messages.redeemInviteTitle,
          body: messages.redeemInviteBody,
          action: DawrSecondaryButton(
            label: messages.redeemInviteAction,
            onPressed: !canMutate
                ? null
                : () => ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(messages.authPlaceholderAction)),
                  ),
          ),
        ),
      ],
    );
  }
}

/// An account type as one button with its explanation.
class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.icon,
    required this.label,
    required this.body,
    required this.onPressed,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final String body;
  final VoidCallback? onPressed;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return OutlinedButton(
      onPressed: onPressed,
      clipBehavior: Clip.none,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
      ),
      child: Row(
        spacing: PaperPassMetrics.md,
        children: [
          IconBadge(
            icon,
            fill: emphasized ? scheme.primary : scheme.surfaceContainer,
            foreground: emphasized ? scheme.onPrimary : scheme.onSurface,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label),
                Text(
                  body,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: onPressed == null ? null : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

/// One way into an Organization: what it means, then its action.
class _WorkspaceCard extends StatelessWidget {
  const _WorkspaceCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.md,
              children: [
                IconBadge(
                  icon,
                  fill: scheme.surfaceContainer,
                  foreground: scheme.onSurface,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.labelLarge),
                      Text(
                        body,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            action,
          ],
        ),
      ),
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
      appBar: AuthAppBar(
        textScaler: MediaQuery.textScalerOf(context),
        onOpenSettings: onOpenSettings,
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
