import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/presentation/offline_guard.dart';
import 'package:dawr/core/presentation/outcome_motion.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(offlineGuardProvider);
    if (!status.isOffline) return const SizedBox.shrink();
    final messages = AppLocalizations.of(context)!;
    final lastSync = status.lastSyncedAt?.toLocal();
    final time = lastSync == null
        ? null
        : PaperPassFormat(Localizations.localeOf(context).languageCode)
              .wallTime(
                lastSync,
                use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
              );
    return SafeArea(
      bottom: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .28,
        ),
        child: SingleChildScrollView(
          primary: false,
          child: StatusBanner(
            key: const Key('offline_banner'),
            message: time == null
                ? messages.offlineUnknown
                : messages.offlineSince(time),
            icon: Icons.cloud_off_outlined,
            warning: true,
          ),
        ),
      ),
    );
  }
}

class StatusBanner extends StatelessWidget {
  const StatusBanner({
    required this.message,
    required this.icon,
    this.warning = false,
    this.ringing = false,
    super.key,
  });

  final String message;
  final IconData icon;
  final bool warning;

  /// Rings the icon once as the banner appears.
  final bool ringing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final foreground = warning ? colors.onWarning : theme.colorScheme.onSurface;
    return Semantics(
      container: true,
      liveRegion: true,
      label: message,
      excludeSemantics: true,
      child: Material(
        color: warning
            ? colors.warning
            : theme.colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: PaperPassMetrics.pageMargin,
            vertical: PaperPassMetrics.sm,
          ),
          child: Row(
            children: [
              if (ringing)
                BellRing(child: Icon(icon, color: foreground))
              else
                Icon(icon, color: foreground),
              const SizedBox(width: PaperPassMetrics.sm),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
