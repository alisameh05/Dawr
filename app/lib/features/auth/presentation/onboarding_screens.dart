import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/features/auth/presentation/auth_scaffold.dart';
import 'package:dawr/features/auth/presentation/sign_out_button.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Entry screen shown to Service Providers who have not joined or created an
/// Organization yet.
class ProviderOnboardingScreen extends ConsumerWidget {
  const ProviderOnboardingScreen({
    required this.onOpenSettings,
    this.onCreateOrganization,
    this.onJoinWithInvite,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback? onCreateOrganization;
  final VoidCallback? onJoinWithInvite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final canMutate = ref.watch(offlineGuardProvider).canMutate;
    final sessionUid = ref.watch(
      sessionStateProvider.select((session) => session.profile?.uid),
    );
    final endedForUid = ref.watch(accessEndedNoticeProvider);
    final showAccessEnded = endedForUid != null && endedForUid == sessionUid;
    return AuthScaffold(
      key: const Key('dawr_provider_onboarding'),
      title: messages.providerOnboardingTitle,
      body: messages.providerOnboardingBody,
      onOpenSettings: onOpenSettings,
      children: [
        if (showAccessEnded) ...[
          const _AccessEndedBanner(),
          const SizedBox(height: PaperPassMetrics.md),
        ],
        _WorkspaceCard(
          icon: Icons.domain_add_outlined,
          title: messages.createOrganizationTitle,
          body: messages.createOrganizationBody,
          action: DawrPrimaryButton(
            key: const Key('provider_create_org_action'),
            label: messages.createOrganizationAction,
            onPressed: !canMutate
                ? null
                : onCreateOrganization ??
                      () => ScaffoldMessenger.of(context).showSnackBar(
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
                : onJoinWithInvite ??
                      () => ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(messages.authPlaceholderAction)),
                      ),
          ),
        ),
        const SizedBox(height: PaperPassMetrics.lg),
        const SignOutButton(),
      ],
    );
  }
}

/// One-time in-session banner telling a removed Service Provider that their
/// Organization membership ended and they can start again (R-04, story 53).
class _AccessEndedBanner extends StatelessWidget {
  const _AccessEndedBanner();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      key: const Key('provider_access_ended_banner'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.md,
          children: [
            IconBadge(
              Icons.info_outline_rounded,
              fill: scheme.surface,
              foreground: scheme.onSurface,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: PaperPassMetrics.xs,
                children: [
                  Semantics(
                    role: SemanticsRole.status,
                    container: true,
                    explicitChildNodes: true,
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        messages.providerAccessEndedTitle,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                  Text(
                    messages.providerAccessEndedBody,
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
