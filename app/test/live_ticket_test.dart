import 'dart:async';

import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  for (final language in ['en', 'ar']) {
    testWidgets(
      'Loading and failed reads never look empty, retry preserves the code ($language)',
      (tester) async {
        final clock = FixedClock(DateTime.utc(2026));
        final backend = FakeBackend(clock: clock);
        addTearDown(backend.close);
        final repo = FakeCustomerTicketRepository(
          backend: backend,
          customerUid: 'c1',
          displayLabel: () => 'Nour',
        );
        final first = StreamController<LiveSnapshot<List<Ticket>>>();
        addTearDown(first.close);
        var attempts = 0;
        var entries = 0;
        await pumpDawrApp(tester, locales: [Locale(language)]);
        await pushDawrScreen(
          tester,
          ProviderScope(
            overrides: [
              customerTicketRepositoryProvider.overrideWithValue(repo),
              activeTicketsProvider(repo).overrideWith(
                (ref) => ++attempts == 1
                    ? first.stream
                    : repo.watchCustomerActiveTickets(),
              ),
            ],
            child: Scaffold(
              body: SafeArea(
                child: CustomerTickets(
                  onOpenTicket: (_) {},
                  onScanQr: () {},
                  onEnterCode: () => entries++,
                ),
              ),
            ),
          ),
        );
        final m = AppLocalizations.of(
          tester.element(find.byType(CustomerTickets)),
        )!;
        final enterCode = find.text(m.enterCodeAction);
        expect(find.text(m.ticketLoading), findsOneWidget);
        expect(enterCode, findsOneWidget);
        first.addError(const ApiFailure(errorCode: 'service_unavailable'));
        await tester.pumpAndSettle();
        expect(find.text(m.errorServiceUnavailable), findsOneWidget);
        expect(find.text(m.ticketEmpty), findsNothing);
        await tapVisible(tester, enterCode);
        expect(entries, 1);
        await tester.tap(find.text(m.ticketRetry));
        await tester.pumpAndSettle();
        expect(find.text(m.ticketEmpty), findsOneWidget);
        await tapVisible(tester, enterCode);
        expect(entries, 2);
      },
    );

    testWidgets('Customer validates and pastes a queue code in $language', (
      tester,
    ) async {
      final clock = FixedClock(DateTime.utc(2026));
      final auth = FakeAuthRepository(
        clock: clock,
        initialUser: AuthUser(uid: 'c1', lastAuthAt: clock.now()),
        initialProfile: UserAccount(
          uid: 'c1',
          role: AccountRole.customer,
          displayName: 'Nour',
          language: language,
          orgId: null,
          memberRole: null,
          assignedQueueIds: const [],
          hasFcmToken: false,
          createdAt: clock.now(),
          updatedAt: clock.now(),
        ),
      );
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        clock: clock,
        locales: [Locale(language)],
      );
      final home = tester.element(find.byType(CustomerTickets));
      final m = AppLocalizations.of(home)!;
      expect(find.text(m.ticketEmpty), findsOneWidget);
      final container = ProviderScope.containerOf(home, listen: false);
      final backend = container.read(fakeBackendProvider);
      const queue = FakeBackend.primaryQueueId;
      backend.joinQueue('earlier', 'Mona', FakeBackend.primaryCode);
      final enterCode = find.text(m.enterCodeAction);
      final preview = find.text(m.joinPreviewAction);
      final join = find.text(m.ticketJoin);
      await tapVisible(tester, enterCode);
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).textDirection, TextDirection.ltr);
      await tester.enterText(field, 'OO1234');
      await tester.pump();
      expect(
        tester.widget<TextField>(field).style?.fontFamily,
        'Plus Jakarta Sans',
      );
      final disallowed = find.text(m.joinCodeDisallowed('\u2066O\u2069'));
      expect(disallowed, findsOneWidget);
      await tapVisible(tester, preview);
      expect(find.byKey(const Key('join_preview_screen')), findsNothing);
      await tester.enterText(field, 'AAAAAA');
      await tapVisible(tester, preview);
      expect(find.text(m.errorQueueCodeInvalid), findsOneWidget);
      await tapVisible(tester, find.text(m.joinEditCode));
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': ' k7m4p9 '} : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.byTooltip(m.ticketPaste));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, 'K7M4P9');
      expect(disallowed, findsNothing);
      await tapVisible(tester, preview);
      await tapVisible(tester, join);
      expect(find.text('A-002'), findsOneWidget);
      expect(
        find.text(m.ticketPosition(language == 'ar' ? '٢' : '2')),
        findsOneWidget,
      );
      backend.setQueueStatus(queue, QueueStatus.paused);
      await tester.pumpAndSettle();
      expect(find.text(m.ticketEstimatePaused), findsOneWidget);
      backend.setQueueStatus(queue, QueueStatus.open);
      backend.callNext(queue);
      backend.startServing(queue);
      backend.complete(queue);
      await tester.pumpAndSettle();
      expect(find.text(m.ticketNextUp), findsOneWidget);
      backend.callNext(queue);
      await tester.pumpAndSettle();
      expect(find.text(m.ticketCallInstruction), findsOneWidget);
      expect(find.text('03:00'), findsOneWidget);
      clock.time = clock.time.add(const Duration(seconds: 90));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('01:30'), findsOneWidget);
      clock.time = clock.time.add(const Duration(seconds: 90));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(m.ticketStatusMissed), findsOneWidget);
      expect(find.text(m.ticketCallInstruction), findsNothing);

      // A later visit leaves the missed notice until the Customer dismisses it.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(m.ticketStatusMissed), findsOneWidget);
      await tapVisible(tester, enterCode);
      await tester.enterText(field, FakeBackend.primaryCode);
      await tapVisible(tester, preview);
      await tapVisible(tester, join);
      expect(find.text('A-003'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      backend.callNext(queue);
      backend.startServing(queue);
      backend.complete(queue);
      await tester.pumpAndSettle();
      expect(find.text(m.ticketStatusMissed), findsOneWidget);
      await scrollAndTap(
        tester,
        find.byTooltip(
          m.ticketDismiss(PaperPassFormat(language).identifier('A-002')),
        ),
      );
      expect(find.text(m.ticketStatusMissed), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
