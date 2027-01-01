import 'dart:async';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/organization_models.dart';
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

final class _SwitchConnectivity implements ConnectivitySource {
  final _controller = StreamController<bool>.broadcast();
  void emit(bool online) => _controller.add(online);
  Future<void> close() => _controller.close();

  @override
  Stream<bool> watchOnline() => _controller.stream;
}

final class _SlowAdvanceRepository implements QueueOpsRepository {
  late QueueOpsRepository _inner;
  void bind(QueueOpsRepository inner) => _inner = inner;

  final pending = <Completer<void>>[];
  int callNextCalls = 0;

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) async {
    if (action == AdvanceAction.callNext) callNextCalls++;
    final gate = Completer<void>();
    pending.add(gate);
    await gate.future;
    return _inner.advanceTicket(
      orgId: orgId,
      queueId: queueId,
      action: action,
      requestId: requestId,
      ticketId: ticketId,
    );
  }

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

final class _OfflineNoDataQueueOps implements QueueOpsRepository {
  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => const Stream.empty();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => const Stream.empty();

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => throw const ApiFailure(errorCode: 'service_unavailable');

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => throw const ApiFailure(errorCode: 'service_unavailable');

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => throw const ApiFailure(errorCode: 'service_unavailable');
}

void main() {
  const primary = Key('staff_primary_action');
  const dock = Key('staff_action_dock');
  const sessionCard = Key('desk_session_card');

  bool enabled(WidgetTester tester, Key key) =>
      tester
          .widget<ButtonStyleButton>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          )
          .onPressed !=
      null;

  String primaryLabel(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(of: find.byKey(primary), matching: find.byType(Text)),
      )
      .data!;

  Future<void> scrollAndTap(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final adminCaller = CallerIdentity(
    uid: FakeBackend.primaryAdminUid,
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    lastAuthAt: staffDeskNow,
  );

  for (final language in ['en', 'ar']) {
    final messages = lookupAppLocalizations(Locale(language));
    final format = PaperPassFormat(language);

    group('Desk layout and state table ($language)', () {
      testWidgets(
        'keeps primary, walk-in and mark absent in dock and session controls in Session card',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          app.backend.joinQueue(
            'cust_1',
            'Nour Hassan',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();

          // Open, desk free
          expect(
            find.descendant(
              of: find.byKey(dock),
              matching: find.byKey(primary),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(dock),
              matching: find.byKey(const Key('staff_action_walkin')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(dock),
              matching: find.byKey(const Key('staff_action_pause')),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(dock),
              matching: find.byKey(const Key('staff_action_close')),
            ),
            findsNothing,
          );
          await tester.scrollUntilVisible(
            find.byKey(sessionCard),
            200,
            scrollable: find.descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byKey(sessionCard),
              matching: find.byKey(const Key('staff_action_pause')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(sessionCard),
              matching: find.byKey(const Key('staff_action_close')),
            ),
            findsOneWidget,
          );

          // Called -> Mark absent sits in the dock.
          await scrollAndTap(tester, primary);
          expect(primaryLabel(tester), messages.staffActionStartServing);
          expect(
            find.descendant(
              of: find.byKey(dock),
              matching: find.byKey(const Key('staff_action_absent')),
            ),
            findsOneWidget,
          );

          // Serving -> Complete in dock, Pause/Close in Session card.
          await scrollAndTap(tester, primary);
          expect(primaryLabel(tester), messages.staffActionComplete);
          expect(
            find.descendant(
              of: find.byKey(dock),
              matching: find.byKey(const Key('staff_action_absent')),
            ),
            findsNothing,
          );
          expect(enabled(tester, const Key('staff_action_walkin')), isTrue);

          // Paused while Serving -> Complete stays primary, walk-ins off, Resume in Session card.
          await scrollAndTap(tester, const Key('staff_action_pause'));
          await scrollAndTap(tester, const Key('session_pause_confirm'));
          expect(primaryLabel(tester), messages.staffActionComplete);
          expect(enabled(tester, const Key('staff_action_walkin')), isFalse);
          expect(find.text(messages.deskWalkInsDisabledPaused), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(sessionCard),
              matching: find.byKey(const Key('staff_action_resume')),
            ),
            findsOneWidget,
          );

          // Resume -> Draining while Serving -> Complete primary, walk-ins off, Close and cancel in Session card.
          await scrollAndTap(tester, const Key('staff_action_resume'));
          app.backend.transitionQueueStatus(
            adminCaller,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.closeDrain,
          );
          await tester.pumpAndSettle();
          expect(primaryLabel(tester), messages.staffActionComplete);
          expect(enabled(tester, const Key('staff_action_walkin')), isFalse);
          expect(
            find.text(messages.deskWalkInsDisabledDraining),
            findsOneWidget,
          );
          expect(find.text(messages.deskSessionCloseAndCancel), findsOneWidget);

          // Completing last Ticket in Draining closes the Queue -> Start new session + restart note.
          await scrollAndTap(tester, primary);
          expect(primaryLabel(tester), messages.staffActionStartSession);
          expect(
            find.byKey(const Key('desk_session_closed_note')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('staff_action_walkin')), findsNothing);
          expect(find.byKey(const Key('staff_action_pause')), findsNothing);
          expect(find.byKey(const Key('staff_action_close')), findsNothing);
        },
      );

      testWidgets(
        'Grace countdown ticks without announcing, checks at zero, keeps Start serving enabled, and only snapshot shows Missed',
        (tester) async {
          final handle = tester.ensureSemantics();
          final clock = _MutableClock(staffDeskNow);
          // Controlled backend without auto-ticking so we can observe exact zero
          // before the server snapshot transitions the Ticket to Missed.
          final backend = FakeBackend(clock: clock);
          addTearDown(backend.close);
          final connectivity = _SwitchConnectivity();
          addTearDown(connectivity.close);
          final user = AuthUser(
            uid: 'staff_desk',
            email: 'staff_desk@example.com',
            emailVerified: true,
            lastAuthAt: staffDeskNow,
          );
          final auth = FakeAuthRepository(
            clock: clock,
            initialUser: user,
            initialProfile: UserAccount(
              uid: user.uid,
              role: AccountRole.serviceProvider,
              displayName: 'Nour Hassan',
              language: language,
              orgId: 'org_university',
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
          addTearDown(platform.clearLocalesTestValue);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...fakeRepositoryOverrides(includeAuth: false),
                clockProvider.overrideWithValue(clock),
                fakeBackendProvider.overrideWithValue(backend),
                preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
                notificationPermissionProvider.overrideWithValue(
                  FakeNotificationPermission(),
                ),
                buildInformationProvider.overrideWithValue(
                  const BuildInformation(number: 1),
                ),
                authRepositoryProvider.overrideWithValue(auth),
                connectivitySourceProvider.overrideWithValue(connectivity),
              ],
              child: const DawrApp(),
            ),
          );
          connectivity.emit(true);
          await tester.pumpAndSettle();
          backend.joinQueue('cust_grace', 'Karim', FakeBackend.primaryCode);
          await tester.pumpAndSettle();
          await scrollAndTap(tester, primary);

          expect(find.byKey(const Key('desk_grace_timer')), findsOneWidget);
          expect(
            tester.widget<Text>(find.byKey(const Key('desk_grace_timer'))).data,
            '03:00',
          );
          // Timer semantics never uses liveRegion.
          final timerNode = tester.getSemantics(
            find.byKey(const Key('desk_grace_timer')),
          );
          expect(timerNode.flagsCollection.isLiveRegion, isFalse);

          // Advance 90 seconds -> 01:30.
          clock.advance(const Duration(seconds: 90));
          await tester.pump(const Duration(seconds: 1));
          expect(
            tester.widget<Text>(find.byKey(const Key('desk_grace_timer'))).data,
            '01:30',
          );
          expect(find.byKey(const Key('desk_grace_checking')), findsNothing);

          // Advance to exact grace expiry -> 00:00, checking message, Start serving enabled, still Called.
          clock.advance(const Duration(seconds: 90));
          await tester.pump(const Duration(seconds: 1));
          expect(
            tester.widget<Text>(find.byKey(const Key('desk_grace_timer'))).data,
            '00:00',
          );
          expect(find.byKey(const Key('desk_grace_checking')), findsOneWidget);
          expect(enabled(tester, primary), isTrue);
          expect(find.text(messages.ticketStatusCalled), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const Key('staff_active_ticket')),
              matching: find.text(messages.ticketStatusMissed),
            ),
            findsNothing,
          );

          // Only a backend snapshot/tick changes the Ticket to Missed.
          backend.tick();
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('staff_active_ticket')), findsNothing);
          expect(find.byKey(const Key('staff_no_active')), findsOneWidget);
          handle.dispose();
        },
      );

      testWidgets(
        'Service timer ticks up, R-13 banner appears at exact 30m once per Ticket, and Complete shows Ticket number and service time',
        (tester) async {
          final handle = tester.ensureSemantics();
          final clock = _MutableClock(staffDeskNow);
          final app = await pumpStaffDesk(
            tester,
            language: language,
            clock: clock,
          );
          app.backend.joinQueue('cust_srv_1', 'First', FakeBackend.primaryCode);
          app.backend.joinQueue(
            'cust_srv_2',
            'Second',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();

          // Call and start serving first Ticket.
          await scrollAndTap(tester, primary);
          await scrollAndTap(tester, primary);
          expect(
            tester
                .widget<Text>(find.byKey(const Key('desk_service_timer')))
                .data,
            '00:00',
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('desk_service_timer')))
                .flagsCollection
                .isLiveRegion,
            isFalse,
          );

          // Just before 30 minutes: no reminder.
          clock.advance(const Duration(minutes: 29, seconds: 59));
          await tester.pump(const Duration(seconds: 1));
          expect(
            tester
                .widget<Text>(find.byKey(const Key('desk_service_timer')))
                .data,
            '29:59',
          );
          expect(find.byKey(const Key('desk_service_reminder')), findsNothing);

          // Exact 30 minutes: non-blocking reminder appears with liveRegion.
          clock.advance(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          expect(
            tester
                .widget<Text>(find.byKey(const Key('desk_service_timer')))
                .data,
            '30:00',
          );
          expect(
            find.byKey(const Key('desk_service_reminder')),
            findsOneWidget,
          );
          expect(enabled(tester, primary), isTrue);
          final reminderText = messages.deskServiceReminder(
            format.identifier('A-001'),
            format.count(30),
          );
          expect(find.text(reminderText), findsOneWidget);
          expect(
            tester
                .getSemantics(find.byKey(const Key('desk_service_reminder')))
                .flagsCollection
                .isLiveRegion,
            isTrue,
          );

          // Next tick drops liveRegion to false and keeps the same reminder text.
          clock.advance(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          expect(
            tester
                .widget<Text>(find.byKey(const Key('desk_service_timer')))
                .data,
            '30:01',
          );
          expect(find.text(reminderText), findsOneWidget);
          expect(
            tester
                .getSemantics(find.byKey(const Key('desk_service_reminder')))
                .flagsCollection
                .isLiveRegion,
            isFalse,
          );

          // Complete first Ticket using the shared clock.
          await scrollAndTap(tester, primary);
          expect(
            find.text(
              messages.deskCompletedNotice(
                format.identifier('A-001'),
                format.isolatedElapsedTimer(
                  const Duration(minutes: 30, seconds: 1),
                ),
              ),
            ),
            findsOneWidget,
          );
          expect(find.byKey(const Key('desk_service_reminder')), findsNothing);

          // Second Ticket announces its own R-13 reminder once at 30 minutes.
          await scrollAndTap(tester, primary);
          await scrollAndTap(tester, primary);
          clock.advance(const Duration(minutes: 30));
          await tester.pump(const Duration(seconds: 1));
          final secondReminderText = messages.deskServiceReminder(
            format.identifier('A-002'),
            format.count(30),
          );
          expect(find.text(secondReminderText), findsOneWidget);
          expect(
            tester
                .getSemantics(find.byKey(const Key('desk_service_reminder')))
                .flagsCollection
                .isLiveRegion,
            isTrue,
          );
          clock.advance(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          expect(
            tester
                .getSemantics(find.byKey(const Key('desk_service_reminder')))
                .flagsCollection
                .isLiveRegion,
            isFalse,
          );
          handle.dispose();
        },
      );

      testWidgets(
        'concurrency conflicts say nothing was applied with no retry button and no actor blame',
        (tester) async {
          final flaky = FlakyQueueOpsRepository();
          final app = await pumpStaffDesk(
            tester,
            language: language,
            flaky: flaky,
          );
          app.backend.joinQueue(
            'cust_conflict',
            'Laila',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();

          for (final code in const [
            'invalid_ticket_state',
            'active_slot_occupied',
            'queue_empty',
          ]) {
            flaky.rejections.add(ApiFailure(errorCode: code));
            await scrollAndTap(tester, primary);
            expect(
              find.text(messages.deskConflictNotice),
              findsOneWidget,
              reason: code,
            );
            expect(find.byKey(const Key('desk_retry_action')), findsNothing);
            expect(
              find.byKey(const Key('desk_check_state_action')),
              findsNothing,
            );
            final lower = messages.deskConflictNotice.toLowerCase();
            expect(lower, isNot(contains('admin')));
            expect(lower, isNot(contains('staff')));
            expect(lower, isNot(contains('device')));
            expect(messages.deskConflictNotice, isNot(contains('مشرف')));
            expect(messages.deskConflictNotice, isNot(contains('موظف')));
            expect(messages.deskConflictNotice, isNot(contains('جهاز')));
          }
        },
      );

      testWidgets(
        'expired Grace Time on Start serving shows neutral conflict notice',
        (tester) async {
          final clock = _MutableClock(staffDeskNow);
          final backend = FakeBackend(clock: clock);
          addTearDown(backend.close);
          final connectivity = _SwitchConnectivity();
          addTearDown(connectivity.close);
          final auth = FakeAuthRepository(
            clock: clock,
            initialUser: AuthUser(
              uid: 'staff_desk',
              email: 'staff_desk@example.com',
              emailVerified: true,
              lastAuthAt: staffDeskNow,
            ),
            initialProfile: UserAccount(
              uid: 'staff_desk',
              role: AccountRole.serviceProvider,
              displayName: 'Nour Hassan',
              language: language,
              orgId: 'org_university',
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
          addTearDown(platform.clearLocalesTestValue);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...fakeRepositoryOverrides(includeAuth: false),
                clockProvider.overrideWithValue(clock),
                fakeBackendProvider.overrideWithValue(backend),
                preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
                notificationPermissionProvider.overrideWithValue(
                  FakeNotificationPermission(),
                ),
                buildInformationProvider.overrideWithValue(
                  const BuildInformation(number: 1),
                ),
                authRepositoryProvider.overrideWithValue(auth),
                connectivitySourceProvider.overrideWithValue(connectivity),
              ],
              child: const DawrApp(),
            ),
          );
          connectivity.emit(true);
          await tester.pumpAndSettle();
          backend.joinQueue('cust_exp_srv', 'Rami', FakeBackend.primaryCode);
          await tester.pumpAndSettle();
          await scrollAndTap(tester, primary);

          // Advance past Grace Time without ticking, then tap Start serving.
          clock.advance(const Duration(minutes: 4));
          await tester.pump(const Duration(seconds: 1));
          expect(enabled(tester, primary), isTrue);
          await scrollAndTap(tester, primary);

          expect(find.text(messages.deskConflictNotice), findsOneWidget);
          expect(find.byKey(const Key('staff_active_ticket')), findsNothing);
        },
      );

      testWidgets(
        'unconfirmed Call next offers Try again with same requestId while other actions offer Check live state',
        (tester) async {
          final flaky = FlakyQueueOpsRepository();
          final app = await pumpStaffDesk(
            tester,
            language: language,
            flaky: flaky,
          );
          app.backend.joinQueue('cust_unconf', 'Omar', FakeBackend.primaryCode);
          await tester.pumpAndSettle();

          // Unconfirmed Call next -> Try again with same requestId.
          flaky.lostResponses.add(
            const ApiFailure(errorCode: 'service_unavailable'),
          );
          await scrollAndTap(tester, primary);
          expect(find.text(messages.deskUnconfirmedCallNext), findsOneWidget);
          expect(find.byKey(const Key('desk_retry_action')), findsOneWidget);
          expect(
            find.byKey(const Key('desk_check_state_action')),
            findsNothing,
          );

          await scrollAndTap(tester, const Key('desk_retry_action'));
          expect(flaky.callNextRequestIds, hasLength(2));
          expect(flaky.callNextRequestIds.first, flaky.callNextRequestIds.last);
          expect(primaryLabel(tester), messages.staffActionStartServing);

          // Unconfirmed Start serving -> Check live state (NO Try again).
          flaky.lostResponses.add(
            const ApiFailure(errorCode: 'internal_error'),
          );
          final advanceBefore = flaky.advanceCalls;
          await scrollAndTap(tester, primary);
          expect(
            find.text(messages.deskUnconfirmedOtherAction),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('desk_check_state_action')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('desk_retry_action')), findsNothing);

          await scrollAndTap(tester, const Key('desk_check_state_action'));
          expect(flaky.advanceCalls, advanceBefore + 1);
          expect(find.text(messages.deskStateCheckedNotice), findsOneWidget);
          expect(primaryLabel(tester), messages.staffActionComplete);
        },
      );

      testWidgets(
        'waiting rows show only the Ticket number and name or label without contact details',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);
          app.backend.joinQueue(
            'cust_private_uid',
            'Tariq Ali',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();

          final row = find.byKey(const Key('staff_waiting_tkt_0000000001'));
          expect(row, findsWidgets);
          expect(find.text(format.identifier('A-001')), findsOneWidget);
          expect(find.text('Tariq Ali'), findsOneWidget);
          expect(find.textContaining('cust_private_uid'), findsNothing);
          expect(find.textContaining('@'), findsNothing);
        },
      );
    });
  }

  testWidgets('double tap on primary sends only one command', (tester) async {
    final slow = _SlowAdvanceRepository();
    final connectivity = _SwitchConnectivity();
    addTearDown(connectivity.close);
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
        orgId: 'org_university',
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
            includeQueueOps: false,
          ),
          clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
          notificationPermissionProvider.overrideWithValue(
            FakeNotificationPermission(),
          ),
          buildInformationProvider.overrideWithValue(
            const BuildInformation(number: 1),
          ),
          authRepositoryProvider.overrideWithValue(auth),
          connectivitySourceProvider.overrideWithValue(connectivity),
          queueOpsRepositoryProvider.overrideWith(
            (ref) => slow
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
    connectivity.emit(true);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DawrApp)),
    );
    container
        .read(fakeBackendProvider)
        .joinQueue('cust_dbl', 'Mona', FakeBackend.primaryCode);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(primary));
    await tester.tap(find.byKey(primary));
    await tester.pump();

    expect(slow.callNextCalls, 1);
    slow.pending.first.complete();
    await tester.pumpAndSettle();
    expect(primaryLabel(tester), 'Start serving');
  });

  testWidgets('offline with nothing saved asks to connect', (tester) async {
    final connectivity = _SwitchConnectivity();
    addTearDown(connectivity.close);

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
        orgId: 'org_university',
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
            includeQueueOps: false,
          ),
          clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
          notificationPermissionProvider.overrideWithValue(
            FakeNotificationPermission(),
          ),
          buildInformationProvider.overrideWithValue(
            const BuildInformation(number: 1),
          ),
          authRepositoryProvider.overrideWithValue(auth),
          connectivitySourceProvider.overrideWithValue(connectivity),
          queueOpsRepositoryProvider.overrideWithValue(
            _OfflineNoDataQueueOps(),
          ),
        ],
        child: const DawrApp(),
      ),
    );
    connectivity.emit(false);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('desk_offline_empty')), findsOneWidget);
    expect(find.text('Connect to load this desk'), findsOneWidget);
    expect(find.byKey(const Key('desk_offline_retry')), findsOneWidget);
  });

  testWidgets(
    'dock stays fixed while rows change and offline saved desk disables actions with sync time and reason',
    (tester) async {
      final connectivity = _SwitchConnectivity();
      addTearDown(connectivity.close);
      final app = await pumpStaffDesk(tester, connectivity: connectivity);
      connectivity.emit(true);
      await tester.pumpAndSettle();

      final dockRectBefore = tester.getRect(find.byKey(dock));
      final primaryRectBefore = tester.getRect(find.byKey(primary));
      app.backend.joinQueue('cust_fix_1', 'One', FakeBackend.primaryCode);
      app.backend.joinQueue('cust_fix_2', 'Two', FakeBackend.primaryCode);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(dock)), dockRectBefore);
      expect(tester.getRect(find.byKey(primary)), primaryRectBefore);

      // Go offline with saved desk data.
      connectivity.emit(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsOneWidget);
      expect(find.textContaining('Last synced at'), findsOneWidget);
      if (find.text('One').evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          find.text('One'),
          150,
          scrollable: find.descendant(
            of: find.byKey(const Key('staff_desk_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
      }
      expect(find.text('One'), findsOneWidget);
      expect(
        find.text('Offline — actions are disabled until you reconnect.'),
        findsOneWidget,
      );
      expect(enabled(tester, primary), isFalse);
      expect(enabled(tester, const Key('staff_action_walkin')), isFalse);
      await scrollAndTap(tester, const Key('staff_action_pause'));
      expect(enabled(tester, const Key('staff_action_pause')), isFalse);
      expect(enabled(tester, const Key('staff_action_close')), isFalse);

      // Reconnecting refreshes live state without replaying taps.
      app.backend.joinQueue('cust_fix_3', 'Three', FakeBackend.primaryCode);
      connectivity.emit(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsNothing);
      expect(find.text('Three'), findsOneWidget);
      expect(enabled(tester, primary), isTrue);
      expect(find.byKey(const Key('staff_active_ticket')), findsNothing);
    },
  );

  testWidgets(
    'Check live state does not report success while offline and succeeds after reconnect',
    (tester) async {
      final connectivity = _SwitchConnectivity();
      addTearDown(connectivity.close);
      final flaky = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(
        tester,
        connectivity: connectivity,
        flaky: flaky,
      );
      connectivity.emit(true);
      await tester.pumpAndSettle();
      app.backend.joinQueue('cust_chk', 'Sami', FakeBackend.primaryCode);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, primary);

      flaky.lostResponses.add(const ApiFailure(errorCode: 'internal_error'));
      await scrollAndTap(tester, primary);
      expect(find.byKey(const Key('desk_check_state_action')), findsOneWidget);

      // Go offline and tap Check live state: must NOT report success.
      connectivity.emit(false);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, const Key('desk_check_state_action'));
      expect(
        find.text('Live state checked. Nothing was sent again.'),
        findsNothing,
      );
      expect(find.byKey(const Key('desk_check_state_action')), findsOneWidget);

      // Reconnect and check live state again: succeeds once fresh snapshot arrives.
      connectivity.emit(true);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, const Key('desk_check_state_action'));
      expect(
        find.text('Live state checked. Nothing was sent again.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Check live state keeps last known desk visible when refresh fails with service_unavailable',
    (tester) async {
      final flaky = FlakyQueueOpsRepository();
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
          orgId: 'org_university',
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);
      final org = await backend
          .watchOrganizationAndQueues(adminCaller, FakeBackend.primaryOrgId)
          .first;
      backend.joinQueue('cust_keep', 'Huda', FakeBackend.primaryCode);
      final called = backend.advanceTicket(
        adminCaller,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000881',
      );
      var orgSubscriptions = 0;
      var ticketSubscriptions = 0;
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
            connectivitySourceProvider.overrideWithValue(
              const _AlwaysOnlineTest(),
            ),
            organizationRepositoryProvider.overrideWith(
              (_) => _FailOnResubscribeOrgRepo(
                () => ++orgSubscriptions > 1
                    ? Stream.error(
                        const ApiFailure(errorCode: 'service_unavailable'),
                      )
                    : Stream.multi((c) => c.add(LiveSnapshot.server(org))),
              ),
            ),
            queueOpsRepositoryProvider.overrideWith(
              (ref) => flaky
                ..bind(
                  _FailOnResubscribeQueueOps(
                    FakeQueueOpsRepository(
                      backend: ref.watch(fakeBackendProvider),
                      caller: ref.watch(providerCallerProvider)!,
                    ),
                    () => ++ticketSubscriptions > 1
                        ? Stream.error(
                            const ApiFailure(errorCode: 'service_unavailable'),
                          )
                        : Stream.multi(
                            (c) => c.add(LiveSnapshot.server([called.ticket])),
                          ),
                  ),
                ),
            ),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);

      flaky.lostResponses.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await scrollAndTap(tester, primary);
      expect(find.byKey(const Key('desk_check_state_action')), findsOneWidget);

      await scrollAndTap(tester, const Key('desk_check_state_action'));
      expect(find.byKey(const Key('desk_offline_empty')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('staff_active_ticket')),
        120,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);
      expect(find.byKey(const Key('desk_offline_empty')), findsNothing);
      expect(
        find.text('Live state checked. Nothing was sent again.'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    '30-minute R-13 reminder is shown and announced once even while scrolled down to the Session card',
    (tester) async {
      final handle = tester.ensureSemantics();
      final clock = _MutableClock(staffDeskNow);
      final app = await pumpStaffDesk(tester, clock: clock);
      for (var i = 1; i <= 16; i++) {
        app.backend.joinQueue(
          'cust_scroll_$i',
          'Visitor $i',
          FakeBackend.primaryCode,
        );
      }
      await tester.pumpAndSettle();

      // Call and start serving A-001 (15 remain waiting).
      await scrollAndTap(tester, primary);
      await scrollAndTap(tester, primary);

      // Scroll all the way down to the Session card.
      await tester.scrollUntilVisible(
        find.byKey(sessionCard),
        300,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desk_service_reminder')), findsNothing);

      // Reach 30 minutes while scrolled down: pinned reminder appears and announces once.
      clock.advance(const Duration(minutes: 30));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('desk_service_reminder')), findsOneWidget);
      expect(
        tester
            .getSemantics(find.byKey(const Key('desk_service_reminder')))
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );

      // Subsequent tick silences liveRegion.
      clock.advance(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester
            .getSemantics(find.byKey(const Key('desk_service_reminder')))
            .flagsCollection
            .isLiveRegion,
        isFalse,
      );
      handle.dispose();
    },
  );
}

final class _AlwaysOnlineTest implements ConnectivitySource {
  const _AlwaysOnlineTest();
  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _FailOnResubscribeOrgRepo implements OrganizationRepository {
  _FailOnResubscribeOrgRepo(this._orgStream);
  final Stream<LiveSnapshot<OrganizationAndQueues>> Function() _orgStream;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) => _orgStream();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FailOnResubscribeQueueOps implements QueueOpsRepository {
  _FailOnResubscribeQueueOps(this._inner, this._ticketsStream);
  final QueueOpsRepository _inner;
  final Stream<LiveSnapshot<List<Ticket>>> Function() _ticketsStream;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _ticketsStream();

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
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => _inner.advanceTicket(
    orgId: orgId,
    queueId: queueId,
    action: action,
    requestId: requestId,
    ticketId: ticketId,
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
}
