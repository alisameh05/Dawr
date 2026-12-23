import 'package:dawr/core/core.dart';
import 'package:dawr/features/settings/presentation/display_preferences.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Compact Arabic and English choice for screens outside Settings. Each
/// language is named in itself, so it can be found from the wrong one.
class LanguageSwitch extends ConsumerWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final choices = ref.watch(displayPreferencesProvider).value;
    final current =
        choices?.locale ?? Locale(Localizations.localeOf(context).languageCode);
    return RadioGroup<Locale>(
      groupValue: current,
      onChanged: (selected) {
        if (selected == null) return;
        _save(
          context,
          ref.read(displayPreferencesProvider.notifier).setLanguage(selected),
        );
      },
      child: Semantics(
        label: messages.settingsLanguage,
        child: Wrap(
          spacing: PaperPassMetrics.sm,
          runSpacing: PaperPassMetrics.sm,
          children: [
            for (final (language, label) in [
              (const Locale('ar'), messages.languageArabic),
              (const Locale('en'), messages.languageEnglish),
            ])
              _LanguageOption(
                value: language,
                label: label,
                enabled: choices != null,
                chosen: language == current,
              ),
          ],
        ),
      ),
    );
  }

  /// The choice already applies on screen, so only a failed save needs words.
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

class _LanguageOption extends StatefulWidget {
  const _LanguageOption({
    required this.value,
    required this.label,
    required this.enabled,
    required this.chosen,
  });

  final Locale value;
  final String label;
  final bool enabled;
  final bool chosen;

  @override
  State<_LanguageOption> createState() => _LanguageOptionState();
}

class _LanguageOptionState extends State<_LanguageOption> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: RawRadio<Locale>(
      value: widget.value,
      groupRegistry: RadioGroup.maybeOf<Locale>(context),
      enabled: widget.enabled,
      toggleable: false,
      autofocus: false,
      focusNode: _focusNode,
      mouseCursor: WidgetStateMouseCursor.clickable,
      builder: (context, _) => ListenableBuilder(
        listenable: _focusNode,
        builder: (context, child) => PaperPassTheme.focusRing(
          Theme.of(context).colorScheme.surface,
          child!,
          focused: _focusNode.hasFocus,
        ),
        child: _face(context),
      ),
    ),
  );

  Widget _face(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(
        minWidth: PaperPassMetrics.minimumTarget,
        minHeight: PaperPassMetrics.minimumTarget,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.md,
        vertical: PaperPassMetrics.sm,
      ),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
        border: widget.chosen
            ? Border.all(color: scheme.primary, width: 2)
            : Border.all(color: scheme.outline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: PaperPassMetrics.sm,
        children: [
          if (widget.chosen)
            Icon(Icons.check_rounded, size: 20, color: scheme.onSurface),
          Flexible(
            child: Text(widget.label, style: theme.textTheme.labelLarge),
          ),
        ],
      ),
    );
  }
}
