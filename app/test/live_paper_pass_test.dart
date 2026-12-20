import 'dart:io';

import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/paper_pass.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      (PaperPassTypography.latinFont, 'assets/fonts/PlusJakartaSans.ttf'),
      (PaperPassTypography.arabicFont, 'assets/fonts/Alexandria.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(file));
      await loader.load();
    }
  });

  testWidgets('a paused queue replaces the time estimate', (tester) async {
    await _pumpPass(tester, queueStatus: QueueStatus.paused);

    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Paused — wait time on hold'), findsOneWidget);
    expect(find.text('About 9 minutes'), findsNothing);
    expect(find.text('Waiting'), findsOneWidget);
  });

  testWidgets('the call remains one live announcement across timer updates', (
    tester,
  ) async {
    await _pumpPass(tester, ticketStatus: TicketStatus.called);

    final call = find.bySemanticsLabel('It’s your turn. Go to the desk.');
    final timer = find.bySemanticsLabel('Time to reach the desk');
    final announcement = tester.getSemantics(call);
    expect(announcement.flagsCollection.isLiveRegion, isTrue);
    expect(tester.getSemantics(timer).flagsCollection.isLiveRegion, isFalse);
    expect(tester.getSemantics(timer).getSemanticsData().value, '01:30');

    await _pumpPass(
      tester,
      ticketStatus: TicketStatus.called,
      now: _now.add(const Duration(seconds: 1)),
    );
    expect(tester.getSemantics(call).id, announcement.id);
    expect(tester.getSemantics(timer).getSemanticsData().value, '01:29');
  });

  // Match the exact Windows and Linux reference strategy used by the app.
  final references = 'goldens/${Platform.operatingSystem}';
  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1, 2]) {
        final variant = '${brightness.name}_${language}_${scale}x';
        testWidgets('Waiting and Called Paper Pass at $variant', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 884);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);

          for (final ticketStatus in [
            TicketStatus.waiting,
            TicketStatus.called,
          ]) {
            await _pumpPass(
              tester,
              ticketStatus: ticketStatus,
              brightness: brightness,
              language: language,
              scale: scale.toDouble(),
            );
            expect(tester.takeException(), isNull);
            expect(find.text('REG-004'), findsOneWidget);
            final identifier = tester.widget<Text>(find.text('REG-004'));
            expect(identifier.textDirection, TextDirection.ltr);
            if (ticketStatus == TicketStatus.waiting) {
              expect(find.text(language == 'ar' ? '٣' : '3'), findsOneWidget);
              expect(
                find.text(
                  language == 'ar' ? 'حوالي ٩ دقائق' : 'About 9 minutes',
                ),
                findsOneWidget,
              );
            }
            await expectLater(
              find.byType(Scaffold),
              matchesGoldenFile(
                '$references/ticket_${ticketStatus.name}_$variant.png',
              ),
            );
            if (ticketStatus == TicketStatus.called && scale == 2) {
              final nextUp = find.text(
                language == 'ar' ? 'دورك قريب' : 'Next up',
              );
              await tester.ensureVisible(nextUp);
              expect(nextUp.hitTestable(), findsOneWidget);
            }
          }
        });
      }
    }
  }
}

final _now = DateTime.utc(2026, 12, 20, 10);

Future<void> _pumpPass(
  WidgetTester tester, {
  TicketStatus ticketStatus = TicketStatus.waiting,
  QueueStatus queueStatus = QueueStatus.open,
  Brightness brightness = Brightness.light,
  String language = 'en',
  double scale = 1,
  DateTime? now,
}) async {
  final ticket = Ticket(
    ticketId: 'ticket-4',
    queueId: 'queue-1',
    orgId: 'venue-1',
    sessionId: 'session-1',
    orgNameAr: 'عيادة النيل',
    orgNameEn: 'Nile Clinic',
    queueNameAr: 'شباك التسجيل',
    queueNameEn: 'Registration Desk',
    ticketNumber: 'REG-004',
    sequenceNumber: 4,
    isWalkIn: false,
    customerUid: 'customer-1',
    displayLabel: null,
    status: ticketStatus,
    joinedAt: _now.subtract(const Duration(minutes: 9)),
    calledAt: ticketStatus == TicketStatus.called
        ? _now.subtract(const Duration(seconds: 90))
        : null,
    graceExpiresAt: ticketStatus == TicketStatus.called
        ? _now.add(const Duration(seconds: 90))
        : null,
  );
  final projection = PublicQueueProjection(
    queueId: ticket.queueId,
    orgId: ticket.orgId,
    orgNameAr: ticket.orgNameAr,
    orgNameEn: ticket.orgNameEn,
    queueNameAr: ticket.queueNameAr,
    queueNameEn: ticket.queueNameEn,
    status: queueStatus,
    sessionId: ticket.sessionId,
    effectiveAvgServiceMinutes: 3,
    capacityCap: null,
    countedSessionTickets: 4,
    waitingTicketIds: ticketStatus == TicketStatus.waiting
        ? const ['ticket-1', 'ticket-2', 'ticket-3', 'ticket-4']
        : const [],
    nowServingNumber: ticketStatus == TicketStatus.called
        ? ticket.ticketNumber
        : null,
    activeTicketStatus: ticketStatus == TicketStatus.called
        ? ActiveTicketStatus.called
        : null,
    updatedAt: _now,
  );
  final locale = Locale(language);
  final theme = brightness == Brightness.dark
      ? PaperPassTheme.dark
      : PaperPassTheme.light;

  await tester.pumpWidget(
    MaterialApp(
      theme: PaperPassTypography.localize(theme, locale),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: PaperPass(
              ticket: ticket,
              projection: projection,
              now: now ?? _now,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
