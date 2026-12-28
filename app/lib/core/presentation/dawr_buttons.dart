import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:flutter/material.dart';

class DawrPrimaryButton extends StatelessWidget {
  const DawrPrimaryButton({
    required this.label,
    required this.onPressed,
    this.focusNode,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    focusNode: focusNode,
    clipBehavior: Clip.none,
    child: Text(label, textAlign: TextAlign.center),
  );
}

class DawrSecondaryButton extends StatelessWidget {
  const DawrSecondaryButton({
    required this.label,
    required this.onPressed,
    this.focusNode,
    this.semanticsLabel,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    focusNode: focusNode,
    clipBehavior: Clip.none,
    child: Text(
      label,
      semanticsLabel: semanticsLabel,
      textAlign: TextAlign.center,
    ),
  );
}

class DawrDestructiveButton extends StatelessWidget {
  const DawrDestructiveButton({
    required this.label,
    required this.onPressed,
    this.focusNode,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      onPressed: onPressed,
      focusNode: focusNode,
      clipBehavior: Clip.none,
      style: ButtonStyle(
        foregroundColor: PaperPassTheme.enabledValue(scheme.error),
        side: PaperPassTheme.enabledValue(BorderSide(color: scheme.error)),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}
