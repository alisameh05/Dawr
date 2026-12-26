import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Customer shell with three DESIGN.md §10 tabs: Home / History / Account.
class CustomerShellScaffold extends StatelessWidget {
  const CustomerShellScaffold({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return Scaffold(
      key: const Key('dawr_customer_shell'),
      body: navigationShell,
      bottomNavigationBar: DawrNavigationBar(
        semanticLabel: messages.navigationLabel,
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(
          index,
          initialLocation: index == navigationShell.currentIndex,
        ),
        destinations: [
          DawrNavDestination(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
            label: messages.navCustomerHome,
          ),
          DawrNavDestination(
            icon: Icons.history_outlined,
            selectedIcon: Icons.history_rounded,
            label: messages.navCustomerHistory,
          ),
          DawrNavDestination(
            icon: Icons.person_outline_rounded,
            selectedIcon: Icons.person_rounded,
            label: messages.navCustomerAccount,
          ),
        ],
      ),
    );
  }
}

/// Admin shell with four DESIGN.md §10 tabs: Overview / Team / Analytics / Reviews.
class AdminShellScaffold extends StatelessWidget {
  const AdminShellScaffold({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return Scaffold(
      key: const Key('dawr_admin_shell'),
      body: navigationShell,
      bottomNavigationBar: DawrNavigationBar(
        semanticLabel: messages.navigationLabel,
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(
          index,
          initialLocation: index == navigationShell.currentIndex,
        ),
        destinations: [
          DawrNavDestination(
            icon: Icons.dashboard_outlined,
            selectedIcon: Icons.dashboard_rounded,
            label: messages.navAdminOverview,
          ),
          DawrNavDestination(
            icon: Icons.group_outlined,
            selectedIcon: Icons.group_rounded,
            label: messages.navAdminTeam,
          ),
          DawrNavDestination(
            icon: Icons.bar_chart_outlined,
            selectedIcon: Icons.bar_chart_rounded,
            label: messages.navAdminAnalytics,
          ),
          DawrNavDestination(
            icon: Icons.reviews_outlined,
            selectedIcon: Icons.reviews_rounded,
            label: messages.navAdminReviews,
          ),
        ],
      ),
    );
  }
}

/// Staff desk placeholder with no tab bar: Queue switcher and labeled Settings
/// button only (DESIGN.md §10). Admin tabs never appear here.
class StaffDeskScreen extends ConsumerStatefulWidget {
  const StaffDeskScreen({
    required this.onOpenSettings,
    required this.onOpenDetail,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onOpenDetail;

  @override
  ConsumerState<StaffDeskScreen> createState() => _StaffDeskScreenState();
}

class _StaffDeskScreenState extends ConsumerState<StaffDeskScreen> {
  Future<void> _showQueuePicker(
    BuildContext context,
    List<String> queueIds,
    String? activeQueueId,
    String Function(String queueId) queueName,
  ) async {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: PaperPassMetrics.md),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: PaperPassMetrics.pageMargin,
                vertical: PaperPassMetrics.sm,
              ),
              child: Text(
                messages.staffQueueSwitcherLabel,
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (queueIds.isEmpty)
              Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                child: Text(
                  messages.staffNoAssignedQueues,
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else
              for (final queueId in queueIds)
                ListTile(
                  minTileHeight: PaperPassMetrics.minimumTarget,
                  selected: queueId == activeQueueId,
                  title: Text(
                    queueName(queueId),
                    style: theme.textTheme.labelLarge,
                  ),
                  trailing: queueId == activeQueueId
                      ? Icon(
                          Icons.check_rounded,
                          color: theme.colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(queueId),
                ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) {
      ref.read(staffSelectedQueueProvider.notifier).select(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final session = ref.watch(sessionStateProvider);
    final queueIds = switch (session) {
      SessionStaff(:final profile) => profile.assignedQueueIds,
      _ => const <String>[],
    };
    final orgId = switch (session) {
      SessionStaff(:final profile) => profile.orgId,
      _ => null,
    };
    final selectedQueueId = ref.watch(staffSelectedQueueProvider);
    final activeQueueId = queueIds.contains(selectedQueueId)
        ? selectedQueueId
        : queueIds.firstOrNull;
    final queues = orgId == null
        ? null
        : ref.watch(organizationAndQueuesProvider(orgId)).value?.queues;
    // The ID stands in until the Organization read delivers the names.
    String queueName(String queueId) {
      final queue = queues
          ?.where((queue) => queue.queueId == queueId)
          .firstOrNull;
      return queue == null
          ? format.identifier(queueId)
          : BilingualName(
              arabic: queue.nameAr,
              english: queue.nameEn,
            ).resolveLocalized(messages);
    }

    return Scaffold(
      key: const Key('dawr_staff_shell'),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: PaperPassMetrics.pageMargin,
                vertical: PaperPassMetrics.sm,
              ),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: PaperPassMetrics.sm,
                    runSpacing: PaperPassMetrics.xs,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DawrLogo(size: 32, semanticLabel: messages.logoLabel),
                          const SizedBox(width: PaperPassMetrics.sm),
                          Flexible(
                            child: Semantics(
                              header: true,
                              child: Text(
                                messages.staffDeskTitle,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: PaperPassMetrics.xs,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PaperPassMetrics.sm,
                              vertical: PaperPassMetrics.xs,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainer,
                              borderRadius: const BorderRadius.all(
                                Radius.circular(PaperPassMetrics.fullRadius),
                              ),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Text(
                              messages.staffRoleBadge,
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                          _SettingsActionButton(
                            onPressed: widget.onOpenSettings,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: PaperPassMetrics.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      key: const Key('staff_queue_switcher'),
                      onPressed: () => _showQueuePicker(
                        context,
                        queueIds,
                        activeQueueId,
                        queueName,
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(
                          PaperPassMetrics.minimumTarget,
                          PaperPassMetrics.minimumTarget,
                        ),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(PaperPassMetrics.fullRadius),
                          ),
                        ),
                        backgroundColor: scheme.surfaceContainer,
                        side: BorderSide(color: scheme.outline),
                        foregroundColor: scheme.onSurface,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              activeQueueId == null
                                  ? messages.staffQueueSwitcherLabel
                                  : queueName(activeQueueId),
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                          const SizedBox(width: PaperPassMetrics.xs),
                          const Icon(Icons.arrow_drop_down_rounded, size: 20),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: activeQueueId == null || orgId == null
                  ? _StaffDeskPlaceholder(onOpenDetail: widget.onOpenDetail)
                  : StaffQueuePanel(
                      key: ValueKey('$orgId/$activeQueueId'),
                      orgId: orgId,
                      queueId: activeQueueId,
                      notConnected: _StaffDeskPlaceholder(
                        onOpenDetail: widget.onOpenDetail,
                      ),
                      footer: DawrSecondaryButton(
                        label: messages.openDetailPlaceholder,
                        onPressed: widget.onOpenDetail,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Body shown while the desk has no Queue to operate.
class _StaffDeskPlaceholder extends StatelessWidget {
  const _StaffDeskPlaceholder({required this.onOpenDetail});

  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            messages.staffDeskPlaceholder,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.lg),
          DawrSecondaryButton(
            label: messages.openDetailPlaceholder,
            onPressed: onOpenDetail,
          ),
        ],
      ),
    );
  }
}

/// Minimal placeholder screen used for Customer and Admin shell tabs until
/// SPEC-3.2 and SPEC-3.3 deliver the feature screens.
class RoleTabPlaceholderScreen extends ConsumerWidget {
  const RoleTabPlaceholderScreen({
    required this.title,
    required this.body,
    this.content,
    required this.onOpenSettings,
    this.onOpenDetail,
    this.showSignOut = false,
    super.key,
  });

  final String title;
  final String body;
  final Widget? content;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenDetail;
  final bool showSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: PaperPassMetrics.pageMargin,
                  vertical: PaperPassMetrics.sm,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: scheme.outlineVariant),
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DawrLogo(size: 32, semanticLabel: messages.logoLabel),
                        const SizedBox(width: PaperPassMetrics.sm),
                        Flexible(
                          child: Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                      ],
                    ),
                    _SettingsActionButton(onPressed: onOpenSettings),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    content ??
                        Text(
                          body,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    if (onOpenDetail != null) ...[
                      const SizedBox(height: PaperPassMetrics.lg),
                      DawrSecondaryButton(
                        label: messages.openDetailPlaceholder,
                        onPressed: onOpenDetail,
                      ),
                    ],
                    if (showSignOut) ...[
                      const SizedBox(height: PaperPassMetrics.lg),
                      DawrDestructiveButton(
                        label: messages.signOutAction,
                        onPressed: !ref.watch(offlineGuardProvider).canMutate
                            ? null
                            : () async {
                                if (!ref.read(offlineGuardProvider).canMutate) {
                                  return;
                                }
                                try {
                                  await ref
                                      .read(authRepositoryProvider)
                                      .signOut();
                                } on ApiFailure catch (failure) {
                                  if (!context.mounted) return;
                                  final copy = errorPresenterFor(
                                    AppLocalizations.of(context)!,
                                  ).present(failure);
                                  ScaffoldMessenger.of(
                                    context,
                                  ).showSnackBar(SnackBar(content: Text(copy)));
                                } catch (_) {
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        AppLocalizations.of(context)!
                                            .errorGeneric,
                                      ),
                                    ),
                                  );
                                }
                              },
                      ),
                    ],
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

/// Detail placeholder mounted on the root navigator so shell tab bars stay
/// hidden and the AppBar back arrow mirrors in Arabic RTL (DESIGN.md §10).
class DetailPlaceholderScreen extends StatelessWidget {
  const DetailPlaceholderScreen({required this.fallbackRoute, super.key});

  final String fallbackRoute;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      key: const Key('dawr_detail_placeholder'),
      appBar: AppBar(
        leading: BackButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(fallbackRoute);
            }
          },
        ),
        title: Text(messages.detailPlaceholderTitle),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: Text(
            messages.detailPlaceholderBody,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ),
    );
  }
}

class _SettingsActionButton extends StatelessWidget {
  const _SettingsActionButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.settings_outlined, size: 20),
      label: Text(messages.settingsTitle),
      style: TextButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurface,
        minimumSize: const Size(
          PaperPassMetrics.minimumTarget,
          PaperPassMetrics.minimumTarget,
        ),
        textStyle: theme.textTheme.labelLarge,
      ),
    );
  }
}
