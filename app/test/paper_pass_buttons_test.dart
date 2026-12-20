import 'dart:ui' as ui;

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

  for (final (buttonType, coral) in [
    ('filled', false),
    ('outlined', true),
    ('text', false),
    ('icon', true),
  ]) {
    final surfaceName = coral ? 'coral' : 'Paper Pass';
    testWidgets('$buttonType paints an inverted focus ring on $surfaceName', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      const key = Key('focus-target');
      await pumpDawrApp(tester);
      await pushDawrScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              final control = Material(
                type: MaterialType.transparency,
                child: switch (buttonType) {
                  'filled' => DawrPrimaryButton(
                    key: key,
                    label: 'Join',
                    focusNode: focus,
                    onPressed: () {},
                  ),
                  'outlined' => DawrSecondaryButton(
                    key: key,
                    label: 'Back',
                    focusNode: focus,
                    onPressed: () {},
                  ),
                  'text' => TextButton(
                    key: key,
                    focusNode: focus,
                    onPressed: () {},
                    child: const Text('Details'),
                  ),
                  _ => IconButton(
                    key: key,
                    focusNode: focus,
                    onPressed: () {},
                    icon: const Icon(Icons.info_outline),
                  ),
                },
              );
              return Center(
                child: coral
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: control,
                        ),
                      )
                    : Container(
                        color: theme.extension<PaperPassColors>()!.pass,
                        padding: const EdgeInsets.all(16),
                        child: control,
                      ),
              );
            },
          ),
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      final rect = tester.getRect(find.byKey(key));
      expect(rect.width, greaterThanOrEqualTo(48));
      expect(rect.height, greaterThanOrEqualTo(48));
      final pixels = await tester.runAsync(() async {
        final image = await captureImage(tester.element(find.byType(Overlay)));
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          Color sample(int aboveButton) {
            final offset =
                ((rect.top.floor() - aboveButton) * image.width +
                    rect.center.dx.floor()) *
                4;
            return Color.fromARGB(
              bytes.getUint8(offset + 3),
              bytes.getUint8(offset),
              bytes.getUint8(offset + 1),
              bytes.getUint8(offset + 2),
            );
          }

          return (ring: sample(3), gap: sample(1));
        } finally {
          image.dispose();
        }
      });
      expect(pixels, (ring: Colors.white, gap: const Color(0xFF222222)));
    });
  }
}
