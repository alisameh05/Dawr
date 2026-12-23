import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final compact in [false, true]) {
    testWidgets(
      'A long Ticket number stays on one line at 2x (compact: $compact)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: PaperPassTheme.light,
            home: MediaQuery.withClampedTextScaling(
              minScaleFactor: 2,
              child: Center(
                child: SizedBox(
                  width: 240,
                  child: TicketNumber('WMQ-120', compact: compact),
                ),
              ),
            ),
          ),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text('WMQ-120'),
        );
        expect(
          paragraph.getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 7),
          ),
          hasLength(1),
        );
        expect(
          tester.getSize(find.byType(TicketNumber)).width,
          lessThanOrEqualTo(240),
        );
      },
    );
  }
}
