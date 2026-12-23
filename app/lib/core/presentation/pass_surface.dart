import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:flutter/material.dart';

/// The charcoal pass card (DESIGN.md §9). A [stub] sits below a perforation
/// whose half-circle cutouts show the canvas behind the card. A [compact] pass
/// is the smaller card listed among others.
class PassSurface extends StatelessWidget {
  const PassSurface({
    required this.child,
    this.stub,
    this.compact = false,
    super.key,
  });

  final Widget child;
  final Widget? stub;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final padding = compact ? PaperPassMetrics.md : PaperPassMetrics.lg;
    final decoration = BoxDecoration(
      color: colors.pass,
      borderRadius: BorderRadius.circular(
        compact ? PaperPassMetrics.largeRadius : PaperPassMetrics.passRadius,
      ),
      border: theme.brightness == Brightness.dark
          ? Border.all(color: colors.passDivider)
          : null,
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: EdgeInsets.all(padding), child: child),
        if (stub case final stub?) ...[
          CustomPaint(
            painter: _Perforation(
              backdrop: theme.colorScheme.surface,
              divider: colors.passDivider,
            ),
            size: Size.fromHeight(
              compact ? PaperPassMetrics.md : PaperPassMetrics.lg,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              padding,
              compact ? PaperPassMetrics.sm : PaperPassMetrics.md,
              padding,
              padding,
            ),
            child: stub,
          ),
        ],
      ],
    );
    // A compact pass is tappable, so its fill must not cover the press ink.
    return compact
        ? Ink(decoration: decoration, child: content)
        : DecoratedBox(decoration: decoration, child: content);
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
