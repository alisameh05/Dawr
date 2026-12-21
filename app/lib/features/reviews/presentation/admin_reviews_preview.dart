import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';
import 'package:dawr/features/reviews/presentation/review_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin Reviews tab preview backed by [ReviewRepository] (API-30, PRD R-21).
class AdminReviewsPreview extends ConsumerStatefulWidget {
  const AdminReviewsPreview({super.key});

  @override
  ConsumerState<AdminReviewsPreview> createState() =>
      _AdminReviewsPreviewState();
}

class _AdminReviewsPreviewState extends ConsumerState<AdminReviewsPreview> {
  int? _ratingFilter;
  final List<Review> _extraItems = [];
  ReviewCursor? _extraCursor;
  bool? _extraHasMore;
  bool _loadingMore = false;
  Object? _loadMoreError;

  void _selectRating(int? rating) {
    if (_ratingFilter == rating) return;
    setState(() {
      _ratingFilter = rating;
      _resetPagination();
    });
  }

  void _resetPagination() {
    _extraItems.clear();
    _extraCursor = null;
    _extraHasMore = null;
    _loadingMore = false;
    _loadMoreError = null;
  }

  Future<void> _loadMore(
    ReviewRepository repo,
    String orgId,
    ReviewCursor cursor,
  ) async {
    final filter = _ratingFilter;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await repo.listOrganizationReviews(
        orgId: orgId,
        rating: filter,
        startAfterCursor: cursor,
      );
      if (!mounted || _ratingFilter != filter) return;
      setState(() {
        _extraItems.addAll(page.items);
        _extraCursor = page.nextCursor;
        _extraHasMore = page.hasMore;
      });
    } catch (error) {
      if (!mounted || _ratingFilter != filter) return;
      setState(() => _loadMoreError = error);
    } finally {
      if (mounted && _ratingFilter == filter) {
        setState(() => _loadingMore = false);
      }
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
    final repo = ref.watch(reviewRepositoryProvider);
    if (session is! SessionAdmin || repo == null) {
      return const SizedBox.shrink();
    }

    final orgId = session.profile.orgId ?? '';
    final queryKey = (
      repository: repo,
      orgId: orgId,
      queueId: null,
      rating: _ratingFilter,
    );
    final reviewsAsync = ref.watch(organizationReviewsProvider(queryKey));
    final queueNames = ref.watch(reviewQueueNamesProvider(orgId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          messages.reviewsPrivateNotice,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        Wrap(
          spacing: PaperPassMetrics.xs,
          runSpacing: PaperPassMetrics.xs,
          children: [
            ChoiceChip(
              key: const Key('reviews_filter_all'),
              label: Text(messages.reviewsFilterAll),
              selected: _ratingFilter == null,
              onSelected: (_) => _selectRating(null),
            ),
            for (final star in const [5, 4, 3, 2, 1])
              ChoiceChip(
                key: Key('reviews_filter_$star'),
                label: Text(format.starCount(star)),
                selected: _ratingFilter == star,
                onSelected: (_) => _selectRating(star),
              ),
          ],
        ),
        const SizedBox(height: PaperPassMetrics.md),
        if (reviewsAsync.isLoading)
          _ReviewsSkeleton(label: messages.reviewsLoading)
        else if (reviewsAsync.hasError)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  _reviewErrorCopy(messages, reviewsAsync.error!),
                  style: TextStyle(color: scheme.error),
                ),
              ),
              const SizedBox(height: PaperPassMetrics.sm),
              DawrSecondaryButton(
                label: messages.ticketRetry,
                onPressed: () {
                  setState(_resetPagination);
                  ref.invalidate(organizationReviewsProvider(queryKey));
                },
              ),
            ],
          )
        else ...[
          _buildList(
            context,
            messages,
            format,
            localeTag,
            repo,
            orgId,
            reviewsAsync.requireValue,
            queueNames,
          ),
        ],
      ],
    );
  }

  Widget _buildList(
    BuildContext context,
    AppLocalizations messages,
    PaperPassFormat format,
    String localeTag,
    ReviewRepository repo,
    String orgId,
    ReviewPage firstPage,
    Map<String, ({String? nameAr, String? nameEn})> queueNames,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = [...firstPage.items, ..._extraItems];
    final hasMore = _extraHasMore ?? firstPage.hasMore;
    final nextCursor = _extraHasMore == null
        ? firstPage.nextCursor
        : _extraCursor;

    if (items.isEmpty) {
      return Container(
        key: const Key('reviews_empty'),
        padding: const EdgeInsets.all(PaperPassMetrics.lg),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: const BorderRadius.all(
            Radius.circular(PaperPassMetrics.largeRadius),
          ),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Text(
          _ratingFilter == null
              ? messages.reviewsEmpty
              : messages.reviewsNoMatches,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final review in items) ...[
          _ReviewCard(
            review: review,
            queueName: _resolveQueueName(
              queueNames[review.queueId],
              localeTag,
              messages.unnamedPlaceholder,
            ),
            format: format,
          ),
          const SizedBox(height: PaperPassMetrics.sm),
        ],
        if (_loadMoreError != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              _reviewErrorCopy(messages, _loadMoreError!),
              style: TextStyle(color: scheme.error),
            ),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
        ],
        if (hasMore && nextCursor != null)
          DawrSecondaryButton(
            label: messages.reviewsLoadMore,
            onPressed: _loadingMore
                ? null
                : () => _loadMore(repo, orgId, nextCursor),
          ),
      ],
    );
  }

  String _resolveQueueName(
    ({String? nameAr, String? nameEn})? names,
    String localeTag,
    String placeholder,
  ) {
    if (names == null) return placeholder;
    return BilingualName(
      arabic: names.nameAr,
      english: names.nameEn,
    ).resolve(localeTag, unnamed: placeholder);
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.review,
    required this.queueName,
    required this.format,
  });

  final Review review;
  final String queueName;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dateText = format.monthDay(CairoTime.toWallClock(review.createdAt));

    return Container(
      key: Key('review_card_${review.reviewId}'),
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
          DawrStarRating(value: review.rating, readOnly: true),
          const SizedBox(height: PaperPassMetrics.xs),
          Wrap(
            spacing: PaperPassMetrics.sm,
            runSpacing: PaperPassMetrics.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                format.identifier(review.ticketNumber),
                style: PaperPassTypography.identifier.copyWith(
                  color: scheme.onSurface,
                  fontSize: 14,
                  height: 20 / 14,
                ),
              ),
              Text(
                queueName,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                dateText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (review.comment != null && review.comment!.isNotEmpty) ...[
            const SizedBox(height: PaperPassMetrics.sm),
            Text(
              review.comment!,
              softWrap: true,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReviewsSkeleton extends StatelessWidget {
  const _ReviewsSkeleton({required this.label});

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
            height: 96,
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

String _reviewErrorCopy(AppLocalizations messages, Object error) =>
    error is ApiFailure
    ? errorPresenterFor(messages).present(error)
    : messages.errorGeneric;
