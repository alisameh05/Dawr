import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;

/// Mutable [QueueOpsRepository] wrapper that lets tests drop replies after the
/// command already committed, or hold a request in flight to test double taps.
final class _ControllableQueueOpsRepository implements QueueOpsRepository {
  _ControllableQueueOpsRepository(this._inner);

  final QueueOpsRepository _inner;
  final List<String> walkInRequestIds = [];
  final List<String?> walkInLabels = [];
  final List<Object> lostAfterCommit = [];
  final List<Completer<void>> pendingGates = [];
  int projectionWatchCount = 0;
  int failProjectionTimes = 0;
  final projectionErrorController = StreamController<Object>.broadcast();

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) async {
    walkInRequestIds.add(requestId);
    walkInLabels.add(walkInLabel);
    if (pendingGates.isNotEmpty) {
      await pendingGates.removeAt(0).future;
    }
    final ticket = await _inner.addWalkInTicket(
      requestId: requestId,
      orgId: orgId,
      queueId: queueId,
      walkInLabel: walkInLabel,
    );
    if (lostAfterCommit.isNotEmpty) {
      throw lostAfterCommit.removeAt(0);
    }
    return ticket;
  }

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

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) {
    projectionWatchCount++;
    if (failProjectionTimes > 0) {
      failProjectionTimes--;
      return Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
    }
    return Stream.multi((controller) {
      final dataSub = _inner
          .watchPublicQueueProjection(queueId)
          .listen(controller.add, onError: controller.addError);
      final errSub = projectionErrorController.stream.listen(
        controller.addError,
      );
      controller.onCancel = () async {
        await dataSub.cancel();
        await errSub.cancel();
      };
    }, isBroadcast: true);
  }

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
  final base = DateTime.utc(2026, 12, 20, 12);

  CallerIdentity adminCaller() => CallerIdentity(
    uid: 'admin_${FakeBackend.primaryOrgId}',
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    emailVerified: true,
    lastAuthAt: base,
  );

  FakeAuthRepository staffAuth({String language = 'en'}) => FakeAuthRepository(
    clock: FixedClock(base),
    initialUser: AuthUser(
      uid: FakeBackend.demoStaffUid,
      email: 'staff@example.com',
      emailVerified: true,
      lastAuthAt: base,
    ),
    initialProfile: UserAccount(
      uid: FakeBackend.demoStaffUid,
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

  Future<
    ({
      FakeBackend backend,
      FakeAuthRepository auth,
      _ControllableQueueOpsRepository repo,
      SwitchableConnectivity connectivity,
      AppLocalizations messages,
      PaperPassFormat format,
    })
  >
  pumpDesk(
    WidgetTester tester, {
    String language = 'en',
    void Function(FakeBackend backend)? seed,
  }) async {
    final backend = FakeBackend(clock: FixedClock(base));
    seed?.call(backend);
    final auth = staffAuth(language: language);
    final connectivity = SwitchableConnectivity();
    addTearDown(connectivity.close);
    final repo = _ControllableQueueOpsRepository(
      FakeQueueOpsRepository(
        backend: backend,
        caller: CallerIdentity(
          uid: FakeBackend.demoStaffUid,
          role: CallerRole.serviceProvider,
          displayName: 'Nour Hassan',
          emailVerified: true,
          lastAuthAt: base,
        ),
      ),
    );
    await pumpDawrApp(
      tester,
      locales: [Locale(language)],
      clock: FixedClock(base),
      backend: backend,
      authRepository: auth,
      connectivity: connectivity,
      queueOpsRepositoryFor: (_) => repo,
    );
    return (
      backend: backend,
      auth: auth,
      repo: repo,
      connectivity: connectivity,
      messages: lookupAppLocalizations(Locale(language)),
      format: PaperPassFormat(language),
    );
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  bool isEnabled(WidgetTester tester, Key key) {
    final button = find.descendant(
      of: find.byKey(key),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    return tester.widget<ButtonStyleButton>(button).onPressed != null;
  }

  for (final language in ['en', 'ar']) {
    testWidgets(
      'sheet shows live status, waiting count, capacity and optional 40-char label ($language)',
      (tester) async {
        final app = await pumpDesk(
          tester,
          language: language,
          seed: (backend) {
            backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
            backend.joinQueue('c2', 'Omar', FakeBackend.primaryCode);
          },
        );
        final m = app.messages;
        final f = app.format;

        await tapKey(tester, const Key('staff_action_walkin'));
        expect(
          find.byKey(const Key('staff_walkin_status_summary')),
          findsOneWidget,
        );
        expect(find.text(m.queueStatusOpen), findsWidgets);
        expect(find.text(m.walkInWaitingCount(f.count(2))), findsOneWidget);
        expect(
          find.text(m.walkInCapacityLimited(f.count(2), f.count(100))),
          findsOneWidget,
        );

        // Enforce 40-character cap.
        await tester.enterText(
          find.byKey(const Key('staff_walkin_label')),
          'x' * 55,
        );
        final field = tester.widget<TextField>(
          find.byKey(const Key('staff_walkin_label')),
        );
        expect(field.controller!.text.length, walkInLabelMaxLength);

        // Empty optional label succeeds and displays large receipt until Done.
        await tester.enterText(find.byKey(const Key('staff_walkin_label')), '');
        await tapKey(tester, const Key('staff_walkin_submit'));

        final expectedNumber = f.identifier('A-003');
        final receipt = find.byKey(const Key('staff_walkin_receipt'));
        expect(receipt, findsOneWidget);
        expect(
          find.descendant(
            of: receipt,
            matching: find.text(m.walkInReceiptTitle),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: receipt, matching: find.text(expectedNumber)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: receipt,
            matching: find.text(m.walkInReceiptReadAloud),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: receipt,
            matching: find.text(m.walkInReceiptHint),
          ),
          findsOneWidget,
        );

        // Dismiss with Done; desk confirmation notice remains until next action.
        await tapKey(tester, const Key('staff_walkin_done'));
        expect(find.byKey(const Key('staff_walkin_receipt')), findsNothing);
        expect(find.text(m.staffWalkInAdded(expectedNumber)), findsOneWidget);

        // Next action clears the desk notice.
        await tapKey(tester, const Key('staff_primary_action'));
        expect(find.text(m.staffWalkInAdded(expectedNumber)), findsNothing);
      },
    );

    testWidgets(
      'displays numbers past 999 cleanly in receipt and waiting list ($language)',
      (tester) async {
        final app = await pumpDesk(
          tester,
          language: language,
          seed: (backend) {
            // Raise cap so we can issue past 999 in one session.
            backend.updateQueueConfig(
              adminCaller(),
              orgId: FakeBackend.primaryOrgId,
              queueId: FakeBackend.primaryQueueId,
              capacityCap: const FieldPatch.set(null),
            );
            for (var i = 0; i < 999; i++) {
              backend.addWalkInTicket(
                adminCaller(),
                requestId:
                    '00000000-0000-4000-8000-${(i + 1).toString().padLeft(12, '0')}',
                orgId: FakeBackend.primaryOrgId,
                queueId: FakeBackend.primaryQueueId,
              );
            }
          },
        );
        final m = app.messages;
        final f = app.format;

        await tapKey(tester, const Key('staff_action_walkin'));
        expect(find.text(m.walkInCapacityUnlimited), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('staff_walkin_label')),
          'Hassan',
        );
        await tapKey(tester, const Key('staff_walkin_submit'));

        final number = f.identifier('A-1000');
        final receipt = find.byKey(const Key('staff_walkin_receipt'));
        expect(receipt, findsOneWidget);
        expect(
          find.descendant(of: receipt, matching: find.text(number)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: receipt,
            matching: find.text(m.walkInReceiptLabel('Hassan')),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tapKey(tester, const Key('staff_walkin_done'));
        expect(find.text(m.staffWalkInAdded(number)), findsOneWidget);
      },
    );
  }

  testWidgets(
    'paused, draining, closed and full each block issuing with their own reason while sheet is open',
    (tester) async {
      final app = await pumpDesk(
        tester,
        seed: (backend) {
          backend.updateQueueConfig(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            capacityCap: const FieldPatch.set(10),
          );
          for (var i = 0; i < 9; i++) {
            backend.joinQueue('c$i', 'Guest $i', FakeBackend.primaryCode);
          }
        },
      );
      final m = app.messages;
      final f = app.format;

      await tapKey(tester, const Key('staff_action_walkin'));
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);

      // 1. Paused while open.
      app.backend.transitionQueueStatus(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.pause,
      );
      await tester.pumpAndSettle();
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);
      expect(find.text(m.walkInBlockedPaused), findsOneWidget);

      // Resume -> enabled again.
      app.backend.transitionQueueStatus(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.resume,
      );
      await tester.pumpAndSettle();
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);

      // 2. Full while open (tenth visitor takes the last place).
      app.backend.joinQueue('c9', 'Omar', FakeBackend.primaryCode);
      await tester.pumpAndSettle();
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);
      expect(
        find.text(m.walkInBlockedFull(f.count(10), f.count(10))),
        findsOneWidget,
      );

      // Raise cap -> enabled again.
      app.backend.updateQueueConfig(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        capacityCap: const FieldPatch.set(15),
      );
      await tester.pumpAndSettle();
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);

      // 3. Draining while open.
      app.backend.transitionQueueStatus(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await tester.pumpAndSettle();
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);
      expect(find.text(m.walkInBlockedDraining), findsOneWidget);

      // 4. Closed while open.
      app.backend.transitionQueueStatus(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeCancel,
      );
      await tester.pumpAndSettle();
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);
      expect(find.text(m.walkInBlockedClosed), findsOneWidget);

      // No walk-in was created across any blocked state.
      expect(app.repo.walkInRequestIds, isEmpty);
    },
  );

  testWidgets(
    'full queue stays openable from the dock so Staff can see why issuing is blocked',
    (tester) async {
      final app = await pumpDesk(
        tester,
        seed: (backend) {
          backend.updateQueueConfig(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            capacityCap: const FieldPatch.set(10),
          );
          for (var i = 0; i < 10; i++) {
            backend.joinQueue('c$i', 'Guest $i', FakeBackend.primaryCode);
          }
        },
      );
      final m = app.messages;
      final f = app.format;

      expect(
        find.text(m.deskWalkInsDisabledFull(f.count(10), f.count(10))),
        findsOneWidget,
      );
      expect(isEnabled(tester, const Key('staff_action_walkin')), isTrue);

      await tapKey(tester, const Key('staff_action_walkin'));
      expect(
        find.text(m.walkInBlockedFull(f.count(10), f.count(10))),
        findsOneWidget,
      );
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);
    },
  );

  testWidgets(
    'lost reply reuses the same requestId even when that walk-in filled the queue, so one person never gets two numbers',
    (tester) async {
      final app = await pumpDesk(
        tester,
        seed: (backend) {
          backend.updateQueueConfig(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            capacityCap: const FieldPatch.set(10),
          );
          for (var i = 0; i < 9; i++) {
            backend.joinQueue('c$i', 'Guest $i', FakeBackend.primaryCode);
          }
        },
      );
      final m = app.messages;
      final f = app.format;

      // Drop the reply after the server committed the last allowed walk-in.
      app.repo.lostAfterCommit.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );
      await tapKey(tester, const Key('staff_action_walkin'));
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Salma',
      );
      await tapKey(tester, const Key('staff_walkin_submit'));

      // Sheet stays open, label survives, queue is now full (10 of 10), yet
      // Try again remains enabled so Staff can safely confirm the original ID.
      expect(find.byKey(const Key('staff_walkin_receipt')), findsNothing);
      expect(find.text(m.walkInUnconfirmedMessage), findsOneWidget);
      expect(find.text(m.deskActionTryAgain), findsOneWidget);
      expect(
        find.text(m.walkInBlockedFull(f.count(10), f.count(10))),
        findsOneWidget,
      );
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);
      final labelField = tester.widget<TextField>(
        find.byKey(const Key('staff_walkin_label')),
      );
      expect(labelField.controller!.text, 'Salma');

      // Tapping Try again replays the exact same requestId and returns A-010.
      await tapKey(tester, const Key('staff_walkin_submit'));
      expect(app.repo.walkInRequestIds, hasLength(2));
      expect(app.repo.walkInRequestIds[0], app.repo.walkInRequestIds[1]);
      final receipt = find.byKey(const Key('staff_walkin_receipt'));
      expect(receipt, findsOneWidget);
      expect(
        find.descendant(
          of: receipt,
          matching: find.text(f.identifier('A-010')),
        ),
        findsOneWidget,
      );

      final projection = await tester.runAsync(
        () => app.backend
            .watchPublicQueueProjection(FakeBackend.primaryQueueId)
            .first,
      );
      expect(projection!.countedSessionTickets, 10);
      expect(projection.waitingTicketIds, hasLength(10));
    },
  );

  testWidgets(
    'changing the label after an unconfirmed error (even A -> B -> A) starts a new requestId',
    (tester) async {
      final app = await pumpDesk(tester);
      final m = app.messages;

      app.repo.lostAfterCommit.add(
        const ApiFailure(errorCode: 'internal_error'),
      );
      await tapKey(tester, const Key('staff_action_walkin'));
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Mona',
      );
      await tapKey(tester, const Key('staff_walkin_submit'));
      expect(find.text(m.deskActionTryAgain), findsOneWidget);

      // Edit to Omar, then back to Mona -> must NOT reuse the original ID.
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Omar',
      );
      await tester.pumpAndSettle();
      expect(find.text(m.staffWalkInSubmit), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Mona',
      );
      await tapKey(tester, const Key('staff_walkin_submit'));

      expect(app.repo.walkInRequestIds, hasLength(2));
      expect(app.repo.walkInRequestIds[1], isNot(app.repo.walkInRequestIds[0]));
      expect(find.byKey(const Key('staff_walkin_receipt')), findsOneWidget);
    },
  );

  testWidgets(
    'label and pending requestId survive offline inside the open sheet without auto-replaying',
    (tester) async {
      final app = await pumpDesk(tester);
      final m = app.messages;

      app.repo.lostAfterCommit.add(
        const ApiFailure(errorCode: 'internal_error'),
      );
      await tapKey(tester, const Key('staff_action_walkin'));
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Karim',
      );
      await tapKey(tester, const Key('staff_walkin_submit'));
      expect(find.text(m.deskActionTryAgain), findsOneWidget);

      // Go offline while sheet is open.
      app.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('staff_walkin_offline_note')),
        findsOneWidget,
      );
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('staff_walkin_label')))
            .controller!
            .text,
        'Karim',
      );

      // Reconnect: nothing sent automatically, label preserved, Try again re-enabled.
      app.connectivity.online = true;
      await tester.pumpAndSettle();
      expect(app.repo.walkInRequestIds, hasLength(1));
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);

      await tapKey(tester, const Key('staff_walkin_submit'));
      expect(app.repo.walkInRequestIds, hasLength(2));
      expect(app.repo.walkInRequestIds[1], app.repo.walkInRequestIds[0]);
      expect(find.byKey(const Key('staff_walkin_receipt')), findsOneWidget);
    },
  );

  testWidgets('double tap on Issue number issues exactly one Ticket', (
    tester,
  ) async {
    final app = await pumpDesk(tester);
    final gate = Completer<void>();
    app.repo.pendingGates.add(gate);

    await tapKey(tester, const Key('staff_action_walkin'));
    await tester.enterText(
      find.byKey(const Key('staff_walkin_label')),
      'Youssef',
    );
    final submit = find.byKey(const Key('staff_walkin_submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();

    // Two rapid taps before the in-flight request completes.
    await tester.tap(submit);
    await tester.tap(submit, warnIfMissed: false);
    await tester.pump();
    expect(find.text(app.messages.walkInIssuingLabel), findsOneWidget);
    expect(find.byKey(const Key('staff_walkin_issuing_hint')), findsOneWidget);
    expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);

    gate.complete();
    await tester.pumpAndSettle();

    expect(app.repo.walkInRequestIds, hasLength(1));
    final receipt = find.byKey(const Key('staff_walkin_receipt'));
    expect(receipt, findsOneWidget);
    expect(
      find.descendant(
        of: receipt,
        matching: find.text(app.format.identifier('A-001')),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'losing Queue access while receipt is open closes the sheet and clears details',
    (tester) async {
      final app = await pumpDesk(tester);
      await tapKey(tester, const Key('staff_action_walkin'));
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Private Guest',
      );
      await tapKey(tester, const Key('staff_walkin_submit'));
      final receipt = find.byKey(const Key('staff_walkin_receipt'));
      expect(receipt, findsOneWidget);
      expect(
        find.descendant(
          of: receipt,
          matching: find.textContaining('Private Guest'),
        ),
        findsOneWidget,
      );

      app.auth.updateMembership(
        FakeBackend.demoStaffUid,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [],
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('staff_walkin_receipt')), findsNothing);
      expect(find.textContaining('Private Guest'), findsNothing);
    },
  );

  for (final language in ['en', 'ar']) {
    testWidgets(
      'closing the sheet mid-request with a lost reply does not reuse requestId and asks to check live state ($language)',
      (tester) async {
        final app = await pumpDesk(tester, language: language);
        final m = app.messages;
        final f = app.format;

        final gate = Completer<void>();
        app.repo.pendingGates.add(gate);
        app.repo.lostAfterCommit.add(
          const ApiFailure(errorCode: 'service_unavailable'),
        );

        // Submit first walk-in with empty label, then close sheet while in flight.
        await tapKey(tester, const Key('staff_action_walkin'));
        await tapKey(tester, const Key('staff_walkin_submit'));
        await tapKey(tester, const Key('staff_sheet_cancel'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);

        // Late lost-reply failure completes after the sheet closed.
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text(m.deskUnconfirmedOtherAction), findsOneWidget);
        expect(find.text(m.walkInUnconfirmedMessage), findsNothing);
        expect(
          find.byKey(const Key('desk_check_state_action')),
          findsOneWidget,
        );

        // Next walk-in (also empty label) must use a fresh requestId and get A-002.
        await tapKey(tester, const Key('staff_action_walkin'));
        await tapKey(tester, const Key('staff_walkin_submit'));
        expect(app.repo.walkInRequestIds, hasLength(2));
        expect(
          app.repo.walkInRequestIds[1],
          isNot(app.repo.walkInRequestIds[0]),
        );
        final receipt = find.byKey(const Key('staff_walkin_receipt'));
        expect(receipt, findsOneWidget);
        expect(
          find.descendant(
            of: receipt,
            matching: find.text(f.identifier('A-002')),
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'late walk-in success arriving while a second sheet is open shows on the desk after closing',
    (tester) async {
      final app = await pumpDesk(tester);
      final m = app.messages;
      final f = app.format;

      final gate = Completer<void>();
      app.repo.pendingGates.add(gate);

      await tapKey(tester, const Key('staff_action_walkin'));
      await tapKey(tester, const Key('staff_walkin_submit'));
      await tapKey(tester, const Key('staff_sheet_cancel'));

      // Open a second sheet before the first request completes.
      await tapKey(tester, const Key('staff_action_walkin'));
      gate.complete();
      await tester.pumpAndSettle();

      await tapKey(tester, const Key('staff_sheet_cancel'));
      expect(
        find.text(m.staffWalkInAdded(f.identifier('A-001'))),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'late walk-in failure arriving while a second sheet is open stays visible after the second sheet succeeds',
    (tester) async {
      final app = await pumpDesk(tester);
      final m = app.messages;

      final gate = Completer<void>();
      app.repo.pendingGates.add(gate);
      app.repo.lostAfterCommit.add(
        const ApiFailure(errorCode: 'service_unavailable'),
      );

      await tapKey(tester, const Key('staff_action_walkin'));
      await tapKey(tester, const Key('staff_walkin_submit'));
      await tapKey(tester, const Key('staff_sheet_cancel'));

      // Open a second sheet before the first request fails.
      await tapKey(tester, const Key('staff_action_walkin'));
      gate.complete();
      await tester.pumpAndSettle();

      // Second visitor succeeds inside its own sheet; dismissing reveals the
      // unseen late failure from the first request.
      await tapKey(tester, const Key('staff_walkin_submit'));
      expect(find.byKey(const Key('staff_walkin_receipt')), findsOneWidget);
      await tapKey(tester, const Key('staff_walkin_done'));
      expect(find.text(m.deskUnconfirmedOtherAction), findsOneWidget);
      expect(find.text(m.walkInUnconfirmedMessage), findsNothing);
      expect(find.byKey(const Key('desk_check_state_action')), findsOneWidget);
    },
  );

  testWidgets(
    'failed queue status read shows an error and retry that restores desk actions',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(base));
      backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      final auth = staffAuth();
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final flakyRepo = _ControllableQueueOpsRepository(
        FakeQueueOpsRepository(
          backend: backend,
          caller: CallerIdentity(
            uid: FakeBackend.demoStaffUid,
            role: CallerRole.serviceProvider,
            displayName: 'Nour Hassan',
            emailVerified: true,
            lastAuthAt: base,
          ),
        ),
      )..failProjectionTimes = 1;

      await pumpDawrApp(
        tester,
        locales: const [Locale('en')],
        clock: FixedClock(base),
        backend: backend,
        authRepository: auth,
        connectivity: connectivity,
        queueOpsRepositoryFor: (_) => flakyRepo,
      );
      final m = lookupAppLocalizations(const Locale('en'));

      expect(find.byKey(const Key('desk_projection_error')), findsOneWidget);
      expect(find.text(m.adminQueueStatusUnavailable), findsOneWidget);
      expect(isEnabled(tester, const Key('staff_primary_action')), isFalse);
      expect(isEnabled(tester, const Key('staff_action_walkin')), isFalse);

      await tapKey(tester, const Key('desk_projection_retry'));
      expect(find.byKey(const Key('desk_projection_error')), findsNothing);
      expect(isEnabled(tester, const Key('staff_primary_action')), isTrue);
      expect(isEnabled(tester, const Key('staff_action_walkin')), isTrue);
      expect(flakyRepo.projectionWatchCount, greaterThanOrEqualTo(2));
    },
  );

  testWidgets(
    'completing a ticket does not free a session cap place; raising the cap re-enables issuing',
    (tester) async {
      final app = await pumpDesk(
        tester,
        seed: (backend) {
          backend.updateQueueConfig(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            capacityCap: const FieldPatch.set(10),
          );
          for (var i = 0; i < 10; i++) {
            backend.joinQueue('c$i', 'Guest $i', FakeBackend.primaryCode);
          }
        },
      );
      final m = app.messages;
      final f = app.format;

      // Call Next -> Start Serving -> Complete one Ticket.
      await tapKey(tester, const Key('staff_primary_action'));
      await tapKey(tester, const Key('staff_primary_action'));
      await tapKey(tester, const Key('staff_primary_action'));

      // Reopen walk-in sheet: still full at 10 of 10 places.
      await tapKey(tester, const Key('staff_action_walkin'));
      expect(
        find.text(m.walkInBlockedFull(f.count(10), f.count(10))),
        findsOneWidget,
      );
      expect(
        m.walkInBlockedFull(f.count(10), f.count(10)),
        isNot(contains('finishes')),
      );
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);

      // Admin raises cap -> issuing becomes enabled again.
      app.backend.updateQueueConfig(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        capacityCap: const FieldPatch.set(12),
      );
      await tester.pumpAndSettle();
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);
    },
  );

  testWidgets(
    'failed status read while the walk-in sheet is open shows status error and retry, not offline',
    (tester) async {
      final app = await pumpDesk(tester);
      addTearDown(app.repo.projectionErrorController.close);
      final m = app.messages;

      await tapKey(tester, const Key('staff_action_walkin'));
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);

      // Non-transient read error while connectivity stays online.
      app.repo.projectionErrorController.add(
        const ApiFailure(errorCode: 'internal_error'),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('staff_walkin_offline_note')), findsNothing);
      expect(
        find.byKey(const Key('staff_walkin_projection_error')),
        findsOneWidget,
      );
      expect(find.text(m.adminQueueStatusUnavailable), findsWidgets);
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isFalse);

      await tapKey(tester, const Key('staff_walkin_projection_retry'));
      expect(
        find.byKey(const Key('staff_walkin_projection_error')),
        findsNothing,
      );
      expect(isEnabled(tester, const Key('staff_walkin_submit')), isTrue);
    },
  );
}
