import 'package:dawr/core/core.dart';
import 'package:dawr/features/settings/presentation/display_preferences.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final choices = ref.watch(displayPreferencesProvider).value;
    final preferences = ref.read(displayPreferencesProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: Text(messages.settingsTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          children: [
            _SettingsRadioGroup(
              label: messages.settingsLanguage,
              value:
                  choices?.locale ??
                  Locale(Localizations.localeOf(context).languageCode),
              enabled: choices != null,
              options: {
                const Locale('ar'): messages.languageArabic,
                const Locale('en'): messages.languageEnglish,
              },
              onChanged: (value) =>
                  _save(context, preferences.setLanguage(value)),
            ),
            const SizedBox(height: PaperPassMetrics.lg),
            _SettingsRadioGroup(
              label: messages.settingsAppearance,
              value: choices?.appearance ?? ThemeMode.system,
              enabled: choices != null,
              options: {
                ThemeMode.system: messages.appearanceSystem,
                ThemeMode.light: messages.appearanceLight,
                ThemeMode.dark: messages.appearanceDark,
              },
              onChanged: (value) =>
                  _save(context, preferences.setAppearance(value)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(BuildContext context, Future<void> write) async {
    try {
      await write;
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.settingsSaveFailed),
        ),
      );
    }
  }
}

class _SettingsRadioGroup<T extends Object> extends StatelessWidget {
  const _SettingsRadioGroup({
    required this.label,
    required this.value,
    required this.enabled,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final bool enabled;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RadioGroup<T>(
      groupValue: value,
      onChanged: (selected) {
        if (selected != null) onChanged(selected);
      },
      child: Semantics(
        label: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Text(label, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: PaperPassMetrics.sm),
            for (final option in options.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: PaperPassMetrics.sm),
                child: _SettingsRadioOption(
                  value: option.key,
                  label: option.value,
                  enabled: enabled,
                  chosen: option.key == value,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsRadioOption<T extends Object> extends StatefulWidget {
  const _SettingsRadioOption({
    required this.value,
    required this.label,
    required this.enabled,
    required this.chosen,
  });

  final T value;
  final String label;
  final bool enabled;
  final bool chosen;

  @override
  State<_SettingsRadioOption<T>> createState() =>
      _SettingsRadioOptionState<T>();
}

class _SettingsRadioOptionState<T extends Object>
    extends State<_SettingsRadioOption<T>> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tile = RadioListTile<T>(
      value: widget.value,
      title: Text(widget.label, style: theme.textTheme.labelLarge),
      enabled: widget.enabled,
      minTileHeight: PaperPassMetrics.minimumTarget,
      controlAffinity: ListTileControlAffinity.trailing,
      contentPadding: const EdgeInsetsDirectional.only(
        start: PaperPassMetrics.md,
        end: PaperPassMetrics.xs,
      ),
      onFocusChange: (focused) => setState(() => _focused = focused),
      shape: RoundedRectangleBorder(
        side: widget.chosen
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : BorderSide(color: theme.colorScheme.outline),
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
      ),
    );
    return PaperPassTheme.focusRing(
      theme.colorScheme.surface,
      tile,
      focused: _focused,
    );
  }
}
