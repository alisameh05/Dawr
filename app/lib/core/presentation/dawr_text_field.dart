import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:flutter/material.dart';

/// A single-line field with its label above it and its hint or error below.
///
/// The label is not a floating one, because the focus ring would cover it.
///
/// The text below is drawn here rather than by [InputDecoration], which
/// announces every error at once. Only the focused field announces its own, so
/// a form with three mistakes reads out the one the person is taken to.
class DawrTextField extends StatelessWidget {
  const DawrTextField({
    required this.controller,
    required this.label,
    this.focusNode,
    this.hint,
    this.error,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.autofillHints,
    this.textDirection,
    this.onChanged,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final FocusNode? focusNode;

  /// What the field accepts. An [error] replaces it.
  final String? hint;
  final String? error;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;

  /// Overrides the app's direction for Latin content such as an email.
  final TextDirection? textDirection;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    child: Builder(
      builder: (context) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final focused = Focus.of(context).hasFocus;
        final error = this.error;
        final note = error ?? hint;
        final isLatin = textDirection == TextDirection.ltr;
        OutlineInputBorder errorBorder(double width) => OutlineInputBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(PaperPassMetrics.largeRadius),
          ),
          borderSide: BorderSide(color: scheme.error, width: width),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // One node, so the field is read out with its label.
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: PaperPassMetrics.sm,
                children: [
                  Text(label, style: theme.textTheme.labelLarge),
                  PaperPassTheme.focusRing(
                    scheme.surface,
                    TextField(
                      controller: controller,
                      focusNode: focusNode,
                      enabled: enabled,
                      readOnly: readOnly,
                      obscureText: obscureText,
                      keyboardType: keyboardType,
                      textCapitalization: textCapitalization,
                      textInputAction: textInputAction,
                      autofillHints: autofillHints,
                      textDirection: textDirection,
                      autocorrect: !obscureText && !isLatin,
                      enableSuggestions: !obscureText,
                      onChanged: onChanged,
                      onSubmitted: onSubmitted,
                      decoration: InputDecoration(
                        enabledBorder: error == null ? null : errorBorder(1),
                        focusedBorder: error == null ? null : errorBorder(2),
                      ),
                    ),
                    focused: focused,
                  ),
                ],
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: PaperPassMetrics.md,
                  end: PaperPassMetrics.md,
                  top: PaperPassMetrics.sm,
                ),
                // An alert may not be a live region itself, so the text is.
                child: Semantics(
                  role: error == null ? null : SemanticsRole.alert,
                  container: true,
                  explicitChildNodes: true,
                  child: Semantics(
                    liveRegion: error != null && focused,
                    child: Text(
                      note,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: error == null
                            ? scheme.onSurfaceVariant
                            : scheme.error,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
