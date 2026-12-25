import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:flutter/material.dart';

const _duration = Duration(milliseconds: 600);

/// Plays [motion] once from the start, or holds its settled end while motion is
/// turned off.
void _playOnce(BuildContext context, AnimationController motion) {
  if (MediaQuery.disableAnimationsOf(context)) {
    motion.value = 1;
  } else if (motion.isDismissed) {
    motion.forward();
  }
}

/// Swings its child once, as a bell does for a call (DESIGN.md §8, M4). It
/// rings again only when built anew, which is once for each alert.
class BellRing extends StatefulWidget {
  const BellRing({required this.child, super.key});

  final Widget child;

  @override
  State<BellRing> createState() => _BellRingState();
}

class _BellRingState extends State<BellRing>
    with SingleTickerProviderStateMixin {
  late final _ring = AnimationController(vsync: this, duration: _duration);
  late final _turns = _ring.drive(
    TweenSequence<double>([
      for (final (from, to) in const [
        (0.0, 0.06),
        (0.06, -0.05),
        (-0.05, 0.03),
        (0.03, 0.0),
      ])
        TweenSequenceItem(
          tween: Tween(begin: from, end: to),
          weight: 1,
        ),
    ]),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playOnce(context, _ring);
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    turns: _turns,
    alignment: Alignment.topCenter,
    child: widget.child,
  );
}

/// Lifts the pass into place once, as a confirmed join issues it (DESIGN.md §8,
/// M3). The number on it never animates on its own.
class PassReveal extends StatefulWidget {
  const PassReveal({required this.shouldLift, required this.child, super.key});

  /// Asked once, when the pass appears. False shows it already in place.
  final bool Function() shouldLift;
  final Widget child;

  @override
  State<PassReveal> createState() => _PassRevealState();
}

class _PassRevealState extends State<PassReveal>
    with SingleTickerProviderStateMixin {
  static const _height = 22.0;

  late final _lift = AnimationController(
    vsync: this,
    duration: PaperPassMetrics.surfaceEnter,
  );
  late final _rise = _lift.drive(
    Tween<double>(
      begin: _height,
      end: 0,
    ).chain(CurveTween(curve: PaperPassMetrics.enterCurve)),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.shouldLift()) _lift.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playOnce(context, _lift);
  }

  @override
  void dispose() {
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _rise,
    builder: (context, child) =>
        Transform.translate(offset: Offset(0, _rise.value), child: child),
    child: widget.child,
  );
}

/// The check of a completed visit (DESIGN.md §8, M5). Decorative: the status
/// badge says the same in words.
class CompletionCheck extends StatefulWidget {
  const CompletionCheck({required this.shouldDraw, super.key});

  /// Asked once, when the check appears. False shows it already drawn.
  final bool Function() shouldDraw;

  @override
  State<CompletionCheck> createState() => _CompletionCheckState();
}

class _CompletionCheckState extends State<CompletionCheck>
    with SingleTickerProviderStateMixin {
  late final _draw = AnimationController(vsync: this, duration: _duration);

  @override
  void initState() {
    super.initState();
    if (!widget.shouldDraw()) _draw.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playOnce(context, _draw);
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<PaperPassColors>()!;
    return Center(
      child: CustomPaint(
        size: const Size.square(48),
        painter: _Check(
          progress: _draw,
          fill: colors.success,
          stroke: colors.onSuccess,
        ),
      ),
    );
  }
}

class _Check extends CustomPainter {
  _Check({required this.progress, required this.fill, required this.stroke})
    : super(repaint: progress);

  final Animation<double> progress;
  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      size.center(Offset.zero),
      size.shortestSide / 2,
      Paint()..color = fill,
    );
    const start = Offset(14, 25);
    const corner = Offset(21, 32);
    const end = Offset(35, 17);
    final ink = Paint()
      ..color = stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    // The short stroke takes the first third.
    final drawn = progress.value * 3;
    if (drawn <= 0) return;
    canvas.drawLine(start, Offset.lerp(start, corner, drawn.clamp(0, 1))!, ink);
    if (drawn <= 1) return;
    canvas.drawLine(corner, Offset.lerp(corner, end, (drawn - 1) / 2)!, ink);
  }

  @override
  bool shouldRepaint(_Check oldDelegate) =>
      fill != oldDelegate.fill || stroke != oldDelegate.stroke;
}
