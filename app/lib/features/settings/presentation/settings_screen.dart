import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/display_preferences.dart';
import 'package:dawr/features/settings/presentation/language_section.dart';
import 'package:dawr/features/settings/presentation/name_section.dart';
import 'package:dawr/features/settings/presentation/settings_radio_group.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The one Settings, for every role. Signed out, it holds only the choices kept
/// on the device.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({
    required this.onOpenPrivacy,
    required this.onDeleteAccount,
    super.key,
  });

  final VoidCallback onOpenPrivacy;
  final VoidCallback onDeleteAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final session = ref.watch(sessionStateProvider);
    final profile = session.profile;
    final isSignedIn =
        session is! SessionSignedOut && session is! SessionLoading;
    final choices = ref.watch(displayPreferencesProvider).value;
    final preferences = ref.read(displayPreferencesProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: Text(messages.settingsTitle)),
      body: SafeArea(
        // Not a lazy list, which would drop a typed name once off screen.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.lg,
            children: [
              if (profile != null)
                NameSection(key: ValueKey(profile.uid), profile: profile),
              LanguageSection(
                reportFailedWrite: (write) =>
                    _reportFailedWrite(context, write),
              ),
              SettingsRadioGroup(
                label: messages.settingsAppearance,
                value: choices?.appearance ?? ThemeMode.system,
                enabled: choices != null,
                options: {
                  ThemeMode.system: messages.appearanceSystem,
                  ThemeMode.light: messages.appearanceLight,
                  ThemeMode.dark: messages.appearanceDark,
                },
                onChanged: (value) => _reportFailedWrite(
                  context,
                  preferences.setAppearance(value),
                ),
              ),
              if (isSignedIn) ...[
                _PrivacyRow(onPressed: onOpenPrivacy),
                const SignOutButton(),
              ],
              if (profile != null) ...[
                const Divider(),
                DawrDestructiveButton(
                  label: messages.deleteAccountAction,
                  onPressed: onDeleteAccount,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reportFailedWrite(
    BuildContext context,
    Future<void> write,
  ) async {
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

class _PrivacyRow extends StatelessWidget {
  const _PrivacyRow({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    clipBehavior: Clip.none,
    child: Row(
      spacing: PaperPassMetrics.sm,
      children: [
        const Icon(Icons.shield_outlined, size: 20),
        Expanded(child: Text(AppLocalizations.of(context)!.privacyTitle)),
        const Icon(Icons.chevron_right_rounded),
      ],
    ),
  );
}
