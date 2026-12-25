import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/join_harness.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';

const queueId = FakeBackend.primaryQueueId;

void main() {
  testWidgets('R-08 Enter code leads to a preview and then the Live Ticket', (
    tester,
  ) async {
    final app = await pumpJoin(tester);
    expect(codeField, findsNothing);
    await previewCode(tester, ' k7m4p9 ');
    expect(app.repository.lookups, ['K7M4P9']);
    for (final text in [
      'Engineering Student Affairs Office',
      'Certificates Window',
      'Open',
      'No one waiting',
      'No one at the desk',
      'Next up if you join',
      'Wait for your call before going to the desk.',
      'This is a preview. You don’t have a ticket yet.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('A-001'), findsNothing);
    expect(app.repository.joins, isEmpty);

    await tapText(tester, 'Join queue');
    expect(app.repository.joins, ['K7M4P9']);
    expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
    expect(find.text('A-001'), findsOneWidget);
    // Back goes Home, never to the preview of a Queue already joined.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    expect(find.text('A-001'), findsOneWidget);
    expect(find.text('Join queue'), findsNothing);
  });

  testWidgets('A disallowed character is named as soon as it is typed', (
    tester,
  ) async {
    final app = await pumpJoin(tester);
    String named(String character) =>
        '\u2066$character\u2069 is never used in queue codes. Codes don’t '
        'contain 0, O, 1, I or L.';
    const six = 'Enter the six letters or digits of your queue code.';
    for (final (typed, character) in [
      ('0', '0'),
      ('ko', 'O'),
      ('k71', '1'),
      ('i', 'I'),
      ('abl', 'L'),
    ]) {
      await typeCode(tester, typed);
      expect(find.text(named(character)), findsOneWidget, reason: typed);
    }
    // Too short is only worth saying once the Customer has asked to go on.
    await typeCode(tester, 'k7m');
    expect(find.text(six), findsNothing);
    await tapText(tester, 'Preview queue');
    expect(find.text(six), findsOneWidget);
    expect(tester.widget<TextField>(codeField).controller!.text, 'K7M');
    await typeCode(tester, 'k7m4');
    expect(find.text(six), findsNothing);
    expect(app.repository.lookups, isEmpty);
  });

  testWidgets('Code entry accepts a paste and either case in place', (
    tester,
  ) async {
    await pumpJoin(tester);
    await typeCode(tester, 'K7P9');
    final controller = tester.widget<TextField>(codeField).controller!;
    // Typing in the middle must not send the cursor to the end.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'K7m4P9',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    expect(controller.text, 'K7M4P9');
    expect(controller.selection, const TextSelection.collapsed(offset: 4));

    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': ' n8r5t2 '} : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.byTooltip('Paste'));
    await tester.pumpAndSettle();
    expect(controller.text, 'N8R5T2');
    expect(
      tester.widget<TextField>(codeField).textDirection,
      TextDirection.ltr,
    );
  });

  testWidgets('An unknown code keeps what was typed for another try', (
    tester,
  ) async {
    final app = await pumpJoin(tester);
    await previewCode(tester, 'AAAAAA');
    expect(
      find.text(
        'This queue code is invalid or no longer active. Please check the '
        'code at the service desk.',
      ),
      findsOneWidget,
    );
    expect(find.text('Join queue'), findsNothing);
    await tapText(tester, 'Edit the code');
    expect(tester.widget<TextField>(codeField).controller!.text, 'AAAAAA');

    await previewCode(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(codeField).controller!.text, 'K7M4P9');
    expect(app.repository.joins, isEmpty);
  });

  testWidgets('A desk QR URL opens its preview and joins', (tester) async {
    const url = 'https://dawr-prod.web.app/q/K7M4P9';
    final app = await pumpJoin(tester, preview: url);
    expect(app.repository.lookups, [url]);
    expect(find.text('Certificates Window'), findsOneWidget);
    await tapText(tester, 'Join queue');
    expect(app.repository.joins, [url]);
    expect(find.text('A-001'), findsOneWidget);
  });

  testWidgets('Only Customers can reach the join routes', (tester) async {
    await pumpDawrApp(
      tester,
      initialLocation: AppRoutes.customerJoinPreview('K7M4P9'),
    );
    expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
  });

  group('R-08 a preview that cannot be joined', () {
    for (final (name, code, arrange, message) in [
      (
        'Paused',
        FakeBackend.primaryCode,
        (FakeBackend backend) =>
            backend.setQueueStatus(queueId, QueueStatus.paused),
        paused,
      ),
      (
        'Draining',
        FakeBackend.primaryCode,
        (FakeBackend backend) {
          backend.joinQueue('guest', 'Guest', FakeBackend.primaryCode);
          backend.setQueueStatus(queueId, QueueStatus.draining);
        },
        '$closed\nExisting visits are still being served.',
      ),
      (
        'Closed',
        FakeBackend.primaryCode,
        (FakeBackend backend) =>
            backend.setQueueStatus(queueId, QueueStatus.closed),
        closed,
      ),
      ('full', FakeBackend.arabicOnlyCode, fill, full),
    ]) {
      testWidgets(name, (tester) async {
        final app = await pumpJoin(
          tester,
          arrange: (backend, _) => arrange(backend),
        );
        await previewCode(tester, code);
        expect(find.text(message), findsOneWidget);
        expect(find.text('Join queue'), findsNothing);
        // Nothing was confirmed, so nothing changed under the Customer.
        expect(find.textContaining('No ticket was issued'), findsNothing);
        expect(
          find.text(
            name == 'Paused'
                ? 'Paused — wait time on hold'
                : 'No one at the desk',
          ),
          findsOneWidget,
        );
        await tapText(tester, 'Recheck availability');
        expect(app.repository.lookups, [code, code]);
        expect(app.repository.joins, isEmpty);
      });
    }

    testWidgets('Recheck availability finds a reopened Queue', (tester) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) =>
            backend.setQueueStatus(queueId, QueueStatus.paused),
      );
      await previewCode(tester);
      app.backend.setQueueStatus(queueId, QueueStatus.open);
      await tapText(tester, 'Recheck availability');
      expect(isEnabled(tester, 'Join queue'), isTrue);
    });

    testWidgets('an existing Ticket opens from the preview', (tester) async {
      await pumpJoin(tester, arrange: (backend, _) => joinBehind(backend, 2));
      await previewCode(tester);
      expect(
        find.text('You already have a ticket in this queue. Open your ticket.'),
        findsOneWidget,
      );
      expect(find.text('A-003'), findsOneWidget);
      expect(find.text('Join queue'), findsNothing);
      await tapText(tester, 'Open your ticket');
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
      expect(find.text('A-003'), findsOneWidget);
    });
  });

  group('R-08 a change between the preview and the join', () {
    Future<void> refuseAfterPreview(
      WidgetTester tester,
      JoinApp app, {
      required String message,
      String code = FakeBackend.primaryCode,
      void Function()? change,
    }) async {
      await previewCode(tester, code);
      change?.call();
      await tapText(tester, 'Join queue');
      expect(
        find.text(
          'Availability changed while confirming. No ticket was issued.\n'
          '$message',
        ),
        findsOneWidget,
      );
      // What the old preview counted would now mislead.
      expect(find.textContaining('at the desk'), findsNothing);
      expect(find.textContaining('waiting'), findsNothing);
      expect(find.textContaining('if you join'), findsNothing);
      expect(find.text('Join queue'), findsNothing);
      expect(app.repository.joins, [code]);
    }

    testWidgets('paused', (tester) async {
      final app = await pumpJoin(tester);
      await refuseAfterPreview(
        tester,
        app,
        message: paused,
        change: () => app.backend.setQueueStatus(queueId, QueueStatus.paused),
      );
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('Open'), findsNothing);
    });

    testWidgets('draining', (tester) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) =>
            backend.joinQueue('guest', 'Guest', FakeBackend.primaryCode),
      );
      await refuseAfterPreview(
        tester,
        app,
        message: '$closed\nExisting visits are still being served.',
        change: () => app.backend.setQueueStatus(queueId, QueueStatus.draining),
      );
      expect(find.text('Draining'), findsOneWidget);
    });

    testWidgets('closed', (tester) async {
      final app = await pumpJoin(tester);
      await refuseAfterPreview(
        tester,
        app,
        message: closed,
        change: () => app.backend.setQueueStatus(queueId, QueueStatus.closed),
      );
      expect(find.text('Closed'), findsOneWidget);
    });

    testWidgets('Draining reads as Closed when the Queue cannot be read', (
      tester,
    ) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) =>
            backend.joinQueue('guest', 'Guest', FakeBackend.primaryCode),
      );
      app.repository.queueReadFailure = StateError('unreadable');
      await refuseAfterPreview(
        tester,
        app,
        message: closed,
        change: () => app.backend.setQueueStatus(queueId, QueueStatus.draining),
      );
      expect(find.text('Closed'), findsOneWidget);
    });

    testWidgets('full', (tester) async {
      final app = await pumpJoin(tester);
      await refuseAfterPreview(
        tester,
        app,
        code: FakeBackend.arabicOnlyCode,
        message: full,
        change: () => fill(app.backend),
      );
    });

    testWidgets('a revoked code', (tester) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      app.repository.rejections.add(
        const ApiFailure(errorCode: 'queue_code_invalid'),
      );
      await tapText(tester, 'Join queue');
      expect(find.textContaining('invalid or no longer'), findsOneWidget);
      expect(find.text('No ticket was issued.'), findsOneWidget);
      await tapText(tester, 'Edit the code');
      expect(tester.widget<TextField>(codeField).controller!.text, 'K7M4P9');
    });

    testWidgets('joined elsewhere opens that Ticket', (tester) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      app.backend.joinQueue(demoCustomer, 'Nour', FakeBackend.primaryCode);
      await tapText(tester, 'Join queue');
      expect(
        find.text('You already have a ticket in this queue. Open your ticket.'),
        findsOneWidget,
      );
      expect(find.text('A-001'), findsOneWidget);
      await tapText(tester, 'Open your ticket');
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
    });

    testWidgets('a reply that does not name the Ticket links Home', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      app.repository.rejections.add(
        const ApiFailure(errorCode: 'already_in_queue'),
      );
      await tapText(tester, 'Join queue');
      expect(find.text('Open your ticket'), findsNothing);
      await tapText(tester, 'View active tickets');
      expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    });

    testWidgets('the three-Ticket limit is left to the server', (tester) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) => holdThree(backend),
      );
      await tester.pumpAndSettle();
      // Home says so instead of offering to join.
      expect(find.text(homeLimit), findsOneWidget);
      expect(find.text('Enter code'), findsNothing);

      appContainer(tester)
          .read(appRouterProvider)
          .go(AppRoutes.customerJoinPreview(FakeBackend.englishOnlyCode));
      await tester.pumpAndSettle();
      await tapText(tester, 'Join queue');
      expect(
        find.text(
          'You can hold up to 3 active tickets at a time. Leave another queue '
          'to join this one.',
        ),
        findsOneWidget,
      );
      expect(app.repository.joins, hasLength(1));
      await tapText(tester, 'View active tickets');
      expect(find.text(homeLimit), findsOneWidget);
    });

    testWidgets('conflict_retry leaves the retry to the Customer', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      app.repository.rejections.add(
        const ApiFailure(errorCode: 'conflict_retry'),
      );
      await tapText(tester, 'Join queue');
      expect(
        find.text(
          'Someone else made a change at the same time. Try again in a moment.',
        ),
        findsOneWidget,
      );
      expect(app.repository.joins, hasLength(1));
      await tapText(tester, 'Join queue');
      expect(find.text('A-001'), findsOneWidget);
      expect(app.repository.joins, hasLength(2));
    });

    testWidgets('a session that ended asks to sign in', (tester) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      app.repository.rejections.add(
        const ApiFailure(errorCode: 'unauthenticated'),
      );
      await tapText(tester, 'Join queue');
      expect(find.byType(SessionExpiredState), findsOneWidget);
    });
  });

  group('R-08 rejoin cooldown', () {
    testWidgets('counts down and never joins by itself', (tester) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) => backend.cancelTicket(
          demoCustomer,
          backend
              .joinQueue(demoCustomer, 'Nour', FakeBackend.primaryCode)
              .ticketId,
        ),
      );
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      expect(find.text('Rejoin cooldown'), findsOneWidget);
      expect(
        find.text(
          'You recently left this queue. You can rejoin in '
          '\u206605:00\u2069.',
        ),
        findsOneWidget,
      );
      expect(find.text('05:00'), findsOneWidget);
      expect(find.text('Join queue'), findsNothing);

      await passTime(tester, app.clock, const Duration(seconds: 1));
      expect(find.text('04:59'), findsOneWidget);
      await passTime(tester, app.clock, const Duration(minutes: 5));
      expect(find.text('You can check again'), findsOneWidget);
      expect(app.repository.joins, hasLength(1));
      expect(app.repository.lookups, hasLength(1));

      await tapText(tester, 'Recheck availability');
      expect(isEnabled(tester, 'Join queue'), isTrue);
      expect(app.repository.joins, hasLength(1));
    });
  });

  group('rate limits', () {
    testWidgets('hold lookup back, on either screen, until zero', (
      tester,
    ) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) =>
            exhaust(() => backend.lookupQueue(demoCustomer, 'AAAAAA'), 10),
      );
      await previewCode(tester);
      expect(find.text('Too many attempts'), findsOneWidget);
      expect(find.text('Try again in \u206601:00\u2069.'), findsOneWidget);
      expect(isEnabled(tester, 'Try again'), isFalse);

      // Leaving the screen does not unlock it.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(isEnabled(tester, 'Preview queue'), isFalse);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await typeCode(tester, 'K7M4P9');
      expect(isEnabled(tester, 'Preview queue'), isFalse);
      await passTime(tester, app.clock, const Duration(seconds: 30));
      expect(find.text('Try again in \u206600:30\u2069.'), findsOneWidget);
      await passTime(tester, app.clock, const Duration(seconds: 30));
      expect(isEnabled(tester, 'Preview queue'), isTrue);
      expect(app.repository.lookups, hasLength(1));
    });

    testWidgets('a limited lookup retries only when tapped', (tester) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) =>
            exhaust(() => backend.lookupQueue(demoCustomer, 'AAAAAA'), 10),
      );
      await previewCode(tester);
      await passTime(tester, app.clock, const Duration(minutes: 1));
      expect(find.text('You can try again now.'), findsOneWidget);
      expect(app.repository.lookups, hasLength(1));
      await tapText(tester, 'Try again');
      expect(isEnabled(tester, 'Join queue'), isTrue);
    });

    testWidgets('hold join back until zero, without joining', (tester) async {
      final app = await pumpJoin(
        tester,
        arrange: (backend, _) =>
            exhaust(() => backend.joinQueue(demoCustomer, 'Nour', 'AAAAAA'), 5),
      );
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      expect(find.text('Too many attempts'), findsOneWidget);
      expect(find.text('Try again in \u206601:00\u2069.'), findsOneWidget);
      expect(isEnabled(tester, 'Join queue'), isFalse);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapText(tester, 'Preview queue');
      expect(isEnabled(tester, 'Join queue'), isFalse);
      await passTime(tester, app.clock, const Duration(minutes: 1));
      expect(find.text('Too many attempts'), findsNothing);
      expect(isEnabled(tester, 'Join queue'), isTrue);
      expect(app.repository.joins, hasLength(1));
    });
  });

  group('an unconfirmed join', () {
    for (final (name, failure) in <(String, Object)>[
      (
        'service_unavailable',
        const ApiFailure(errorCode: 'service_unavailable'),
      ),
      ('internal_error', const ApiFailure(errorCode: 'internal_error')),
      ('a lost connection', TimeoutException('reply lost')),
    ]) {
      testWidgets('after $name that had joined shows the Ticket', (
        tester,
      ) async {
        final app = await pumpJoin(tester);
        app.repository.lostResponses.add(failure);
        await previewCode(tester);
        await tapText(tester, 'Join queue');
        expect(find.text('We couldn’t confirm your ticket'), findsOneWidget);
        expect(find.text('Join queue'), findsNothing);
        expect(find.text('A-001'), findsNothing);
        // Checking comes before anything else.
        expect(
          tester.getTopLeft(find.text('View active tickets')).dy,
          lessThan(tester.getTopLeft(find.text('Recheck availability')).dy),
        );
        await tester.pump(const Duration(minutes: 1));
        expect(app.repository.joins, hasLength(1));

        await tapText(tester, 'Recheck availability');
        expect(find.text('A-001'), findsOneWidget);
        expect(find.text('Open your ticket'), findsOneWidget);
        expect(app.repository.joins, hasLength(1));

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('A-001'), findsOneWidget);
      });
    }

    testWidgets('that did not join can be checked and sent again', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      app.repository.rejections.add(StateError('dropped'));
      await previewCode(tester);
      await tapText(tester, 'Join queue');
      await tapText(tester, 'View active tickets');
      expect(find.text('No active tickets'), findsOneWidget);
      expect(app.repository.joins, hasLength(1));

      await previewCode(tester);
      await tapText(tester, 'Join queue');
      expect(find.text('A-001'), findsOneWidget);
    });
  });

  group('a pending join', () {
    testWidgets('locks Join and shows no Ticket until confirmed', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      final reply = Completer<void>();
      app.repository.commandGate = reply.future;
      await tester.tap(find.text('Join queue'));
      await tester.pump();
      expect(isEnabled(tester, 'Joining…'), isFalse);
      await tester.tap(find.text('Joining…'), warnIfMissed: false);
      await tester.pump();
      expect(find.byKey(const Key('live_ticket_screen')), findsNothing);
      expect(find.text('A-001'), findsNothing);
      expect(app.repository.joins, hasLength(1));

      reply.complete();
      await tester.pumpAndSettle();
      expect(find.text('A-001'), findsOneWidget);
    });

    testWidgets('left behind does not pull the Customer back', (tester) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      final reply = Completer<void>();
      app.repository.commandGate = reply.future;
      await tester.tap(find.text('Join queue'));
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      reply.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('join_code_screen')), findsOneWidget);
      expect(find.byKey(const Key('live_ticket_screen')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stays locked for a Customer who leaves and returns', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      final reply = Completer<void>();
      app.repository.commandGate = reply.future;
      await tester.tap(find.text('Join queue'));
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapText(tester, 'Preview queue');
      expect(isEnabled(tester, 'Joining…'), isFalse);

      reply.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
      expect(find.text('A-001'), findsOneWidget);
      expect(app.repository.joins, hasLength(1));
    });

    testWidgets('is not sent again after a disconnect', (tester) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      final reply = Completer<void>();
      app.repository.commandGate = reply.future;
      await tester.tap(find.text('Join queue'));
      app.connectivity.online = false;
      await tester.pump();
      app.connectivity.online = true;
      await tester.pump();
      reply.complete();
      await tester.pumpAndSettle();
      expect(app.repository.joins, hasLength(1));
      expect(find.text('A-001'), findsOneWidget);
    });
  });

  group('offline', () {
    testWidgets('before the lookup sends nothing, then waits for a tap', (
      tester,
    ) async {
      final app = await pumpJoin(tester);
      app.connectivity.online = false;
      await tester.pumpAndSettle();
      appContainer(tester)
          .read(appRouterProvider)
          .go(AppRoutes.customerJoinPreview('K7M4P9'));
      await tester.pumpAndSettle();
      expect(find.text('Can’t check availability'), findsOneWidget);
      await tapText(tester, 'Check connection');

      app.connectivity.online = true;
      await tester.pumpAndSettle();
      expect(app.repository.lookups, isEmpty);
      await tapText(tester, 'Check availability');
      expect(app.repository.lookups, ['K7M4P9']);
      expect(isEnabled(tester, 'Join queue'), isTrue);
    });

    testWidgets('disables code entry with its reason', (tester) async {
      final app = await pumpJoin(tester);
      await typeCode(tester, 'K7M4P9');
      app.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(isEnabled(tester, 'Preview queue'), isFalse);
      expect(
        find.text('You’re offline. Connect to preview a queue.'),
        findsOneWidget,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      app.connectivity.online = true;
      await tester.pumpAndSettle();
      expect(app.repository.lookups, isEmpty);
      expect(tester.widget<TextField>(codeField).controller!.text, 'K7M4P9');
    });

    testWidgets('disables Join and replays no tap', (tester) async {
      final app = await pumpJoin(tester);
      await previewCode(tester);
      app.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(isEnabled(tester, 'Join queue'), isFalse);
      expect(find.text('You’re offline. Connect to join.'), findsOneWidget);
      await tester.tap(find.text('Join queue'), warnIfMissed: false);
      app.connectivity.online = true;
      await tester.pumpAndSettle();
      expect(app.repository.joins, isEmpty);
      expect(isEnabled(tester, 'Join queue'), isTrue);
    });
  });

  testWidgets('the lookup is shown and announced while it runs', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = await pumpJoin(tester);
    final reply = Completer<void>();
    app.repository.lookupGate = reply.future;
    await previewCode(tester);
    expect(find.text('Checking queue and estimate…'), findsOneWidget);
    expect(liveLabels(), ['Checking queue and estimate…']);
    expect(find.text('Join queue'), findsNothing);
    reply.complete();
    await tester.pumpAndSettle();
    expect(find.text('Checking queue and estimate…'), findsNothing);
    expect(find.text('Join queue'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a failed lookup can be retried', (tester) async {
    final app = await pumpJoin(tester);
    app.repository.lookupFailures.add(
      const ApiFailure(errorCode: 'service_unavailable'),
    );
    await previewCode(tester);
    expect(find.text('Can’t load queue'), findsOneWidget);
    await tapText(tester, 'Try again');
    expect(isEnabled(tester, 'Join queue'), isTrue);
    expect(app.repository.lookups, hasLength(2));
  });

  testWidgets('R-16 the preview and the new Ticket show one estimate', (
    tester,
  ) async {
    await pumpJoin(
      tester,
      arrange: (backend, clock) {
        // Three visits averaging 163 1/3 seconds: 2.72 minutes each.
        const service = 'que_service';
        for (final seconds in [100, 200, 190]) {
          backend.joinQueue('served', 'Guest', FakeBackend.englishOnlyCode);
          backend.callNext(service);
          backend.startServing(service);
          clock.time = clock.time.add(Duration(seconds: seconds));
          backend.complete(service);
        }
        for (var guest = 0; guest < 4; guest++) {
          backend.joinQueue('g$guest', 'Guest', FakeBackend.englishOnlyCode);
        }
      },
    );
    await previewCode(tester, FakeBackend.englishOnlyCode);
    expect(find.text('4 people waiting'), findsOneWidget);
    expect(find.text('About 11 minutes if you join'), findsOneWidget);
    await tapText(tester, 'Join queue');
    expect(find.text('About 11 minutes'), findsOneWidget);
  });
  testWidgets('a confirmed Ticket stays while the active list lags', (
    tester,
  ) async {
    final (:backend, :repository) = customerFakes();
    // The same Ticket the app is about to be issued, to read its Queue from.
    final twin = customerFakes();
    final expected = twin.backend.joinQueue(
      demoCustomer,
      'Nour',
      FakeBackend.primaryCode,
    );
    final lagging = SnapshotRepository(
      repository,
      tickets: const LiveSnapshot.server([]),
      projection: LiveSnapshot.server(projectionFor(expected)),
    );
    addTearDown(lagging.close);
    await pumpRepository(tester, lagging);
    await previewCode(tester);
    await tapText(tester, 'Join queue');
    expect(find.text('A-001'), findsOneWidget);
    expect(find.text('Ticket no longer available'), findsNothing);

    // Once the list has named it, the list is believed again.
    final ticket = backend
        .lookupQueue(demoCustomer, FakeBackend.primaryCode)
        .existingTicketId!;
    expect(ticket, expected.ticketId);
    lagging.tickets.set(LiveSnapshot.server([expected]));
    await tester.pumpAndSettle();
    expect(find.text('A-001'), findsOneWidget);
    lagging.tickets.set(const LiveSnapshot.server([]));
    await tester.pumpAndSettle();
    expect(find.text('A-001'), findsNothing);
  });

  /// How far below its place the pass is drawn.
  double lift(WidgetTester tester) {
    final reveal = find.byType(PassReveal);
    final pass = find.descendant(
      of: reveal,
      matching: find.byType(PassSurface),
    );
    return tester.getTopLeft(pass).dy - tester.getTopLeft(reveal).dy;
  }

  Future<void> pumpToPass(WidgetTester tester) async {
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump();
      if (find.byType(PassReveal).evaluate().isNotEmpty) return;
    }
    fail('No pass appeared');
  }

  testWidgets('DESIGN M3 the pass of a confirmed join lifts once', (
    tester,
  ) async {
    final app = await pumpJoin(tester, reduceMotion: false);
    await previewCode(tester);
    await tester.tap(find.text('Join queue'));
    await pumpToPass(tester);
    expect(lift(tester), greaterThan(10));
    await tester.pumpAndSettle();
    expect(lift(tester), moreOrLessEquals(0));

    // Neither a change of the Queue nor reopening it lifts it again.
    joinBehind(app.backend, 0, uid: 'later');
    await tester.pump();
    expect(lift(tester), moreOrLessEquals(0));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-001'));
    await pumpToPass(tester);
    expect(lift(tester), moreOrLessEquals(0));
  });

  testWidgets('a join left behind does not lift its pass later', (
    tester,
  ) async {
    final app = await pumpJoin(tester, reduceMotion: false);
    await previewCode(tester);
    final reply = Completer<void>();
    app.repository.commandGate = reply.future;
    await tester.tap(find.text('Join queue'));
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    reply.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-001'));
    await pumpToPass(tester);
    expect(lift(tester), moreOrLessEquals(0));
  });

  testWidgets('opening a Ticket already held does not lift it', (tester) async {
    await pumpJoin(
      tester,
      arrange: (backend, _) => joinBehind(backend, 0),
      reduceMotion: false,
    );
    await previewCode(tester);
    await tester.tap(find.text('Open your ticket'));
    await pumpToPass(tester);
    expect(lift(tester), moreOrLessEquals(0));
  });

  testWidgets('reduced motion shows the new pass in place', (tester) async {
    await pumpJoin(tester);
    await previewCode(tester);
    await tester.tap(find.text('Join queue'));
    await pumpToPass(tester);
    expect(lift(tester), 0);
  });

  testWidgets('one announcement for each change of status', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await pumpJoin(tester);
    await previewCode(tester);
    expect(liveLabels(), ['This is a preview. You don’t have a ticket yet.']);

    final reply = Completer<void>();
    app.repository.commandGate = reply.future;
    await tester.tap(find.text('Join queue'));
    await tester.pump();
    expect(liveLabels(), ['Joining…']);
    app.repository.rejections.add(
      const ApiFailure(errorCode: 'conflict_retry'),
    );
    reply.complete();
    await tester.pumpAndSettle();
    expect(liveLabels(), [
      'Someone else made a change at the same time. Try again in a moment.',
    ]);
    app.repository.commandGate = null;

    app.backend.setQueueStatus(queueId, QueueStatus.paused);
    await tapText(tester, 'Join queue');
    expect(liveLabels(), [
      'Availability changed while confirming. No ticket was issued.\n$paused',
    ]);
    semantics.dispose();
  });

  testWidgets('a countdown is announced once, not at every tick', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = await pumpJoin(
      tester,
      arrange: (backend, _) => backend.cancelTicket(
        demoCustomer,
        backend
            .joinQueue(demoCustomer, 'Nour', FakeBackend.primaryCode)
            .ticketId,
      ),
    );
    await previewCode(tester);
    await tapText(tester, 'Join queue');
    expect(liveLabels(), ['Rejoin cooldown']);
    await passTime(tester, app.clock, const Duration(seconds: 1));
    expect(liveLabels(), ['Rejoin cooldown']);
    semantics.dispose();
  });

  testWidgets('Home offers Scan QR and Enter code beneath the cards too', (
    tester,
  ) async {
    final app = await pumpJoin(
      tester,
      arrange: (backend, _) => joinBehind(backend, 0),
    );
    expect(find.widgetWithText(DawrSecondaryButton, 'Scan QR'), findsOne);
    expect(find.widgetWithText(DawrSecondaryButton, 'Enter code'), findsOne);
    app.connectivity.online = false;
    await tester.pumpAndSettle();
    expect(isEnabled(tester, 'Scan QR'), isTrue);
    expect(isEnabled(tester, 'Enter code'), isTrue);
  });
}

const paused =
    'This queue is temporarily paused and not accepting new tickets.';
const closed = 'This queue is currently closed.';
const full = 'This queue has reached its capacity limit for this session.';
const homeLimit =
    'You have 3 active tickets, the most you can hold. Leave or finish one to '
    'join another queue.';

/// Takes all ten places of the clinic Queue.
void fill(FakeBackend backend) {
  for (var guest = 0; guest < 10; guest++) {
    backend.joinQueue('guest_$guest', 'Guest', FakeBackend.arabicOnlyCode);
  }
}

/// Gives the demo Customer all the Tickets one may hold.
void holdThree(FakeBackend backend) {
  for (final code in [
    FakeBackend.primaryCode,
    FakeBackend.longNameCode,
    FakeBackend.arabicOnlyCode,
  ]) {
    backend.joinQueue(demoCustomer, 'Nour', code);
  }
}

/// Uses up a rate-limit window.
void exhaust(void Function() attempt, int times) {
  for (var i = 0; i < times; i++) {
    try {
      attempt();
    } on ApiFailure {
      // Only the attempt is wanted.
    }
  }
}
