import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  testWidgets('launches DawrApp and lands on Welcome when signed out', (
    WidgetTester tester,
  ) async {
    await pumpDawrApp(tester);

    expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
    expect(find.text('DAWR'), findsOneWidget);
    expect(find.text('دور'), findsOneWidget);
    expect(find.text('Flutter Demo Home Page'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders Dawr launch surface cleanly in RTL with large text', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: LaunchScreen(),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('dawr_launch_marker')), findsOneWidget);
    expect(find.text('DAWR'), findsOneWidget);
    expect(find.text('دور'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
