import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/presentation/notification_access.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Says why alerts help before Android asks (R-17).
class AlertsExplanationScreen extends ConsumerStatefulWidget {
  const AlertsExplanationScreen({required this.onContinue, super.key});

  final VoidCallback onContinue;

  @override
  ConsumerState<AlertsExplanationScreen> createState() =>
      _AlertsExplanationScreenState();
}

class _AlertsExplanationScreenState
    extends ConsumerState<AlertsExplanationScreen> {
  /// What the last request was refused with. Later status reads say only
  /// "denied", so they can't tell whether Android will ask again.
  NotificationAccess? _refusal;
  bool _asking = false;
  bool _settingsFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(alertsExplainedProvider.notifier).markExplained();
    });
  }

  Future<void> _ask() async {
    if (_asking) return;
    setState(() => _asking = true);
    final result = await ref
        .read(notificationAccessProvider.notifier)
        .request();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _refusal = switch (result) {
        NotificationAccess.denied ||
        NotificationAccess.permanentlyDenied => result,
        _ => null,
      };
    });
  }

  Future<void> _openSettings() async {
    setState(() => _settingsFailed = false);
    final opened = await ref
        .read(deviceSettingsOpenerProvider)
        .openAppSettings();
    if (mounted) setState(() => _settingsFailed = !opened);
  }

  Widget _view(AppLocalizations messages) {
    final access = ref.watch(notificationAccessProvider).value;
    if (access == NotificationAccess.granted) {
      return TicketMessageState(
        key: const ValueKey('enabled'),
        icon: Icons.check_circle_outline,
        title: messages.alertsEnabledTitle,
        body: messages.alertsEnabledBody,
        actions: [_toHome(messages)],
      );
    }
    if (access == NotificationAccess.unavailable) {
      return TicketMessageState(
        key: const ValueKey('unavailable'),
        icon: Icons.notifications_off_outlined,
        title: messages.alertsUnavailableTitle,
        body: messages.alertsUnavailableBody,
        actions: [_toHome(messages)],
      );
    }
    if (_refusal case final refusal?) {
      return TicketMessageState(
        key: const ValueKey('denied'),
        icon: Icons.notifications_off_outlined,
        title: messages.alertsDeniedTitle,
        body: messages.alertsDeniedBody,
        actions: [
          _toHome(messages),
          if (refusal == NotificationAccess.permanentlyDenied) ...[
            DawrSecondaryButton(
              label: messages.alertsDeviceSettingsAction,
              onPressed: _openSettings,
            ),
            if (_settingsFailed)
              InlineStatus(text: messages.alertsSettingsFailed, isAlert: true),
          ] else
            DawrSecondaryButton(
              label: messages.alertsEnableAction,
              onPressed: _asking ? null : _ask,
            ),
        ],
      );
    }
    return TicketMessageState(
      icon: Icons.notifications_active_outlined,
      title: messages.alertsIntroTitle,
      body: messages.alertsIntroBody,
      // Opening a screen is not a status change.
      announce: false,
      actions: [
        DawrPrimaryButton(
          label: messages.alertsEnableAction,
          onPressed: _asking ? null : _ask,
        ),
        DawrSecondaryButton(
          label: messages.alertsNotNowAction,
          onPressed: widget.onContinue,
        ),
      ],
    );
  }

  Widget _toHome(AppLocalizations messages) => DawrPrimaryButton(
    label: messages.alertsContinueAction,
    onPressed: widget.onContinue,
  );

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    // Back means the same as moving on, and never leaves the app.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onContinue();
      },
      child: Scaffold(
        key: const Key('alerts_explanation_screen'),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: _view(messages),
          ),
        ),
      ),
    );
  }
}
