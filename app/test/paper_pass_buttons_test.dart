import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  testWidgets('button targets and label styles follow the shared theme', (
    tester,
  ) async {
    final primaryFocus = FocusNode();
    addTearDown(primaryFocus.dispose);
    final actions = <String>[];
    await pumpDawrApp(tester);
    await pushDawrScreen(
      tester,
      Scaffold(
        body: Column(
          children: [
            DawrPrimaryButton(
              label: 'Join',
              focusNode: primaryFocus,
              onPressed: () => actions.add('Join'),
            ),
            DawrSecondaryButton(
              label: 'Back',
              onPressed: () => actions.add('Back'),
            ),
            DawrDestructiveButton(
              label: 'Leave',
              onPressed: () => actions.add('Leave'),
            ),
          ],
        ),
      ),
    );

    for (final label in ['Join', 'Back', 'Leave']) {
      final target = find.bySemanticsLabel(label);
      final size = tester.getSize(target);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      final textStyle = DefaultTextStyle.of(tester.element(find.text(label)))
          .style;
      expect(textStyle.fontSize, 16);
      expect(textStyle.fontWeight, FontWeight.w600);
    }

    final primary = find.bySemanticsLabel('Join');
    final primaryText = tester.element(find.text('Join'));
    expect(
      DefaultTextStyle.of(primaryText).style.color,
      const Color(0xFF121212),
    );
    final press = await tester.startGesture(tester.getCenter(primary));
    await tester.pumpAndSettle();
    expect(DefaultTextStyle.of(primaryText).style.color, Colors.white);
    await press.up();
    expect(actions, ['Join']);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(primaryFocus.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(actions, ['Join', 'Join']);
  });
}
