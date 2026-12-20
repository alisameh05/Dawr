import 'package:flutter/animation.dart';

/// Shared layout, shape and motion values from DESIGN.md §§5–8 and §12.
abstract final class PaperPassMetrics {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const pageMargin = 20.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const smallRadius = 4.0;
  static const mediumRadius = 8.0;
  static const mediumPlusRadius = 12.0;
  static const largeRadius = 16.0;
  static const passRadius = 24.0;
  static const fullRadius = 999.0;
  static const minimumTarget = 48.0;
  static const stateChange = Duration(milliseconds: 120);
  static const stateChangeCurve = Curves.easeOut;
  static const surfaceEnter = Duration(milliseconds: 240);
  static const enterCurve = Cubic(0.2, 0, 0, 1);
  static const focusWidth = 3.0;
  static const focusGap = 2.0;
}
