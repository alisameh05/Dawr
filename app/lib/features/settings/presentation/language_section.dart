import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/account_language.dart';
import 'package:dawr/features/settings/presentation/display_preferences.dart';
import 'package:dawr/features/settings/presentation/settings_radio_group.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Chooses the app language and says whether the account has it too.
class LanguageSection extends ConsumerStatefulWidget {
  const LanguageSection({required this.onSaveDeviceChoice, super.key});

  /// Explains a choice the device couldn't keep.
  final void Function(Future<void> write) onSaveDeviceChoice;

  @override
  ConsumerState<LanguageSection> createState() => _LanguageSectionState();
}

class _LanguageSectionState extends ConsumerState<LanguageSection> {
  bool _isOnScreen = true;

  /// Whether a save finished here since the last change.
  bool _wasSaved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Coming back to the screen would announce it a second time.
    _isOnScreen = TickerMode.valuesOf(context).enabled;
    if (!_isOnScreen) _wasSaved = false;
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final choices = ref.watch(displayPreferencesProvider).value;
    final hasAccount = ref.watch(sessionStateProvider).profile != null;
    final status = ref.watch(accountLanguageProvider);
    final canMutate = ref.watch(offlineGuardProvider).canMutate;
    ref.listen(accountLanguageProvider, (previous, next) {
      setState(
        () => _wasSaved =
            _isOnScreen &&
            previous == AccountLanguageStatus.saving &&
            next == AccountLanguageStatus.inStep,
      );
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        SettingsRadioGroup(
          label: messages.settingsLanguage,
          value:
              choices?.locale ??
              Locale(Localizations.localeOf(context).languageCode),
          enabled: choices != null,
          options: {
            const Locale('ar'): messages.languageArabic,
            const Locale('en'): messages.languageEnglish,
          },
          onChanged: (value) {
            setState(() => _wasSaved = false);
            widget.onSaveDeviceChoice(
              ref.read(accountLanguageProvider.notifier).choose(value),
            );
          },
        ),
        // Below the options, so they don't move under a finger.
        if (hasAccount)
          ...switch (status) {
            AccountLanguageStatus.saving => [
              InlineStatus(
                text: messages.settingsLanguageSaving,
                isAlert: false,
              ),
            ],
            AccountLanguageStatus.unsaved => [
              InlineStatus(
                text: messages.settingsLanguageUnsaved,
                isAlert: true,
              ),
              DawrSecondaryButton(
                label: messages.settingsLanguageRetry,
                onPressed: canMutate
                    ? ref.read(accountLanguageProvider.notifier).retry
                    : null,
              ),
            ],
            AccountLanguageStatus.inStep when _wasSaved => [
              InlineStatus(
                text: messages.settingsLanguageSaved,
                isAlert: false,
              ),
            ],
            AccountLanguageStatus.inStep => const [],
          },
      ],
    );
  }
}
