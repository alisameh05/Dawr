import 'package:dawr/core/core.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';
import 'package:dawr/features/reviews/presentation/review_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Post-service Customer review card using [DawrStarRating] and honoring
/// [reviewCanMutateProvider] for offline locking (API-18, PRD R-21).
class ReviewSubmissionCard extends ConsumerStatefulWidget {
  const ReviewSubmissionCard({
    required this.ticket,
    this.repository,
    this.canMutate,
    this.onSubmitted,
    super.key,
  });

  final Ticket ticket;
  final ReviewRepository? repository;
  final bool? canMutate;
  final ValueChanged<SubmitReviewResult>? onSubmitted;

  @override
  ConsumerState<ReviewSubmissionCard> createState() =>
      _ReviewSubmissionCardState();
}

class _ReviewSubmissionCardState extends ConsumerState<ReviewSubmissionCard> {
  final _commentController = TextEditingController();
  int? _rating;
  bool _submitting = false;
  bool _submitted = false;
  Object? _error;
  bool _ratingMissing = false;

  @override
  void initState() {
    super.initState();
    _submitted = widget.ticket.reviewed;
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit(ReviewRepository repo) async {
    final bool canMutate =
        widget.canMutate ?? ref.read<bool>(reviewCanMutateProvider);
    if (!canMutate || _submitting || _submitted) return;
    final rating = _rating;
    if (rating == null) {
      setState(() {
        _ratingMissing = true;
        _error = null;
      });
      return;
    }
    final rawComment = _commentController.text.trim();
    final comment = rawComment.isEmpty ? null : rawComment;
    setState(() {
      _submitting = true;
      _ratingMissing = false;
      _error = null;
    });
    final onSubmitted = widget.onSubmitted;
    try {
      final result = await repo.submitReview(
        ticketId: widget.ticket.ticketId,
        rating: rating,
        comment: comment,
      );
      onSubmitted?.call(result);
      if (!mounted) return;
      setState(() => _submitted = true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final repo = widget.repository ?? ref.watch(reviewRepositoryProvider);
    final bool canMutate =
        widget.canMutate ?? ref.watch<bool>(reviewCanMutateProvider);
    final locked = _submitted || _submitting || !canMutate;
    final queueLabel = BilingualName(
      arabic: widget.ticket.queueNameAr,
      english: widget.ticket.queueNameEn,
    ).resolve(localeTag, unnamed: messages.unnamedPlaceholder);
    final commentLength = _commentController.text.length;

    return Container(
      key: const Key('review_submission_card'),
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
          Text(messages.reviewPromptTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: PaperPassMetrics.xs),
          Wrap(
            spacing: PaperPassMetrics.sm,
            runSpacing: PaperPassMetrics.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                format.identifier(widget.ticket.ticketNumber),
                style: PaperPassTypography.identifier.copyWith(
                  color: scheme.onSurface,
                ),
              ),
              Text(
                queueLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: PaperPassMetrics.md),
          if (!_submitted) ...[
            InfoNote(
              icon: Icons.lock_outline_rounded,
              text: messages.reviewPrivacyNotice,
            ),
            const SizedBox(height: PaperPassMetrics.md),
          ],
          DawrStarRating(
            value: _rating,
            readOnly: _submitted,
            enabled: !_submitting && canMutate,
            onChanged: locked
                ? null
                : (stars) => setState(() {
                    _rating = stars;
                    _ratingMissing = false;
                    _error = null;
                  }),
          ),
          if (_submitted) ...[
            const SizedBox(height: PaperPassMetrics.md),
            Semantics(
              liveRegion: true,
              child: Text(
                messages.reviewSubmittedConfirmation,
                key: const Key('review_submitted_confirmation'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.extension<PaperPassColors>()!.onSuccess,
                ),
              ),
            ),
          ] else ...[
            const SizedBox(height: PaperPassMetrics.md),
            TextField(
              key: const Key('review_comment_field'),
              controller: _commentController,
              enabled: !locked,
              minLines: 2,
              maxLines: 4,
              inputFormatters: [
                LengthLimitingTextInputFormatter(
                  ReviewContractLimits.maxCommentLength,
                ),
              ],
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: messages.reviewCommentLabel,
                hintText: messages.reviewCommentHint,
                counterText: messages.reviewCommentCounter(
                  format.count(commentLength),
                  format.count(ReviewContractLimits.maxCommentLength),
                ),
              ),
            ),
            if (!canMutate) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  messages.reviewOfflineDisabled,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (_ratingMissing) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  messages.reviewRatingRequired,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ] else if (_error != null) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error is ApiFailure
                      ? errorPresenterFor(messages)
                            .present(_error! as ApiFailure)
                      : messages.errorGeneric,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ],
            const SizedBox(height: PaperPassMetrics.md),
            DawrPrimaryButton(
              label: messages.reviewSubmitAction,
              onPressed: repo == null || locked ? null : () => _submit(repo),
            ),
          ],
        ],
      ),
    );
  }
}
