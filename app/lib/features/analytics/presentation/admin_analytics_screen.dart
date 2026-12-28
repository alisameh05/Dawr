import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/analytics/domain/analytics_repository.dart';
import 'package:dawr/features/analytics/domain/analytics_summary.dart';
import 'package:dawr/features/analytics/presentation/analytics_providers.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Full Admin Analytics tab backed by [AnalyticsRepository] and live Queue
/// metadata including archived Queues (API-29, API-25, PRD R-19, TR-10).
class AdminAnalyticsScreen extends ConsumerStatefulWidget {
  const AdminAnalyticsScreen({
    required this.orgId,
    required this.onOpenSettings,
    super.key,
  });

  final String orgId;
  final VoidCallback onOpenSettings;

  @override
  ConsumerState<AdminAnalyticsScreen> createState() =>
      _AdminAnalyticsScreenState();
}

class _AdminAnalyticsScreenState extends ConsumerState<AdminAnalyticsScreen>
    with WidgetsBindingObserver {
  AnalyticsDateRange _range = AnalyticsDateRange.today;
  String? _selectedQueueId;
  late String _todayCairo;
  Timer? _midnightTimer;

  @override
  void initState() {
    super.initState();
    _todayCairo = CairoTime.dateString(ref.read(clockProvider).now());
    _scheduleMidnightRefresh();
    WidgetsBinding.instance.addObserver(this);
  }

  void _scheduleMidnightRefresh() {
    _midnightTimer?.cancel();
    final now = ref.read(clockProvider).now().toUtc();
    final nextMidnight = CairoTime.staffReadableUntil(_todayCairo);
    final delay = nextMidnight.difference(now);
    _midnightTimer = Timer(delay <= Duration.zero ? Duration.zero : delay, () {
      if (!mounted) return;
      _refreshCairoDate();
    });
  }

  void _refreshCairoDate() {
    final currentCairo = CairoTime.dateString(ref.read(clockProvider).now());
    if (currentCairo != _todayCairo) {
      setState(() => _todayCairo = currentCairo);
    }
    _scheduleMidnightRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _refreshCairoDate();
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String _queueName(
    QueueConfig? queue,
    AppLocalizations messages, {
    String? fallback,
  }) => queue == null
      ? (fallback ?? messages.unnamedPlaceholder)
      : BilingualName(
          arabic: queue.nameAr,
          english: queue.nameEn,
        ).resolveLocalized(messages);

  AnimationStyle? _sheetAnimationStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : null;

  void _selectRange(AnalyticsDateRange range) {
    final currentCairo = CairoTime.dateString(ref.read(clockProvider).now());
    final dayChanged = currentCairo != _todayCairo;
    if (_range == range && !dayChanged) return;
    setState(() {
      _range = range;
      _todayCairo = currentCairo;
    });
    if (dayChanged) _scheduleMidnightRefresh();
  }

  void _selectQueue(String? queueId) {
    final currentCairo = CairoTime.dateString(ref.read(clockProvider).now());
    final dayChanged = currentCairo != _todayCairo;
    if (_selectedQueueId == queueId && !dayChanged) return;
    setState(() {
      _selectedQueueId = queueId;
      _todayCairo = currentCairo;
    });
    if (dayChanged) _scheduleMidnightRefresh();
  }

  Future<void> _showQueuePicker(
    BuildContext context,
    List<QueueConfig> queues,
  ) async {
    final messages = AppLocalizations.of(context)!;
    final activeQueues = queues.where((q) => !q.archived).toList();
    final archivedQueues = queues.where((q) => q.archived).toList();

    final result = await showModalBottomSheet<({String? queueId})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: _sheetAnimationStyle(context),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return ConstrainedBox(
          key: const Key('analytics_queue_picker_sheet'),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetHeader(
                  title: messages.analyticsQueuePickerTitle,
                  closeLabel: messages.analyticsCloseSheet,
                  onClose: () => Navigator.of(sheetContext).pop(),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                _QueueOptionTile(
                  key: const Key('analytics_queue_option_all'),
                  label: messages.analyticsFilterAllQueues,
                  icon: Icons.layers_outlined,
                  selected: _selectedQueueId == null,
                  onTap: () => Navigator.of(sheetContext).pop((queueId: null)),
                ),
                for (final queue in activeQueues)
                  _QueueOptionTile(
                    key: Key('analytics_queue_option_${queue.queueId}'),
                    label: _queueName(queue, messages),
                    icon: Icons.confirmation_number_outlined,
                    selected: _selectedQueueId == queue.queueId,
                    onTap: () =>
                        Navigator.of(sheetContext)
                            .pop((queueId: queue.queueId)),
                  ),
                if (archivedQueues.isNotEmpty) ...[
                  Divider(
                    height: PaperPassMetrics.lg,
                    color: scheme.outlineVariant,
                  ),
                  Text(
                    messages.analyticsHistoryOnly,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: PaperPassMetrics.xs),
                  for (final queue in archivedQueues)
                    _QueueOptionTile(
                      key: Key('analytics_queue_option_${queue.queueId}'),
                      label: _queueName(queue, messages),
                      subtitle: messages.analyticsHistoryOnly,
                      icon: Icons.archive_outlined,
                      selected: _selectedQueueId == queue.queueId,
                      onTap: () =>
                          Navigator.of(sheetContext)
                              .pop((queueId: queue.queueId)),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );

    if (result != null && mounted) {
      _selectQueue(result.queueId);
    }
  }

  Future<void> _showHowCalculated(
    BuildContext context,
    AnalyticsSummary summary,
    PaperPassFormat format,
  ) async {
    final messages = AppLocalizations.of(context)!;
    final completed = format.count(summary.completedCount);
    final autoClosed = format.count(summary.autoClosedCount);
    final totalServed = format.count(summary.totalServed);
    final missed = format.count(summary.missedCount);
    final canceled = format.count(summary.canceledCount);
    final eligible = format.count(summary.eligibleOutcomeCount);

    final waitFormula = summary.avgWaitMinutes == null
        ? messages.analyticsMathAvgWaitUnavailable
        : messages.analyticsMathAvgWaitFormula(
            format.averageMinutes(summary.totalWaitSeconds / 60),
            format.count(summary.waitSampleCount),
            format.averageMinutes(summary.avgWaitMinutes!),
          );
    final serviceFormula = summary.avgServiceMinutes == null
        ? messages.analyticsMathAvgServiceUnavailable
        : messages.analyticsMathAvgServiceFormula(
            format.averageMinutes(summary.totalValidServiceSeconds / 60),
            format.count(summary.validServiceSampleCount),
            format.averageMinutes(summary.avgServiceMinutes!),
          );
    final completionFormula = summary.completionRatePercent == null
        ? messages.analyticsMathNoEligible
        : messages.analyticsMathCompletionFormula(
            completed,
            missed,
            canceled,
            eligible,
            format.percent(summary.completionRatePercent!),
          );
    final missedFormula = summary.missedRatePercent == null
        ? messages.analyticsMathNoEligible
        : messages.analyticsMathMissedFormula(
            missed,
            completed,
            canceled,
            eligible,
            format.percent(summary.missedRatePercent!),
          );

    final entries = [
      (
        title: messages.analyticsServedLabel,
        body: messages.analyticsMathServedFormula(
          completed,
          autoClosed,
          totalServed,
        ),
      ),
      (title: messages.analyticsAvgWaitLabel, body: waitFormula),
      (title: messages.analyticsAvgServiceLabel, body: serviceFormula),
      (title: messages.analyticsCompletionRateLabel, body: completionFormula),
      (title: messages.analyticsMissedLabel, body: missedFormula),
      (
        title: messages.analyticsCanceledLabel,
        body: messages.analyticsMathCanceledFormula(canceled),
      ),
      (
        title: messages.hourlyBarsTitle,
        body: messages.analyticsMathPeakFormula,
      ),
    ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: _sheetAnimationStyle(context),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return ConstrainedBox(
          key: const Key('analytics_math_sheet'),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetHeader(
                  title: messages.analyticsHowCalculatedTitle,
                  closeLabel: messages.analyticsCloseSheet,
                  onClose: () => Navigator.of(sheetContext).pop(),
                ),
                const SizedBox(height: PaperPassMetrics.md),
                for (final (:title, :body) in entries) ...[
                  Text(
                    title,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: PaperPassMetrics.xs),
                  Text(
                    body,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Divider(
                    height: PaperPassMetrics.lg,
                    color: scheme.outlineVariant,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showAllHours(
    BuildContext context,
    AnalyticsSummary summary,
    PaperPassFormat format,
  ) async {
    final messages = AppLocalizations.of(context)!;
    final peakHour = summary.peakHour;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: _sheetAnimationStyle(context),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return ConstrainedBox(
          key: const Key('analytics_all_hours_sheet'),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  PaperPassMetrics.pageMargin,
                  PaperPassMetrics.pageMargin,
                  PaperPassMetrics.pageMargin,
                  PaperPassMetrics.sm,
                ),
                child: _SheetHeader(
                  title: messages.analyticsAllHoursTitle,
                  closeLabel: messages.analyticsCloseSheet,
                  onClose: () => Navigator.of(sheetContext).pop(),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    PaperPassMetrics.pageMargin,
                    0,
                    PaperPassMetrics.pageMargin,
                    PaperPassMetrics.pageMargin,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var hour = 0; hour < 24; hour++) ...[
                        _HourListRow(
                          key: Key(
                            'analytics_hour_row_${hour.toString().padLeft(2, '0')}',
                          ),
                          hourLabel: format.cairoHour(hour),
                          countLabel: messages.analyticsHoursServedCount(
                            summary.hourlyCounts[CairoTime.allHourKeys[hour]] ??
                                0,
                            format.count(
                              summary.hourlyCounts[CairoTime
                                      .allHourKeys[hour]] ??
                                  0,
                            ),
                          ),
                          isPeak: peakHour == hour,
                          peakLabel: messages.analyticsPeakBadge,
                        ),
                        if (hour < 23)
                          Divider(height: 1, color: scheme.outlineVariant),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final session = ref.watch(sessionStateProvider);
    final repo = ref.watch(analyticsRepositoryProvider);
    if (session is! SessionAdmin || repo == null) {
      return const SizedBox.shrink();
    }

    final orgAsync = ref.watch(organizationAllQueuesProvider(widget.orgId));
    final orgData = orgAsync.hasValue ? orgAsync.requireValue : null;
    final queues = orgData?.queues ?? const <QueueConfig>[];
    final venueName = orgData == null
        ? null
        : BilingualName(
            arabic: orgData.organization.nameAr,
            english: orgData.organization.nameEn,
          ).resolveLocalized(messages);

    final selectedQueue = _selectedQueueId == null
        ? null
        : queues.where((q) => q.queueId == _selectedQueueId).firstOrNull;
    final bounds = _range.boundsEndingAt(_todayCairo);
    final queryKey = (
      repository: repo,
      orgId: widget.orgId,
      queueId: _selectedQueueId,
      startDateCairo: bounds.startDateCairo,
      endDateCairo: bounds.endDateCairo,
    );
    final statsAsync = ref.watch(dailyQueueStatsProvider(queryKey));

    final dateRangeText = _range == AnalyticsDateRange.today
        ? format.monthDay(CairoTime.toDateWallClock(bounds.endDateCairo))
        : '${format.monthDay(CairoTime.toDateWallClock(bounds.startDateCairo))} – '
              '${format.monthDay(CairoTime.toDateWallClock(bounds.endDateCairo))}';

    final selectedQueueLabel = _selectedQueueId == null
        ? messages.analyticsFilterAllQueues
        : _queueName(selectedQueue, messages);

    return Scaffold(
      key: const Key('admin_analytics_screen'),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          key: const Key('admin_analytics_scroll'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AnalyticsHeader(
                title: messages.navAdminAnalytics,
                venueName: venueName,
                onOpenSettings: widget.onOpenSettings,
              ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
                  child: Padding(
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Filters remain visible and keep their values across
                        // loading, empty, and error states.
                        Wrap(
                          spacing: PaperPassMetrics.sm,
                          runSpacing: PaperPassMetrics.xs,
                          children: [
                            ChoiceChip(
                              key: const Key('analytics_range_today'),
                              label: Text(messages.analyticsRangeToday),
                              selected: _range == AnalyticsDateRange.today,
                              onSelected: (_) =>
                                  _selectRange(AnalyticsDateRange.today),
                            ),
                            ChoiceChip(
                              key: const Key('analytics_range_7d'),
                              label: Text(messages.analyticsRangeLast7Days),
                              selected: _range == AnalyticsDateRange.last7Days,
                              onSelected: (_) =>
                                  _selectRange(AnalyticsDateRange.last7Days),
                            ),
                            ChoiceChip(
                              key: const Key('analytics_range_30d'),
                              label: Text(messages.analyticsRangeLast30Days),
                              selected: _range == AnalyticsDateRange.last30Days,
                              onSelected: (_) =>
                                  _selectRange(AnalyticsDateRange.last30Days),
                            ),
                          ],
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
                        _QueueFilterButton(
                          key: const Key('analytics_queue_filter'),
                          label: messages.analyticsFilterQueueLabel,
                          value: selectedQueueLabel,
                          archived: selectedQueue?.archived ?? false,
                          historyOnlyLabel: messages.analyticsHistoryOnly,
                          onPressed: queues.isEmpty && !orgAsync.hasValue
                              ? null
                              : () => _showQueuePicker(context, queues),
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: PaperPassMetrics.sm,
                          runSpacing: PaperPassMetrics.xs,
                          children: [
                            Text(
                              dateRangeText,
                              key: const Key('analytics_date_range'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (_selectedQueueId != null)
                              TextButton(
                                key: const Key('analytics_view_all_queues'),
                                onPressed: () => _selectQueue(null),
                                style: TextButton.styleFrom(
                                  foregroundColor: scheme.onSurface,
                                ),
                                child: Text(messages.analyticsViewAllQueues),
                              ),
                          ],
                        ),
                        if (orgAsync.hasError) ...[
                          const SizedBox(height: PaperPassMetrics.sm),
                          InlineStatus(
                            key: const Key('analytics_queue_list_error'),
                            isAlert: true,
                            text: messages.analyticsQueueListError,
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton(
                              key: const Key('analytics_queue_list_retry'),
                              onPressed: () => ref.invalidate(
                                organizationAllQueuesProvider(widget.orgId),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: scheme.onSurface,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: PaperPassMetrics.sm,
                                  vertical: PaperPassMetrics.xs,
                                ),
                              ),
                              child: Text(messages.ticketRetry),
                            ),
                          ),
                        ],
                        if (selectedQueue?.archived ?? false) ...[
                          const SizedBox(height: PaperPassMetrics.sm),
                          InfoNote(
                            key: const Key('analytics_archived_banner'),
                            icon: Icons.archive_outlined,
                            text: messages.analyticsArchivedBanner,
                          ),
                        ],
                        const SizedBox(height: PaperPassMetrics.md),
                        if (statsAsync.isLoading)
                          TicketSkeleton(
                            key: const Key('analytics_loading'),
                            label: messages.analyticsLoading,
                          )
                        else if (statsAsync.hasError)
                          TicketRetry(
                            key: const Key('analytics_error'),
                            message: failureCopy(messages, statsAsync.error!),
                            retry: () {
                              final currentCairo = CairoTime.dateString(
                                ref.read(clockProvider).now(),
                              );
                              if (currentCairo != _todayCairo) {
                                setState(() => _todayCairo = currentCairo);
                                _scheduleMidnightRefresh();
                                return;
                              }
                              ref.invalidate(dailyQueueStatsProvider(queryKey));
                            },
                          )
                        else
                          _buildContent(
                            context,
                            messages,
                            format,
                            statsAsync.requireValue,
                            queues,
                            hasQueueList: orgAsync.hasValue,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AppLocalizations messages,
    PaperPassFormat format,
    List<DailyQueueStats> stats,
    List<QueueConfig> queues, {
    required bool hasQueueList,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = AnalyticsSummary.fromStats(stats);

    if (!summary.hasActivity) {
      return Container(
        key: const Key('analytics_empty'),
        padding: const EdgeInsets.all(PaperPassMetrics.lg),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: const BorderRadius.all(
            Radius.circular(PaperPassMetrics.largeRadius),
          ),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                messages.analyticsEmpty,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.xs),
            Text(
              messages.analyticsEmptyHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final peakHour = summary.peakHour;
    final peakSummaryText = peakHour == null
        ? messages.analyticsPeakHourNone
        : messages.analyticsPeakHourSummary(
            format.cairoHour(peakHour),
            messages.analyticsHoursServedCount(
              summary.peakHourCount,
              format.count(summary.peakHourCount),
            ),
          );

    final comparison = _selectedQueueId == null && hasQueueList
        ? AnalyticsComparison.fromStats(stats: stats, queues: queues)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReportHero(summary: summary, format: format),
        const SizedBox(height: PaperPassMetrics.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('analytics_math_button'),
            onPressed: () => _showHowCalculated(context, summary, format),
            style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
            icon: const Icon(Icons.calculate_outlined, size: 20),
            label: Text(messages.analyticsHowCalculatedAction),
          ),
        ),
        const SizedBox(height: PaperPassMetrics.md),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: PaperPassMetrics.sm,
          runSpacing: PaperPassMetrics.xs,
          children: [
            Text(
              peakSummaryText,
              key: const Key('analytics_peak_hour'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextButton.icon(
              key: const Key('analytics_all_hours_button'),
              onPressed: () => _showAllHours(context, summary, format),
              style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
              icon: const Icon(Icons.list_alt_rounded, size: 20),
              label: Text(messages.analyticsAllHoursAction),
            ),
          ],
        ),
        const SizedBox(height: PaperPassMetrics.xs),
        DawrHourlyBars(
          key: ValueKey((_selectedQueueId, _range, _todayCairo)),
          hourlyCounts: summary.hourlyCounts,
        ),
        if (comparison != null) ...[
          const SizedBox(height: PaperPassMetrics.lg),
          _CompareQueuesCard(
            key: const Key('analytics_compare_section'),
            comparison: comparison,
            format: format,
            queueName: (row) => _queueName(row.queue, messages),
            onSelectQueue: _selectQueue,
          ),
        ],
      ],
    );
  }
}

class _AnalyticsHeader extends StatelessWidget {
  const _AnalyticsHeader({
    required this.title,
    required this.venueName,
    required this.onOpenSettings,
  });

  final String title;
  final String? venueName;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.pageMargin,
        vertical: PaperPassMetrics.sm,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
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
                      child: Text(title, style: theme.textTheme.titleMedium),
                    ),
                  ),
                ],
              ),
              TextButton.icon(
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
            ],
          ),
          if (venueName case final venue?) ...[
            const SizedBox(height: PaperPassMetrics.xs),
            Text(
              venue,
              key: const Key('analytics_venue_name'),
              softWrap: true,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QueueFilterButton extends StatelessWidget {
  const _QueueFilterButton({
    required this.label,
    required this.value,
    required this.archived,
    required this.historyOnlyLabel,
    required this.onPressed,
    super.key,
  });

  final String label;
  final String value;
  final bool archived;
  final String historyOnlyLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final semanticLabel = archived
        ? '$label: $value ($historyOnlyLabel)'
        : '$label: $value';

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsets.symmetric(
              horizontal: PaperPassMetrics.md,
              vertical: PaperPassMetrics.sm,
            ),
            minimumSize: const Size(
              PaperPassMetrics.minimumTarget,
              PaperPassMetrics.minimumTarget,
            ),
          ),
          child: Row(
            children: [
              Icon(
                archived ? Icons.archive_outlined : Icons.filter_list_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: PaperPassMetrics.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      archived ? '$value · $historyOnlyLabel' : value,
                      softWrap: true,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.expand_more, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueOptionTile extends StatelessWidget {
  const _QueueOptionTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.subtitle,
    super.key,
  });

  final String label;
  final String? subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.mediumPlusRadius),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: PaperPassMetrics.minimumTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PaperPassMetrics.sm,
              vertical: PaperPassMetrics.sm,
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: PaperPassMetrics.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        softWrap: true,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (subtitle case final sub?)
                        Text(
                          sub,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(Icons.check_rounded, size: 20, color: scheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// People served first (with completed / auto-closed split), then wait,
/// service time, completion rate, missed (count and rate) and canceled.
class _ReportHero extends StatelessWidget {
  const _ReportHero({required this.summary, required this.format});

  final AnalyticsSummary summary;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;

    final avgWait = summary.avgWaitMinutes;
    final avgService = summary.avgServiceMinutes;
    final completionRate = summary.completionRatePercent;
    final missedRate = summary.missedRatePercent;

    final row1 = [
      (
        key: const Key('analytics_kpi_avg_wait'),
        label: messages.analyticsAvgWaitLabel,
        value: avgWait == null
            ? messages.analyticsUnavailable
            : format.averageMinutes(avgWait),
      ),
      (
        key: const Key('analytics_kpi_avg_service'),
        label: messages.analyticsAvgServiceLabel,
        value: avgService == null
            ? messages.analyticsUnavailable
            : format.averageMinutes(avgService),
      ),
      (
        key: const Key('analytics_kpi_completion_rate'),
        label: messages.analyticsCompletionRateLabel,
        value: completionRate == null
            ? messages.analyticsUnavailable
            : format.percent(completionRate),
      ),
    ];

    final row2 = [
      (
        key: const Key('analytics_kpi_missed'),
        label: messages.analyticsMissedLabel,
        value: messages.analyticsMissedValueWithRate(
          format.count(summary.missedCount),
          missedRate == null
              ? messages.analyticsUnavailable
              : format.percent(missedRate),
        ),
      ),
      (
        key: const Key('analytics_kpi_canceled'),
        label: messages.analyticsCanceledLabel,
        value: format.count(summary.canceledCount),
      ),
    ];

    Widget metricCell(
      ({Key key, String label, String value}) cell,
    ) => MergeSemantics(
      child: Column(
        key: cell.key,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cell.value,
            style: theme.textTheme.labelLarge?.copyWith(color: colors.onPass),
          ),
          Text(
            cell.label,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
          ),
        ],
      ),
    );

    return PassSurface(
      key: const Key('analytics_hero'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: PaperPassMetrics.sm,
              children: [
                Text(
                  format.count(summary.totalServed),
                  style: theme.textTheme.headlineLarge?.copyWith(
                    color: colors.onPass,
                  ),
                ),
                Text(
                  messages.analyticsServedLabel,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onPass,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            messages.analyticsServedSplit(
              format.count(summary.completedCount),
              format.count(summary.autoClosedCount),
            ),
            key: const Key('analytics_served_split'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
          ),
          Divider(height: PaperPassMetrics.xl, color: colors.passDivider),
          if (largeText)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.md,
              children: [
                for (final cell in [...row1, ...row2]) metricCell(cell),
              ],
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                for (final cell in row1) Expanded(child: metricCell(cell)),
              ],
            ),
            const SizedBox(height: PaperPassMetrics.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                for (final cell in row2) Expanded(child: metricCell(cell)),
                const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CompareQueuesCard extends StatelessWidget {
  const _CompareQueuesCard({
    required this.comparison,
    required this.format,
    required this.queueName,
    required this.onSelectQueue,
    super.key,
  });

  final AnalyticsComparison comparison;
  final PaperPassFormat format;
  final String Function(QueueComparisonRow row) queueName;
  final ValueChanged<String> onSelectQueue;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;

    String waitText(AnalyticsSummary s) => s.avgWaitMinutes == null
        ? messages.analyticsUnavailable
        : format.averageMinutes(s.avgWaitMinutes!);
    String completionText(AnalyticsSummary s) => s.completionRatePercent == null
        ? messages.analyticsUnavailable
        : format.percent(s.completionRatePercent!);

    Widget metricPair(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurface),
        ),
      ],
    );

    Widget metricsBlock(AnalyticsSummary summary) {
      final items = [
        metricPair(
          messages.analyticsServedLabel,
          format.count(summary.totalServed),
        ),
        metricPair(messages.analyticsAvgWaitLabel, waitText(summary)),
        metricPair(
          messages.analyticsCompletionRateLabel,
          completionText(summary),
        ),
      ];
      if (largeText) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.xs,
          children: items,
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: PaperPassMetrics.sm,
        children: [for (final item in items) Expanded(child: item)],
      );
    }

    return Container(
      padding: const EdgeInsets.all(PaperPassMetrics.md),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            messages.analyticsCompareTitle,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            messages.analyticsCompareHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          for (final row in comparison.rows) ...[
            Divider(height: PaperPassMetrics.md, color: scheme.outlineVariant),
            Builder(
              builder: (_) {
                final name = queueName(row);
                final servedText = format.count(row.summary.totalServed);
                final wait = waitText(row.summary);
                final completion = completionText(row.summary);
                final label = row.archived
                    ? '$name (${messages.analyticsHistoryOnly})'
                    : name;
                return Semantics(
                  button: true,
                  label: messages.analyticsCompareRowSemantics(
                    label,
                    servedText,
                    wait,
                    completion,
                  ),
                  onTap: () => onSelectQueue(row.queueId),
                  child: ExcludeSemantics(
                    child: InkWell(
                      key: Key('analytics_compare_row_${row.queueId}'),
                      onTap: () => onSelectQueue(row.queueId),
                      borderRadius: const BorderRadius.all(
                        Radius.circular(PaperPassMetrics.mediumPlusRadius),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: PaperPassMetrics.minimumTarget,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: PaperPassMetrics.sm,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: PaperPassMetrics.xs,
                                      runSpacing: PaperPassMetrics.xs,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          name,
                                          softWrap: true,
                                          style: theme.textTheme.labelLarge,
                                        ),
                                        if (row.archived)
                                          Text(
                                            messages.analyticsHistoryOnly,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                          ),
                                      ],
                                    ),
                                    if (!row.summary.hasActivity) ...[
                                      const SizedBox(
                                        height: PaperPassMetrics.xs,
                                      ),
                                      Text(
                                        messages.analyticsCompareNoActivity,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                    const SizedBox(height: PaperPassMetrics.sm),
                                    metricsBlock(row.summary),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right,
                                color: scheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
          Divider(height: PaperPassMetrics.lg, color: scheme.outline),
          Column(
            key: const Key('analytics_compare_total'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                messages.analyticsCompareTotalLabel,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.sm),
              metricsBlock(comparison.total),
            ],
          ),
        ],
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.title,
    required this.closeLabel,
    required this.onClose,
  });

  final String title;
  final String closeLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ),
        IconButton(
          onPressed: onClose,
          tooltip: closeLabel,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

class _HourListRow extends StatelessWidget {
  const _HourListRow({
    required this.hourLabel,
    required this.countLabel,
    required this.isPeak,
    required this.peakLabel,
    super.key,
  });

  final String hourLabel;
  final String countLabel;
  final bool isPeak;
  final String peakLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: PaperPassMetrics.minimumTarget,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: PaperPassMetrics.sm),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: PaperPassMetrics.sm,
          runSpacing: PaperPassMetrics.xs,
          children: [
            Text(
              hourLabel,
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurface,
                fontWeight: isPeak ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            Wrap(
              spacing: PaperPassMetrics.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isPeak)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PaperPassMetrics.sm,
                      vertical: PaperPassMetrics.xs,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(PaperPassMetrics.smallRadius),
                      ),
                      border: Border.all(color: scheme.outline),
                    ),
                    child: Text(
                      peakLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                Text(
                  countLabel,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: isPeak ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
