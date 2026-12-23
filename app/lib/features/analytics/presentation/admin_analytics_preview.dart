import 'package:dawr/core/core.dart';
import 'package:dawr/features/analytics/domain/analytics_repository.dart';
import 'package:dawr/features/analytics/domain/analytics_summary.dart';
import 'package:dawr/features/analytics/presentation/analytics_providers.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin Analytics tab preview backed by [AnalyticsRepository] (API-29, PRD R-19).
class AdminAnalyticsPreview extends ConsumerStatefulWidget {
  const AdminAnalyticsPreview({super.key});

  @override
  ConsumerState<AdminAnalyticsPreview> createState() =>
      _AdminAnalyticsPreviewState();
}

class _AdminAnalyticsPreviewState extends ConsumerState<AdminAnalyticsPreview> {
  AnalyticsDateRange _range = AnalyticsDateRange.today;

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

    final todayCairo = CairoTime.dateString(ref.read(clockProvider).now());
    final bounds = _range.boundsEndingAt(todayCairo);
    final queryKey = (
      repository: repo,
      orgId: session.profile.orgId ?? '',
      queueId: null,
      startDateCairo: bounds.startDateCairo,
      endDateCairo: bounds.endDateCairo,
    );
    final statsAsync = ref.watch(dailyQueueStatsProvider(queryKey));

    final dateRangeText = _range == AnalyticsDateRange.today
        ? format.monthDay(CairoTime.toDateWallClock(bounds.endDateCairo))
        : '${format.monthDay(CairoTime.toDateWallClock(bounds.startDateCairo))} – '
              '${format.monthDay(CairoTime.toDateWallClock(bounds.endDateCairo))}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: PaperPassMetrics.sm,
          runSpacing: PaperPassMetrics.sm,
          children: [
            ChoiceChip(
              key: const Key('analytics_range_today'),
              label: Text(messages.analyticsRangeToday),
              selected: _range == AnalyticsDateRange.today,
              onSelected: (_) =>
                  setState(() => _range = AnalyticsDateRange.today),
            ),
            ChoiceChip(
              key: const Key('analytics_range_7d'),
              label: Text(messages.analyticsRangeLast7Days),
              selected: _range == AnalyticsDateRange.last7Days,
              onSelected: (_) =>
                  setState(() => _range = AnalyticsDateRange.last7Days),
            ),
          ],
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        Text(
          dateRangeText,
          key: const Key('analytics_date_range'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: PaperPassMetrics.md),
        if (statsAsync.isLoading)
          _AnalyticsSkeleton(label: messages.analyticsLoading)
        else if (statsAsync.hasError)
          TicketRetry(
            message: _errorCopy(messages, statsAsync.error!),
            retry: () => ref.invalidate(dailyQueueStatsProvider(queryKey)),
          )
        else ...[
          _buildContent(
            context,
            messages,
            format,
            AnalyticsSummary.fromStats(statsAsync.requireValue),
          ),
        ],
      ],
    );
  }

  Widget _buildContent(
    BuildContext context,
    AppLocalizations messages,
    PaperPassFormat format,
    AnalyticsSummary summary,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
        child: Text(
          messages.analyticsEmpty,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final avgWait = summary.avgWaitMinutes;
    final completionRate = summary.completionRatePercent;
    final missedRate = summary.missedRatePercent;

    final metrics = [
      (
        label: messages.analyticsAvgWaitLabel,
        value: avgWait == null
            ? messages.analyticsUnavailable
            : format.durationMinutes(avgWait.round()),
      ),
      (
        label: messages.analyticsCompletionRateLabel,
        value: completionRate == null
            ? messages.analyticsUnavailable
            : format.percent(completionRate),
      ),
      (
        label: messages.analyticsMissedLabel,
        value: missedRate == null
            ? format.count(summary.missedCount)
            : '${format.count(summary.missedCount)} (${format.percent(missedRate)})',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReportHero(
          served: format.count(summary.totalServed),
          metrics: metrics,
        ),
        const SizedBox(height: PaperPassMetrics.md),
        DawrHourlyBars(hourlyCounts: summary.hourlyCounts),
      ],
    );
  }
}

/// People served first, with the rates that explain it below.
class _ReportHero extends StatelessWidget {
  const _ReportHero({required this.served, required this.metrics});

  final String served;
  final List<({String label, String value})> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;
    final cells = [
      for (final (:label, :value) in metrics)
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onPass,
                ),
              ),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.passMuted,
                ),
              ),
            ],
          ),
        ),
    ];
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
                  served,
                  style: theme.textTheme.headlineLarge?.copyWith(
                    color: colors.onPass,
                    fontSize: 32,
                    height: 40 / 32,
                  ),
                ),
                Text(
                  AppLocalizations.of(context)!.analyticsServedLabel,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onPass,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: PaperPassMetrics.xl, color: colors.passDivider),
          if (largeText)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.md,
              children: cells,
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [for (final cell in cells) Expanded(child: cell)],
            ),
        ],
      ),
    );
  }
}

class _AnalyticsSkeleton extends StatelessWidget {
  const _AnalyticsSkeleton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label),
          const SizedBox(height: PaperPassMetrics.sm),
          Container(
            height: 120,
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: const BorderRadius.all(
                Radius.circular(PaperPassMetrics.largeRadius),
              ),
              border: Border.all(color: scheme.outlineVariant),
            ),
          ),
        ],
      ),
    );
  }
}

String _errorCopy(AppLocalizations messages, Object error) =>
    error is ApiFailure
    ? errorPresenterFor(messages).present(error)
    : messages.errorGeneric;
