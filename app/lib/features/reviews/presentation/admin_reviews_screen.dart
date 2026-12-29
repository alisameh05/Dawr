import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';
import 'package:dawr/features/reviews/presentation/review_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin Reviews tab with combined Queue and star-rating filters, 20-item
/// cursor paging, archived Queue names, and expandable long comments
/// (API-30, API-25, PRD R-21, TR-14).
class AdminReviewsScreen extends ConsumerStatefulWidget {
  const AdminReviewsScreen({
    required this.orgId,
    required this.onOpenSettings,
    super.key,
  });

  final String orgId;
  final VoidCallback onOpenSettings;

  @override
  ConsumerState<AdminReviewsScreen> createState() => _AdminReviewsScreenState();
}

class _AdminReviewsScreenState extends ConsumerState<AdminReviewsScreen> {
  String? _selectedQueueId;
  int? _ratingFilter;

  OrganizationReviewsQueryKey? _extraItemsKey;
  final List<Review> _extraItems = [];
  ReviewCursor? _extraCursor;
  bool? _extraHasMore;
  bool _loadingMore = false;
  Object? _loadMoreError;
  int _paginationGeneration = 0;

  bool get _hasActiveFilters =>
      _selectedQueueId != null || _ratingFilter != null;

  @override
  void didUpdateWidget(covariant AdminReviewsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _selectedQueueId = null;
      _ratingFilter = null;
      _resetPagination();
    }
  }

  void _resetPagination() {
    _paginationGeneration++;
    _extraItemsKey = null;
    _extraItems.clear();
    _extraCursor = null;
    _extraHasMore = null;
    _loadingMore = false;
    _loadMoreError = null;
  }

  void _selectRating(int? rating) {
    if (_ratingFilter == rating) return;
    setState(() {
      _ratingFilter = rating;
      _resetPagination();
    });
  }

  void _selectQueue(String? queueId) {
    if (_selectedQueueId == queueId) return;
    setState(() {
      _selectedQueueId = queueId;
      _resetPagination();
    });
  }

  void _clearFilters() {
    if (!_hasActiveFilters) return;
    setState(() {
      _selectedQueueId = null;
      _ratingFilter = null;
      _resetPagination();
    });
  }

  String _queueName(QueueConfig? queue, AppLocalizations messages) =>
      queue == null
      ? messages.unnamedPlaceholder
      : BilingualName(
          arabic: queue.nameAr,
          english: queue.nameEn,
        ).resolveLocalized(messages);

  AnimationStyle? _sheetAnimationStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : null;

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
          key: const Key('reviews_queue_picker_sheet'),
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
                  key: const Key('reviews_queue_option_all'),
                  label: messages.analyticsFilterAllQueues,
                  icon: Icons.layers_outlined,
                  selected: _selectedQueueId == null,
                  onTap: () => Navigator.of(sheetContext).pop((queueId: null)),
                ),
                for (final queue in activeQueues)
                  _QueueOptionTile(
                    key: Key('reviews_queue_option_${queue.queueId}'),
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
                      key: Key('reviews_queue_option_${queue.queueId}'),
                      label: _queueName(queue, messages),
                      subtitle: messages.reviewsQueueArchivedLabel,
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

  Future<void> _loadMore(
    OrganizationReviewsQueryKey queryKey,
    ReviewCursor cursor,
  ) async {
    if (_loadingMore && _extraItemsKey == queryKey) return;
    final generation = _paginationGeneration;
    setState(() {
      if (_extraItemsKey != queryKey) {
        _extraItemsKey = queryKey;
        _extraItems.clear();
        _extraCursor = null;
        _extraHasMore = null;
      }
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await queryKey.repository.listOrganizationReviews(
        orgId: queryKey.orgId,
        queueId: queryKey.queueId,
        rating: queryKey.rating,
        pageSize: ReviewContractLimits.defaultPageSize,
        startAfterCursor: cursor,
      );
      if (!mounted ||
          _paginationGeneration != generation ||
          _extraItemsKey != queryKey) {
        return;
      }
      setState(() {
        _extraItems.addAll(page.items);
        _extraCursor = page.nextCursor;
        _extraHasMore = page.hasMore;
      });
    } catch (error) {
      if (!mounted ||
          _paginationGeneration != generation ||
          _extraItemsKey != queryKey) {
        return;
      }
      setState(() => _loadMoreError = error);
    } finally {
      if (mounted &&
          _paginationGeneration == generation &&
          _extraItemsKey == queryKey) {
        setState(() => _loadingMore = false);
      }
    }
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
    final repo = ref.watch(reviewRepositoryProvider);
    if (session is! SessionAdmin || repo == null) {
      return Scaffold(
        key: const Key('admin_reviews_screen'),
        body: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: TicketMessageState(
              icon: Icons.lock_outline_rounded,
              title: messages.reviewsNotAvailableTitle,
              body: messages.reviewsNotAvailableBody,
            ),
          ),
        ),
      );
    }

    final orgAsync = ref.watch(organizationAllQueuesProvider(widget.orgId));
    final orgData = orgAsync.hasValue ? orgAsync.requireValue : null;
    final queues = orgData?.queues ?? const <QueueConfig>[];
    final queuesById = {for (final queue in queues) queue.queueId: queue};
    final venueName = orgData == null
        ? null
        : BilingualName(
            arabic: orgData.organization.nameAr,
            english: orgData.organization.nameEn,
          ).resolveLocalized(messages);

    final selectedQueue = _selectedQueueId == null
        ? null
        : queuesById[_selectedQueueId];
    final selectedQueueLabel = _selectedQueueId == null
        ? messages.analyticsFilterAllQueues
        : _queueName(selectedQueue, messages);

    final queryKey = (
      repository: repo,
      orgId: widget.orgId,
      queueId: _selectedQueueId,
      rating: _ratingFilter,
    );
    final reviewsAsync = ref.watch(organizationReviewsProvider(queryKey));

    return Scaffold(
      key: const Key('admin_reviews_screen'),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          key: const Key('admin_reviews_scroll'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ReviewsHeader(
                title: messages.navAdminReviews,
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
                        InfoNote(
                          icon: Icons.lock_outline_rounded,
                          text: messages.reviewsPrivateNotice,
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
                        // Filters remain visible and keep their values across
                        // loading, empty, and error states.
                        _QueueFilterButton(
                          key: const Key('reviews_queue_filter'),
                          label: messages.analyticsFilterQueueLabel,
                          value: selectedQueueLabel,
                          archived: selectedQueue?.archived ?? false,
                          archivedLabel: messages.reviewsQueueArchivedLabel,
                          onPressed: queues.isEmpty && !orgAsync.hasValue
                              ? null
                              : () => _showQueuePicker(context, queues),
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
                        Text(
                          messages.reviewsFilterRatingLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: PaperPassMetrics.xs),
                        Wrap(
                          spacing: PaperPassMetrics.xs,
                          runSpacing: PaperPassMetrics.xs,
                          children: [
                            ChoiceChip(
                              key: const Key('reviews_filter_all'),
                              label: Text(messages.reviewsFilterAll),
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: PaperPassMetrics.xs,
                              ),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              selected: _ratingFilter == null,
                              onSelected: (_) => _selectRating(null),
                            ),
                            for (final star in const [5, 4, 3, 2, 1])
                              ChoiceChip(
                                key: Key('reviews_filter_$star'),
                                label: Text(format.starCount(star)),
                                labelPadding: const EdgeInsets.symmetric(
                                  horizontal: PaperPassMetrics.sm,
                                ),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                selected: _ratingFilter == star,
                                onSelected: (_) => _selectRating(star),
                              ),
                          ],
                        ),
                        if (_hasActiveFilters) ...[
                          const SizedBox(height: PaperPassMetrics.xs),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              key: const Key('reviews_clear_filters'),
                              onPressed: _clearFilters,
                              style: TextButton.styleFrom(
                                foregroundColor: scheme.onSurface,
                                minimumSize: const Size(
                                  PaperPassMetrics.minimumTarget,
                                  PaperPassMetrics.minimumTarget,
                                ),
                              ),
                              icon: const Icon(Icons.close_rounded, size: 18),
                              label: Text(messages.reviewsClearFilters),
                            ),
                          ),
                        ],
                        if (orgAsync.hasError) ...[
                          const SizedBox(height: PaperPassMetrics.sm),
                          InlineStatus(
                            key: const Key('reviews_queue_list_error'),
                            isAlert: true,
                            text: messages.reviewsQueueListError,
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton(
                              key: const Key('reviews_queue_list_retry'),
                              onPressed: () => ref.invalidate(
                                organizationAllQueuesProvider(widget.orgId),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: scheme.onSurface,
                                minimumSize: const Size(
                                  PaperPassMetrics.minimumTarget,
                                  PaperPassMetrics.minimumTarget,
                                ),
                              ),
                              child: Text(messages.ticketRetry),
                            ),
                          ),
                        ],
                        const SizedBox(height: PaperPassMetrics.md),
                        if (reviewsAsync.isLoading)
                          TicketSkeleton(
                            key: const Key('reviews_loading'),
                            label: messages.reviewsLoading,
                          )
                        else if (reviewsAsync.hasError)
                          TicketRetry(
                            key: const Key('reviews_error'),
                            message: _reviewErrorCopy(
                              messages,
                              reviewsAsync.error!,
                            ),
                            retry: () {
                              setState(_resetPagination);
                              ref.invalidate(
                                organizationReviewsProvider(queryKey),
                              );
                            },
                          )
                        else
                          _buildList(
                            context,
                            messages,
                            format,
                            queryKey,
                            reviewsAsync.requireValue,
                            queuesById,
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

  Widget _buildList(
    BuildContext context,
    AppLocalizations messages,
    PaperPassFormat format,
    OrganizationReviewsQueryKey queryKey,
    ReviewPage firstPage,
    Map<String, QueueConfig> queuesById,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasExtraForKey = _extraItemsKey == queryKey;
    final extraItems = hasExtraForKey ? _extraItems : const <Review>[];
    final extraHasMore = hasExtraForKey ? _extraHasMore : null;
    final extraCursor = hasExtraForKey ? _extraCursor : null;
    final isLoadingMore = hasExtraForKey && _loadingMore;
    final loadMoreError = hasExtraForKey ? _loadMoreError : null;

    final items = [...firstPage.items, ...extraItems];
    final hasMore = extraHasMore ?? firstPage.hasMore;
    final nextCursor = extraHasMore == null
        ? firstPage.nextCursor
        : extraCursor;

    if (items.isEmpty) {
      final isFiltered = _hasActiveFilters;
      return Container(
        key: Key(isFiltered ? 'reviews_no_matches' : 'reviews_empty'),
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
                isFiltered ? messages.reviewsNoMatches : messages.reviewsEmpty,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.xs),
            Text(
              isFiltered
                  ? messages.reviewsNoMatchesHint
                  : messages.reviewsEmptyHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (isFiltered) ...[
              const SizedBox(height: PaperPassMetrics.md),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DawrSecondaryButton(
                  key: const Key('reviews_empty_clear_filters'),
                  label: messages.reviewsClearFilters,
                  onPressed: _clearFilters,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final review in items) ...[
          Builder(
            builder: (_) {
              final queue = queuesById[review.queueId];
              return _ReviewCard(
                review: review,
                queueName: _queueName(queue, messages),
                isArchivedQueue: queue?.archived ?? false,
                archivedLabel: messages.reviewsQueueArchivedLabel,
                format: format,
              );
            },
          ),
          const SizedBox(height: PaperPassMetrics.sm),
        ],
        if (loadMoreError != null && hasMore && nextCursor != null) ...[
          InlineStatus(
            key: const Key('reviews_load_more_error'),
            isAlert: true,
            text: _reviewErrorCopy(messages, loadMoreError),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          DawrSecondaryButton(
            key: const Key('reviews_load_more_retry'),
            label: messages.ticketRetry,
            onPressed: isLoadingMore
                ? null
                : () => _loadMore(queryKey, nextCursor),
          ),
        ] else if (hasMore && nextCursor != null)
          DawrSecondaryButton(
            key: const Key('reviews_load_more'),
            label: isLoadingMore
                ? messages.reviewsLoadingMore
                : messages.reviewsLoadMore,
            onPressed: isLoadingMore
                ? null
                : () => _loadMore(queryKey, nextCursor),
          ),
      ],
    );
  }
}

class _ReviewsHeader extends StatelessWidget {
  const _ReviewsHeader({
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
              key: const Key('reviews_venue_name'),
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
    required this.archivedLabel,
    required this.onPressed,
    super.key,
  });

  final String label;
  final String value;
  final bool archived;
  final String archivedLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final semanticLabel = archived
        ? '$label: $value ($archivedLabel)'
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
                      archived ? '$value · $archivedLabel' : value,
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

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.review,
    required this.queueName,
    required this.isArchivedQueue,
    required this.archivedLabel,
    required this.format,
  });

  final Review review;
  final String queueName;
  final bool isArchivedQueue;
  final String archivedLabel;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final createdWall = CairoTime.toWallClock(review.createdAt);
    final timeText =
        '${format.monthDayYear(createdWall)} · '
        '${format.wallTime(createdWall, use24HourFormat: use24Hour)}';

    return Container(
      key: Key('review_card_${review.reviewId}'),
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
          DawrStarRating(value: review.rating, readOnly: true),
          const SizedBox(height: PaperPassMetrics.xs),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: PaperPassMetrics.sm,
            runSpacing: PaperPassMetrics.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                format.identifier(review.ticketNumber),
                style: PaperPassTypography.identifier.copyWith(
                  color: scheme.onSurface,
                ),
              ),
              Text(
                timeText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  isArchivedQueue
                      ? Icons.archive_outlined
                      : Icons.confirmation_number_outlined,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: PaperPassMetrics.xs),
              Expanded(
                child: Wrap(
                  spacing: PaperPassMetrics.xs,
                  runSpacing: PaperPassMetrics.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      queueName,
                      softWrap: true,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (isArchivedQueue)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PaperPassMetrics.xs,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(PaperPassMetrics.smallRadius),
                          ),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Text(
                          archivedLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (review.comment != null && review.comment!.isNotEmpty) ...[
            const SizedBox(height: PaperPassMetrics.sm),
            _ReviewComment(reviewId: review.reviewId, comment: review.comment!),
          ],
        ],
      ),
    );
  }
}

class _ReviewComment extends StatefulWidget {
  const _ReviewComment({required this.reviewId, required this.comment});

  final String reviewId;
  final String comment;

  @override
  State<_ReviewComment> createState() => _ReviewCommentState();
}

class _ReviewCommentState extends State<_ReviewComment> {
  static const int _collapsedMaxLines = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface);
    final commentKey = Key('review_comment_${widget.reviewId}');

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.comment, style: style),
          maxLines: _collapsedMaxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final exceedsLimit = painter.didExceedMaxLines;
        painter.dispose();

        if (!exceedsLimit) {
          return Text(
            widget.comment,
            key: commentKey,
            softWrap: true,
            style: style,
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_expanded)
              Text(
                widget.comment,
                key: commentKey,
                softWrap: true,
                style: style,
              )
            else
              // Full text reaches TalkBack even while visually collapsed.
              Semantics(
                label: widget.comment,
                excludeSemantics: true,
                child: Text(
                  widget.comment,
                  key: commentKey,
                  maxLines: _collapsedMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: Key('review_expand_${widget.reviewId}'),
                onPressed: () => setState(() => _expanded = !_expanded),
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurface,
                  minimumSize: const Size(
                    PaperPassMetrics.minimumTarget,
                    PaperPassMetrics.minimumTarget,
                  ),
                ),
                child: Text(
                  _expanded
                      ? messages.reviewsShowLess
                      : messages.reviewsShowMore,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

String _reviewErrorCopy(AppLocalizations messages, Object error) =>
    error is ApiFailure
    ? errorPresenterFor(messages).present(error)
    : messages.errorGeneric;
