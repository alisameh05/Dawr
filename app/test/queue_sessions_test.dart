import 'dart:async';
import 'dart:ui' show SemanticsRole, Tristate;

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/flaky_queue_ops_repository.dart';
import 'support/staff_desk_harness.dart';

final class _DelayedOrgRepository implements OrganizationRepository {
  _DelayedOrgRepository(FakeBackend backend, CallerIdentity caller)
    : _inner = FakeOrganizationRepository(backend: backend, caller: caller);

  final FakeOrganizationRepository _inner;
  bool holdSnapshots = false;
  LiveSnapshot<OrganizationAndQueues>? _held;
  LiveSnapshot<OrganizationAndQueues>? _lastServer;
  final _controllers =
      <StreamController<LiveSnapshot<OrganizationAndQueues>>>[];

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) {
    final controller =
        StreamController<LiveSnapshot<OrganizationAndQueues>>.broadcast();
    _controllers.add(controller);
    final sub = _inner
        .watchOrganizationAndQueues(orgId, includeArchived: includeArchived)
        .listen((snapshot) {
          if (holdSnapshots) {
            _held = snapshot;
          } else {
            _lastServer = snapshot;
            controller.add(snapshot);
          }
        }, onError: controller.addError);
    controller.onCancel = () async {
      _controllers.remove(controller);
      await sub.cancel();
    };
    return controller.stream;
  }

  /// Re-emits the last server value as a cache snapshot while holding server
  /// updates, simulating cache-before-server delivery during a refresh.
  void emitCachedLast() {
    final last = _lastServer;
    if (last == null) return;
    final cached = LiveSnapshot<OrganizationAndQueues>(
      last.data,
      isFromCache: true,
      serverAttempted: false,
    );
    for (final c in List.of(_controllers)) {
      if (!c.isClosed) c.add(cached);
    }
  }

  void releaseHeld() {
    holdSnapshots = false;
    final held = _held;
    _held = null;
    if (held == null) return;
    _lastServer = held;
    for (final c in List.of(_controllers)) {
      if (!c.isClosed) c.add(held);
    }
  }

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) => _inner.createOrganization(
    requestId: requestId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) => _inner.updateOrganization(
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => _inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) => _inner.createStaffInvite(
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => _inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      _inner.redeemStaffInvite(inviteCode);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) => _inner.assignStaffQueues(
    orgId: orgId,
    staffUid: staffUid,
    assignedQueueIds: assignedQueueIds,
  );

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => _inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<QueueConfig> createQueue({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  }) => _inner.createQueue(
    requestId: requestId,
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

  @override
  Future<QueueConfig> updateQueueConfig({
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  }) => _inner.updateQueueConfig(
    orgId: orgId,
    queueId: queueId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => _inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => _inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      _inner.watchOrganizationTeam(orgId);
}

final class _AlwaysOnline implements ConnectivitySource {
  const _AlwaysOnline();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _SwitchConnectivity implements ConnectivitySource {
  final changes = StreamController<bool>.broadcast();

  void emit(bool online) => changes.add(online);

  Future<void> close() => changes.close();

  @override
  Stream<bool> watchOnline() => changes.stream;
}

final class _InterceptQueueOpsRepository implements QueueOpsRepository {
  late QueueOpsRepository _inner;

  void bind(QueueOpsRepository inner) => _inner = inner;

  int transitionCalls = 0;
  final transitionActions = <QueueTransitionAction>[];
  final transitionRejections = <Object>[];
  final transitionLostResponses = <Object>[];
  int? overrideCanceledCount;
  void Function(QueueTransitionAction action)? beforeTransition;
  Completer<void>? completeReplyGate;
  Completer<void>? closeDrainReplyGate;

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => _inner.addWalkInTicket(
    requestId: requestId,
    orgId: orgId,
    queueId: queueId,
    walkInLabel: walkInLabel,
  );

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) async {
    final result = await _inner.advanceTicket(
      orgId: orgId,
      queueId: queueId,
      action: action,
      requestId: requestId,
      ticketId: ticketId,
    );
    if (action == AdvanceAction.complete && completeReplyGate != null) {
      final gate = completeReplyGate!;
      completeReplyGate = null;
      await gate.future;
    }
    return result;
  }

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) async {
    transitionCalls++;
    transitionActions.add(action);
    beforeTransition?.call(action);
    if (transitionRejections.isNotEmpty) {
      throw transitionRejections.removeAt(0);
    }
    final result = await _inner.transitionQueueStatus(
      orgId: orgId,
      queueId: queueId,
      action: action,
    );
    if (action == QueueTransitionAction.closeDrain &&
        closeDrainReplyGate != null) {
      final gate = closeDrainReplyGate!;
      closeDrainReplyGate = null;
      await gate.future;
    }
    if (transitionLostResponses.isNotEmpty) {
      throw transitionLostResponses.removeAt(0);
    }
    if (overrideCanceledCount != null &&
        action == QueueTransitionAction.closeCancel) {
      final count = overrideCanceledCount!;
      overrideCanceledCount = null;
      return QueueTransitionResult(
        queueId: result.queueId,
        status: result.status,
        sessionId: result.sessionId,
        canceledTicketCount: count,
        updatedAt: result.updatedAt,
      );
    }
    return result;
  }

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _inner.watchPublicQueueProjection(queueId);

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _inner.watchActiveSessionTickets(
    orgId: orgId,
    queueId: queueId,
    sessionId: sessionId,
    statuses: statuses,
  );
}

void main() {
  const primary = Key('staff_primary_action');

  final admin = CallerIdentity(
    uid: FakeBackend.primaryAdminUid,
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    emailVerified: true,
    lastAuthAt: staffDeskNow,
  );

  bool isEnabled(WidgetTester tester, Key key) =>
      tester
          .widget<ButtonStyleButton>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          )
          .onPressed !=
      null;

  Future<void> scrollTo(
    WidgetTester tester,
    Finder finder, {
    double delta = 200,
  }) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        delta,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    await scrollTo(tester, finder);
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final language in ['en', 'ar']) {
    final messages = lookupAppLocalizations(Locale(language));
    final format = PaperPassFormat(language);

    group('Queue sessions and closing ($language)', () {
      testWidgets(
        'Start new session and Pause ask first; Resume does not; numbering restarts',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          app.backend.joinQueue(
            'cust_pause_1',
            'Laila',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();

          // Pause asks first; canceling keeps the Queue Open.
          await tapKey(tester, const Key('staff_action_pause'));
          expect(find.byKey(const Key('session_pause_sheet')), findsOneWidget);
          expect(find.text(messages.sessionPauseConfirmTitle), findsOneWidget);
          expect(find.text(messages.sessionPauseConfirmBody), findsOneWidget);
          await tapKey(tester, const Key('staff_sheet_cancel'));
          expect(find.byKey(const Key('session_pause_sheet')), findsNothing);
          await scrollTo(
            tester,
            find.text(messages.queueStatusOpen),
            delta: -200,
          );
          expect(find.text(messages.queueStatusOpen), findsOneWidget);

          // Confirming Pause blocks joins and walk-ins while allowing calls.
          await tapKey(tester, const Key('staff_action_pause'));
          await tapKey(tester, const Key('session_pause_confirm'));
          expect(find.byKey(const Key('session_pause_sheet')), findsNothing);
          await scrollTo(
            tester,
            find.text(messages.queueStatusPaused),
            delta: -200,
          );
          expect(find.text(messages.queueStatusPaused), findsOneWidget);
          expect(isEnabled(tester, const Key('staff_action_walkin')), isFalse);
          expect(
            () => app.backend.joinQueue(
              'cust_blocked',
              'Blocked',
              FakeBackend.primaryCode,
            ),
            throwsA(
              isA<ApiFailure>().having(
                (e) => e.errorCode,
                'errorCode',
                'queue_paused',
              ),
            ),
          );
          // Staff can keep calling while paused.
          expect(isEnabled(tester, primary), isTrue);
          await tapKey(tester, primary);
          expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);

          // Resume does NOT ask first.
          await tapKey(tester, const Key('staff_action_resume'));
          expect(find.byKey(const Key('session_pause_sheet')), findsNothing);
          expect(find.byKey(const Key('session_start_sheet')), findsNothing);
          await scrollTo(
            tester,
            find.text(messages.queueStatusOpen),
            delta: -200,
          );
          expect(find.text(messages.queueStatusOpen), findsOneWidget);

          // Start serving, complete, close empty queue via Close now.
          await tapKey(tester, primary);
          await tapKey(tester, primary);
          await tapKey(tester, const Key('staff_action_close'));
          expect(
            find.byKey(const Key('staff_close_empty_body')),
            findsOneWidget,
          );
          await tapKey(tester, const Key('staff_sheet_confirm'));
          await scrollTo(
            tester,
            find.text(messages.queueStatusClosed),
            delta: -200,
          );
          expect(find.text(messages.queueStatusClosed), findsOneWidget);

          // Start new session asks first and states that numbering restarts.
          await tapKey(tester, primary);
          expect(find.byKey(const Key('session_start_sheet')), findsOneWidget);
          expect(find.text(messages.sessionStartConfirmTitle), findsOneWidget);
          expect(
            find.text(
              messages.sessionStartConfirmBody(format.identifier('A-001')),
            ),
            findsOneWidget,
          );
          await tapKey(tester, const Key('staff_sheet_cancel'));
          expect(find.text(messages.queueStatusClosed), findsOneWidget);

          await tapKey(tester, primary);
          await tapKey(tester, const Key('session_start_confirm'));
          await scrollTo(
            tester,
            find.text(messages.queueStatusOpen),
            delta: -200,
          );
          expect(find.text(messages.queueStatusOpen), findsOneWidget);
          final nextTicket = app.backend.joinQueue(
            'cust_restarted',
            'Restarted',
            FakeBackend.primaryCode,
          );
          expect(nextTicket.ticketNumber, 'A-001');
        },
      );

      testWidgets(
        'closing table row 1 (empty): offers Close now with no choice cards and closes immediately',
        (tester) async {
          await pumpStaffDesk(tester, language: language);

          await tapKey(tester, const Key('staff_action_close'));
          expect(find.byKey(const Key('staff_close_sheet')), findsOneWidget);
          expect(find.text(messages.sessionCloseEmptyTitle), findsOneWidget);
          expect(find.text(messages.sessionCloseEmptyBody), findsOneWidget);
          expect(find.byKey(const Key('staff_close_drain')), findsNothing);
          expect(find.byKey(const Key('staff_close_cancel')), findsNothing);

          await tapKey(tester, const Key('staff_sheet_confirm'));
          expect(find.byKey(const Key('staff_close_sheet')), findsNothing);
          expect(
            find.byKey(const Key('session_cancel_receipt_sheet')),
            findsNothing,
          );
          await scrollTo(
            tester,
            find.text(messages.queueStatusClosed),
            delta: -200,
          );
          expect(find.text(messages.queueStatusClosed), findsOneWidget);
          expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
        },
      );

      testWidgets(
        'closing table row 2 (waiting/called only): offers Finish remaining and Cancel remaining with second confirmation and receipt',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          app.backend.joinQueue('cust_c1', 'Nadia', FakeBackend.primaryCode);
          final walkIn = app.backend.addWalkInTicket(
            admin,
            requestId: '00000000-0000-4000-8000-000000000801',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: 'Tariq Walk-in',
          );
          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000000802',
          );
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('staff_action_close'));
          expect(
            tester
                .getSemantics(find.byKey(const Key('staff_close_drain')))
                .getSemanticsData()
                .flagsCollection
                .isEnabled,
            Tristate.isTrue,
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('staff_close_cancel')))
                .getSemanticsData()
                .flagsCollection
                .isEnabled,
            Tristate.isTrue,
          );

          await tapKey(tester, const Key('staff_close_cancel'));
          await tapKey(tester, const Key('staff_sheet_confirm'));

          // Second confirmation lists affected Tickets (Called + Waiting), no PII.
          final cancelSheet = find.byKey(
            const Key('staff_cancel_confirm_sheet'),
          );
          expect(cancelSheet, findsOneWidget);
          expect(
            find.descendant(
              of: cancelSheet,
              matching: find.text(format.identifier('A-001')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: cancelSheet,
              matching: find.text(format.identifier('A-002')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: cancelSheet,
              matching: find.text('Tariq Walk-in'),
            ),
            findsOneWidget,
          );
          expect(find.textContaining('cust_c1'), findsNothing);
          expect(find.textContaining('@'), findsNothing);

          await tapKey(tester, const Key('staff_cancel_confirm'));

          // Receipt shows canceledTicketCount and confirmed walk-ins only.
          final receiptSheet = find.byKey(
            const Key('session_cancel_receipt_sheet'),
          );
          expect(receiptSheet, findsOneWidget);
          expect(
            find.text(messages.sessionCancelReceiptCount(2, format.count(2))),
            findsOneWidget,
          );
          expect(
            find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: receiptSheet,
              matching: find.text('Tariq Walk-in'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: receiptSheet, matching: find.text('Nadia')),
            findsNothing,
          );

          // Must say NOTHING about alerts delivered.
          final receiptTexts = tester
              .widgetList<Text>(
                find.descendant(
                  of: find.byKey(const Key('session_cancel_receipt_sheet')),
                  matching: find.byType(Text),
                ),
              )
              .map((w) => (w.data ?? '').toLowerCase())
              .join(' ');
          for (final forbidden in const [
            'alert',
            'notification',
            'push',
            'sent',
            'delivered',
            'تنبيه',
            'إشعار',
            'أُرسل',
          ]) {
            expect(receiptTexts, isNot(contains(forbidden)), reason: forbidden);
          }

          await tapKey(tester, const Key('session_cancel_receipt_done'));
          expect(
            find.byKey(const Key('session_cancel_receipt_sheet')),
            findsNothing,
          );
          await scrollTo(
            tester,
            find.text(messages.queueStatusClosed),
            delta: -200,
          );
          expect(find.text(messages.queueStatusClosed), findsOneWidget);
          expect(find.text(messages.deskClosedBecauseEmpty), findsNothing);
        },
      );

      testWidgets(
        'closing table row 3 (someone Serving): offers Finish remaining and blocks Cancel remaining until Complete',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          final first = app.backend.addWalkInTicket(
            admin,
            requestId: '00000000-0000-4000-8000-000000000803',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: 'Serving guest',
          );
          app.backend.addWalkInTicket(
            admin,
            requestId: '00000000-0000-4000-8000-000000000804',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: 'Waiting guest',
          );
          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000000805',
          );
          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.startServing,
            ticketId: first.ticketId,
          );
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('staff_action_close'));
          expect(
            tester
                .getSemantics(find.byKey(const Key('staff_close_drain')))
                .getSemanticsData()
                .flagsCollection
                .isEnabled,
            Tristate.isTrue,
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('staff_close_cancel')))
                .getSemanticsData()
                .flagsCollection
                .isEnabled,
            Tristate.isFalse,
          );
          expect(find.text(messages.staffCloseCancelBlocked), findsOneWidget);

          // Finish remaining enters Draining and shows remaining count (2 people).
          await tapKey(tester, const Key('staff_close_drain'));
          await tapKey(tester, const Key('staff_sheet_confirm'));
          await scrollTo(tester, find.byKey(const Key('desk_drain_progress')));
          expect(
            find.text(messages.deskDrainingRemaining(2, format.count(2))),
            findsOneWidget,
          );

          // While Draining AND Serving, both cards in Close sheet are disabled.
          await tapKey(tester, const Key('staff_action_close'));
          expect(
            tester
                .getSemantics(find.byKey(const Key('staff_close_drain')))
                .getSemanticsData()
                .flagsCollection
                .isEnabled,
            Tristate.isFalse,
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('staff_close_cancel')))
                .getSemanticsData()
                .flagsCollection
                .isEnabled,
            Tristate.isFalse,
          );
          expect(
            find.text(messages.sessionCloseCancelBlockedWhileDraining),
            findsOneWidget,
          );
          await tapKey(tester, const Key('staff_sheet_cancel'));

          // Complete the Serving ticket -> remaining drops to 1, cancel unblocks.
          await tapKey(tester, primary);
          await scrollTo(tester, find.byKey(const Key('desk_drain_progress')));
          expect(
            find.text(messages.deskDrainingRemaining(1, format.count(1))),
            findsOneWidget,
          );
          await tapKey(tester, const Key('staff_action_close'));
          expect(
            tester
                .getSemantics(find.byKey(const Key('staff_close_cancel')))
                .getSemanticsData()
                .flagsCollection
                .isEnabled,
            Tristate.isTrue,
          );
        },
      );

      testWidgets(
        'closing table row 4 (already draining): offers Cancel remaining only and announces auto-close when last person finishes',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          app.backend.joinQueue('cust_d1', 'Yara', FakeBackend.primaryCode);
          app.backend.transitionQueueStatus(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.closeDrain,
          );
          await tester.pumpAndSettle();

          await scrollTo(tester, find.byKey(const Key('desk_drain_progress')));
          expect(
            find.text(messages.deskDrainingRemaining(1, format.count(1))),
            findsOneWidget,
          );

          // Call -> Start serving -> Complete last person -> closes automatically.
          await tapKey(tester, primary);
          await tapKey(tester, primary);
          await tapKey(tester, primary);
          await scrollTo(
            tester,
            find.text(messages.queueStatusClosed),
            delta: -200,
          );
          expect(find.text(messages.queueStatusClosed), findsOneWidget);
          expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
        },
      );

      testWidgets(
        'line changing while Cancel remaining confirmation is open updates the list and requires confirming again',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          app.backend.addWalkInTicket(
            admin,
            requestId: '00000000-0000-4000-8000-000000000811',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: 'First walk-in',
          );
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('staff_action_close'));
          await tapKey(tester, const Key('staff_close_cancel'));
          await tapKey(tester, const Key('staff_sheet_confirm'));

          final cancelSheet = find.byKey(
            const Key('staff_cancel_confirm_sheet'),
          );
          expect(
            find.descendant(
              of: cancelSheet,
              matching: find.text('First walk-in'),
            ),
            findsOneWidget,
          );
          expect(isEnabled(tester, const Key('staff_cancel_confirm')), isTrue);

          // A second person joins while the confirmation sheet is open.
          final lateJoin = app.backend.addWalkInTicket(
            admin,
            requestId: '00000000-0000-4000-8000-000000000812',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: 'Second walk-in',
          );
          await tester.pumpAndSettle();

          // List updates, warning shows, destructive button disables until reviewed.
          expect(
            find.descendant(
              of: cancelSheet,
              matching: find.text('Second walk-in'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('staff_cancel_line_changed')),
            findsOneWidget,
          );
          expect(find.text(messages.sessionCancelLineChanged), findsOneWidget);
          expect(isEnabled(tester, const Key('staff_cancel_confirm')), isFalse);

          // Reviewing the updated list re-enables confirm.
          await tapKey(tester, const Key('staff_cancel_review_updated'));
          expect(
            find.byKey(const Key('staff_cancel_line_changed')),
            findsNothing,
          );
          expect(isEnabled(tester, const Key('staff_cancel_confirm')), isTrue);

          // Confirm cancels both and shows both walk-ins in the receipt.
          await tapKey(tester, const Key('staff_cancel_confirm'));
          expect(
            find.text(messages.sessionCancelReceiptCount(2, format.count(2))),
            findsOneWidget,
          );
          expect(
            find.byKey(Key('cancel_receipt_walkin_${lateJoin.ticketId}')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'line becoming Serving while Cancel remaining confirmation is open blocks confirm',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          final first = app.backend.addWalkInTicket(
            admin,
            requestId: '00000000-0000-4000-8000-000000000821',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: 'Guest',
          );
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('staff_action_close'));
          await tapKey(tester, const Key('staff_close_cancel'));
          await tapKey(tester, const Key('staff_sheet_confirm'));
          expect(isEnabled(tester, const Key('staff_cancel_confirm')), isTrue);

          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000000822',
          );
          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.startServing,
            ticketId: first.ticketId,
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('staff_cancel_serving_blocked')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('staff_cancel_line_changed')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('staff_cancel_review_updated')),
            findsNothing,
          );
          expect(isEnabled(tester, const Key('staff_cancel_confirm')), isFalse);
        },
      );

      testWidgets(
        'receipt shows server canceledTicketCount and only the walk-ins on screen when confirmed',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(staffDeskNow));
          addTearDown(backend.close);
          final spy = _InterceptQueueOpsRepository();
          final user = AuthUser(
            uid: 'staff_desk',
            email: 'staff_desk@example.com',
            emailVerified: true,
            lastAuthAt: staffDeskNow,
          );
          final auth = FakeAuthRepository(
            clock: FixedClock(staffDeskNow),
            initialUser: user,
            initialProfile: UserAccount(
              uid: user.uid,
              role: AccountRole.serviceProvider,
              displayName: 'Nour Hassan',
              language: language,
              orgId: FakeBackend.primaryOrgId,
              memberRole: MemberRole.staff,
              assignedQueueIds: const [FakeBackend.primaryQueueId],
              hasFcmToken: false,
              createdAt: staffDeskNow,
              updatedAt: staffDeskNow,
            ),
          );
          addTearDown(auth.dispose);

          final platform = tester.binding.platformDispatcher;
          platform.localesTestValue = [Locale(language)];
          platform.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 884);
          addTearDown(platform.clearLocalesTestValue);
          addTearDown(platform.clearAccessibilityFeaturesTestValue);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...fakeRepositoryOverrides(
                  includeAuth: false,
                  includeQueueOps: false,
                ),
                clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
                fakeBackendProvider.overrideWithValue(backend),
                preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
                notificationPermissionProvider.overrideWithValue(
                  FakeNotificationPermission(),
                ),
                buildInformationProvider.overrideWithValue(
                  const BuildInformation(number: 1),
                ),
                authRepositoryProvider.overrideWithValue(auth),
                connectivitySourceProvider.overrideWithValue(
                  const _AlwaysOnline(),
                ),
                queueOpsRepositoryProvider.overrideWith(
                  (ref) => spy
                    ..bind(
                      FakeQueueOpsRepository(
                        backend: ref.watch(fakeBackendProvider),
                        caller: ref.watch(providerCallerProvider)!,
                      ),
                    ),
                ),
              ],
              child: const DawrApp(),
            ),
          );
          await tester.pumpAndSettle();

          final visibleWalkIn = backend.addWalkInTicket(
            admin,
            requestId: '00000000-0000-4000-8000-000000000841',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: 'Visible Walk-in',
          );
          backend.joinQueue('cust_r1', 'App user', FakeBackend.primaryCode);
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('staff_action_close'));
          await tapKey(tester, const Key('staff_close_cancel'));
          await tapKey(tester, const Key('staff_sheet_confirm'));

          // Simulate a late walk-in joining right after confirmation on server:
          // server reports canceledTicketCount == 3, while the receipt lists
          // only the walk-in that was on screen when confirmed.
          spy.beforeTransition = (action) {
            if (action == QueueTransitionAction.closeCancel) {
              backend.addWalkInTicket(
                admin,
                requestId: '00000000-0000-4000-8000-000000000842',
                orgId: FakeBackend.primaryOrgId,
                queueId: FakeBackend.primaryQueueId,
                walkInLabel: 'After-confirm Walk-in',
              );
            }
          };
          await tapKey(tester, const Key('staff_cancel_confirm'));

          expect(spy.transitionCalls, 1);
          expect(
            find.text(messages.sessionCancelReceiptCount(3, format.count(3))),
            findsOneWidget,
          );
          expect(
            find.byKey(Key('cancel_receipt_walkin_${visibleWalkIn.ticketId}')),
            findsOneWidget,
          );
          expect(find.text('After-confirm Walk-in'), findsNothing);
        },
      );

      testWidgets(
        'receipt shows empty walk-ins note when only app Customers were confirmed',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          app.backend.joinQueue('cust_r2', 'App user', FakeBackend.primaryCode);
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('staff_action_close'));
          await tapKey(tester, const Key('staff_close_cancel'));
          await tapKey(tester, const Key('staff_sheet_confirm'));
          await tapKey(tester, const Key('staff_cancel_confirm'));

          expect(
            find.text(messages.sessionCancelReceiptCount(1, format.count(1))),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('cancel_receipt_no_walkins')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'omits Open since, Paused since, and yesterday session details',
        (tester) async {
          await pumpStaffDesk(tester, language: language);
          expect(find.textContaining('Open since'), findsNothing);
          expect(find.textContaining('Paused since'), findsNothing);
          expect(find.textContaining('مفتوح منذ'), findsNothing);
          expect(find.textContaining('متوقف منذ'), findsNothing);
          expect(find.textContaining('yesterday'), findsNothing);
          expect(find.textContaining('الأمس'), findsNothing);

          await tapKey(tester, const Key('staff_action_pause'));
          await tapKey(tester, const Key('session_pause_confirm'));
          expect(find.textContaining('Paused since'), findsNothing);
          expect(find.textContaining('متوقف منذ'), findsNothing);
        },
      );
    });
  }

  testWidgets(
    'session changed on another device says nothing was applied and shows current status without naming anyone',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      // Pause externally while local Pause confirm sheet triggers invalid_queue_transition.
      flaky.rejections.add(
        const ApiFailure(errorCode: 'invalid_queue_transition'),
      );
      await tapKey(tester, const Key('staff_action_pause'));
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.pause,
      );
      await tester.pumpAndSettle();

      // Sheet itself reflects the live status change and disables confirm.
      expect(
        find.byKey(const Key('session_pause_unavailable')),
        findsOneWidget,
      );
      expect(isEnabled(tester, const Key('session_pause_confirm')), isFalse);
      await tapKey(tester, const Key('staff_sheet_cancel'));

      // Also verify backend rejection surfaces neutral status notice without actor names.
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.resume,
      );
      await tester.pumpAndSettle();
      await tapKey(tester, const Key('staff_action_pause'));
      await tapKey(tester, const Key('session_pause_confirm'));

      final notice = messages.sessionConflictNotice(messages.queueStatusOpen);
      expect(find.text(notice), findsOneWidget);
      expect(find.byKey(const Key('desk_retry_action')), findsNothing);
      final lower = notice.toLowerCase();
      expect(lower, isNot(contains('admin')));
      expect(lower, isNot(contains('staff')));
      expect(lower, isNot(contains('device')));

      // serving_ticket_active rejection shows neutral message without retry.
      app.backend.joinQueue('cust_srv', 'Guest', FakeBackend.primaryCode);
      await tester.pumpAndSettle();
      flaky.rejections.add(
        const ApiFailure(errorCode: 'serving_ticket_active'),
      );
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.sessionConflictServingActive), findsOneWidget);
      expect(find.byKey(const Key('desk_retry_action')), findsNothing);
    },
  );

  testWidgets(
    'unconfirmed session transition offers Check live state and never retries automatically',
    (tester) async {
      final handle = tester.ensureSemantics();
      final flaky = FlakyQueueOpsRepository();
      await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      final before = flaky.transitionCalls;
      await tapKey(tester, const Key('staff_action_pause'));
      await tapKey(tester, const Key('session_pause_confirm'));

      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);
      expect(find.byKey(const Key('desk_check_state_action')), findsOneWidget);
      expect(find.byKey(const Key('desk_retry_action')), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.role == SemanticsRole.alert,
        ),
        findsOneWidget,
      );

      await tapKey(tester, const Key('desk_check_state_action'));
      expect(flaky.transitionCalls, before + 1);
      expect(find.text(messages.deskStateCheckedNotice), findsOneWidget);
      handle.dispose();
    },
  );

  testWidgets('every session action inside open sheets is disabled offline', (
    tester,
  ) async {
    final connectivity = _SwitchConnectivity();
    addTearDown(connectivity.changes.close);
    final flaky = FlakyQueueOpsRepository();
    final app = await pumpStaffDesk(
      tester,
      connectivity: connectivity,
      flaky: flaky,
    );
    connectivity.emit(true);
    await tester.pumpAndSettle();
    app.backend.addWalkInTicket(
      admin,
      requestId: '00000000-0000-4000-8000-000000000831',
      orgId: FakeBackend.primaryOrgId,
      queueId: FakeBackend.primaryQueueId,
      walkInLabel: 'Offline guest',
    );
    await tester.pumpAndSettle();

    // Pause confirm sheet offline.
    await tapKey(tester, const Key('staff_action_pause'));
    expect(isEnabled(tester, const Key('session_pause_confirm')), isTrue);
    connectivity.emit(false);
    await tester.pumpAndSettle();
    expect(isEnabled(tester, const Key('session_pause_confirm')), isFalse);
    expect(find.byKey(const Key('session_sheet_offline_note')), findsOneWidget);
    await tapKey(tester, const Key('staff_sheet_cancel'));

    // Cancel confirm sheet offline + line change review button offline.
    connectivity.emit(true);
    await tester.pumpAndSettle();
    await tapKey(tester, const Key('staff_action_close'));
    await tapKey(tester, const Key('staff_close_cancel'));
    await tapKey(tester, const Key('staff_sheet_confirm'));
    app.backend.addWalkInTicket(
      admin,
      requestId: '00000000-0000-4000-8000-000000000832',
      orgId: FakeBackend.primaryOrgId,
      queueId: FakeBackend.primaryQueueId,
      walkInLabel: 'Late guest',
    );
    await tester.pumpAndSettle();
    expect(isEnabled(tester, const Key('staff_cancel_review_updated')), isTrue);
    connectivity.emit(false);
    await tester.pumpAndSettle();
    expect(
      isEnabled(tester, const Key('staff_cancel_review_updated')),
      isFalse,
    );
    expect(isEnabled(tester, const Key('staff_cancel_confirm')), isFalse);
    expect(flaky.transitionCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'AIR-156-001 lost reply to Cancel remaining preserves confirmed walk-ins when live check confirms Closed',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      final walkIn = app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000911',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Samir Walk-in',
      );
      await tester.pumpAndSettle();

      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));

      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);
      expect(find.byKey(const Key('desk_check_state_action')), findsOneWidget);

      await tapKey(tester, const Key('desk_check_state_action'));
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsOneWidget,
      );
      expect(
        find.text(messages.sessionCancelReceiptCountUnknown),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
        findsOneWidget,
      );
      expect(find.text('Samir Walk-in'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-002 status-scoped session notices clear when the live Queue status changes',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      // Empty close shows deskClosedBecauseEmpty; remote open clears it.
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);

      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.open,
      );
      await tester.pumpAndSettle();
      expect(find.text(messages.deskClosedBecauseEmpty), findsNothing);

      // Conflict notice updates when the real Paused snapshot arrives, then
      // clears on the subsequent remote Resume back to Open.
      flaky.rejections.add(
        const ApiFailure(errorCode: 'invalid_queue_transition'),
      );
      await tapKey(tester, const Key('staff_action_pause'));
      await tapKey(tester, const Key('session_pause_confirm'));
      expect(
        find.text(messages.sessionConflictNotice(messages.queueStatusOpen)),
        findsOneWidget,
      );

      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.pause,
      );
      await tester.pumpAndSettle();
      final pausedConflict = messages.sessionConflictNotice(
        messages.queueStatusPaused,
      );
      expect(find.text(pausedConflict), findsOneWidget);

      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.resume,
      );
      await tester.pumpAndSettle();
      expect(find.text(pausedConflict), findsNothing);
    },
  );

  testWidgets(
    'AIR-156-001 delayed Closed snapshot after unconfirmed Cancel remaining still shows walk-ins on live check',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final flaky = FlakyQueueOpsRepository();
      late _DelayedOrgRepository delayedOrg;
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => delayedOrg = _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => flaky
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      final walkIn = backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000951',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Delayed Walk-in',
      );
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));

      // Hold back the Closed snapshot while closeCancel applies and loses reply.
      delayedOrg.holdSnapshots = true;
      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapKey(tester, const Key('staff_cancel_confirm'));
      // Pump extra frames while desk still shows Open for the same session.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Now deliver the Closed snapshot and check live state.
      delayedOrg.releaseHeld();
      await tester.pumpAndSettle();
      await tapKey(tester, const Key('desk_check_state_action'));

      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsOneWidget,
      );
      expect(
        find.text(messages.sessionCancelReceiptCountUnknown),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
        findsOneWidget,
      );
      expect(find.text('Delayed Walk-in'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-004 delayed Closed snapshot after Close now keeps deskClosedBecauseEmpty visible until remote reopen',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      late _DelayedOrgRepository delayedOrg;
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => delayedOrg = _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_action_close'));
      delayedOrg.holdSnapshots = true;
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tester.pump();
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);

      delayedOrg.releaseHeld();
      await tester.pumpAndSettle();
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);

      backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.open,
      );
      await tester.pumpAndSettle();
      expect(find.text(messages.deskClosedBecauseEmpty), findsNothing);
    },
  );

  testWidgets(
    'AIR-156-003 unconfirmed Cancel remaining that was not applied still shows auto-close after live check',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      app.backend.joinQueue('cust_d_retry', 'Hana', FakeBackend.primaryCode);
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      // Reject before reaching the backend so the Queue remains Draining.
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      await tapKey(tester, const Key('desk_check_state_action'));
      expect(find.text(messages.deskStateCheckedNotice), findsOneWidget);
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );

      // Call, serve, and complete the last Ticket -> auto-close notice shows.
      await tapKey(tester, primary);
      await tapKey(tester, primary);
      await tapKey(tester, primary);
      await scrollTo(
        tester,
        find.text(messages.queueStatusClosed),
        delta: -200,
      );
      expect(find.text(messages.queueStatusClosed), findsOneWidget);
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-001 live check waits for refreshed Organization snapshot when it answers last',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final flaky = FlakyQueueOpsRepository();
      late _DelayedOrgRepository delayedOrg;
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => delayedOrg = _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => flaky
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      final walkIn = backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000971',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Last-answer Walk-in',
      );
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));

      // Hold back Organization snapshots while closeCancel applies and loses reply.
      delayedOrg.holdSnapshots = true;
      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Tap Check live state while the Organization snapshot is STILL held
      // so projection/ticket reads answer before Organization does.
      await tapKey(tester, const Key('desk_check_state_action'));
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );

      // Release Organization snapshot LAST; receipt must open with the walk-in.
      delayedOrg.releaseHeld();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsOneWidget,
      );
      expect(
        find.text(messages.sessionCancelReceiptCountUnknown),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
        findsOneWidget,
      );
      expect(find.text('Last-answer Walk-in'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-001 tapping Start new session while unconfirmed walk-ins are pending shows the receipt first',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      final walkIn = app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000972',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Before-reopen Walk-in',
      );
      await tester.pumpAndSettle();

      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Tap Start new session directly without tapping Check live state first.
      await tapKey(tester, primary);
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsOneWidget,
      );
      expect(
        find.text(messages.sessionCancelReceiptCountUnknown),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
        findsOneWidget,
      );
      expect(find.text('Before-reopen Walk-in'), findsOneWidget);
      expect(find.byKey(const Key('session_start_sheet')), findsNothing);
    },
  );

  testWidgets(
    'AIR-156-005 completing the last ticket of a draining Queue keeps deskClosedBecauseEmpty when Closed snapshot renders before reply',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final spy = _InterceptQueueOpsRepository();
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => spy
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      backend.joinQueue('cust_drain_last', 'Nadia', FakeBackend.primaryCode);
      backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      await tapKey(tester, primary); // Call next
      await tapKey(tester, primary); // Start serving

      // Hold the Complete reply while the Closed snapshot renders immediately.
      final gate = Completer<void>();
      spy.completeReplyGate = gate;
      await tester.tap(find.byKey(primary));
      await tester.pumpAndSettle();
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);

      // Release the Complete reply; deskClosedBecauseEmpty must NOT be replaced.
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
      expect(find.textContaining('Completed A-001'), findsNothing);
    },
  );

  testWidgets(
    'AIR-156-001 cached Open snapshot before server Closed during live check still opens receipt',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final flaky = FlakyQueueOpsRepository();
      late _DelayedOrgRepository delayedOrg;
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => delayedOrg = _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => flaky
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      final walkIn = backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000981',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Cached-first Walk-in',
      );
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));

      delayedOrg.holdSnapshots = true;
      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      await tapKey(tester, const Key('desk_check_state_action'));
      // Emit a cached Open snapshot before the server Closed snapshot arrives.
      delayedOrg.emitCachedLast();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );

      // Now deliver the server Closed snapshot LAST.
      delayedOrg.releaseHeld();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
        findsOneWidget,
      );
      expect(find.text('Cached-first Walk-in'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-001 repeated closeCancel rejected with invalid_queue_transition preserves pending walk-ins',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final flaky = FlakyQueueOpsRepository();
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => flaky
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      final walkIn = backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000982',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Repeat-cancel Walk-in',
      );
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));

      // First cancel loses its reply before the desk gets the Closed snapshot.
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_cancel_confirm'));

      // Repeated closeCancel is rejected with invalid_queue_transition
      // (as when the first cancel had already closed the Queue on the server).
      // The receipt must open immediately with no conflict notice.
      flaky.rejections.add(
        const ApiFailure(errorCode: 'invalid_queue_transition'),
      );
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));

      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('session_cancel_receipt_sheet')),
          matching: find.text('Repeat-cancel Walk-in'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('staff_notice')), findsNothing);
    },
  );

  testWidgets(
    'AIR-156-001 remote new session opened before check shows pending walk-in receipt instead of dropping it',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      final walkIn = app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000983',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Remote-reopen Walk-in',
      );
      await tester.pumpAndSettle();

      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Another device opens a new session before Staff tap Check live state.
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.open,
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsOneWidget,
      );
      expect(
        find.text(messages.sessionCancelReceiptCountUnknown),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('cancel_receipt_walkin_${walkIn.ticketId}')),
        findsOneWidget,
      );
      expect(find.text('Remote-reopen Walk-in'), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-006 serving after unconfirmed Cancel remaining clears pending walk-ins so Start new session does not show a cancel receipt',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000984',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Served Walk-in',
      );
      await tester.pumpAndSettle();

      // Reject before reaching backend so the walk-in is still in line.
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Keep serving the walk-in, then close the empty Queue normally.
      await tapKey(tester, primary); // Call next
      await tapKey(tester, primary); // Start serving
      await tapKey(tester, primary); // Complete
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_sheet_confirm')); // Close now

      // Start new session must open the Start confirmation, NOT a cancel receipt.
      await tapKey(tester, primary);
      expect(find.byKey(const Key('session_start_sheet')), findsOneWidget);
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AIR-156-003 marking the last Called ticket absent after unapplied Cancel remaining still shows deskClosedBecauseEmpty',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      app.backend.joinQueue('cust_skip_last', 'Omar', FakeBackend.primaryCode);
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000991',
      );
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      // Reject closeCancel before it reaches the backend (Queue stays Draining).
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Mark the last Called ticket absent -> Queue closes and shows why.
      await tapKey(tester, const Key('staff_action_absent'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await scrollTo(
        tester,
        find.text(messages.queueStatusClosed),
        delta: -200,
      );
      expect(find.text(messages.queueStatusClosed), findsOneWidget);
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-006 remote serving and close after unapplied Cancel remaining clears pending walk-ins',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      final walkIn = app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000992',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Remotely-served Walk-in',
      );
      await tester.pumpAndSettle();

      // Reject closeCancel before reaching the backend.
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Another caller calls, serves, completes the walk-in, and closes empty.
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000993',
      );
      await tester.pumpAndSettle();
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.startServing,
        ticketId: walkIn.ticketId,
      );
      await tester.pumpAndSettle();
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.complete,
        ticketId: walkIn.ticketId,
      );
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      // Check live state must NOT show a cancel receipt.
      await tapKey(tester, const Key('desk_check_state_action'));
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );

      // Start new session must open the Start confirmation, NOT a cancel receipt.
      await tapKey(tester, primary);
      expect(find.byKey(const Key('session_start_sheet')), findsOneWidget);
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AIR-156-006 missed last Called walk-in of a draining Queue after unapplied Cancel remaining shows deskClosedBecauseEmpty and no cancel receipt',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      final walkIn = app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000995',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Missed Walk-in',
      );
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000996',
      );
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      // Reject closeCancel before it reaches the backend (Queue stays Draining).
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Another caller skips the last Called walk-in -> Missed and Queue Closed.
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.skip,
        ticketId: walkIn.ticketId,
      );
      await tester.pumpAndSettle();

      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
      // Start new session must open the Start confirmation, NOT a cancel receipt.
      await tapKey(tester, primary);
      expect(find.byKey(const Key('session_start_sheet')), findsOneWidget);
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AIR-156-006 missed last Called app Ticket of a draining Queue after unapplied Cancel remaining shows deskClosedBecauseEmpty and no cancel receipt',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(tester, flaky: flaky);
      final messages = lookupAppLocalizations(const Locale('en'));

      final joined = app.backend.joinQueue(
        'cust_missed_app',
        'Youssef App',
        FakeBackend.primaryCode,
      );
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-0000000009a1',
      );
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      // Reject closeCancel before it reaches the backend (Queue stays Draining).
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Another caller skips the last Called app Ticket -> Missed and Queue Closed.
      app.backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.skip,
        ticketId: joined.ticketId,
      );
      await tester.pumpAndSettle();

      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
      // Start new session must open the Start confirmation, NOT a cancel receipt.
      await tapKey(tester, primary);
      expect(find.byKey(const Key('session_start_sheet')), findsOneWidget);
      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AIR-156-006 missed last Called Ticket arriving with Closed status during Check live state shows deskClosedBecauseEmpty and no cancel receipt',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
      late _DelayedOrgRepository delayedOrg;
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      final user = AuthUser(
        uid: FakeBackend.demoStaffUid,
        email: 'staff@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => delayedOrg = _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => flaky
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      final walkIn = backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-0000000009a2',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Late-missed Walk-in',
      );
      backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-0000000009a3',
      );
      backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      // Reject closeCancel before it reaches the backend, while holding org snapshots.
      delayedOrg.holdSnapshots = true;
      flaky.rejections.add(const ApiFailure(errorCode: 'service_unavailable'));
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      await tapKey(tester, const Key('staff_cancel_confirm'));
      expect(find.text(messages.deskUnconfirmedOtherAction), findsOneWidget);

      // Ticket is skipped while org snapshot is still held as Draining.
      backend.advanceTicket(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.skip,
        ticketId: walkIn.ticketId,
      );
      await tester.pump();
      await tester.pump();

      // Staff taps Check live state, and the held Closed snapshot lands.
      await tapKey(tester, const Key('desk_check_state_action'));
      delayedOrg.releaseHeld();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('session_cancel_receipt_sheet')),
        findsNothing,
      );
      expect(find.text(messages.deskClosedBecauseEmpty), findsOneWidget);
      await tapKey(tester, primary);
      expect(find.byKey(const Key('session_start_sheet')), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-156-007 confirming Start, Pause, and Close now never flashes unavailable warning during exit animation',
    (tester) async {
      await pumpStaffDesk(tester);
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: false);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      // Pause confirmation exit frames.
      await tapKey(tester, const Key('staff_action_pause'));
      await tester.tap(find.byKey(const Key('session_pause_confirm')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(
          find.byKey(const Key('session_pause_unavailable')),
          findsNothing,
        );
      }
      await tester.pumpAndSettle();

      // Resume directly, then Close now exit frames.
      await tapKey(tester, const Key('staff_action_resume'));
      await tapKey(tester, const Key('staff_action_close'));
      await tester.tap(find.byKey(const Key('staff_sheet_confirm')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(
          find.byKey(const Key('session_close_unavailable')),
          findsNothing,
        );
      }
      await tester.pumpAndSettle();

      // Start new session exit frames.
      await tapKey(tester, primary);
      await tester.tap(find.byKey(const Key('session_start_confirm')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(
          find.byKey(const Key('session_start_unavailable')),
          findsNothing,
        );
      }
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'AIR-156-008 announces drain auto-close once and each cancel line change alert once',
    (tester) async {
      final handle = tester.ensureSemantics();
      final app = await pumpStaffDesk(tester);
      final messages = lookupAppLocalizations(const Locale('en'));

      // Drain finishing announces deskClosedBecauseEmpty once as a live region.
      app.backend.joinQueue('cust_ann_d', 'Mona', FakeBackend.primaryCode);
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();
      await tapKey(tester, primary);
      await tapKey(tester, primary);
      await tapKey(tester, primary);
      final closedLiveRegions = find.semantics
          .byPredicate(
            (node) =>
                node.flagsCollection.isLiveRegion &&
                node.label.contains(messages.deskClosedBecauseEmpty),
          )
          .evaluate();
      expect(closedLiveRegions, hasLength(1));

      // Reopen and verify line-changed alert fires once per change, not on rebuilds.
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.open,
      );
      app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000997',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Guest 1',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));

      bool isAlert(Widget w) =>
          w is Semantics && w.properties.role == SemanticsRole.alert;

      // Change 1: alert is present on first frame, then cleared after post-frame.
      app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000998',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Guest 2',
      );
      await tester.pump();
      await tester.pump();
      expect(find.byWidgetPredicate(isAlert), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate(isAlert), findsNothing);

      // Change 2: alert fires once again, then clears.
      app.backend.addWalkInTicket(
        admin,
        requestId: '00000000-0000-4000-8000-000000000999',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Guest 3',
      );
      await tester.pump();
      await tester.pump();
      expect(find.byWidgetPredicate(isAlert), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate(isAlert), findsNothing);

      handle.dispose();
    },
  );

  testWidgets(
    'AIR-156-009 closing because empty announces only deskClosedBecauseEmpty without doubling QueueStatusRibbon',
    (tester) async {
      final handle = tester.ensureSemantics();
      final app = await pumpStaffDesk(tester);
      final messages = lookupAppLocalizations(const Locale('en'));

      List<String> liveRegionLabels() => [
        for (final node
            in find.semantics
                .byPredicate((node) => node.flagsCollection.isLiveRegion)
                .evaluate())
          node.label,
      ];

      // 1. Completing the last Ticket in a draining Queue announces only once.
      app.backend.joinQueue('cust_ann_last', 'Salma', FakeBackend.primaryCode);
      app.backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();
      await tapKey(tester, primary); // Call next
      await tapKey(tester, primary); // Start serving
      await tapKey(tester, primary); // Complete
      await tester.pumpAndSettle();
      // Scroll back to top so QueueStatusRibbon is mounted on screen.
      await tester.drag(
        find.byKey(const Key('staff_desk_list')),
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      expect(liveRegionLabels(), [messages.deskClosedBecauseEmpty]);

      // 2. Reopen and close empty via Close now: announces only once.
      await tapKey(tester, primary);
      await tester.ensureVisible(
        find.byKey(const Key('session_start_confirm')),
      );
      await tester.tap(find.byKey(const Key('session_start_confirm')));
      await tester.pumpAndSettle();
      await tapKey(tester, const Key('staff_action_close'));
      await tester.ensureVisible(find.byKey(const Key('staff_sheet_confirm')));
      await tester.tap(find.byKey(const Key('staff_sheet_confirm')));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('staff_desk_list')),
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      expect(liveRegionLabels(), [messages.deskClosedBecauseEmpty]);

      handle.dispose();
    },
  );

  testWidgets(
    'AIR-156-009 Close now keeps status ribbon silent when Closed snapshot beats reply',
    (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final spy = _InterceptQueueOpsRepository();
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => spy
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      List<String> liveRegionLabels() => [
        for (final node
            in find.semantics
                .byPredicate((node) => node.flagsCollection.isLiveRegion)
                .evaluate())
          node.label,
      ];

      // Hold the closeDrain reply while the Closed snapshot renders first.
      final gate = Completer<void>();
      spy.closeDrainReplyGate = gate;
      await tapKey(tester, const Key('staff_action_close'));
      await tester.ensureVisible(find.byKey(const Key('staff_sheet_confirm')));
      await tester.tap(find.byKey(const Key('staff_sheet_confirm')));
      await tester.pumpAndSettle();

      // Ribbon must NOT announce Closed while the local closeDrain is in flight.
      expect(liveRegionLabels(), isNot(contains(messages.queueStatusClosed)));

      // Release the reply; deskClosedBecauseEmpty is the only closing live region.
      gate.complete();
      await tester.pumpAndSettle();
      expect(liveRegionLabels(), [messages.deskClosedBecauseEmpty]);

      handle.dispose();
    },
  );

  testWidgets(
    'AIR-156-002 conflict notice clears on next status change when snapshot arrived before error reply',
    (tester) async {
      final spy = _InterceptQueueOpsRepository();
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => spy
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Another device pauses before our pause reply returns invalid_queue_transition.
      spy.beforeTransition = (action) {
        if (action == QueueTransitionAction.pause) {
          backend.transitionQueueStatus(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.pause,
          );
        }
      };
      await tapKey(tester, const Key('staff_action_pause'));
      await tester.ensureVisible(
        find.byKey(const Key('session_pause_confirm')),
      );
      await tester.tap(find.byKey(const Key('session_pause_confirm')));
      await tester.pumpAndSettle();

      expect(
        find.text(messages.sessionConflictNotice(messages.queueStatusPaused)),
        findsOneWidget,
      );

      // Remote resume to Open must clear the conflict notice, NOT rewrite it to Open.
      backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.resume,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('staff_notice')), findsNothing);
      expect(
        find.text(messages.sessionConflictNotice(messages.queueStatusOpen)),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AIR-156-011 Cancel confirm hides review-list alert when last ticket leaves line',
    (tester) async {
      final app = await pumpStaffDesk(tester);
      final messages = lookupAppLocalizations(const Locale('en'));

      final ticket = app.backend.joinQueue(
        'cust_last_leave',
        'Rami',
        FakeBackend.primaryCode,
      );
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_close_cancel'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      expect(
        find.byKey(const Key('staff_cancel_confirm_sheet')),
        findsOneWidget,
      );

      // The last Waiting Customer leaves while confirmation is open.
      app.backend.cancelTicket('cust_last_leave', ticket.ticketId);
      await tester.pump();
      await tester.pump();

      expect(find.text(messages.sessionCancelNoTicketsLeft), findsOneWidget);
      expect(find.text(messages.sessionCloseNowAction), findsOneWidget);
      expect(find.byKey(const Key('staff_cancel_line_changed')), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff_cancel_line_changed')), findsNothing);
    },
  );

  testWidgets(
    'AIR-156-012 empty draining state disables Close now and never dispatches closeDrain',
    (tester) async {
      final spy = _InterceptQueueOpsRepository();
      late _DelayedOrgRepository delayedOrg;
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => delayedOrg = _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => spy
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      final ticket = backend.joinQueue(
        'cust_drain_skew',
        'Laila',
        FakeBackend.primaryCode,
      );
      backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_action_close'));
      expect(find.byKey(const Key('staff_close_sheet')), findsOneWidget);

      // Hold the Closed org snapshot while the last Ticket cancels.
      delayedOrg.holdSnapshots = true;
      backend.cancelTicket('cust_drain_skew', ticket.ticketId);
      await tester.pumpAndSettle();

      final confirmButton = tester.widget<DawrPrimaryButton>(
        find.byKey(const Key('staff_sheet_confirm')),
      );
      expect(confirmButton.onPressed, isNull);
      expect(
        spy.transitionActions,
        isNot(contains(QueueTransitionAction.closeDrain)),
      );

      // Clean up held snapshot.
      delayedOrg.releaseHeld();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'AIR-156-013 delayed conflict notice never rewrites to new status on clearing frame',
    (tester) async {
      final spy = _InterceptQueueOpsRepository();
      late _DelayedOrgRepository delayedOrg;
      final backend = FakeBackend(clock: FixedClock(staffDeskNow));
      addTearDown(backend.close);
      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final messages = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            fakeBackendProvider.overrideWithValue(backend),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith(
              (ref) => delayedOrg = _DelayedOrgRepository(
                ref.watch(fakeBackendProvider),
                ref.watch(providerCallerProvider)!,
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => spy
                ..bind(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: ref.watch(providerCallerProvider)!,
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Hold the remote Paused snapshot so the conflict reply returns while cached status is Open.
      delayedOrg.holdSnapshots = true;
      spy.transitionRejections.add(
        const ApiFailure(errorCode: 'invalid_queue_transition'),
      );
      await tapKey(tester, const Key('staff_action_pause'));
      await tester.ensureVisible(
        find.byKey(const Key('session_pause_confirm')),
      );
      await tester.tap(find.byKey(const Key('session_pause_confirm')));
      await tester.pumpAndSettle();

      // Delayed Paused snapshot arrives and locks statusScoped to Paused.
      backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.pause,
      );
      delayedOrg.releaseHeld();
      await tester.pumpAndSettle();
      expect(
        find.text(messages.sessionConflictNotice(messages.queueStatusPaused)),
        findsOneWidget,
      );

      // Remote resume to Open: even on the very first frame, never show "queue is now Open".
      backend.transitionQueueStatus(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.resume,
      );
      await tester.pump();
      expect(
        find.text(messages.sessionConflictNotice(messages.queueStatusOpen)),
        findsNothing,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff_notice')), findsNothing);
    },
  );
}
