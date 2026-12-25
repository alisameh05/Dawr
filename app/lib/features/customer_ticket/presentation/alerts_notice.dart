import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/presentation/notification_access.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A quiet reminder that alerts need the app open. It stays beside the Tickets
/// without blocking them, so it is not announced.
class AlertsNotice extends ConsumerStatefulWidget {
  const AlertsNotice({super.key});

  @override
  ConsumerState<AlertsNotice> createState() => _AlertsNoticeState();
}

class _AlertsNoticeState extends ConsumerState<AlertsNotice> {
  bool _openFailed = false;

  Future<void> _openSettings() async {
    setState(() => _openFailed = false);
    final opened = await ref
        .read(deviceSettingsOpenerProvider)
        .openAppSettings();
    if (mounted) setState(() => _openFailed = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // Device settings can't fix a device that can't deliver them.
    final unavailable =
        ref.watch(notificationAccessProvider).value ==
        NotificationAccess.unavailable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.sm,
      children: [
        InfoNote(
          icon: Icons.notifications_off_outlined,
          text: unavailable
              ? '${messages.alertsUnavailableTitle}\n'
                    '${messages.alertsUnavailableBody}'
              : messages.alertsOffNotice,
          action: unavailable
              ? null
              : TextButton(
                  onPressed: _openSettings,
                  // A link, not coral: that is kept for the primary action.
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.onSurface,
                    // Lines the link up with the text above it.
                    padding: const EdgeInsets.symmetric(
                      vertical: PaperPassMetrics.sm,
                    ),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      decoration: TextDecoration.underline,
                    ),
                  ),
                  child: Text(messages.alertsDeviceSettingsAction),
                ),
        ),
        if (_openFailed)
          InlineStatus(text: messages.alertsSettingsFailed, isAlert: true),
      ],
    );
  }
}
