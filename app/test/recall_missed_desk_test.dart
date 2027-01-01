import 'dart:async';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/auth/auth.dart';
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

final class _MutableClock implements Clock {
  _MutableClock(this._now);
  DateTime _now;
  @override
  DateTime now() => _now;
  void advance(Duration by) => _now = _now.add(by);
}

final class _Connected implements ConnectivitySource {
  const _Connected();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _SwitchConnectivity implements ConnectivitySource {
  final _controller = StreamController<bool>.broadcast();
  void emit(bool online) => _controller.add(online);
  Future<void> close() => _controller.close();

  @override
  Stream<bool> watchOnline() => _controller.stream;
}

final class _SpyQueueOpsRepository implements QueueOpsRepository {
  late QueueOpsRepository _inner;
  void bind(QueueOpsRepository inner) => _inner = inner;

  int sessionStreamSubscriptions = 0;
  final recordedStatuses = <Set<TicketStatus>>[];
  int recallCalls = 0;
  Completer<void>? gate;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) {
    sessionStreamSubscriptions++;
    recordedStatuses.add(Set<TicketStatus>.from(statuses));
    return _inner.watchActiveSessionTickets(
      orgId: orgId,
      queueId: queueId,
      sessionId: sessionId,
      statuses: statuses,
    );
  }

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _inner.watchPublicQueueProjection(queueId);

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
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => _inner.transitionQueueStatus(
    orgId: orgId,
    queueId: queueId,
    action: action,
  );

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) async {
    if (action == AdvanceAction.recall) recallCalls++;
    final pendingGate = gate;
    if (pendingGate != null) {
      await pendingGate.future;
    }
    return _inner.advanceTicket(
      orgId: orgId,
      queueId: queueId,
      action: action,
      requestId: requestId,
      ticketId: ticketId,
    );
  }
}

void main() {
  final base = DateTime.utc(2026, 12, 20, 12, 0, 0);

  CallerIdentity staffCaller() => CallerIdentity(
    uid: FakeBackend.primaryAdminUid,
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    emailVerified: true,
    lastAuthAt: base,
  );

  Ticket addAndSkip(
    FakeBackend backend,
    _MutableClock clock, {
    required String customerUid,
    required String name,
    required Duration waitBeforeSkip,
    required int reqNum,
    bool walkIn = false,
  }) {
    final ticket = walkIn
        ? backend.addWalkInTicket(
            staffCaller(),
            requestId:
                '00000000-0000-4000-8000-${reqNum.toString().padLeft(12, '0')}',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            walkInLabel: name,
          )
        : backend.joinQueue(customerUid, name, FakeBackend.primaryCode);
    backend.advanceTicket(
      staffCaller(),
      orgId: FakeBackend.primaryOrgId,
      queueId: FakeBackend.primaryQueueId,
      action: AdvanceAction.callNext,
      requestId:
          '00000000-0000-4000-8000-${(reqNum + 500).toString().padLeft(12, '0')}',
    );
    clock.advance(waitBeforeSkip);
    backend.advanceTicket(
      staffCaller(),
      orgId: FakeBackend.primaryOrgId,
      queueId: FakeBackend.primaryQueueId,
      action: AdvanceAction.skip,
      ticketId: ticket.ticketId,
    );
    return ticket;
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        150,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    await scrollTo(tester, finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  bool isButtonEnabled(WidgetTester tester, Key key) =>
      tester.widget<DawrSecondaryButton>(find.byKey(key)).onPressed != null;

  for (final language in ['en', 'ar']) {
    final messages = lookupAppLocalizations(Locale(language));
    final format = PaperPassFormat(language);

    group('Recall missed Tickets ($language)', () {
      testWidgets(
        'reads missed Tickets from the single session stream, sorts newest first, and recalls without confirmation',
        (tester) async {
          final clock = _MutableClock(base);
          final spy = _SpyQueueOpsRepository();
          final backend = FakeBackend(clock: clock);
          final first = addAndSkip(
            backend,
            clock,
            customerUid: 'c1',
            name: 'Mona Hassan',
            waitBeforeSkip: const Duration(minutes: 2),
            reqNum: 1,
          );
          clock.advance(const Duration(minutes: 3));
          final second = addAndSkip(
            backend,
            clock,
            customerUid: 'c2',
            name: 'Omar Khaled',
            waitBeforeSkip: const Duration(minutes: 1),
            reqNum: 2,
            walkIn: true,
          );
          clock.advance(const Duration(minutes: 1));
          // Leave one waiting Ticket so Call next stays enabled in the dock.
          backend.joinQueue('c3', 'Lina Samy', FakeBackend.primaryCode);

          final user = AuthUser(
            uid: FakeBackend.demoStaffUid,
            email: 'staff@example.com',
            emailVerified: true,
            lastAuthAt: base,
          );
          final auth = FakeAuthRepository(
            clock: clock,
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
              createdAt: base,
              updatedAt: base,
            ),
          );

          final platform = tester.binding.platformDispatcher;
          platform.localesTestValue = [Locale(language)];
          addTearDown(platform.clearLocalesTestValue);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...fakeRepositoryOverrides(
                  includeAuth: false,
                  includeQueueOps: false,
                ),
                clockProvider.overrideWithValue(clock),
                preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
                notificationPermissionProvider.overrideWithValue(
                  FakeNotificationPermission(),
                ),
                buildInformationProvider.overrideWithValue(
                  const BuildInformation(number: 1),
                ),
                fakeBackendProvider.overrideWithValue(backend),
                authRepositoryProvider.overrideWithValue(auth),
                connectivitySourceProvider.overrideWithValue(
                  const _Connected(),
                ),
                queueOpsRepositoryProvider.overrideWith(
                  (ref) => spy
                    ..bind(
                      FakeQueueOpsRepository(
                        backend: backend,
                        caller: ref.watch(providerCallerProvider)!,
                      ),
                    ),
                ),
              ],
              child: const DawrApp(),
            ),
          );
          await tester.pumpAndSettle();

          // Exactly one session stream subscription with missed included.
          expect(spy.sessionStreamSubscriptions, 1);
          expect(spy.recordedStatuses.single, contains(TicketStatus.missed));

          final dockRectBefore = tester.getRect(
            find.byKey(const Key('staff_action_dock')),
          );
          final primaryRectBefore = tester.getRect(
            find.byKey(const Key('staff_primary_action')),
          );
          final primaryLabelBefore = tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(const Key('staff_primary_action')),
                  matching: find.byType(Text),
                ),
              )
              .data;

          // Switch to Missed tab: dock and primary action stay in place.
          await tapKey(tester, const Key('desk_tab_missed'));
          expect(
            tester.getRect(find.byKey(const Key('staff_action_dock'))),
            dockRectBefore,
          );
          expect(
            tester.getRect(find.byKey(const Key('staff_primary_action'))),
            primaryRectBefore,
          );
          expect(
            tester
                .widget<Text>(
                  find.descendant(
                    of: find.byKey(const Key('staff_primary_action')),
                    matching: find.byType(Text),
                  ),
                )
                .data,
            primaryLabelBefore,
          );

          // Newest missed (A-002) appears above older missed (A-001).
          final rowSecond = find.byKey(Key('desk_missed_${second.ticketId}'));
          final rowFirst = find.byKey(Key('desk_missed_${first.ticketId}'));
          expect(rowSecond, findsOneWidget);
          expect(rowFirst, findsOneWidget);
          expect(
            tester.getTopLeft(rowSecond).dy,
            lessThan(tester.getTopLeft(rowFirst).dy),
          );

          // Shows number, label, walk-in badge, and Cairo wall time missed.
          expect(
            find.descendant(
              of: rowSecond,
              matching: find.text(format.identifier('A-002')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: rowSecond, matching: find.text('Omar Khaled')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: rowSecond,
              matching: find.text(messages.staffWalkInBadge),
            ),
            findsOneWidget,
          );
          final expectedTime = format.wallTime(
            CairoTime.toWallClock(base.add(const Duration(minutes: 6))),
            use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(
              tester.element(rowSecond),
            ),
          );
          expect(
            find.descendant(
              of: rowSecond,
              matching: find.text(messages.deskMissedAt(expectedTime)),
            ),
            findsOneWidget,
          );

          // Still only one stream subscription after switching tabs.
          expect(spy.sessionStreamSubscriptions, 1);

          // Double-tap Recall without confirmation: only one command sent,
          // returns to Waiting tab with Ticket at desk and fresh Grace Timer.
          spy.gate = Completer<void>();
          final recallBtn = find.byKey(Key('desk_recall_${first.ticketId}'));
          await scrollTo(tester, recallBtn);
          await tester.tap(recallBtn);
          await tester.pump();
          await tester.tap(recallBtn, warnIfMissed: false);
          await tester.pump();
          expect(spy.recallCalls, 1);
          spy.gate!.complete();
          await tester.pumpAndSettle();

          // Back on Waiting tab with A-001 Called and full 03:00 Grace Timer.
          final active = find.byKey(const Key('staff_active_ticket'));
          expect(active, findsOneWidget);
          expect(
            find.descendant(
              of: active,
              matching: find.text(format.identifier('A-001')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: active,
              matching: find.text(messages.ticketStatusCalled),
            ),
            findsOneWidget,
          );
          expect(find.text('03:00'), findsOneWidget);
          expect(find.byKey(const Key('desk_missed_list')), findsNothing);
        },
      );

      testWidgets(
        'handles busy, paused, draining, closed read-only and new session cleanly',
        (tester) async {
          final clock = _MutableClock(base);
          final connectivity = _SwitchConnectivity();
          addTearDown(connectivity.close);
          final app = await pumpStaffDesk(
            tester,
            language: language,
            clock: clock,
            connectivity: connectivity,
          );
          connectivity.emit(true);
          final missed = addAndSkip(
            app.backend,
            clock,
            customerUid: 'c1',
            name: 'Mona',
            waitBeforeSkip: const Duration(minutes: 1),
            reqNum: 20,
          );
          final waiting = app.backend.joinQueue(
            'c2',
            'Omar',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('desk_tab_missed'));
          expect(
            isButtonEnabled(tester, Key('desk_recall_${missed.ticketId}')),
            isTrue,
          );

          // Desk busy -> one reason banner above the list, Recall disabled.
          app.backend.advanceTicket(
            staffCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000000902',
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('desk_recall_disabled_reason')),
            findsOneWidget,
          );
          expect(
            find.text(
              messages.deskRecallDisabledBusy(format.identifier('A-002')),
            ),
            findsOneWidget,
          );
          expect(
            isButtonEnabled(tester, Key('desk_recall_${missed.ticketId}')),
            isFalse,
          );

          // Complete A-002 and Pause -> paused reason, Recall disabled.
          app.backend.advanceTicket(
            staffCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.startServing,
            ticketId: waiting.ticketId,
          );
          app.backend.advanceTicket(
            staffCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.complete,
            ticketId: waiting.ticketId,
          );
          app.backend.transitionQueueStatus(
            staffCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.pause,
          );
          await tester.pumpAndSettle();
          expect(find.text(messages.deskRecallDisabledPaused), findsOneWidget);
          expect(
            isButtonEnabled(tester, Key('desk_recall_${missed.ticketId}')),
            isFalse,
          );

          // Offline -> offline reason, Recall disabled.
          connectivity.emit(false);
          await tester.pumpAndSettle();
          expect(find.text(messages.deskRecallDisabledOffline), findsOneWidget);
          expect(
            isButtonEnabled(tester, Key('desk_recall_${missed.ticketId}')),
            isFalse,
          );

          // Reconnect, resume, add one waiting, drain -> Recall enabled.
          connectivity.emit(true);
          await tester.pumpAndSettle();
          app.backend.transitionQueueStatus(
            staffCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.resume,
          );
          app.backend.joinQueue('c3', 'Lina', FakeBackend.primaryCode);
          app.backend.transitionQueueStatus(
            staffCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.closeDrain,
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('desk_recall_disabled_reason')),
            findsNothing,
          );
          expect(
            isButtonEnabled(tester, Key('desk_recall_${missed.ticketId}')),
            isTrue,
          );

          // Close Queue -> list remains read-only with closed reason.
          app.backend.transitionQueueStatus(
            staffCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.closeCancel,
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('desk_recall_disabled_reason')),
            findsOneWidget,
          );
          expect(find.text(messages.deskRecallDisabledClosed), findsOneWidget);
          expect(
            isButtonEnabled(tester, Key('desk_recall_${missed.ticketId}')),
            isFalse,
          );
          expect(
            find.byKey(Key('desk_missed_${missed.ticketId}')),
            findsOneWidget,
          );
          // Primary action stays in the dock on the Missed tab while Closed.
          expect(find.text(messages.staffActionStartSession), findsOneWidget);

          // Start new session -> confirm, then Missed list starts empty.
          await tapKey(tester, const Key('staff_primary_action'));
          await tester.ensureVisible(
            find.byKey(const Key('session_start_confirm')),
          );
          await tester.tap(find.byKey(const Key('session_start_confirm')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('desk_missed_empty')), findsOneWidget);
          expect(find.text(messages.deskNoMissed), findsOneWidget);
        },
      );

      testWidgets(
        'shows conflict when another device calls first and offers state check on unconfirmed recall',
        (tester) async {
          final clock = _MutableClock(base);
          final flaky = FlakyQueueOpsRepository();
          final app = await pumpStaffDesk(
            tester,
            language: language,
            clock: clock,
            flaky: flaky,
          );
          final missed = addAndSkip(
            app.backend,
            clock,
            customerUid: 'c1',
            name: 'Mona',
            waitBeforeSkip: const Duration(minutes: 1),
            reqNum: 30,
          );
          app.backend.joinQueue('c2', 'Omar', FakeBackend.primaryCode);
          await tester.pumpAndSettle();

          await tapKey(tester, const Key('desk_tab_missed'));

          // Another device calls first -> active_slot_occupied, nothing applied.
          flaky.rejections.add(
            const ApiFailure(errorCode: 'active_slot_occupied'),
          );
          await tapKey(tester, Key('desk_recall_${missed.ticketId}'));
          expect(find.text(messages.deskConflictNotice), findsOneWidget);
          expect(find.byKey(const Key('desk_retry_action')), findsNothing);
          expect(find.byKey(const Key('desk_missed_list')), findsOneWidget);

          // Unconfirmed outcome -> offers Check live state, never auto-retries.
          final callsBefore = flaky.advanceCalls;
          flaky.rejections.add(const ApiFailure(errorCode: 'internal_error'));
          await tapKey(tester, Key('desk_recall_${missed.ticketId}'));
          expect(
            find.text(messages.deskUnconfirmedOtherAction),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('desk_check_state_action')),
            findsOneWidget,
          );
          expect(flaky.advanceCalls, callsBefore + 1);
          await tapKey(tester, const Key('desk_check_state_action'));
          expect(flaky.advanceCalls, callsBefore + 1);
          expect(find.text(messages.deskStateCheckedNotice), findsOneWidget);
        },
      );

      testWidgets('resets to Waiting tab when switching Queues', (
        tester,
      ) async {
        final clock = _MutableClock(base);
        final backend = FakeBackend(clock: clock);
        final user = AuthUser(
          uid: FakeBackend.demoStaffUid,
          email: 'staff@example.com',
          emailVerified: true,
          lastAuthAt: base,
        );
        final auth = FakeAuthRepository(
          clock: clock,
          initialUser: user,
          initialProfile: UserAccount(
            uid: user.uid,
            role: AccountRole.serviceProvider,
            displayName: 'Nour Hassan',
            language: language,
            orgId: FakeBackend.primaryOrgId,
            memberRole: MemberRole.staff,
            assignedQueueIds: const [
              FakeBackend.primaryQueueId,
              FakeBackend.secondaryQueueId,
            ],
            hasFcmToken: false,
            createdAt: base,
            updatedAt: base,
          ),
        );
        await pumpDawrApp(
          tester,
          clock: clock,
          backend: backend,
          authRepository: auth,
          locales: [Locale(language)],
        );

        await tapKey(tester, const Key('desk_tab_missed'));
        expect(find.byKey(const Key('desk_missed_empty')), findsOneWidget);

        // Switch to secondary queue via switcher.
        final switcher = find.byKey(const Key('staff_queue_switcher'));
        await tester.ensureVisible(switcher);
        await tester.tap(switcher);
        await tester.pumpAndSettle();
        final otherQueueName = language == 'ar'
            ? 'شباك البيانات'
            : 'Transcripts Window';
        await tester.tap(find.text(otherQueueName).last);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('desk_missed_empty')), findsNothing);
        expect(find.text(messages.staffNoWaiting), findsOneWidget);
      });

      testWidgets(
        'announces grace expiry again after recalling a missed Ticket',
        (tester) async {
          final handle = tester.ensureSemantics();
          final clock = _MutableClock(base);
          final ticketsStream =
              StreamController<LiveSnapshot<List<Ticket>>>.broadcast();
          addTearDown(ticketsStream.close);
          var emittedInitial = false;
          final backend = FakeBackend(clock: clock);
          final user = AuthUser(
            uid: FakeBackend.demoStaffUid,
            email: 'staff@example.com',
            emailVerified: true,
            lastAuthAt: base,
          );
          final auth = FakeAuthRepository(
            clock: clock,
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
              createdAt: base,
              updatedAt: base,
            ),
          );
          final firstCalled = backend
              .joinQueue('c1', 'Mona Hassan', FakeBackend.primaryCode)
              .copyWith(
                status: TicketStatus.called,
                calledAt: base,
                graceExpiresAt: base.add(const Duration(minutes: 3)),
              );
          final missedTicket = firstCalled.copyWith(
            status: TicketStatus.missed,
            finalizedAt: base.add(const Duration(minutes: 3)),
          );
          final recalledCalled = missedTicket.copyWith(
            status: TicketStatus.called,
            calledAt: base.add(const Duration(minutes: 4)),
            graceExpiresAt: base.add(const Duration(minutes: 7)),
          );

          final repo = _ManualTicketsRepo(
            inner: FakeQueueOpsRepository(
              backend: backend,
              caller: staffCaller(),
            ),
            stream: Stream.multi((controller) {
              if (!emittedInitial) {
                emittedInitial = true;
                controller.add(LiveSnapshot.server([firstCalled]));
              }
              final sub = ticketsStream.stream.listen(
                controller.add,
                onError: controller.addError,
                onDone: controller.close,
              );
              controller.onCancel = sub.cancel;
            }),
            recalledTicket: recalledCalled,
            onRecall: () =>
                ticketsStream.add(LiveSnapshot.server([recalledCalled])),
          );

          final platform = tester.binding.platformDispatcher;
          platform.localesTestValue = [Locale(language)];
          addTearDown(platform.clearLocalesTestValue);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...fakeRepositoryOverrides(
                  includeAuth: false,
                  includeQueueOps: false,
                ),
                clockProvider.overrideWithValue(clock),
                preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
                notificationPermissionProvider.overrideWithValue(
                  FakeNotificationPermission(),
                ),
                buildInformationProvider.overrideWithValue(
                  const BuildInformation(number: 1),
                ),
                fakeBackendProvider.overrideWithValue(backend),
                authRepositoryProvider.overrideWithValue(auth),
                connectivitySourceProvider.overrideWithValue(
                  const _Connected(),
                ),
                queueOpsRepositoryProvider.overrideWithValue(repo),
              ],
              child: const DawrApp(),
            ),
          );
          await tester.pumpAndSettle();

          bool? checkingIsLiveRegion() {
            final checking = find.byKey(const Key('desk_grace_checking'));
            if (checking.evaluate().isEmpty) return null;
            return tester
                .widget<Semantics>(
                  find
                      .ancestor(of: checking, matching: find.byType(Semantics))
                      .first,
                )
                .properties
                .liveRegion;
          }

          await scrollTo(tester, find.byKey(const Key('staff_active_ticket')));

          // First grace expiry announces once, then clears.
          clock.advance(const Duration(minutes: 3));
          await tester.pump(const Duration(seconds: 1));
          expect(checkingIsLiveRegion(), isTrue);
          await tester.pump();
          expect(checkingIsLiveRegion(), isFalse);

          // Server marks the Ticket Missed, then Staff recall it.
          ticketsStream.add(LiveSnapshot.server([missedTicket]));
          await tester.pumpAndSettle();
          await tapKey(tester, const Key('desk_tab_missed'));
          await tapKey(tester, Key('desk_recall_${firstCalled.ticketId}'));
          await scrollTo(tester, find.byKey(const Key('staff_active_ticket')));

          // Second grace expiry after recall announces once more, then clears.
          clock.advance(const Duration(minutes: 4));
          await tester.pump(const Duration(seconds: 1));
          expect(checkingIsLiveRegion(), isTrue);
          await tester.pump();
          expect(checkingIsLiveRegion(), isFalse);
          handle.dispose();
        },
      );
    });
  }
}

final class _ManualTicketsRepo implements QueueOpsRepository {
  _ManualTicketsRepo({
    required this.inner,
    required this.stream,
    required this.recalledTicket,
    required this.onRecall,
  });

  final QueueOpsRepository inner;
  final Stream<LiveSnapshot<List<Ticket>>> stream;
  final Ticket recalledTicket;
  final VoidCallback onRecall;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => stream;

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => inner.watchPublicQueueProjection(queueId);

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => inner.addWalkInTicket(
    requestId: requestId,
    orgId: orgId,
    queueId: queueId,
    walkInLabel: walkInLabel,
  );

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => inner.transitionQueueStatus(
    orgId: orgId,
    queueId: queueId,
    action: action,
  );

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) async {
    onRecall();
    return AdvanceTicketResult(
      ticket: recalledTicket,
      queueStatus: QueueStatus.open,
      effectiveAvgServiceMinutes: 5,
    );
  }
}
