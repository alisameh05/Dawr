import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/reviews/domain/review_eligibility.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';
import 'package:dawr/features/reviews/presentation/review_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Dedicated private post-service Review screen covering checking, empty,
/// ready, invalid, saving, sent, uncertain, expired, and unavailable states
/// (PRD R-21, API-18, SECURITY SC-06, DESIGN.md §9).
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({
    required this.ticketId,
    required this.loadTicket,
    required this.refreshTicket,
    required this.onReviewed,
    required this.onBack,
    required this.onBackToHistory,
    this.initialTicket,
    this.isAlreadyReviewed = false,
    this.repository,
    this.canMutate,
    super.key,
  });

  final String ticketId;

  /// Loads the visit when opening directly (deep link or cold route).
  final Future<Ticket?> Function(String ticketId) loadTicket;

  /// Reads the latest Ticket state from the repository (never a stale cache)
  /// after an unconfirmed submission before allowing a manual retry.
  final Future<Ticket?> Function(String ticketId) refreshTicket;

  /// Notifies the session so completion summary, History, and visit details
  /// immediately show Reviewed without a restart.
  final ValueChanged<String> onReviewed;

  final VoidCallback onBack;
  final VoidCallback onBackToHistory;

  /// Optional snapshot already known by the caller (e.g. from the completion
  /// summary, History, or visit details) to skip the loading flash.
  final Ticket? initialTicket;

  /// Whether this session already recorded a submitted Review for [ticketId].
  final bool isAlreadyReviewed;

  /// Optional override used by tests; defaults to [reviewRepositoryProvider].
  final ReviewRepository? repository;

  /// Optional override used by tests; defaults to [reviewCanMutateProvider].
  final bool? canMutate;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

enum _ReviewPhase {
  checking,
  loadError,
  unavailable,
  sessionExpired,
  form,
  saving,
  sent,
  uncertain,
  expired,
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  final _commentController = TextEditingController();
  Ticket? _ticket;
  _ReviewPhase _phase = _ReviewPhase.checking;
  int? _rating;
  bool _ratingMissing = false;
  bool _checkingStatus = false;
  bool _checkStatusFailed = false;
  Object? _error;
  bool _loadStarted = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTicket;
    if (initial != null) {
      _applyTicket(
        initial,
        respectSessionReviewed: true,
        notifyReviewed: false,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadStarted && widget.initialTicket == null) {
      _loadStarted = true;
      unawaited(_loadInitial());
    }
  }

  @override
  void didUpdateWidget(covariant ReviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ticketId != widget.ticketId) {
      _ticket = null;
      _rating = null;
      _ratingMissing = false;
      _checkingStatus = false;
      _checkStatusFailed = false;
      _error = null;
      _commentController.clear();
      final initial = widget.initialTicket;
      if (initial != null) {
        _loadStarted = true;
        _applyTicket(
          initial,
          respectSessionReviewed: true,
          notifyReviewed: false,
        );
      } else {
        _phase = _ReviewPhase.checking;
        _loadStarted = true;
        unawaited(_loadInitial());
      }
      return;
    }
    if (!oldWidget.isAlreadyReviewed &&
        widget.isAlreadyReviewed &&
        _ticket?.status == TicketStatus.completed) {
      _phase = _ReviewPhase.sent;
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  DateTime _now() => ref.read(clockProvider).now();

  void _applyTicket(
    Ticket? ticket, {
    required bool respectSessionReviewed,
    required bool notifyReviewed,
  }) {
    _ticket = ticket;
    if (ticket == null ||
        ticket.status != TicketStatus.completed ||
        ticket.completedAt == null) {
      _phase = _ReviewPhase.unavailable;
      return;
    }
    final alreadyReviewed =
        ticket.reviewed || (respectSessionReviewed && widget.isAlreadyReviewed);
    if (alreadyReviewed) {
      if (notifyReviewed && ticket.reviewed) widget.onReviewed(ticket.ticketId);
      _phase = _ReviewPhase.sent;
      return;
    }
    if (visitReviewStatus(ticket, _now()) == VisitReviewStatus.windowClosed) {
      _phase = _ReviewPhase.expired;
      return;
    }
    _phase = _ReviewPhase.form;
  }

  Future<void> _loadInitial() async {
    setState(() {
      _phase = _ReviewPhase.checking;
      _error = null;
    });
    try {
      final ticket = await widget.loadTicket(widget.ticketId);
      if (!mounted) return;
      setState(
        () => _applyTicket(
          ticket,
          respectSessionReviewed: true,
          notifyReviewed: true,
        ),
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        if (failure.errorCode == 'unauthenticated') {
          _phase = _ReviewPhase.sessionExpired;
        } else {
          _error = failure;
          _phase = _ReviewPhase.loadError;
        }
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _phase = _ReviewPhase.loadError;
      });
    }
  }

  Future<void> _checkStatus() async {
    final isOffline = widget.canMutate != null
        ? !widget.canMutate!
        : ref.read(offlineGuardProvider).isOffline;
    if (_checkingStatus || isOffline) return;
    setState(() {
      _checkingStatus = true;
      _checkStatusFailed = false;
      _error = null;
    });
    try {
      final ticket = await widget.refreshTicket(widget.ticketId);
      if (!mounted) return;
      setState(() {
        _checkingStatus = false;
        _applyTicket(
          ticket,
          respectSessionReviewed: false,
          notifyReviewed: true,
        );
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _checkingStatus = false;
        if (failure.errorCode == 'unauthenticated') {
          _phase = _ReviewPhase.sessionExpired;
        } else {
          _checkStatusFailed = true;
          _error = failure;
        }
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _checkingStatus = false;
        _checkStatusFailed = true;
        _error = error;
      });
    }
  }

  Future<void> _submit(ReviewRepository repo) async {
    final ticket = _ticket;
    if (ticket == null || _phase != _ReviewPhase.form) return;
    final canMutate =
        widget.canMutate ?? ref.read<bool>(reviewCanMutateProvider);
    if (!canMutate) return;

    // Re-check the 24-hour deadline right before sending (PRD R-21).
    if (visitReviewStatus(ticket, _now()) == VisitReviewStatus.windowClosed) {
      setState(() {
        _phase = _ReviewPhase.expired;
        _ratingMissing = false;
        _error = null;
      });
      return;
    }

    final rating = _rating;
    if (rating == null) {
      setState(() {
        _ratingMissing = true;
        _error = null;
      });
      return;
    }

    final comment = normalizeReviewComment(_commentController.text);
    setState(() {
      _phase = _ReviewPhase.saving;
      _ratingMissing = false;
      _error = null;
    });

    try {
      await repo.submitReview(
        ticketId: ticket.ticketId,
        rating: rating,
        comment: comment,
      );
      widget.onReviewed(ticket.ticketId);
      if (!mounted) return;
      setState(() => _phase = _ReviewPhase.sent);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        switch (failure.errorCode) {
          case 'review_already_submitted':
            _rating = null;
            widget.onReviewed(ticket.ticketId);
            _phase = _ReviewPhase.sent;
          case 'review_window_expired':
            _phase = _ReviewPhase.expired;
          case 'invalid_ticket_state' || 'not_found':
            _phase = _ReviewPhase.unavailable;
          case 'unauthenticated':
            _phase = _ReviewPhase.sessionExpired;
          default:
            if (isUnconfirmed(failure)) {
              _checkStatusFailed = false;
              _error = null;
              _phase = _ReviewPhase.uncertain;
            } else {
              _error = failure;
              _phase = _ReviewPhase.form;
            }
        }
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        if (isUnconfirmed(error)) {
          _checkStatusFailed = false;
          _error = null;
          _phase = _ReviewPhase.uncertain;
        } else {
          _error = error;
          _phase = _ReviewPhase.form;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final repo = widget.repository ?? ref.watch(reviewRepositoryProvider);
    final canMutate =
        widget.canMutate ?? ref.watch<bool>(reviewCanMutateProvider);
    final isOffline = widget.canMutate != null
        ? !widget.canMutate!
        : ref.watch(offlineGuardProvider.select((status) => status.isOffline));
    final ticket = _ticket;

    // Watch the clock only while the visit is still eligible so the stream
    // auto-disposes once the 24-hour window closes (matches History/Detail).
    final initialNow = _now();
    final now =
        _phase == _ReviewPhase.form &&
            ticket != null &&
            visitReviewStatus(ticket, initialNow) == VisitReviewStatus.eligible
        ? (ref.watch(reviewClockProvider).value ?? initialNow)
        : initialNow;
    final effectivePhase =
        _phase == _ReviewPhase.form &&
            ticket != null &&
            visitReviewStatus(ticket, now) == VisitReviewStatus.windowClosed
        ? _ReviewPhase.expired
        : _phase;
    final saving = effectivePhase == _ReviewPhase.saving;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !saving) widget.onBack();
      },
      child: Scaffold(
        key: const Key('review_screen'),
        appBar: AppBar(
          leading: BackButton(onPressed: saving ? null : widget.onBack),
          title: Text(messages.reviewScreenTitle),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.md,
              children: [
                if (ticket != null &&
                    effectivePhase != _ReviewPhase.unavailable &&
                    effectivePhase != _ReviewPhase.sessionExpired)
                  _VisitHeader(ticket: ticket),
                _buildBody(
                  context,
                  messages: messages,
                  phase: effectivePhase,
                  ticket: ticket,
                  repo: repo,
                  canMutate: canMutate,
                  isOffline: isOffline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required AppLocalizations messages,
    required _ReviewPhase phase,
    required Ticket? ticket,
    required ReviewRepository? repo,
    required bool canMutate,
    required bool isOffline,
  }) => switch (phase) {
    _ReviewPhase.checking => _CheckingView(onBack: widget.onBack),
    _ReviewPhase.loadError => _LoadErrorView(
      error: _error,
      announce: !isOffline,
      onRetry: _loadInitial,
      onBack: widget.onBack,
    ),
    _ReviewPhase.unavailable => TicketMessageState(
      key: const Key('review_unavailable_view'),
      icon: Icons.rate_review_outlined,
      title: messages.reviewUnavailableTitle,
      body: messages.reviewUnavailableBody,
      actions: [
        DawrSecondaryButton(
          label: messages.historyBackToHistory,
          onPressed: widget.onBackToHistory,
        ),
      ],
    ),
    _ReviewPhase.sessionExpired => const _ReviewSessionExpiredView(),
    _ReviewPhase.expired => _ExpiredView(
      ticket: ticket!,
      onBackToHistory: widget.onBackToHistory,
    ),
    _ReviewPhase.sent => _SentView(
      rating: _rating,
      onBackToHistory: widget.onBackToHistory,
    ),
    _ReviewPhase.form ||
    _ReviewPhase.saving ||
    _ReviewPhase.uncertain => _buildForm(
      context,
      messages: messages,
      phase: phase,
      ticket: ticket!,
      repo: repo,
      canMutate: canMutate,
      isOffline: isOffline,
    ),
  };

  Widget _buildForm(
    BuildContext context, {
    required AppLocalizations messages,
    required _ReviewPhase phase,
    required Ticket ticket,
    required ReviewRepository? repo,
    required bool canMutate,
    required bool isOffline,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final deadline = reviewDeadline(ticket);
    final deadlineWall = deadline == null
        ? null
        : CairoTime.toWallClock(deadline);
    final saving = phase == _ReviewPhase.saving;
    final uncertain = phase == _ReviewPhase.uncertain;
    final locked = saving || uncertain || !canMutate;
    final commentLength = _commentController.text.length;

    return Column(
      key: Key(
        uncertain
            ? 'review_uncertain_view'
            : saving
            ? 'review_saving_view'
            : _ratingMissing
            ? 'review_invalid_view'
            : _rating != null
            ? 'review_ready_view'
            : 'review_empty_view',
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        if (uncertain)
          Container(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            decoration: BoxDecoration(
              color: colors.warning,
              borderRadius: const BorderRadius.all(
                Radius.circular(PaperPassMetrics.largeRadius),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                Icon(Icons.wifi_off_rounded, color: colors.onWarning, size: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PaperPassMetrics.xs,
                    children: [
                      Semantics(
                        liveRegion:
                            !_checkingStatus &&
                            !_checkStatusFailed &&
                            !isOffline,
                        header: true,
                        child: Text(
                          messages.reviewUncertainTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onWarning,
                          ),
                        ),
                      ),
                      Text(
                        messages.reviewUncertainBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onWarning,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          InfoNote(
            icon: Icons.lock_outline_rounded,
            text: deadlineWall != null
                ? messages.reviewNoticeWithDeadline(
                    format.monthDayYear(deadlineWall),
                    format.wallTime(deadlineWall, use24HourFormat: use24Hour),
                  )
                : messages.reviewPrivacyNotice,
          ),
        DawrStarRating(
          value: _rating,
          enabled: !locked,
          onChanged: locked
              ? null
              : (stars) => setState(() {
                  _rating = stars;
                  _ratingMissing = false;
                  _error = null;
                }),
        ),
        if (_ratingMissing)
          InlineStatus(
            text: messages.reviewRatingRequired,
            isAlert: true,
            isAnnounced: !isOffline,
          ),
        TextField(
          key: const Key('review_comment_field'),
          controller: _commentController,
          enabled: !locked,
          minLines: 3,
          maxLines: 5,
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
        if (isOffline || (!canMutate && !uncertain))
          Semantics(
            liveRegion: !isOffline && !canMutate && !uncertain,
            child: Text(
              messages.reviewOfflineDisabled,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_checkStatusFailed)
          InlineStatus(
            text: messages.reviewCheckStatusFailed,
            isAlert: true,
            isAnnounced: !isOffline,
          )
        else if (_error != null && !uncertain)
          InlineStatus(
            text: _error is ApiFailure
                ? errorPresenterFor(messages).present(_error! as ApiFailure)
                : messages.errorGeneric,
            isAlert: true,
            isAnnounced: !isOffline,
          ),
        if (uncertain) ...[
          DawrPrimaryButton(
            label: _checkingStatus
                ? messages.reviewCheckingStatus
                : messages.reviewCheckStatusAction,
            onPressed: _checkingStatus || isOffline ? null : _checkStatus,
          ),
          DawrSecondaryButton(
            label: messages.reviewNotNowAction,
            onPressed: _checkingStatus ? null : widget.onBack,
          ),
        ] else ...[
          DawrPrimaryButton(
            label: saving
                ? messages.reviewSavingAction
                : messages.reviewSubmitAction,
            onPressed: repo == null || locked ? null : () => _submit(repo),
          ),
          DawrSecondaryButton(
            label: messages.reviewNotNowAction,
            onPressed: saving ? null : widget.onBack,
          ),
        ],
      ],
    );
  }
}

class _VisitHeader extends StatelessWidget {
  const _VisitHeader({required this.ticket});

  final Ticket ticket;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = AppLocalizations.of(context)!;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final venue = ticket.venueName.resolveLocalized(messages);
    final queue = ticket.queueName.resolveLocalized(messages);
    final completedAt = ticket.completedAt;
    final completedWall = completedAt == null
        ? null
        : CairoTime.toWallClock(completedAt);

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.xs,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: PaperPassMetrics.sm,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: PaperPassMetrics.xs,
                  children: [
                    Text(venue, style: theme.textTheme.titleMedium),
                    Text(
                      queue,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                format.identifier(ticket.ticketNumber),
                style: PaperPassTypography.identifier.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          if (completedWall != null)
            Text(
              messages.reviewCompletedAt(
                format.monthDayYear(completedWall),
                format.wallTime(completedWall, use24HourFormat: use24Hour),
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _CheckingView extends StatelessWidget {
  const _CheckingView({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Column(
      key: const Key('review_check_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        Container(
          padding: const EdgeInsets.all(PaperPassMetrics.lg),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: const BorderRadius.all(
              Radius.circular(PaperPassMetrics.largeRadius),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: PaperPassMetrics.sm,
            children: [
              if (reduceMotion)
                Icon(
                  Icons.hourglass_empty_rounded,
                  size: 32,
                  color: scheme.onSurfaceVariant,
                )
              else
                const SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              Semantics(
                liveRegion: true,
                header: true,
                child: Text(
                  messages.reviewCheckingTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text(
                messages.reviewCheckingBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        DawrSecondaryButton(
          label: messages.reviewBackToVisit,
          onPressed: onBack,
        ),
      ],
    );
  }
}

class _SentView extends StatelessWidget {
  const _SentView({required this.rating, required this.onBackToHistory});

  final int? rating;
  final VoidCallback onBackToHistory;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;

    return Column(
      key: const Key('review_sent_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        Container(
          padding: const EdgeInsets.all(PaperPassMetrics.lg),
          decoration: BoxDecoration(
            color: colors.success,
            borderRadius: const BorderRadius.all(
              Radius.circular(PaperPassMetrics.largeRadius),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: PaperPassMetrics.sm,
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 40,
                color: colors.onSuccess,
              ),
              Semantics(
                liveRegion: true,
                header: true,
                child: Text(
                  messages.reviewSentTitle,
                  key: const Key('review_submitted_confirmation'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onSuccess,
                  ),
                ),
              ),
              Text(
                messages.reviewSentBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSuccess,
                ),
              ),
            ],
          ),
        ),
        if (rating != null)
          Container(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: const BorderRadius.all(
                Radius.circular(PaperPassMetrics.largeRadius),
              ),
            ),
            child: DawrStarRating(value: rating, readOnly: true),
          ),
        DawrPrimaryButton(
          label: messages.historyBackToHistory,
          onPressed: onBackToHistory,
        ),
      ],
    );
  }
}

class _ExpiredView extends StatelessWidget {
  const _ExpiredView({required this.ticket, required this.onBackToHistory});

  final Ticket ticket;
  final VoidCallback onBackToHistory;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final deadline = reviewDeadline(ticket);
    final deadlineWall = deadline == null
        ? null
        : CairoTime.toWallClock(deadline);

    return Column(
      key: const Key('review_expired_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        Container(
          padding: const EdgeInsets.all(PaperPassMetrics.lg),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: const BorderRadius.all(
              Radius.circular(PaperPassMetrics.largeRadius),
            ),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: PaperPassMetrics.sm,
            children: [
              Icon(Icons.schedule, size: 40, color: scheme.onSurfaceVariant),
              Semantics(
                liveRegion: true,
                header: true,
                child: Text(
                  messages.reviewExpiredTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (deadlineWall != null)
                Text(
                  messages.reviewExpiredBody(
                    format.monthDayYear(deadlineWall),
                    format.wallTime(deadlineWall, use24HourFormat: use24Hour),
                  ),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        DawrPrimaryButton(
          label: messages.historyBackToHistory,
          onPressed: onBackToHistory,
        ),
      ],
    );
  }
}

class _ReviewSessionExpiredView extends ConsumerStatefulWidget {
  const _ReviewSessionExpiredView();

  @override
  ConsumerState<_ReviewSessionExpiredView> createState() =>
      _ReviewSessionExpiredViewState();
}

class _ReviewSessionExpiredViewState
    extends ConsumerState<_ReviewSessionExpiredView> {
  bool _signingOut = false;

  Future<void> _signIn() async {
    if (_signingOut || ref.read(offlineGuardProvider).isOffline) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (error) {
      if (!mounted) return;
      final messages = AppLocalizations.of(context)!;
      final text = error is ApiFailure
          ? errorPresenterFor(messages).present(error)
          : messages.errorGeneric;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    return TicketMessageState(
      key: const Key('review_session_expired_view'),
      icon: Icons.lock_outline,
      title: messages.ticketSessionExpiredTitle,
      body: messages.ticketSessionExpiredBody,
      actions: [
        DawrPrimaryButton(
          label: messages.ticketSignIn,
          onPressed: _signingOut || offline ? null : _signIn,
        ),
      ],
    );
  }
}

class _LoadErrorView extends StatelessWidget {
  const _LoadErrorView({
    required this.error,
    required this.announce,
    required this.onRetry,
    required this.onBack,
  });

  final Object? error;
  final bool announce;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final detail = error is ApiFailure
        ? errorPresenterFor(messages).present(error! as ApiFailure)
        : messages.errorGeneric;

    return TicketMessageState(
      key: const Key('review_load_error_view'),
      icon: Icons.cloud_off_outlined,
      title: messages.reviewLoadErrorTitle,
      body: detail,
      announce: announce,
      actions: [
        DawrPrimaryButton(label: messages.ticketRetry, onPressed: onRetry),
        DawrSecondaryButton(
          label: messages.reviewBackToVisit,
          onPressed: onBack,
        ),
      ],
    );
  }
}
