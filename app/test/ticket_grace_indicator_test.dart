import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:dawr/core/presentation/ticket_grace_indicator.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'the large-text grace bar exposes its remaining time',
    semanticsEnabled: true,
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PaperPassTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2)),
              child: TicketGraceIndicator(
                remaining: Duration(seconds: 90),
                window: Duration(minutes: 3),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final labeledTime = find.bySemanticsLabel('Time to reach the desk');
      expect(
        tester.getSemantics(labeledTime).getSemanticsData().value,
        '01:30',
      );
      expect(
        tester
            .getSemantics(
              find.bySemanticsLabel('It’s your turn. Go to the desk.'),
            )
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      expect(find.text('01:30'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester.getCenter(find.text('01:30')).dx,
        closeTo(tester.getCenter(find.byType(LinearProgressIndicator)).dx, 0.5),
      );
    },
  );
}
