import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:flutter/material.dart';

/// The charcoal pass card (DESIGN.md §9). A [stub] sits below a perforation
/// whose half-circle cutouts show the canvas behind the card.
class PassSurface extends StatelessWidget {
  const PassSurface({required this.child, this.stub, super.key});

  final Widget child;
  final Widget? stub;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.pass,
        borderRadius: BorderRadius.circular(PaperPassMetrics.passRadius),
        border: theme.brightness == Brightness.dark
            ? Border.all(color: colors.passDivider)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.lg),
            child: child,
          ),
          if (stub case final stub?) ...[
            CustomPaint(
              painter: _Perforation(
                backdrop: theme.colorScheme.surface,
                divider: colors.passDivider,
              ),
              size: const Size.fromHeight(PaperPassMetrics.lg),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                PaperPassMetrics.lg,
                PaperPassMetrics.md,
                PaperPassMetrics.lg,
                PaperPassMetrics.lg,
              ),
              child: stub,
            ),
          ],
        ],
      ),
    );
  }
}

class _Perforation extends CustomPainter {
  const _Perforation({required this.backdrop, required this.divider});

  final Color backdrop;
  final Color divider;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final ends = Paint()..color = backdrop;
    canvas.drawCircle(Offset(0, centerY), centerY, ends);
    canvas.drawCircle(Offset(size.width, centerY), centerY, ends);

    final ink = Paint()..color = divider;
    const dash = 5.0;
    const step = dash + 4;
    final available = size.width - 2 * PaperPassMetrics.lg;
    final count = (available / step).floor();
    final start = (size.width - count * step + step - dash) / 2;
    for (var i = 0; i < count; i++) {
      final x = start + i * step;
      canvas.drawLine(Offset(x, centerY), Offset(x + dash, centerY), ink);
    }
  }

  @override
  bool shouldRepaint(_Perforation oldDelegate) =>
      backdrop != oldDelegate.backdrop || divider != oldDelegate.divider;
}
