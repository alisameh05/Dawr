import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('launches DawrApp and renders visible Dawr launch marker', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const DawrApp());

    expect(find.byKey(const Key('dawr_launch_marker')), findsOneWidget);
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
