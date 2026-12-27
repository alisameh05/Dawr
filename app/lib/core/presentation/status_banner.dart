import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/presentation/offline_guard.dart';
import 'package:dawr/core/presentation/outcome_motion.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shows [banner] above [child]. Whichever is on top takes the status bar inset,
/// so a page below a banner never adds it a second time.
class BannerStack extends StatelessWidget {
  const BannerStack({
    required this.banner,
    required this.maxHeightFactor,
    required this.child,
    super.key,
  });

  final Widget? banner;

  /// The share of the available height the banner may take before it scrolls.
  /// A stack inside another one only shares what the outer banner leaves.
  final double maxHeightFactor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, room) => Column(
        // Paint the banner after the page so a route's modal semantics cannot
        // hide its live region from TalkBack.
        verticalDirection: VerticalDirection.up,
        children: [
          Expanded(
            // Always present, so showing a banner never remounts the page.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: banner != null,
              child: child,
            ),
          ),
          if (banner != null)
            SafeArea(
              bottom: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: room.maxHeight * maxHeightFactor,
                ),
                child: SingleChildScrollView(primary: false, child: banner),
              ),
            ),
        ],
      ),
    );
  }
}

class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(offlineGuardProvider);
    return BannerStack(
      banner: status.isOffline ? _banner(context, status.lastSyncedAt) : null,
      // Fits the whole message at 2x text on a 320 x 568 dp phone, whatever the
      // time. On wider phones it takes less than half the screen.
      maxHeightFactor: .6,
      child: child,
    );
  }

  Widget _banner(BuildContext context, DateTime? lastSyncedAt) {
    final messages = AppLocalizations.of(context)!;
    final lastSync = lastSyncedAt?.toLocal();
    final time = lastSync == null
        ? null
        : PaperPassFormat(Localizations.localeOf(context).languageCode)
              .wallTime(
                lastSync,
                use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
              );
    return StatusBanner(
      key: const Key('offline_banner'),
      message: time == null
          ? messages.offlineUnknown
          : messages.offlineSince(time),
      icon: Icons.cloud_off_outlined,
      warning: true,
    );
  }
}

class StatusBanner extends StatelessWidget {
  const StatusBanner({
    required this.message,
    required this.icon,
    this.warning = false,
    this.ringing = false,
    this.liveRegion = true,
    super.key,
  });

  final String message;
  final IconData icon;
  final bool warning;

  /// Rings the icon once as the banner appears.
  final bool ringing;

  /// Whether TalkBack announces this banner automatically when rendered.
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final foreground = warning ? colors.onWarning : theme.colorScheme.onSurface;
    return Semantics(
      container: true,
      liveRegion: liveRegion,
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
