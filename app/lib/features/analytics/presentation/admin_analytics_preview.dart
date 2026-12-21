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
          _InlineRetry(
            message: _errorCopy(messages, statsAsync.error!),
            retryLabel: messages.ticketRetry,
            onRetry: () => ref.invalidate(dailyQueueStatsProvider(queryKey)),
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

    final kpis = [
      (
        label: messages.analyticsServedLabel,
        value: format.count(summary.totalServed),
      ),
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
        LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns =
                constraints.maxWidth >= 280 &&
                MediaQuery.textScalerOf(context).scale(16) < 28;
            final cardWidth = twoColumns
                ? (constraints.maxWidth - PaperPassMetrics.sm) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: PaperPassMetrics.sm,
              runSpacing: PaperPassMetrics.sm,
              children: [
                for (final kpi in kpis)
                  SizedBox(
                    width: cardWidth,
                    child: _KpiCard(label: kpi.label, value: kpi.value),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: PaperPassMetrics.md),
        DawrHourlyBars(hourlyCounts: summary.hourlyCounts),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(PaperPassMetrics.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              color: scheme.onSurface,
            ),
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

class _InlineRetry extends StatelessWidget {
  const _InlineRetry({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        DawrSecondaryButton(label: retryLabel, onPressed: onRetry),
      ],
    );
  }
}

String _errorCopy(AppLocalizations messages, Object error) =>
    error is ApiFailure
    ? errorPresenterFor(messages).present(error)
    : messages.errorGeneric;
