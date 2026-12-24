import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// How each account type looks and reads wherever it is offered or shown.
extension AccountRolePresentation on AccountRole {
  IconData get icon => switch (this) {
    AccountRole.customer => Icons.confirmation_number_outlined,
    AccountRole.serviceProvider => Icons.storefront_outlined,
  };

  String label(AppLocalizations messages) => switch (this) {
    AccountRole.customer => messages.roleCustomerLabel,
    AccountRole.serviceProvider => messages.roleProviderLabel,
  };

  String description(AppLocalizations messages) => switch (this) {
    AccountRole.customer => messages.roleCustomerBody,
    AccountRole.serviceProvider => messages.roleProviderBody,
  };
}

/// The role an account has or is about to be registered under, which can't
/// change.
class ChosenRoleCard extends StatelessWidget {
  const ChosenRoleCard({required this.role, super.key});

  final AccountRole role;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
                role.icon,
                fill: scheme.surface,
                foreground: scheme.onSurface,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      role.label(messages),
                      style: theme.textTheme.labelLarge,
                    ),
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
