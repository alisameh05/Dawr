import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/domain/desk_daily_state.dart';
import 'package:dawr/features/queue_ops/domain/desk_recall.dart';
import 'package:dawr/features/queue_ops/domain/desk_session_state.dart';
import 'package:dawr/features/queue_ops/domain/desk_timing.dart';
import 'package:dawr/features/queue_ops/presentation/desk_daily_counts.dart';
import 'package:dawr/features/queue_ops/presentation/desk_missed_list.dart';
import 'package:dawr/features/queue_ops/presentation/desk_session_card.dart';
import 'package:dawr/features/queue_ops/presentation/desk_session_sheets.dart';
import 'package:dawr/features/queue_ops/presentation/queue_ops_providers.dart';
import 'package:dawr/features/queue_ops/presentation/staff_action_dock.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Closes any modal sheet or dialog pushed above the active page route,
/// leaving the page itself mounted so it can render its new state.
void dismissOpenOverlays(BuildContext context) {
  final navigator = Navigator.maybeOf(context);
  if (navigator == null || !navigator.mounted) return;
  navigator.popUntil((route) => route.isFirst || route.settings is Page);
}

enum _DeskNoticeAction { retryCallNext, checkLiveState }

final class _DeskNotice {
  const _DeskNotice({
    required this.text,
    required this.isError,
    this.action,
    this.statusScoped,
    this.awaitStatusMatch = false,
    this.liveSessionConflict = false,
    this.conflictInitialStatus,
  });

  final String text;
  final bool isError;
  final _DeskNoticeAction? action;

  /// When set, this notice describes a specific live [QueueStatus] and is
  /// cleared automatically once the observed status changes away from it.
  final QueueStatus? statusScoped;

  /// Delays clearing [statusScoped] until the live stream has observed
  /// [statusScoped] at least once (handles replies arriving before snapshots).
  final bool awaitStatusMatch;

  /// When true, the displayed text is rendered live from the current
  /// [QueueStatus] so a delayed snapshot corrects the conflict message instead
  /// of deleting it.
  final bool liveSessionConflict;

  /// Cached status at the time a [liveSessionConflict] reply arrived.
  final QueueStatus? conflictInitialStatus;

  _DeskNotice copyWith({QueueStatus? statusScoped, bool? awaitStatusMatch}) =>
      _DeskNotice(
        text: text,
        isError: isError,
        action: action,
        statusScoped: statusScoped ?? this.statusScoped,
        awaitStatusMatch: awaitStatusMatch ?? this.awaitStatusMatch,
        liveSessionConflict: liveSessionConflict,
        conflictInitialStatus: conflictInitialStatus,
      );
}

({bool clear, _DeskNotice? updated}) _computeStatusNoticeUpdate({
  required _DeskNotice? notice,
  required QueueStatus liveStatus,
  required bool drainAutoClosed,
}) {
  if (notice == null || drainAutoClosed) {
    return (clear: false, updated: null);
  }
  if (notice.liveSessionConflict) {
    if (notice.statusScoped == null) {
      if (liveStatus != notice.conflictInitialStatus) {
        return (
          clear: false,
          updated: notice.copyWith(statusScoped: liveStatus),
        );
      }
      return (clear: false, updated: null);
    }
    if (liveStatus != notice.statusScoped) {
      return (clear: true, updated: null);
    }
    return (clear: false, updated: null);
  }
  final scoped = notice.statusScoped;
  if (scoped == null) return (clear: false, updated: null);
  if (notice.awaitStatusMatch) {
    if (liveStatus == scoped) {
      return (clear: false, updated: notice.copyWith(awaitStatusMatch: false));
    }
    return (clear: false, updated: null);
  }
  if (liveStatus != scoped) {
    return (clear: true, updated: null);
  }
  return (clear: false, updated: null);
}

/// The shared live desk for one Queue (SPEC-3.1.7, SPEC-3.3.3, SPEC-3.3.13):
/// live Queue state, active Ticket with timers and R-13 reminder, compact
/// waiting rows, separate Session card and fixed action dock.
/// Used identically by both Staff and Admins.
class StaffQueuePanel extends ConsumerStatefulWidget {
  const StaffQueuePanel({
    required this.orgId,
    required this.queueId,
    required this.notConnected,
    this.footer,
    this.onAccessChanged,
    super.key,
  });

  final String orgId;
  final String queueId;

  /// Shown when the fake data source has no such Organization or Queue yet
  /// (`not_found`), instead of an error: there is nothing to operate.
  final Widget notConnected;

  /// Optional content scrolled after the Session card.
  final Widget? footer;

  /// Notifies the host screen when live Queue access is lost (`true`) or
  /// confirmed (`false`) on either the Organization or Ticket stream, so a
  /// detail header can hide the Queue name immediately.
  final ValueChanged<bool>? onAccessChanged;

  @override
  ConsumerState<StaffQueuePanel> createState() => _StaffQueuePanelState();
}

class _StaffQueuePanelState extends ConsumerState<StaffQueuePanel>
    with WidgetsBindingObserver {
  /// `requestId` of a Call Next that may need a retry. It is kept only after a
  /// failure whose outcome is unknown (or `conflict_retry`), so the retry
  /// returns the original result (API-21); a fresh tap after any other outcome
  /// gets a new id.
  String? _callNextRequestId;

  /// A Walk-in submission that failed with an unknown outcome, retried from
  /// the same sheet with the same label (API-19). Closing the sheet or
  /// editing the label starts a new submission with a new id.
  ({String requestId, String label})? _walkInRetry;

  /// Monotonic token scoped to the currently open walk-in sheet so late
  /// responses from a closed sheet can never restore `_walkInRetry`.
  int _walkInSheetToken = 0;
  bool _walkInSheetOpen = false;

  /// Latest outcome from a closed sheet that arrived while a newer walk-in
  /// sheet was open; surfaced on the desk once the newer sheet closes.
  _DeskNotice? _pendingLateWalkInNotice;

  /// Ticket IDs whose R-13 30-minute reminder has already been announced.
  final _announcedReminderTicketIds = <String>{};

  /// Call-scoped keys (`ticketId:calledAt`) whose zero-grace checking notice
  /// has already been announced, so a recalled Ticket announces expiry again.
  final _announcedGraceExpiredKeys = <String>{};

  /// Left-desk explanation keys that have already been announced once.
  final _announcedLeftDeskKeys = <String>{};

  /// Ticket IDs acted on by this device (in flight or confirmed), so we never
  /// blame another device or Grace expiry for a local tap.
  final _locallyActedTicketIds = <String>{};

  DeskTicketSnapshot? _previousSnapshot;
  TicketLeftDeskEvent? _leftDeskEvent;

  DailyCountsState _dailyCounts = const DailyCountsLoading();
  String? _countsCairoDate;
  List<Ticket>? _lastTicketsRef;
  Timer? _countsDebounce;
  bool _countsInFlight = false;
  bool _countsDirty = false;
  int _countsGeneration = 0;
  bool _observedSnapshotScheduled = false;
  TicketLeftDeskEvent? _pendingLeftEvent;
  bool _pendingClearLeftEvent = false;
  bool _pendingDateChanged = false;
  bool _pendingImmediateCountsRead = false;
  bool _pendingDebouncedCountsRead = false;

  bool _busy = false;
  bool _ticketAccessLost = false;
  bool _checkingLiveState = false;
  bool _awaitingOrgRefreshForLiveCheck = false;
  bool _suppressDrainAutoClose = false;
  bool _pendingDrainAutoClosed = false;
  bool _closeDrainInFlight = false;
  bool _pendingClearStaleStatusNotice = false;
  List<Ticket>? _pendingReceiptWalkIns;
  DeskListTab _selectedTab = DeskListTab.waiting;

  /// Affected Ticket IDs and walk-ins captured when confirming `closeCancel`
  /// if the reply was lost (AIR-156-001, AIR-156-006), preserved until a live
  /// check settles the outcome.
  ({String? sessionId, List<Ticket> walkIns, Set<String> affectedTicketIds})?
  _unconfirmedCancelWalkIns;

  List<String> _missedPendingCancelIds(
    Set<String> affectedTicketIds,
    List<Ticket> tickets,
  ) => [
    for (final ticket in tickets)
      if (affectedTicketIds.contains(ticket.ticketId) &&
          ticket.status == TicketStatus.missed)
        ticket.ticketId,
  ];

  /// Latest outcome, shown above the dock so nothing covers the dock itself.
  _DeskNotice? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countsDebounce?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final todayCairo = CairoTime.dateString(ref.read(clockProvider).now());
    if (_countsCairoDate != null && _countsCairoDate != todayCairo) {
      _handleCairoDateChange(todayCairo);
    }
  }

  @override
  void didUpdateWidget(StaffQueuePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId ||
        oldWidget.queueId != widget.queueId) {
      _busy = false;
      _ticketAccessLost = false;
      _checkingLiveState = false;
      _awaitingOrgRefreshForLiveCheck = false;
      _suppressDrainAutoClose = false;
      _pendingDrainAutoClosed = false;
      _closeDrainInFlight = false;
      _pendingClearStaleStatusNotice = false;
      _pendingReceiptWalkIns = null;
      _unconfirmedCancelWalkIns = null;
      _selectedTab = DeskListTab.waiting;
      _callNextRequestId = null;
      _walkInSheetToken++;
      _walkInSheetOpen = false;
      _walkInRetry = null;
      _pendingLateWalkInNotice = null;
      _notice = null;
      _previousSnapshot = null;
      _leftDeskEvent = null;
      _locallyActedTicketIds.clear();
      _pendingLeftEvent = null;
      _pendingClearLeftEvent = false;
      _pendingDateChanged = false;
      _pendingImmediateCountsRead = false;
      _pendingDebouncedCountsRead = false;
      _resetDailyCounts();
    }
  }

  void _resetCountsReadState() {
    _countsGeneration++;
    _countsDebounce?.cancel();
    _countsDebounce = null;
    _countsInFlight = false;
    _countsDirty = false;
  }

  void _resetDailyCounts() {
    _resetCountsReadState();
    _countsCairoDate = null;
    _lastTicketsRef = null;
    _dailyCounts = const DailyCountsLoading();
  }

  void _handleCairoDateChange(String todayCairo) {
    _resetCountsReadState();
    _countsCairoDate = todayCairo;
    setState(() => _dailyCounts = const DailyCountsLoading());
    _scheduleDailyCountsRead(immediate: true);
  }

  void _scheduleDailyCountsRead({bool immediate = false}) {
    _countsDebounce?.cancel();
    _countsDebounce = null;
    if (immediate) {
      unawaited(_fetchDailyCounts());
      return;
    }
    _countsDebounce = Timer(dailyCountsDebounce, () {
      _countsDebounce = null;
      if (mounted) unawaited(_fetchDailyCounts());
    });
  }

  Future<void> _fetchDailyCounts() async {
    final repo = ref.read(analyticsRepositoryProvider);
    if (repo == null) return;
    if (_countsInFlight) {
      _countsDirty = true;
      return;
    }
    _countsInFlight = true;
    _countsDirty = false;
    var immediateFollowUp = false;
    final generation = ++_countsGeneration;
    final orgId = widget.orgId;
    final queueId = widget.queueId;
    // Never send yesterday's date across Cairo midnight: Staff may only read
    // today's stats (API-29), and a stale date would raise forbidden_org_access.
    final requestDate = CairoTime.dateString(ref.read(clockProvider).now());
    if (_countsCairoDate != requestDate) {
      _countsCairoDate = requestDate;
    }
    try {
      final stats = await repo.queryDailyQueueStats(
        orgId: orgId,
        queueId: queueId,
        startDateCairo: requestDate,
        endDateCairo: requestDate,
      );
      if (!mounted || generation != _countsGeneration) return;
      final currentCairo = CairoTime.dateString(ref.read(clockProvider).now());
      if (currentCairo != requestDate) {
        // Midnight rolled over while yesterday's read was in flight; discard
        // yesterday's totals and re-read for today immediately.
        _countsCairoDate = currentCairo;
        _countsDirty = true;
        immediateFollowUp = true;
        setState(() => _dailyCounts = const DailyCountsLoading());
        return;
      }
      final summary = AnalyticsSummary.fromStats(stats);
      setState(() {
        _dailyCounts = DailyCountsReady(
          served: summary.totalServed,
          missed: summary.missedCount,
          canceled: summary.canceledCount,
        );
      });
    } on Object catch (error) {
      if (!mounted || generation != _countsGeneration) return;
      final currentCairo = CairoTime.dateString(ref.read(clockProvider).now());
      if (_isAccessLost(error) && currentCairo != requestDate) {
        // Midnight rolled over while the request was in flight; clear stale
        // yesterday counts and re-read today immediately.
        _countsCairoDate = currentCairo;
        _countsDirty = true;
        immediateFollowUp = true;
        setState(() => _dailyCounts = const DailyCountsLoading());
      } else {
        // Keep the desk live: Organization and Ticket streams own desk access.
        // A refused API-29 read (e.g. a Staff phone clock slightly behind
        // Cairo midnight) only marks counts unavailable or outdated with Retry.
        setState(() {
          _dailyCounts = switch (_dailyCounts) {
            DailyCountsReady(:final served, :final missed, :final canceled) =>
              DailyCountsReady(
                served: served,
                missed: missed,
                canceled: canceled,
                isStale: true,
              ),
            _ => const DailyCountsUnavailable(),
          };
        });
      }
    } finally {
      if (mounted && generation == _countsGeneration) {
        _countsInFlight = false;
        if (_countsDirty) {
          _countsDirty = false;
          _scheduleDailyCountsRead(immediate: immediateFollowUp);
        }
      }
    }
  }

  void _observeDeskSnapshot({
    required QueueConfig queue,
    required List<Ticket> tickets,
  }) {
    final rawActive = findActiveTicket(tickets);
    final active = queue.status == QueueStatus.closed ? null : rawActive;
    final waitingCount = queue.status == QueueStatus.closed
        ? 0
        : tickets.where((t) => t.status == TicketStatus.waiting).length;
    final previous = _previousSnapshot;
    final now = ref.read(clockProvider).now();
    final todayCairo = CairoTime.dateString(now);

    // Check for missed pending affected Tickets BEFORE detectTicketLeftDesk and
    // drainAutoClosed so normal missed/auto-close notices fire if an
    // unconfirmed closeCancel was never applied (AIR-156-006).
    final pendingCancelBeforeChecks = _unconfirmedCancelWalkIns;
    if (pendingCancelBeforeChecks != null &&
        (pendingCancelBeforeChecks.sessionId == queue.currentSessionId ||
            pendingCancelBeforeChecks.sessionId == previous?.sessionId)) {
      final missedPendingIds = _missedPendingCancelIds(
        pendingCancelBeforeChecks.affectedTicketIds,
        tickets,
      );
      if (missedPendingIds.isNotEmpty) {
        _unconfirmedCancelWalkIns = null;
        _suppressDrainAutoClose = false;
        _locallyActedTicketIds.removeAll(missedPendingIds);
      }
    }

    // If a Ticket returns to active (e.g. recalled after a local Skip), stop
    // suppressing future left-desk explanations for it.
    if (active != null && active.ticketId != previous?.active?.ticketId) {
      _locallyActedTicketIds.remove(active.ticketId);
    }

    TicketLeftDeskEvent? nextLeftEvent;
    var clearLeftEvent = false;
    if (previous != null) {
      final detected = detectTicketLeftDesk(
        previous: previous,
        queue: queue,
        currentTickets: tickets,
        todayCairo: todayCairo,
        now: now,
        locallyActedTicketIds: _locallyActedTicketIds,
      );
      if (detected != null) {
        nextLeftEvent = detected;
      } else if (_leftDeskEvent != null &&
          ((active != null && active.ticketId != previous.active?.ticketId) ||
              (previous.queueStatus == QueueStatus.closed &&
                  queue.status == QueueStatus.open))) {
        clearLeftEvent = true;
      }
    }

    // Preserve the pre-midnight date while the same open/paused/draining
    // session waits for the EV-02 sweep to close it, so Row 4 (dailyReset)
    // still fires once the closed snapshot arrives after midnight.
    final effectiveCairo = effectiveQueueCairoDate(
      queue: queue,
      todayCairo: todayCairo,
    );
    final snapshotDate =
        previous != null &&
            queue.status != QueueStatus.closed &&
            queue.currentSessionId != null &&
            queue.currentSessionId == previous.sessionId &&
            effectiveCairo.compareTo(previous.cairoDate) > 0
        ? previous.cairoDate
        : effectiveCairo;

    // Wait for the Ticket stream before dropping the previous active Ticket
    // when the Queue closes, unless a daily reset was just detected (Row 4).
    final snapshotActive =
        queue.status == QueueStatus.closed &&
            nextLeftEvent?.reason != TicketLeftDeskReason.dailyReset &&
            previous?.active != null &&
            rawActive?.ticketId == previous!.active!.ticketId
        ? previous.active
        : active;

    _previousSnapshot = DeskTicketSnapshot(
      queueStatus: queue.status,
      active: snapshotActive,
      waitingCount: waitingCount,
      cairoDate: snapshotDate,
      sessionId: queue.currentSessionId,
    );

    final isFirstRead = _countsCairoDate == null;
    final dateChanged =
        _countsCairoDate != null && _countsCairoDate != todayCairo;
    final ticketsChanged =
        _lastTicketsRef != null && !identical(tickets, _lastTicketsRef);
    _lastTicketsRef = tickets;

    if (isFirstRead || dateChanged) {
      _countsCairoDate = todayCairo;
    }

    final drainAutoClosed =
        previous != null &&
        previous.queueStatus == QueueStatus.draining &&
        queue.status == QueueStatus.closed &&
        nextLeftEvent?.reason != TicketLeftDeskReason.dailyReset &&
        !_suppressDrainAutoClose;

    final currentNotice = _notice;
    final statusNoticeUpdate = _computeStatusNoticeUpdate(
      notice: currentNotice,
      liveStatus: queue.status,
      drainAutoClosed: drainAutoClosed,
    );
    final clearStaleStatusNotice = statusNoticeUpdate.clear;
    final updateNotice = statusNoticeUpdate.updated != null;

    if (queue.status != QueueStatus.closed) {
      final pendingCancel = _unconfirmedCancelWalkIns;
      final sameSession =
          pendingCancel != null &&
          queue.currentSessionId == pendingCancel.sessionId;
      final remoteProgressInSameSession =
          sameSession &&
          (active?.status == TicketStatus.serving ||
              (previous != null &&
                  previous.queueStatus == QueueStatus.open &&
                  (queue.status == QueueStatus.paused ||
                      queue.status == QueueStatus.draining)));
      if (remoteProgressInSameSession) {
        // Another device kept operating this session, proving the earlier
        // unconfirmed closeCancel was not applied (AIR-156-006).
        _unconfirmedCancelWalkIns = null;
        _suppressDrainAutoClose = false;
      }
    }

    var queuePendingReceipt = false;
    if (queue.status == QueueStatus.open) {
      _suppressDrainAutoClose = false;
      // Preserve unconfirmed walk-ins while the same session is still cached
      // as Open (delayed Closed snapshot). If a different session opened on
      // another device, the prior session closed, so surface the receipt once
      // instead of dropping it (AIR-156-001).
      final pendingCancel = _unconfirmedCancelWalkIns;
      if (pendingCancel != null &&
          queue.currentSessionId != pendingCancel.sessionId) {
        _unconfirmedCancelWalkIns = null;
        _pendingReceiptWalkIns = pendingCancel.walkIns;
        queuePendingReceipt = true;
      }
    }

    final shouldUpdateState =
        nextLeftEvent != null ||
        clearLeftEvent ||
        dateChanged ||
        drainAutoClosed ||
        clearStaleStatusNotice ||
        updateNotice ||
        queuePendingReceipt;

    if (!shouldUpdateState && !isFirstRead && !ticketsChanged) return;

    if (nextLeftEvent != null) {
      _pendingLeftEvent = nextLeftEvent;
      _pendingClearLeftEvent = false;
    } else if (clearLeftEvent) {
      _pendingLeftEvent = null;
      _pendingClearLeftEvent = true;
    }
    if (drainAutoClosed) _pendingDrainAutoClosed = true;
    if (clearStaleStatusNotice) _pendingClearStaleStatusNotice = true;
    if (dateChanged) _pendingDateChanged = true;
    if (isFirstRead || dateChanged) {
      _pendingImmediateCountsRead = true;
    } else if (ticketsChanged) {
      _pendingDebouncedCountsRead = true;
    }

    if (_observedSnapshotScheduled) return;
    _observedSnapshotScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _observedSnapshotScheduled = false;
      final leftEvent = _pendingLeftEvent;
      final clearLeft = _pendingClearLeftEvent;
      final pendingDateChanged = _pendingDateChanged;
      final pendingDrainClosed = _pendingDrainAutoClosed;
      final pendingClearStaleNotice = _pendingClearStaleStatusNotice;
      final pendingReceiptWalkIns = _pendingReceiptWalkIns;
      final immediateRead = _pendingImmediateCountsRead;
      final debouncedRead = _pendingDebouncedCountsRead;
      _pendingLeftEvent = null;
      _pendingClearLeftEvent = false;
      _pendingDateChanged = false;
      _pendingDrainAutoClosed = false;
      _pendingClearStaleStatusNotice = false;
      _pendingReceiptWalkIns = null;
      _pendingImmediateCountsRead = false;
      _pendingDebouncedCountsRead = false;
      if (!mounted) return;
      final liveStatus = _previousSnapshot?.queueStatus;
      final postFrameNoticeUpdate = liveStatus == null
          ? (clear: false, updated: null)
          : _computeStatusNoticeUpdate(
              notice: _notice,
              liveStatus: liveStatus,
              drainAutoClosed: pendingDrainClosed,
            );
      final shouldClearStale =
          (pendingClearStaleNotice || postFrameNoticeUpdate.clear) &&
          postFrameNoticeUpdate.clear;
      final updatedNotice = postFrameNoticeUpdate.updated;
      if (leftEvent != null ||
          clearLeft ||
          pendingDateChanged ||
          pendingDrainClosed ||
          shouldClearStale ||
          updatedNotice != null) {
        final messages = AppLocalizations.of(context)!;
        setState(() {
          if (leftEvent != null) {
            _leftDeskEvent = leftEvent;
          } else if (clearLeft) {
            _leftDeskEvent = null;
          }
          if (pendingDrainClosed) {
            _notice = _DeskNotice(
              text: messages.deskClosedBecauseEmpty,
              isError: false,
              statusScoped: QueueStatus.closed,
            );
          } else if (updatedNotice != null) {
            _notice = updatedNotice;
          } else if (shouldClearStale) {
            _notice = null;
          }
          if (pendingDateChanged) {
            _resetCountsReadState();
            _dailyCounts = const DailyCountsLoading();
          }
        });
      }
      if (immediateRead) {
        _scheduleDailyCountsRead(immediate: true);
      } else if (debouncedRead) {
        _scheduleDailyCountsRead();
      }
      if (pendingReceiptWalkIns != null && mounted) {
        unawaited(
          showCancelReceiptSheet(
            context,
            canceledTicketCount: null,
            confirmedWalkIns: pendingReceiptWalkIns,
          ),
        );
      }
    });
  }

  void _retryDailyCounts() => _scheduleDailyCountsRead(immediate: true);

  void _markLeftDeskAnnounced(String eventKey) {
    _announcedLeftDeskKeys.add(eventKey);
  }

  /// Runs [command] with one action in flight, mapping failures via [onFailure].
  Future<Object?> _perform<T>({
    required Future<T> Function() command,
    void Function(T result)? onSuccess,
    required _DeskNotice Function(AppLocalizations messages, Object failure)
    onFailure,
  }) async {
    if (_busy || !ref.read(queueOpsCanMutateProvider)) return null;
    final messages = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _notice = null;
    });
    Object? failed;
    try {
      final result = await command();
      if (mounted && onSuccess != null) {
        onSuccess(result);
      }
    } on Object catch (failure) {
      failed = failure;
      if (mounted) {
        _notice = onFailure(messages, failure);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return failed;
  }

  _DeskNotice _mapDeskFailure(
    AppLocalizations messages,
    Object failure, {
    required bool isCallNext,
    QueueStatus? currentQueueStatus,
    QueueTransitionAction? attemptedTransitionAction,
  }) {
    if (isSessionStateConflict(failure)) {
      final apiFailure = failure as ApiFailure;
      if (apiFailure.errorCode == 'serving_ticket_active') {
        return _DeskNotice(
          text: messages.sessionConflictServingActive,
          isError: true,
          statusScoped: currentQueueStatus,
        );
      }
      final text = currentQueueStatus != null
          ? messages.sessionConflictNotice(
              localizedQueueStatus(messages, currentQueueStatus),
            )
          : messages.errorInvalidQueueTransition;
      final alreadyConflicting =
          currentQueueStatus != null &&
          attemptedTransitionAction != null &&
          !queueStatusAllowsAction(
            currentQueueStatus,
            attemptedTransitionAction,
          );
      return _DeskNotice(
        text: text,
        isError: true,
        statusScoped: alreadyConflicting ? currentQueueStatus : null,
        liveSessionConflict: currentQueueStatus != null && !alreadyConflicting,
        conflictInitialStatus: currentQueueStatus,
      );
    }
    if (isDeskStateConflict(failure)) {
      return _DeskNotice(text: messages.deskConflictNotice, isError: true);
    }
    if (isCallNext && shouldReuseRequestId(failure)) {
      final text = isUnconfirmed(failure)
          ? messages.deskUnconfirmedCallNext
          : _failureText(messages, failure);
      return _DeskNotice(
        text: text,
        isError: true,
        action: _DeskNoticeAction.retryCallNext,
      );
    }
    if (isUnconfirmed(failure)) {
      return _DeskNotice(
        text: messages.deskUnconfirmedOtherAction,
        isError: true,
        action: _DeskNoticeAction.checkLiveState,
      );
    }
    return _DeskNotice(text: _failureText(messages, failure), isError: true);
  }

  Future<void> _advance(AdvanceAction action, {String? ticketId}) async {
    if (_busy || !ref.read(queueOpsCanMutateProvider)) return;
    if (action != AdvanceAction.callNext) {
      final trackedLocalId =
          ticketId != null &&
              (action == AdvanceAction.complete || action == AdvanceAction.skip)
          ? ticketId
          : null;
      final commandOrgId = widget.orgId;
      final commandQueueId = widget.queueId;
      if (trackedLocalId != null) _locallyActedTicketIds.add(trackedLocalId);
      final failure = await _perform<AdvanceTicketResult?>(
        command: () async {
          final repo = ref.read(queueOpsRepositoryProvider);
          if (repo == null) return null;
          return repo.advanceTicket(
            orgId: commandOrgId,
            queueId: commandQueueId,
            action: action,
            ticketId: ticketId,
          );
        },
        onSuccess: (result) {
          _callNextRequestId = null;
          // Any successful Ticket action in the same session proves an earlier
          // unconfirmed closeCancel was not applied (AIR-156-006).
          _unconfirmedCancelWalkIns = null;
          if (result?.queueStatus != QueueStatus.closed) {
            _suppressDrainAutoClose = false;
          }
          if (action == AdvanceAction.recall &&
              commandOrgId == widget.orgId &&
              commandQueueId == widget.queueId) {
            _selectedTab = DeskListTab.waiting;
          }
          if ((action == AdvanceAction.complete ||
                  action == AdvanceAction.skip) &&
              result != null &&
              result.queueStatus == QueueStatus.closed) {
            final messages = AppLocalizations.of(context)!;
            _suppressDrainAutoClose = true;
            _notice = _DeskNotice(
              text: messages.deskClosedBecauseEmpty,
              isError: false,
              statusScoped: QueueStatus.closed,
              awaitStatusMatch: _currentQueueStatus() != QueueStatus.closed,
            );
            return;
          }
          if (action == AdvanceAction.complete && result != null) {
            final messages = AppLocalizations.of(context)!;
            final format = PaperPassFormat(messages.localeName);
            final number = format.identifier(result.ticket.ticketNumber);
            final seconds = result.ticket.serviceDurationSeconds;
            _notice = _DeskNotice(
              text: seconds == null
                  ? messages.deskCompletedNoDurationNotice(number)
                  : messages.deskCompletedNotice(
                      number,
                      format.isolatedElapsedTimer(Duration(seconds: seconds)),
                    ),
              isError: false,
            );
          }
        },
        onFailure: (messages, failure) =>
            _mapDeskFailure(messages, failure, isCallNext: false),
      );
      if (trackedLocalId != null &&
          failure != null &&
          !isUnconfirmed(failure)) {
        _locallyActedTicketIds.remove(trackedLocalId);
      }
      return;
    }

    final requestId = _callNextRequestId ??= ref
        .read(requestIdGeneratorProvider)
        .next();
    final failure = await _perform<AdvanceTicketResult?>(
      command: () async {
        final repo = ref.read(queueOpsRepositoryProvider);
        if (repo == null) return null;
        return repo.advanceTicket(
          orgId: widget.orgId,
          queueId: widget.queueId,
          action: action,
          requestId: requestId,
        );
      },
      onSuccess: (result) {
        _unconfirmedCancelWalkIns = null;
        if (result?.queueStatus != QueueStatus.closed) {
          _suppressDrainAutoClose = false;
        }
      },
      onFailure: (messages, failure) =>
          _mapDeskFailure(messages, failure, isCallNext: true),
    );
    if (failure == null || !shouldReuseRequestId(failure)) {
      _callNextRequestId = null;
    }
  }

  QueueStatus? _currentQueueStatus() =>
      switch (ref.read(organizationAndQueuesProvider(widget.orgId))) {
        AsyncData(:final value) =>
          value.queues
              .where((q) => q.queueId == widget.queueId && !q.archived)
              .firstOrNull
              ?.status,
        _ => null,
      };

  Future<void> _transition(
    QueueTransitionAction action, {
    List<Ticket> confirmedWalkIns = const [],
    Set<String> affectedTicketIds = const {},
  }) async {
    if (_busy || !ref.read(queueOpsCanMutateProvider)) return;
    final activeId = action == QueueTransitionAction.closeCancel
        ? _previousSnapshot?.active?.ticketId
        : null;
    if (activeId != null) _locallyActedTicketIds.add(activeId);
    final cancelSessionId = action == QueueTransitionAction.closeCancel
        ? _currentSessionId()
        : null;
    if (action == QueueTransitionAction.closeCancel) {
      _suppressDrainAutoClose = true;
    }
    final isLocalCloseDrain = action == QueueTransitionAction.closeDrain;
    if (isLocalCloseDrain) {
      _closeDrainInFlight = true;
    }
    QueueTransitionResult? succeededResult;
    final Object? failure;
    try {
      failure = await _perform<QueueTransitionResult?>(
        command: () async {
          final repo = ref.read(queueOpsRepositoryProvider);
          if (repo == null) return null;
          return repo.transitionQueueStatus(
            orgId: widget.orgId,
            queueId: widget.queueId,
            action: action,
          );
        },
        onSuccess: (result) {
          if (isLocalCloseDrain) _closeDrainInFlight = false;
          succeededResult = result;
          _callNextRequestId = null;
          if (action == QueueTransitionAction.open) {
            _leftDeskEvent = null;
            _suppressDrainAutoClose = false;
            _unconfirmedCancelWalkIns = null;
          } else if (action == QueueTransitionAction.closeCancel) {
            _unconfirmedCancelWalkIns = null;
          } else if (action == QueueTransitionAction.closeDrain &&
              result?.status == QueueStatus.closed) {
            _unconfirmedCancelWalkIns = null;
            _suppressDrainAutoClose = true;
            final messages = AppLocalizations.of(context)!;
            _notice = _DeskNotice(
              text: messages.deskClosedBecauseEmpty,
              isError: false,
              statusScoped: QueueStatus.closed,
              awaitStatusMatch: _currentQueueStatus() != QueueStatus.closed,
            );
          } else {
            // pause, resume, or closeDrain -> draining proves an earlier
            // unconfirmed closeCancel was not applied (AIR-156-006).
            _unconfirmedCancelWalkIns = null;
            _suppressDrainAutoClose = false;
          }
        },
        onFailure: (messages, failure) {
          if (isLocalCloseDrain) _closeDrainInFlight = false;
          return _mapDeskFailure(
            messages,
            failure,
            isCallNext: false,
            currentQueueStatus: _currentQueueStatus(),
            attemptedTransitionAction: action,
          );
        },
      );
    } finally {
      if (isLocalCloseDrain) _closeDrainInFlight = false;
    }
    final priorPendingCancel = action == QueueTransitionAction.closeCancel
        ? _unconfirmedCancelWalkIns
        : null;
    if (action == QueueTransitionAction.closeCancel && failure != null) {
      if (isUnconfirmed(failure)) {
        _unconfirmedCancelWalkIns = (
          sessionId: cancelSessionId,
          walkIns: confirmedWalkIns,
          affectedTicketIds: {...affectedTicketIds, ?activeId},
        );
      } else if (failure is ApiFailure &&
          failure.errorCode == 'invalid_queue_transition' &&
          priorPendingCancel != null) {
        // A repeated closeCancel is rejected with invalid_queue_transition
        // because the earlier unconfirmed cancel already closed the Queue;
        // clear the stale conflict notice and show the receipt right away
        // (AIR-156-001).
        _unconfirmedCancelWalkIns = null;
        if (mounted) {
          setState(() => _notice = null);
          await showCancelReceiptSheet(
            context,
            canceledTicketCount: null,
            confirmedWalkIns: priorPendingCancel.walkIns,
          );
        }
      } else if (failure is ApiFailure &&
          failure.errorCode == 'invalid_queue_transition') {
        // No earlier unconfirmed cancel; keep the conflict notice as-is.
      } else {
        _suppressDrainAutoClose = false;
        _unconfirmedCancelWalkIns = null;
      }
    }
    if (activeId != null && failure != null && !isUnconfirmed(failure)) {
      _locallyActedTicketIds.remove(activeId);
    }
    if (action == QueueTransitionAction.closeCancel &&
        succeededResult != null &&
        mounted) {
      await showCancelReceiptSheet(
        context,
        canceledTicketCount: succeededResult!.canceledTicketCount,
        confirmedWalkIns: confirmedWalkIns,
      );
    }
  }

  String? _currentSessionId() =>
      switch (ref.read(organizationAndQueuesProvider(widget.orgId))) {
        AsyncData(:final value) =>
          value.queues
              .where((q) => q.queueId == widget.queueId && !q.archived)
              .firstOrNull
              ?.currentSessionId,
        _ => null,
      };

  QueueStatus? _queueStatusFrom(OrganizationAndQueues value) => value.queues
      .where((q) => q.queueId == widget.queueId && !q.archived)
      .firstOrNull
      ?.status;

  String? _queueSessionIdFrom(OrganizationAndQueues value) => value.queues
      .where((q) => q.queueId == widget.queueId && !q.archived)
      .firstOrNull
      ?.currentSessionId;

  void _completeLiveStateCheck(
    AppLocalizations messages, {
    QueueStatus? observedStatus,
    String? observedSessionId,
  }) {
    final currentStatus = observedStatus ?? _currentQueueStatus();
    final currentSessionId = observedSessionId ?? _currentSessionId();
    if (currentStatus == QueueStatus.draining) {
      _suppressDrainAutoClose = false;
    }
    final pendingCancel = _unconfirmedCancelWalkIns;
    final pendingSessionId = pendingCancel?.sessionId;
    final pendingTickets = pendingCancel == null || pendingSessionId == null
        ? const <Ticket>[]
        : (ref
                  .read(
                    deskTicketsProvider((
                      orgId: widget.orgId,
                      queueId: widget.queueId,
                      sessionId: pendingSessionId,
                    )),
                  )
                  .value ??
              const <Ticket>[]);
    final missedPendingIds = pendingCancel == null
        ? const <String>[]
        : _missedPendingCancelIds(
            pendingCancel.affectedTicketIds,
            pendingTickets,
          );
    final cancelNotApplied = missedPendingIds.isNotEmpty;
    final wasDrainingBeforeClose =
        _previousSnapshot?.queueStatus == QueueStatus.draining;
    if (cancelNotApplied) {
      _unconfirmedCancelWalkIns = null;
      _suppressDrainAutoClose = false;
      _locallyActedTicketIds.removeAll(missedPendingIds);
    } else if (pendingCancel != null && currentStatus != null) {
      _unconfirmedCancelWalkIns = null;
    }
    final showPendingReceipt =
        !cancelNotApplied &&
        pendingCancel != null &&
        (currentStatus == QueueStatus.closed ||
            (currentSessionId != null &&
                currentSessionId != pendingCancel.sessionId));
    setState(() {
      _checkingLiveState = false;
      _awaitingOrgRefreshForLiveCheck = false;
      _notice =
          cancelNotApplied &&
              currentStatus == QueueStatus.closed &&
              wasDrainingBeforeClose
          ? _DeskNotice(
              text: messages.deskClosedBecauseEmpty,
              isError: false,
              statusScoped: QueueStatus.closed,
            )
          : _DeskNotice(text: messages.deskStateCheckedNotice, isError: false);
    });
    if (showPendingReceipt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          showCancelReceiptSheet(
            context,
            canceledTicketCount: null,
            confirmedWalkIns: pendingCancel.walkIns,
          ),
        );
      });
    }
  }

  void _checkLiveState() {
    if (_checkingLiveState) return;
    final offlineState = ref.read(offlineGuardProvider);
    if (offlineState.isOffline) {
      // Re-check connectivity without claiming live state was verified;
      // keep the unconfirmed warning and button on screen.
      ref.read(offlineGuardProvider.notifier).refresh();
      return;
    }
    final awaitOrgSnapshot = _unconfirmedCancelWalkIns != null;
    setState(() {
      _checkingLiveState = true;
      _awaitingOrgRefreshForLiveCheck = awaitOrgSnapshot;
    });
    // Re-attach existing live reads while retaining last known snapshots;
    // never invalidate them here or a failing refresh wipes the desk.
    ref.read(offlineGuardProvider.notifier).refresh();
    if (mounted && _checkingLiveState && !_awaitingOrgRefreshForLiveCheck) {
      final after = ref.read(offlineGuardProvider);
      if (after.canMutate) {
        _completeLiveStateCheck(AppLocalizations.of(context)!);
      } else if (after.readFailed) {
        setState(() => _checkingLiveState = false);
      }
    }
  }

  void _refreshOffline() {
    ref.read(offlineGuardProvider.notifier).refresh();
    final orgAsync = ref.read(organizationAndQueuesProvider(widget.orgId));
    if (!orgAsync.hasValue) {
      ref.invalidate(organizationAndQueuesProvider(widget.orgId));
      return;
    }
    final sessionId = _currentSessionId();
    if (sessionId != null) {
      final key = (
        orgId: widget.orgId,
        queueId: widget.queueId,
        sessionId: sessionId,
      );
      if (!ref.read(deskTicketsProvider(key)).hasValue) {
        ref.invalidate(deskTicketsProvider(key));
      }
    }
  }

  Future<void> _addWalkIn({
    required QueueStatus initialStatus,
    required int initialWaitingCount,
    required int initialCountedCount,
    required int? initialCapacityCap,
  }) async {
    final sheetToken = ++_walkInSheetToken;
    _walkInSheetOpen = true;
    _walkInRetry = null;
    try {
      await showWalkInSheet(
        context,
        queueId: widget.queueId,
        initialStatus: initialStatus,
        initialWaitingCount: initialWaitingCount,
        initialCountedCount: initialCountedCount,
        initialCapacityCap: initialCapacityCap,
        submit: (label) => _submitWalkIn(label, sheetToken: sheetToken),
        onLabelChanged: () => _clearWalkInRetry(sheetToken),
      );
    } finally {
      if (_walkInSheetToken == sheetToken) {
        _walkInSheetToken++;
        _walkInSheetOpen = false;
        _walkInRetry = null;
        final pending = _pendingLateWalkInNotice;
        if (pending != null && mounted) {
          _pendingLateWalkInNotice = null;
          setState(() => _notice = pending);
        }
      }
    }
  }

  void _recordLateWalkInNotice(_DeskNotice notice) {
    if (!mounted) return;
    if (_walkInSheetOpen) {
      // Keep an unseen failure over a later-arriving success.
      if (_pendingLateWalkInNotice?.isError != true || notice.isError) {
        _pendingLateWalkInNotice = notice;
      }
      return;
    }
    setState(() => _notice = notice);
  }

  void _clearWalkInRetry(int sheetToken) {
    if (_walkInSheetToken == sheetToken) {
      _walkInRetry = null;
    }
  }

  /// Sends one Walk-in and returns the receipt Ticket or error details.
  Future<WalkInSubmitOutcome> _submitWalkIn(
    String rawLabel, {
    required int sheetToken,
  }) async {
    final messages = AppLocalizations.of(context)!;
    if (!ref.read(queueOpsCanMutateProvider)) {
      return (
        ticket: null,
        error: messages.offlineUnknown,
        canRetrySameId: false,
      );
    }
    final repo = ref.read(queueOpsRepositoryProvider);
    if (repo == null) {
      return (
        ticket: null,
        error: _failureText(
          messages,
          const ApiFailure(errorCode: 'unauthenticated'),
        ),
        canRetrySameId: false,
      );
    }
    final format = PaperPassFormat(messages.localeName);
    final label = rawLabel.trim();
    final retry = sheetToken == _walkInSheetToken ? _walkInRetry : null;
    final requestId = retry != null && retry.label == label
        ? retry.requestId
        : ref.read(requestIdGeneratorProvider).next();
    try {
      final ticket = await repo.addWalkInTicket(
        requestId: requestId,
        orgId: widget.orgId,
        queueId: widget.queueId,
        walkInLabel: label.isEmpty ? null : label,
      );
      if (sheetToken == _walkInSheetToken) {
        _walkInRetry = null;
        if (mounted) {
          setState(() {
            _notice = _DeskNotice(
              text: messages.staffWalkInAdded(
                format.identifier(ticket.ticketNumber),
              ),
              isError: false,
            );
          });
        }
      } else {
        _recordLateWalkInNotice(
          _DeskNotice(
            text: messages.staffWalkInAdded(
              format.identifier(ticket.ticketNumber),
            ),
            isError: false,
          ),
        );
      }
      return (ticket: ticket, error: null, canRetrySameId: false);
    } on Object catch (failure) {
      final reusable = shouldReuseRequestId(failure);
      final unconfirmed = isUnconfirmed(failure);
      final sheetErrorText = unconfirmed
          ? messages.walkInUnconfirmedMessage
          : _failureText(messages, failure);
      if (sheetToken == _walkInSheetToken) {
        _walkInRetry = reusable ? (requestId: requestId, label: label) : null;
      } else {
        // The sheet closed before this reply arrived: never poison a future
        // sheet's retry ID, and never promise a same-request retry on the desk
        // once the requestId has been dropped.
        final deskErrorText = unconfirmed
            ? messages.deskUnconfirmedOtherAction
            : _failureText(messages, failure);
        _recordLateWalkInNotice(
          _DeskNotice(
            text: deskErrorText,
            isError: true,
            action: unconfirmed ? _DeskNoticeAction.checkLiveState : null,
          ),
        );
      }
      return (ticket: null, error: sheetErrorText, canRetrySameId: reusable);
    }
  }

  Future<void> _markAbsent(Ticket ticket) async {
    final format = PaperPassFormat(AppLocalizations.of(context)!.localeName);
    final confirmed = await showMarkAbsentSheet(
      context,
      ticketLabel: format.identifier(ticket.ticketNumber),
    );
    if (!confirmed || !mounted) return;
    await _advance(AdvanceAction.skip, ticketId: ticket.ticketId);
  }

  Future<void> _startSession() async {
    final pendingCancel = _unconfirmedCancelWalkIns;
    if (pendingCancel != null && _currentQueueStatus() == QueueStatus.closed) {
      _unconfirmedCancelWalkIns = null;
      await showCancelReceiptSheet(
        context,
        canceledTicketCount: null,
        confirmedWalkIns: pendingCancel.walkIns,
      );
      return;
    }
    final confirmed = await showStartSessionSheet(
      context,
      orgId: widget.orgId,
      queueId: widget.queueId,
    );
    if (!confirmed || !mounted) return;
    await _transition(QueueTransitionAction.open);
  }

  Future<void> _pauseSession() async {
    final confirmed = await showPauseSessionSheet(
      context,
      orgId: widget.orgId,
      queueId: widget.queueId,
    );
    if (!confirmed || !mounted) return;
    await _transition(QueueTransitionAction.pause);
  }

  Future<void> _closeQueue() async {
    final result = await showCloseQueueSheet(
      context,
      orgId: widget.orgId,
      queueId: widget.queueId,
    );
    if (result == null || !mounted) return;
    switch (result) {
      case CloseQueueDrain():
        await _transition(QueueTransitionAction.closeDrain);
      case CloseQueueCancel(:final confirmedWalkIns, :final affectedTicketIds):
        await _transition(
          QueueTransitionAction.closeCancel,
          confirmedWalkIns: confirmedWalkIns,
          affectedTicketIds: affectedTicketIds,
        );
    }
  }

  void _markReminderAnnounced(String ticketId) {
    _announcedReminderTicketIds.add(ticketId);
  }

  void _markGraceExpiredAnnounced(String callKey) {
    _announcedGraceExpiredKeys.add(callKey);
  }

  Widget _offlineOrLoading(BuildContext context, bool isOffline) => isOffline
      ? _DeskOfflineEmpty(onRetry: _refreshOffline)
      : _DeskMessage(
          child: Text(
            AppLocalizations.of(context)!.staffDeskLoading,
            key: const Key('staff_desk_loading'),
          ),
        );

  Widget _offlineOrError(Object error, bool isOffline, VoidCallback retry) =>
      _isAccessLost(error)
      ? widget.notConnected
      : isOffline
      ? _DeskOfflineEmpty(onRetry: _refreshOffline)
      : _DeskFailure(error: error, retry: retry);

  @override
  Widget build(BuildContext context) {
    final isOffline = ref.watch(
      offlineGuardProvider.select((state) => state.isOffline),
    );
    ref.listen<OfflineState>(offlineGuardProvider, (previous, next) {
      final reconnected =
          (previous?.isOffline == true && !next.isOffline) ||
          (previous?.readFailed == true &&
              !next.readFailed &&
              next.canMutate &&
              _dailyCounts is DailyCountsUnavailable);
      if (reconnected && mounted && _countsCairoDate != null) {
        final todayCairo = CairoTime.dateString(ref.read(clockProvider).now());
        if (todayCairo != _countsCairoDate) {
          _handleCairoDateChange(todayCairo);
        } else {
          _scheduleDailyCountsRead();
        }
      }
      if (!_checkingLiveState || !mounted) return;
      if (next.canMutate) {
        if (!_awaitingOrgRefreshForLiveCheck) {
          _completeLiveStateCheck(AppLocalizations.of(context)!);
        } else {
          // OfflineGuard publishes canMutate just before forwarding the
          // refreshed Organization snapshot via output.add (AIR-156-001).
          // Finish on the next frame so any queued server snapshot lands first.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_checkingLiveState) return;
            if (ref.read(offlineGuardProvider).canMutate) {
              _completeLiveStateCheck(AppLocalizations.of(context)!);
            }
          });
        }
      } else if (next.readFailed) {
        setState(() {
          _checkingLiveState = false;
          _awaitingOrgRefreshForLiveCheck = false;
        });
      }
    });
    ref.listen<AsyncValue<OrganizationAndQueues>>(
      organizationAndQueuesProvider(widget.orgId),
      (_, next) {
        final lost = switch (next) {
          AsyncData(:final value) => !value.queues.any(
            (candidate) =>
                candidate.queueId == widget.queueId && !candidate.archived,
          ),
          AsyncError(:final error) => _isAccessLost(error),
          _ => false,
        };
        if (lost && mounted) {
          dismissOpenOverlays(context);
          widget.onAccessChanged?.call(true);
        } else if (!lost &&
            next is AsyncData &&
            !_ticketAccessLost &&
            mounted) {
          widget.onAccessChanged?.call(false);
        }
        if (_awaitingOrgRefreshForLiveCheck && mounted) {
          switch (next) {
            case AsyncData(:final value):
              // Only settle on a server snapshot (canMutate == true). Cached
              // snapshots arrive while canMutate is still false and must NOT
              // clear the wait (AIR-156-001).
              if (ref.read(offlineGuardProvider).canMutate) {
                final observedStatus = _queueStatusFrom(value);
                final observedSessionId = _queueSessionIdFrom(value);
                _completeLiveStateCheck(
                  AppLocalizations.of(context)!,
                  observedStatus: observedStatus,
                  observedSessionId: observedSessionId,
                );
              }
            case AsyncError():
              setState(() {
                _checkingLiveState = false;
                _awaitingOrgRefreshForLiveCheck = false;
              });
            case AsyncLoading():
              break;
          }
        }
      },
    );
    final queues = ref.watch(organizationAndQueuesProvider(widget.orgId));
    return queues.when(
      loading: () => _offlineOrLoading(context, isOffline),
      error: (error, _) => _offlineOrError(
        error,
        isOffline,
        () => ref.invalidate(organizationAndQueuesProvider(widget.orgId)),
      ),
      data: (data) {
        final queue = data.queues
            .where(
              (candidate) =>
                  candidate.queueId == widget.queueId && !candidate.archived,
            )
            .firstOrNull;
        if (queue == null) return widget.notConnected;
        return _buildDesk(context, data.organization, queue, isOffline);
      },
    );
  }

  Widget _buildDesk(
    BuildContext context,
    Organization organization,
    QueueConfig queue,
    bool isOffline,
  ) {
    final sessionId = queue.currentSessionId;
    final ticketsKey = sessionId == null
        ? null
        : (orgId: widget.orgId, queueId: widget.queueId, sessionId: sessionId);
    if (ticketsKey != null) {
      ref.listen<AsyncValue<List<Ticket>>>(deskTicketsProvider(ticketsKey), (
        _,
        next,
      ) {
        if (next case AsyncError(:final error) when _isAccessLost(error)) {
          _ticketAccessLost = true;
          if (mounted) {
            dismissOpenOverlays(context);
            widget.onAccessChanged?.call(true);
          }
        } else if (next is AsyncData) {
          _ticketAccessLost = false;
          if (mounted) {
            widget.onAccessChanged?.call(false);
          }
        }
      });
    }
    // Rebuild promptly when the Cairo calendar day rolls over at midnight.
    ref.watch(deskCairoDateProvider);
    // Keep the API-24 projection alive across session changes so starting a
    // new session does not dispose and re-subscribe while tickets load.
    ref.watch(publicQueueProjectionProvider(queue.queueId));
    final AsyncValue<List<Ticket>> tickets = ticketsKey == null
        ? const AsyncData(<Ticket>[])
        : ref.watch(deskTicketsProvider(ticketsKey));
    return tickets.when(
      loading: () => _offlineOrLoading(context, isOffline),
      error: (error, _) => _offlineOrError(error, isOffline, () {
        if (ticketsKey != null) {
          ref.invalidate(deskTicketsProvider(ticketsKey));
        }
      }),
      data: (list) {
        _observeDeskSnapshot(queue: queue, tickets: list);
        final announceStatusRibbon =
            !_pendingDrainAutoClosed &&
            !(_closeDrainInFlight && queue.status == QueueStatus.closed) &&
            !(_notice != null &&
                !_notice!.isError &&
                _notice!.statusScoped == queue.status);
        return _DeskBody(
          organization: organization,
          queue: queue,
          tickets: list,
          dailyCounts: _dailyCounts,
          leftDeskEvent: _leftDeskEvent,
          announcedLeftDeskKeys: _announcedLeftDeskKeys,
          onLeftDeskAnnounced: _markLeftDeskAnnounced,
          onRetryDailyCounts: _retryDailyCounts,
          busy: _busy,
          checkingLiveState: _checkingLiveState,
          selectedTab: _selectedTab,
          onTabSelected: (tab) => setState(() => _selectedTab = tab),
          notice: _notice,
          announceStatusRibbon: announceStatusRibbon,
          footer: widget.footer,
          announcedReminderTicketIds: _announcedReminderTicketIds,
          onReminderAnnounced: _markReminderAnnounced,
          announcedGraceExpiredKeys: _announcedGraceExpiredKeys,
          onGraceExpiredAnnounced: _markGraceExpiredAnnounced,
          onCallNext: () => _advance(AdvanceAction.callNext),
          onStartServing: (ticket) =>
              _advance(AdvanceAction.startServing, ticketId: ticket.ticketId),
          onComplete: (ticket) =>
              _advance(AdvanceAction.complete, ticketId: ticket.ticketId),
          onRecall: (ticket) =>
              _advance(AdvanceAction.recall, ticketId: ticket.ticketId),
          onOpen: _startSession,
          onPause: _pauseSession,
          onResume: () => _transition(QueueTransitionAction.resume),
          onAddWalkIn: _addWalkIn,
          onMarkAbsent: _markAbsent,
          onClose: _closeQueue,
          onRetryCallNext: () => _advance(AdvanceAction.callNext),
          onCheckLiveState: _checkLiveState,
        );
      },
    );
  }
}

class _DeskBody extends ConsumerWidget {
  const _DeskBody({
    required this.organization,
    required this.queue,
    required this.tickets,
    required this.dailyCounts,
    required this.leftDeskEvent,
    required this.announcedLeftDeskKeys,
    required this.onLeftDeskAnnounced,
    required this.onRetryDailyCounts,
    required this.busy,
    required this.checkingLiveState,
    required this.selectedTab,
    required this.onTabSelected,
    required this.notice,
    required this.announceStatusRibbon,
    required this.footer,
    required this.announcedReminderTicketIds,
    required this.onReminderAnnounced,
    required this.announcedGraceExpiredKeys,
    required this.onGraceExpiredAnnounced,
    required this.onCallNext,
    required this.onStartServing,
    required this.onComplete,
    required this.onRecall,
    required this.onOpen,
    required this.onPause,
    required this.onResume,
    required this.onAddWalkIn,
    required this.onMarkAbsent,
    required this.onClose,
    required this.onRetryCallNext,
    required this.onCheckLiveState,
  });

  final Organization organization;
  final QueueConfig queue;
  final List<Ticket> tickets;
  final DailyCountsState dailyCounts;
  final TicketLeftDeskEvent? leftDeskEvent;
  final Set<String> announcedLeftDeskKeys;
  final ValueChanged<String> onLeftDeskAnnounced;
  final VoidCallback onRetryDailyCounts;
  final bool busy;
  final bool checkingLiveState;
  final DeskListTab selectedTab;
  final ValueChanged<DeskListTab> onTabSelected;
  final _DeskNotice? notice;
  final bool announceStatusRibbon;
  final Widget? footer;
  final Set<String> announcedReminderTicketIds;
  final ValueChanged<String> onReminderAnnounced;
  final Set<String> announcedGraceExpiredKeys;
  final ValueChanged<String> onGraceExpiredAnnounced;
  final VoidCallback onCallNext;
  final void Function(Ticket) onStartServing;
  final void Function(Ticket) onComplete;
  final void Function(Ticket) onRecall;
  final VoidCallback onOpen;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final void Function({
    required QueueStatus initialStatus,
    required int initialWaitingCount,
    required int initialCountedCount,
    required int? initialCapacityCap,
  })
  onAddWalkIn;
  final void Function(Ticket) onMarkAbsent;
  final VoidCallback onClose;
  final VoidCallback onRetryCallNext;
  final VoidCallback onCheckLiveState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(messages.localeName);
    final offlineState = ref.watch(offlineGuardProvider);
    final isOffline = offlineState.isOffline;
    final canMutate = offlineState.canMutate && !busy;

    final status = queue.status;
    final active = status == QueueStatus.closed
        ? null
        : findActiveTicket(tickets);
    final waiting = status == QueueStatus.closed
        ? const <Ticket>[]
        : tickets.where((t) => t.status == TicketStatus.waiting).toList();
    final missed = sortMissedTickets(tickets);
    final recallBlockReason = resolveRecallBlockReason(
      isOffline: isOffline,
      status: status,
      activeTicket: active,
    );
    final projectionAsync = ref.watch(
      publicQueueProjectionProvider(queue.queueId),
    );
    final projection = projectionAsync.value;
    final liveWaitingCount =
        projection?.waitingTicketIds.length ?? waiting.length;
    final liveCountedCount = projection?.countedSessionTickets ?? 0;
    final liveCapacityCap = projection != null
        ? projection.capacityCap
        : queue.capacityCap;
    final liveStatus = projection?.status ?? status;
    final walkInBlockReason = resolveWalkInBlockReason(
      status: liveStatus,
      countedSessionTickets: liveCountedCount,
      capacityCap: liveCapacityCap,
    );

    final needsClock =
        active != null &&
        ((active.status == TicketStatus.called &&
                active.graceExpiresAt != null) ||
            (active.status == TicketStatus.serving &&
                active.servingStartedAt != null));
    final initialNow = ref.read(clockProvider).now();
    final now = needsClock
        ? (ref.watch(deskClockProvider).value ?? initialNow)
        : initialNow;
    final reminderDue = active != null && isServingReminderDue(active, now);

    final primarySpec = resolveDeskPrimaryAction(
      status,
      active,
      waiting.isNotEmpty,
    );
    final (primaryLabel, onPrimary) = switch (primarySpec.kind) {
      DeskPrimaryActionKind.startSession => (
        messages.staffActionStartSession,
        onOpen,
      ),
      DeskPrimaryActionKind.callNext => (
        messages.staffActionCallNext,
        primarySpec.enabled ? onCallNext : null,
      ),
      DeskPrimaryActionKind.startServing => (
        messages.staffActionStartServing,
        () => onStartServing(active!),
      ),
      DeskPrimaryActionKind.complete => (
        messages.staffActionComplete,
        () => onComplete(active!),
      ),
    };

    final secondary = <DockAction>[
      if (status != QueueStatus.closed)
        (
          key: const Key('staff_action_walkin'),
          label: messages.staffActionAddWalkIn,
          // Keep open when full so Staff can open the sheet and read why.
          onPressed: status == QueueStatus.open
              ? () => onAddWalkIn(
                  initialStatus: liveStatus,
                  initialWaitingCount: liveWaitingCount,
                  initialCountedCount: liveCountedCount,
                  initialCapacityCap: liveCapacityCap,
                )
              : null,
          destructive: false,
        ),
      if (active?.status == TicketStatus.called)
        (
          key: const Key('staff_action_absent'),
          label: messages.staffActionMarkAbsent,
          onPressed: () => onMarkAbsent(active!),
          destructive: false,
        ),
    ];

    final dockStatusNote = isOffline
        ? messages.deskOfflineActionsDisabled
        : status == QueueStatus.paused
        ? messages.deskWalkInsDisabledPaused
        : status == QueueStatus.draining
        ? messages.deskWalkInsDisabledDraining
        : walkInBlockReason == WalkInBlockReason.full
        ? messages.deskWalkInsDisabledFull(
            format.count(liveCountedCount),
            format.count(liveCapacityCap!),
          )
        : null;

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reminderDue)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * 0.25,
              ),
              child: SingleChildScrollView(
                primary: false,
                child: _AnnounceOnce(
                  statusKey: active.ticketId,
                  isAlreadyAnnounced: announcedReminderTicketIds.contains(
                    active.ticketId,
                  ),
                  onAnnounced: () => onReminderAnnounced(active.ticketId),
                  builder: (_, isNews) => StatusBanner(
                    key: const Key('desk_service_reminder'),
                    message: messages.deskServiceReminder(
                      format.identifier(active.ticketNumber),
                      format.count(stuckServingReminderThreshold.inMinutes),
                    ),
                    icon: Icons.schedule_rounded,
                    warning: true,
                    liveRegion: isNews,
                  ),
                ),
              ),
            ),
          if (leftDeskEvent case final event?)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * 0.25,
              ),
              child: SingleChildScrollView(
                primary: false,
                child: _AnnounceOnce(
                  statusKey: event.eventKey,
                  isAlreadyAnnounced: announcedLeftDeskKeys.contains(
                    event.eventKey,
                  ),
                  onAnnounced: () => onLeftDeskAnnounced(event.eventKey),
                  builder: (_, isNews) => StatusBanner(
                    key: const Key('desk_left_banner'),
                    message: _leftDeskMessage(messages, format, event),
                    icon: Icons.info_outline_rounded,
                    warning:
                        event.reason ==
                            TicketLeftDeskReason.autoClosedFourHourLimit ||
                        event.reason ==
                            TicketLeftDeskReason.graceExpiredMissed ||
                        event.reason ==
                            TicketLeftDeskReason.markedMissedElsewhere,
                    liveRegion: isNews,
                  ),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              key: const Key('staff_desk_list'),
              // Desk children are heterogeneous sections and spacers, not a
              // uniform list; skipping IndexedSemantics avoids bogus indices
              // and a Flutter semantics geometry crash on viewport shrink.
              addSemanticIndexes: false,
              padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
              children: [
                Text(
                  BilingualName(
                    arabic: organization.nameAr,
                    english: organization.nameEn,
                  ).resolveLocalized(messages),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: QueueStatusRibbon(
                    status,
                    announce: announceStatusRibbon,
                  ),
                ),
                const SizedBox(height: PaperPassMetrics.md),
                DeskDailyCounts(
                  waitingCount: waiting.length,
                  state: dailyCounts,
                  onRetry: onRetryDailyCounts,
                ),
                const SizedBox(height: PaperPassMetrics.md),
                if (active == null)
                  _FreeDesk(next: waiting.firstOrNull, format: format)
                else
                  _ActiveTicket(
                    key: const Key('staff_active_ticket'),
                    ticket: active,
                    queue: queue,
                    now: now,
                    format: format,
                    isGraceExpiredAnnounced: announcedGraceExpiredKeys.contains(
                      _graceExpiredKey(active),
                    ),
                    onGraceExpiredAnnounced: () =>
                        onGraceExpiredAnnounced(_graceExpiredKey(active)),
                  ),
                const SizedBox(height: PaperPassMetrics.lg),
                DeskListTabs(
                  selected: selectedTab,
                  waitingCount: waiting.length,
                  missedCount: missed.length,
                  onSelected: onTabSelected,
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                if (selectedTab == DeskListTab.waiting) ...[
                  if (waiting.isEmpty)
                    const _EmptyLine()
                  else
                    _WaitingLine(tickets: waiting, format: format),
                ] else
                  DeskMissedList(
                    tickets: missed,
                    blockReason: recallBlockReason,
                    canMutate: canMutate,
                    onRecall: onRecall,
                  ),
                const SizedBox(height: PaperPassMetrics.lg),
                DeskSessionCard(
                  queue: queue,
                  enabled: canMutate,
                  remainingCount: remainingInLineCount(active, waiting),
                  onPause: onPause,
                  onResume: onResume,
                  onClose: onClose,
                ),
                if (footer != null) ...[
                  const SizedBox(height: PaperPassMetrics.lg),
                  footer!,
                ],
              ],
            ),
          ),
          if (projectionAsync.hasError && !isOffline)
            _ProjectionErrorBanner(
              onRetry: () =>
                  ref.invalidate(publicQueueProjectionProvider(queue.queueId)),
            ),
          if (notice case final notice?)
            _NoticeBanner(
              notice: notice.liveSessionConflict
                  ? _DeskNotice(
                      text: messages.sessionConflictNotice(
                        localizedQueueStatus(
                          messages,
                          notice.statusScoped ?? status,
                        ),
                      ),
                      isError: notice.isError,
                      action: notice.action,
                      statusScoped: notice.statusScoped,
                      awaitStatusMatch: notice.awaitStatusMatch,
                      liveSessionConflict: true,
                      conflictInitialStatus: notice.conflictInitialStatus,
                    )
                  : notice,
              canMutate: canMutate,
              busy: busy,
              checkingLiveState: checkingLiveState,
              onRetryCallNext: onRetryCallNext,
              onCheckLiveState: onCheckLiveState,
            ),
          StaffActionDock(
            primaryLabel: primaryLabel,
            onPrimary: onPrimary,
            secondary: secondary,
            enabled: canMutate,
            statusNote: dockStatusNote,
            maxHeight: constraints.maxHeight * 0.45,
          ),
        ],
      ),
    );
  }
}

/// Announces a status widget once per [statusKey], clearing `liveRegion`
/// after the first frame so subsequent clock ticks and remounts stay silent.
class _AnnounceOnce extends StatefulWidget {
  const _AnnounceOnce({
    required this.statusKey,
    required this.isAlreadyAnnounced,
    required this.onAnnounced,
    required this.builder,
  });

  final String statusKey;
  final bool isAlreadyAnnounced;
  final VoidCallback onAnnounced;
  final Widget Function(BuildContext context, bool isNews) builder;

  @override
  State<_AnnounceOnce> createState() => _AnnounceOnceState();
}

class _AnnounceOnceState extends State<_AnnounceOnce> {
  late bool _isNew = !widget.isAlreadyAnnounced;
  Locale? _locale;

  void _scheduleAnnounced() {
    if (!_isNew) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onAnnounced();
      if (_isNew) setState(() => _isNew = false);
    });
  }

  @override
  void initState() {
    super.initState();
    _scheduleAnnounced();
  }

  @override
  void didUpdateWidget(_AnnounceOnce oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.statusKey != widget.statusKey) {
      _isNew = !widget.isAlreadyAnnounced;
      _scheduleAnnounced();
    } else if (widget.isAlreadyAnnounced && _isNew) {
      _isNew = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    final isOnTop = TickerMode.valuesOf(context).enabled;
    if (!isOnTop || (_locale != null && locale != _locale)) _isNew = false;
    _locale = locale;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _isNew);
}

/// Shown while nobody is at the desk, naming who Call next will bring.
class _FreeDesk extends StatelessWidget {
  const _FreeDesk({required this.next, required this.format});

  final Ticket? next;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final next = this.next;
    return _DeskCard(
      filled: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: PaperPassMetrics.md,
        children: [
          IconBadge(
            Icons.desk_outlined,
            fill: scheme.surface,
            foreground: scheme.onSurface,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    messages.staffNoActiveTicket,
                    key: const Key('staff_no_active'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  next == null
                      ? messages.staffDeskFreeBody
                      : messages.staffNextInLine(
                          [
                            format.identifier(next.ticketNumber),
                            ?_labelOf(next),
                          ].join(' · '),
                        ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveTicket extends StatelessWidget {
  const _ActiveTicket({
    required this.ticket,
    required this.queue,
    required this.now,
    required this.format,
    required this.isGraceExpiredAnnounced,
    required this.onGraceExpiredAnnounced,
    super.key,
  });

  final Ticket ticket;
  final QueueConfig queue;
  final DateTime now;
  final PaperPassFormat format;
  final bool isGraceExpiredAnnounced;
  final VoidCallback onGraceExpiredAnnounced;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final remaining = graceRemaining(ticket, now);
    final elapsed = servingElapsed(ticket, now);
    return Semantics(
      container: true,
      child: _DeskCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.xs,
          children: [
            TicketStatusBadge(ticket.status),
            Semantics(
              header: true,
              child: TicketNumber(
                format.identifier(ticket.ticketNumber),
                compact: true,
              ),
            ),
            Wrap(
              spacing: PaperPassMetrics.sm,
              children: [
                if (_labelOf(ticket) case final label?)
                  Text(label, style: theme.textTheme.labelLarge),
                Text(
                  ticket.isWalkIn
                      ? messages.staffWalkInBadge
                      : messages.staffAppTicket,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (remaining != null) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              Divider(height: 1, color: scheme.outlineVariant),
              const SizedBox(height: PaperPassMetrics.sm),
              _DeskGraceTimer(
                ticket: ticket,
                remaining: remaining,
                window: Duration(minutes: queue.graceTimerMinutes),
                now: now,
                format: format,
                isExpiredAnnounced: isGraceExpiredAnnounced,
                onExpiredAnnounced: onGraceExpiredAnnounced,
              ),
            ],
            if (elapsed != null) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              Divider(height: 1, color: scheme.outlineVariant),
              const SizedBox(height: PaperPassMetrics.sm),
              _DeskServiceTimer(elapsed: elapsed, format: format),
            ],
          ],
        ),
      ),
    );
  }
}

/// Live Grace Time countdown on the desk (reuses [GraceTimerGauge] from core).
class _DeskGraceTimer extends StatelessWidget {
  const _DeskGraceTimer({
    required this.ticket,
    required this.remaining,
    required this.window,
    required this.now,
    required this.format,
    required this.isExpiredAnnounced,
    required this.onExpiredAnnounced,
  });

  final Ticket ticket;
  final Duration remaining;
  final Duration window;
  final DateTime now;
  final PaperPassFormat format;
  final bool isExpiredAnnounced;
  final VoidCallback onExpiredAnnounced;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final expired = isGraceExpired(ticket, now);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.sm,
      children: [
        GraceTimerGauge(
          label: messages.deskGraceRemainingLabel,
          timeText: format.countdown(remaining),
          fraction: graceFraction(ticket, now, window),
          foreground: scheme.onSurface,
          muted: scheme.onSurfaceVariant,
          trackColor: scheme.outlineVariant,
          timerKey: const Key('desk_grace_timer'),
          ringSize: 48,
          strokeWidth: 4,
          showTimeInsideRing: false,
        ),
        if (expired)
          _AnnounceOnce(
            statusKey: _graceExpiredKey(ticket),
            isAlreadyAnnounced: isExpiredAnnounced,
            onAnnounced: onExpiredAnnounced,
            builder: (_, isNews) => Semantics(
              container: true,
              liveRegion: isNews,
              child: Text(
                messages.deskGraceChecking,
                key: const Key('desk_grace_checking'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.extension<PaperPassColors>()!.onWarning,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Live elapsed service timer on the desk (ticks are never announced).
class _DeskServiceTimer extends StatelessWidget {
  const _DeskServiceTimer({required this.elapsed, required this.format});

  final Duration elapsed;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final timeText = format.elapsedTimer(elapsed);

    return Semantics(
      container: true,
      label: messages.deskServiceElapsedLabel,
      value: timeText,
      liveRegion: false,
      excludeSemantics: true,
      child: Row(
        spacing: PaperPassMetrics.sm,
        children: [
          Icon(Icons.timer_outlined, size: 20, color: scheme.onSurfaceVariant),
          Expanded(
            child: Wrap(
              spacing: PaperPassMetrics.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  messages.deskServiceElapsedLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  timeText,
                  key: const Key('desk_service_timer'),
                  textDirection: TextDirection.ltr,
                  style: PaperPassTypography.identifier.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The waiting Tickets in call order, one compact row each.
/// Shows only the Ticket number and the name or label (plus walk-in/position).
class _WaitingLine extends StatelessWidget {
  const _WaitingLine({required this.tickets, required this.format});

  final List<Ticket> tickets;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) => _DeskCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (index, ticket) in tickets.indexed) ...[
          if (index > 0)
            Divider(
              height: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          _WaitingRow(
            key: Key('staff_waiting_${ticket.ticketId}'),
            ticket: ticket,
            position: index + 1,
            format: format,
          ),
        ],
      ],
    ),
  );
}

class _WaitingRow extends StatelessWidget {
  const _WaitingRow({
    required this.ticket,
    required this.position,
    required this.format,
    super.key,
  });

  final Ticket ticket;
  final int position;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: PaperPassMetrics.minimumTarget,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: PaperPassMetrics.md,
            vertical: PaperPassMetrics.sm,
          ),
          child: Row(
            spacing: PaperPassMetrics.sm,
            children: [
              Icon(
                ticket.isWalkIn
                    ? Icons.directions_walk_rounded
                    : Icons.person_outline_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Text(
                      format.identifier(ticket.ticketNumber),
                      style: PaperPassTypography.identifier.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    if (ticket.isWalkIn)
                      _Pill(text: messages.staffWalkInBadge, outlined: true),
                    if (_labelOf(ticket) case final label?)
                      Text(label, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              _Pill(text: '#${format.count(position)}'),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.outlined = false});

  final String text;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.fullRadius),
        border: outlined ? Border.all(color: scheme.outlineVariant) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.sm,
          vertical: 2,
        ),
        child: Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _DeskCard(
      filled: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: IconBadge(
              Icons.hourglass_empty_rounded,
              fill: scheme.surface,
              foreground: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          Text(
            messages.staffNoWaiting,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelLarge,
          ),
          Text(
            messages.staffNoWaitingBody,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeskOfflineEmpty extends StatelessWidget {
  const _DeskOfflineEmpty({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      key: const Key('desk_offline_empty'),
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: TicketMessageState(
        icon: Icons.cloud_off_outlined,
        title: messages.deskOfflineEmptyTitle,
        body: messages.deskOfflineEmptyBody,
        announce: false,
        actions: [
          DawrSecondaryButton(
            key: const Key('desk_offline_retry'),
            label: messages.deskOfflineRetry,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

class _DeskCard extends StatelessWidget {
  const _DeskCard({
    required this.child,
    this.filled = false,
    this.padding = const EdgeInsets.all(PaperPassMetrics.md),
  });

  final Widget child;
  final bool filled;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? scheme.surfaceContainer : scheme.surface,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

String _graceExpiredKey(Ticket ticket) =>
    '${ticket.ticketId}:${ticket.calledAt?.microsecondsSinceEpoch ?? 0}';

String? _labelOf(Ticket ticket) {
  final label = ticket.displayLabel?.trim();
  return label == null || label.isEmpty ? null : label;
}

class _DeskMessage extends StatelessWidget {
  const _DeskMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
    child: Semantics(liveRegion: true, child: child),
  );
}

class _DeskFailure extends StatelessWidget {
  const _DeskFailure({required this.error, required this.retry});

  final Object error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final text = error is ApiFailure
        ? errorPresenterFor(messages).present(error as ApiFailure)
        : messages.errorGeneric;
    return Padding(
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: TicketRetry(message: text, retry: retry),
    );
  }
}

bool _isAccessLost(Object error) =>
    error is ApiFailure &&
    (error.errorCode == 'not_found' ||
        error.errorCode == 'forbidden_org_access');

/// Outcome of the last action, announced politely above the dock.
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.notice,
    required this.canMutate,
    required this.busy,
    required this.checkingLiveState,
    required this.onRetryCallNext,
    required this.onCheckLiveState,
  });

  final _DeskNotice notice;
  final bool canMutate;
  final bool busy;
  final bool checkingLiveState;
  final VoidCallback onRetryCallNext;
  final VoidCallback onCheckLiveState;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final color = notice.isError ? scheme.error : scheme.onSurface;
    final action = notice.action;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.pageMargin,
        vertical: PaperPassMetrics.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.xs,
        children: [
          Semantics(
            // Errors use alert semantics; successes are a polite live region.
            role: notice.isError ? SemanticsRole.alert : null,
            liveRegion: !notice.isError,
            container: true,
            child: Row(
              children: [
                Icon(
                  notice.isError
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  color: color,
                  size: 20,
                ),
                const SizedBox(width: PaperPassMetrics.sm),
                Expanded(
                  child: Text(
                    notice.text,
                    key: const Key('staff_notice'),
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
          if (action != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Builder(
                builder: (_) {
                  final (key, onPressed, icon, label) = switch (action) {
                    _DeskNoticeAction.retryCallNext => (
                      const Key('desk_retry_action'),
                      canMutate ? onRetryCallNext : null,
                      Icons.refresh_rounded,
                      messages.deskActionTryAgain,
                    ),
                    _DeskNoticeAction.checkLiveState => (
                      const Key('desk_check_state_action'),
                      busy || checkingLiveState ? null : onCheckLiveState,
                      Icons.sync_rounded,
                      messages.deskActionCheckState,
                    ),
                  };
                  return TextButton.icon(
                    key: key,
                    onPressed: onPressed,
                    icon: Icon(icon, size: 18),
                    label: Text(label),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(
                        PaperPassMetrics.minimumTarget,
                        PaperPassMetrics.minimumTarget,
                      ),
                      foregroundColor: scheme.onSurface,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

String _leftDeskMessage(
  AppLocalizations messages,
  PaperPassFormat format,
  TicketLeftDeskEvent event,
) {
  final ticket = event.ticketNumber == null
      ? ''
      : format.identifier(event.ticketNumber!);
  return switch (event.reason) {
    TicketLeftDeskReason.graceExpiredMissed => messages.deskLeftGraceExpired(
      ticket,
    ),
    TicketLeftDeskReason.markedMissedElsewhere =>
      messages.deskLeftMarkedMissedElsewhere(ticket),
    TicketLeftDeskReason.calledGone => messages.deskLeftCalledGone(ticket),
    TicketLeftDeskReason.autoClosedFourHourLimit => messages.deskLeftAutoClosed(
      ticket,
      format.count(autoCloseThreshold.inHours),
    ),
    TicketLeftDeskReason.dailyReset => messages.deskLeftDailyReset,
    TicketLeftDeskReason.servingFinishedElsewhere =>
      messages.deskLeftFinishedElsewhere(ticket),
  };
}

String _failureText(AppLocalizations messages, Object failure) =>
    failure is ApiFailure
    ? errorPresenterFor(messages).present(failure)
    : messages.errorGeneric;

/// Surfaces a failed API-24 queue status read above the dock with a manual
/// retry so desk actions are never silently locked without an explanation.
class _ProjectionErrorBanner extends StatelessWidget {
  const _ProjectionErrorBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: const Key('desk_projection_error'),
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.pageMargin,
        vertical: PaperPassMetrics.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.xs,
        children: [
          Semantics(
            role: SemanticsRole.alert,
            container: true,
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: scheme.error,
                  size: 20,
                ),
                const SizedBox(width: PaperPassMetrics.sm),
                Expanded(
                  child: Text(
                    messages.adminQueueStatusUnavailable,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: scheme.error),
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('desk_projection_retry'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(messages.ticketRetry),
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  PaperPassMetrics.minimumTarget,
                  PaperPassMetrics.minimumTarget,
                ),
                foregroundColor: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
