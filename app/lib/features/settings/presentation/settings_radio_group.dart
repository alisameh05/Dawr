import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';

/// A titled Settings choice that applies as soon as it is made.
class SettingsRadioGroup<T extends Object> extends StatelessWidget {
  const SettingsRadioGroup({
    required this.label,
    required this.value,
    required this.enabled,
    required this.options,
    required this.onChanged,
    super.key,
  });

  final String label;
  final T value;
  final bool enabled;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => RadioGroup<T>(
    groupValue: value,
    onChanged: (selected) {
      if (selected != null) onChanged(selected);
    },
    child: Semantics(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.sm,
        children: [
          ExcludeSemantics(
            child: Text(label, style: Theme.of(context).textTheme.titleMedium),
          ),
          for (final option in options.entries)
            DawrRadioTile(
              value: option.key,
              label: option.value,
              enabled: enabled,
              chosen: option.key == value,
            ),
        ],
      ),
    ),
  );
}
