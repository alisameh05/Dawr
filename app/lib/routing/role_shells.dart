import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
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

/// Staff desk with no tab bar: Queue switcher and labeled Settings button
/// only (DESIGN.md §10). Admin tabs never appear here.
class StaffDeskScreen extends ConsumerStatefulWidget {
  const StaffDeskScreen({
    required this.onOpenSettings,
    this.onOpenPoster,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final void Function(String queueId)? onOpenPoster;

  @override
  ConsumerState<StaffDeskScreen> createState() => _StaffDeskScreenState();
}

class _StaffDeskScreenState extends ConsumerState<StaffDeskScreen> {
  bool _pickerOpen = false;
  List<String>? _lastVisibleQueueIds;
  String? _lastActiveQueueId;
  String? _lastOrgId;

  List<String> _computeVisibleQueueIds(
    List<String> assignedIds,
    List<QueueConfig>? queues,
  ) => queues == null
      ? assignedIds
      : assignedIds
            .where((id) => queues.any((q) => q.queueId == id && !q.archived))
            .toList();

  void _reconcileQueues(String? orgId, List<String> nextVisible) {
    if (orgId != _lastOrgId) {
      _lastOrgId = orgId;
      _lastVisibleQueueIds = nextVisible;
      _lastActiveQueueId = nextVisible.firstOrNull;
      return;
    }
    final prevVisible = _lastVisibleQueueIds;
    final prevActive = _lastActiveQueueId;
    final selected = ref.read(staffSelectedQueueProvider);
    final selectedLost = selected != null && !nextVisible.contains(selected);
    final activeLost = prevActive != null && !nextVisible.contains(prevActive);
    final pickerStale =
        _pickerOpen &&
        prevVisible != null &&
        prevVisible.join('\u0000') != nextVisible.join('\u0000');
    _lastVisibleQueueIds = nextVisible;
    _lastActiveQueueId = nextVisible.contains(selected)
        ? selected
        : nextVisible.firstOrNull;
    if (activeLost || pickerStale) {
      if (mounted) dismissOpenOverlays(context);
    }
    if (activeLost || selectedLost) {
      ref.read(staffSelectedQueueProvider.notifier).select(null);
    }
  }

  Future<void> _showQueuePicker(
    BuildContext context,
    List<String> queueIds,
    String? activeQueueId,
    String Function(String queueId) queueName,
  ) async {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    _pickerOpen = true;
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
    _pickerOpen = false;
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
    final assignedQueueIds = switch (session) {
      SessionStaff(:final profile) => profile.assignedQueueIds,
      _ => const <String>[],
    };
    final orgId = switch (session) {
      SessionStaff(:final profile) => profile.orgId,
      _ => null,
    };
    final queuesAsync = orgId == null
        ? null
        : ref.watch(organizationAndQueuesProvider(orgId));
    final queues = switch (queuesAsync) {
      AsyncData(:final value) => value.queues,
      _ => null,
    };

    // Reconcile when either API-22 (profile) or API-25 (Organization/Queues)
    // removes or archives a Queue so an open picker closes and any removed
    // selection clears regardless of which stream emits first.
    ref.listen<SessionState>(sessionStateProvider, (_, next) {
      final nextOrgId = switch (next) {
        SessionStaff(:final profile) => profile.orgId,
        _ => null,
      };
      if (next is! SessionStaff) return;
      final currentQueues = nextOrgId == null
          ? null
          : switch (ref.read(organizationAndQueuesProvider(nextOrgId))) {
              AsyncData(:final value) => value.queues,
              _ => null,
            };
      _reconcileQueues(
        nextOrgId,
        _computeVisibleQueueIds(next.profile.assignedQueueIds, currentQueues),
      );
    });
    if (orgId != null) {
      ref.listen<AsyncValue<OrganizationAndQueues>>(
        organizationAndQueuesProvider(orgId),
        (_, next) {
          if (next case AsyncData(:final value)) {
            final currentSession = ref.read(sessionStateProvider);
            if (currentSession is! SessionStaff ||
                currentSession.profile.orgId != orgId) {
              return;
            }
            _reconcileQueues(
              orgId,
              _computeVisibleQueueIds(
                currentSession.profile.assignedQueueIds,
                value.queues,
              ),
            );
          }
        },
      );
    }

    // Once API-25 loads, exclude any Queue that is no longer active/assigned.
    final queueIds = _computeVisibleQueueIds(assignedQueueIds, queues);
    final selectedQueueId = ref.watch(staffSelectedQueueProvider);
    final activeQueueId = queueIds.contains(selectedQueueId)
        ? selectedQueueId
        : queueIds.firstOrNull;
    _lastOrgId = orgId;
    _lastVisibleQueueIds = queueIds;
    _lastActiveQueueId = activeQueueId;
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
                  if (queueIds.isNotEmpty) ...[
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
                ],
              ),
            ),
            Expanded(
              child: orgId == null || activeQueueId == null
                  ? const _StaffNoQueuesState()
                  : StaffQueuePanel(
                      key: ValueKey('$orgId/$activeQueueId'),
                      orgId: orgId,
                      queueId: activeQueueId,
                      notConnected: const QueueUnavailableView(),
                      footer: widget.onOpenPoster == null
                          ? null
                          : DawrSecondaryButton(
                              key: const Key('staff_open_poster'),
                              label: messages.staffOpenPosterAction,
                              onPressed: () =>
                                  widget.onOpenPoster!(activeQueueId),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Empty state for Staff with no assigned Queues (story 55).
class _StaffNoQueuesState extends StatelessWidget {
  const _StaffNoQueuesState();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      key: const Key('staff_no_assigned_queues'),
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: TicketMessageState(
        icon: Icons.assignment_outlined,
        title: messages.staffNoAssignedQueuesTitle,
        body: messages.staffNoAssignedQueuesBody,
        announce: false,
      ),
    );
  }
}

/// Admin detail screen wrapping the shared [StaffQueuePanel] so Admins can
/// operate any non-archived Queue without duplicating the desk. Mounted on the
/// root navigator so the Admin bottom tab bar stays hidden.
class AdminQueueDeskScreen extends ConsumerStatefulWidget {
  const AdminQueueDeskScreen({
    required this.orgId,
    required this.queueId,
    required this.onBack,
    super.key,
  });

  final String? orgId;
  final String queueId;
  final VoidCallback onBack;

  @override
  ConsumerState<AdminQueueDeskScreen> createState() =>
      _AdminQueueDeskScreenState();
}

class _AdminQueueDeskScreenState extends ConsumerState<AdminQueueDeskScreen> {
  bool _accessLost = false;

  @override
  void didUpdateWidget(AdminQueueDeskScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId ||
        oldWidget.queueId != widget.queueId) {
      _accessLost = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final orgId = widget.orgId;
    final queue = _accessLost || orgId == null
        ? null
        : switch (ref.watch(organizationAndQueuesProvider(orgId))) {
            AsyncData(:final value) =>
              value.queues
                  .where((q) => q.queueId == widget.queueId && !q.archived)
                  .firstOrNull,
            _ => null,
          };
    // Never name an unknown, archived or unauthorized Queue.
    final title = queue == null
        ? messages.adminQueueDeskTitle
        : BilingualName(
            arabic: queue.nameAr,
            english: queue.nameEn,
          ).resolveLocalized(messages);

    return Scaffold(
      key: const Key('admin_queue_desk_screen'),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: PaperPassMetrics.xs,
                vertical: PaperPassMetrics.xs,
              ),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  BackButton(
                    key: const Key('admin_queue_desk_back'),
                    onPressed: widget.onBack,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: PaperPassMetrics.pageMargin,
                        top: PaperPassMetrics.xs,
                        bottom: PaperPassMetrics.xs,
                      ),
                      child: Semantics(
                        header: true,
                        child: Text(title, style: theme.textTheme.titleMedium),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: orgId == null
                  ? QueueUnavailableView(onBack: widget.onBack)
                  : StaffQueuePanel(
                      key: ValueKey('$orgId/${widget.queueId}'),
                      orgId: orgId,
                      queueId: widget.queueId,
                      notConnected: QueueUnavailableView(onBack: widget.onBack),
                      onAccessChanged: (lost) {
                        if (_accessLost != lost && mounted) {
                          setState(() => _accessLost = lost);
                        }
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Minimal placeholder screen used for Customer and Admin shell tabs until
/// SPEC-3.2 and SPEC-3.3 deliver the feature screens.
class RoleTabPlaceholderScreen extends StatelessWidget {
  const RoleTabPlaceholderScreen({
    required this.title,
    required this.body,
    this.content,
    required this.onOpenSettings,
    super.key,
  });

  final String title;
  final String body;
  final Widget? content;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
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
