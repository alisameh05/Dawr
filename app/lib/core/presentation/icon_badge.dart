import 'package:flutter/material.dart';

/// A decorative icon on a filled circle that introduces a row or card.
class IconBadge extends StatelessWidget {
  const IconBadge(
    this.icon, {
    required this.fill,
    required this.foreground,
    super.key,
  });

  final IconData icon;
  final Color fill;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
    child: SizedBox.square(
      dimension: 40,
      child: Icon(icon, size: 20, color: foreground),
    ),
  );
}
