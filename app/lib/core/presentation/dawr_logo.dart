import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The unmirrored Logo B line art. Supply a label when the mark conveys
/// identity on its own.
class DawrLogo extends StatelessWidget {
  const DawrLogo({this.size = 48, this.semanticLabel, super.key});

  static const asset = 'assets/brand/logo_b.svg';
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final dimension = math.max(32.0, size);
    final art = SvgPicture.asset(
      asset,
      width: dimension,
      height: dimension,
      colorFilter: ColorFilter.mode(
        Theme.of(context).colorScheme.primary,
        BlendMode.srcIn,
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: art);
    return Semantics(
      image: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: art,
    );
  }
}
