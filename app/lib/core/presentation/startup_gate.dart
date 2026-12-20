import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/presentation/dawr_buttons.dart';
import 'package:dawr/core/presentation/dawr_logo.dart';
import 'package:dawr/core/presentation/device_providers.dart';
import 'package:dawr/core/presentation/launch_screen.dart';
import 'package:dawr/core/presentation/startup_providers.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Gates the entire app Navigator on API-31 maintenance and minimum-build
/// checks before routing.
class StartupGate extends ConsumerStatefulWidget {
  const StartupGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends ConsumerState<StartupGate>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final _launchTurn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  late final Animation<double> _launchTurns = _launchTurn.drive(
    CurveTween(curve: Curves.easeInOutCubic),
  );
  bool _wasPaused = false;
  bool _recheckRequested = false;
  bool? _recheckWasMaintenance;
  bool _showRecheckFeedback = false;
  bool _launchTurnStoppedWhileBlocked = false;
  bool _linkOpenFailed = false;
  int _linkLaunchEpoch = 0;
  String? _lastUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _launchTurn.isDismissed) _launchTurn.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _launchTurn.value = 1;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _launchTurn.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _wasPaused = true;
    } else if (state == AppLifecycleState.resumed && _wasPaused) {
      _wasPaused = false;
      final config = ref.read(startupConfigProvider).value;
      if (config == null) return;
      final decision = evaluateStartupGate(
        config: config,
        installedBuildNumber: ref.read(buildInformationProvider).number,
      );
      if (decision is! StartupGateAllowed) {
        _recheck(userInitiated: false);
      }
    }
  }

  void _recheck({required bool userInitiated, bool? fromMaintenance}) {
    setState(() {
      _recheckRequested = userInitiated;
      _recheckWasMaintenance = fromMaintenance;
      _showRecheckFeedback = false;
      _linkOpenFailed = false;
      _linkLaunchEpoch++;
    });
    ref.invalidate(startupConfigProvider);
  }

  Future<void> _openUpdateLink(Uri uri) async {
    final epoch = ++_linkLaunchEpoch;
    if (_linkOpenFailed) {
      setState(() => _linkOpenFailed = false);
    }
    final opened = await ref
        .read(externalLinkLauncherProvider)
        .openExternalHttps(uri);
    if (!mounted || epoch != _linkLaunchEpoch) return;
    if (!opened) {
      setState(() => _linkOpenFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<StartupConfig>>(startupConfigProvider, (_, next) {
      if (next.isLoading || next.isRefreshing) return;
      final config = next.value ?? StartupConfig.defaults;
      final decision = evaluateStartupGate(
        config: config,
        installedBuildNumber: ref.read(buildInformationProvider).number,
      );
      final isBlocked = decision is! StartupGateAllowed;
      final isMaintenance = decision is MaintenanceGateBlocked;
      final sameGate =
          _recheckWasMaintenance != null &&
          isBlocked &&
          _recheckWasMaintenance == isMaintenance;
      final urlChanged = config.updateDownloadUrl != _lastUrl;

      setState(() {
        if (isBlocked) {
          _launchTurn.stop();
          _launchTurnStoppedWhileBlocked = true;
        } else if (_launchTurnStoppedWhileBlocked) {
          _launchTurn.value = 1;
          _launchTurnStoppedWhileBlocked = false;
        }
        _showRecheckFeedback = _recheckRequested && sameGate;
        _recheckRequested = false;
        _recheckWasMaintenance = null;
        if (urlChanged || !isBlocked) {
          _linkOpenFailed = false;
          _linkLaunchEpoch++;
        }
        _lastUrl = config.updateDownloadUrl;
      });
    });

    final configAsync = ref.watch(startupConfigProvider);
    final build = ref.watch(buildInformationProvider);
    if (!configAsync.hasValue && configAsync.isLoading) {
      return LaunchMotionScope(
        turns: _launchTurns,
        child: const LaunchScreen(reserveSettingsSpace: true),
      );
    }

    final config = configAsync.value ?? StartupConfig.defaults;
    final decision = evaluateStartupGate(
      config: config,
      installedBuildNumber: build.number,
    );

    final isChecking = configAsync.isRefreshing || configAsync.isLoading;
    return switch (decision) {
      MaintenanceGateBlocked() => MaintenanceScreen(
        config: decision.config,
        isChecking: isChecking,
        showStillBlocked: _showRecheckFeedback,
        onCheckAgain: () =>
            _recheck(userInitiated: true, fromMaintenance: true),
      ),
      UpdateGateBlocked() => UpdateRequiredScreen(
        decision: decision,
        isChecking: isChecking,
        showStillBlocked: _showRecheckFeedback,
        linkOpenFailed: _linkOpenFailed,
        onOpenUpdate: _openUpdateLink,
        onCheckAgain: () =>
            _recheck(userInitiated: true, fromMaintenance: false),
      ),
      StartupGateAllowed() => LaunchMotionScope(
        turns: _launchTurns,
        child: widget.child,
      ),
    };
  }
}

/// Blocking screen displayed when API-31 maintenance mode is enabled.
class MaintenanceScreen extends StatelessWidget {
  const MaintenanceScreen({
    required this.config,
    required this.isChecking,
    required this.showStillBlocked,
    required this.onCheckAgain,
    super.key,
  });

  final StartupConfig config;
  final bool isChecking;
  final bool showStillBlocked;
  final VoidCallback onCheckAgain;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final passColors = theme.extension<PaperPassColors>()!;
    final localeTag = Localizations.localeOf(context).toLanguageTag();

    return _StartupGateScaffold(
      heroIcon: Icons.build_rounded,
      heroIconColor: passColors.onWarning,
      badgeIcon: Icons.info_outline_rounded,
      badgeLabel: messages.startupMaintenanceBadge,
      title: messages.startupMaintenanceTitle,
      bodyCard: _GateCard(
        children: [
          Text(
            config.messageFor(localeTag),
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          Text(
            messages.startupQueueSafeNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
      inlineStatus: showStillBlocked && !isChecking
          ? _InlineStatus(
              text: messages.startupStillMaintenance,
              isAlert: false,
            )
          : null,
      footer: DawrSecondaryButton(
        label: isChecking
            ? messages.startupChecking
            : messages.startupCheckAgain,
        onPressed: isChecking ? null : onCheckAgain,
      ),
    );
  }
}

/// Blocking screen displayed when the installed build is below the minimum.
class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({
    required this.decision,
    required this.isChecking,
    required this.showStillBlocked,
    required this.linkOpenFailed,
    required this.onOpenUpdate,
    required this.onCheckAgain,
    super.key,
  });

  final UpdateGateBlocked decision;
  final bool isChecking;
  final bool showStillBlocked;
  final bool linkOpenFailed;
  final ValueChanged<Uri> onOpenUpdate;
  final VoidCallback onCheckAgain;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final updateUri = decision.config.updateUri;
    final installedLabel = format.identifier(
      decision.installedBuildNumber.toString(),
    );
    final minimumLabel = format.identifier(
      decision.minSupportedBuildNumber.toString(),
    );

    final inlineStatus = switch ((
      updateUri == null,
      linkOpenFailed,
      showStillBlocked && !isChecking,
    )) {
      (true, _, _) => _InlineStatus(
        text: messages.startupUpdateLinkUnavailable,
        isAlert: true,
      ),
      (false, true, _) => _InlineStatus(
        text: messages.startupUpdateLinkOpenFailed,
        isAlert: true,
      ),
      (false, false, true) => _InlineStatus(
        text: messages.startupUpdateStillRequired(minimumLabel),
        isAlert: false,
      ),
      _ => null,
    };

    final largeText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;

    return _StartupGateScaffold(
      heroIcon: Icons.system_update_rounded,
      heroIconColor: scheme.onSurface,
      badgeIcon: Icons.update_rounded,
      badgeLabel: messages.startupUpdateBadge,
      title: messages.startupUpdateTitle,
      bodyCard: _GateCard(
        children: [
          Text(
            messages.startupUpdateBody,
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            messages.startupQueueSafeNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: PaperPassMetrics.sm),
          if (largeText)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BuildMetric(
                  label: messages.startupInstalledBuild,
                  value: installedLabel,
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                _BuildMetric(
                  label: messages.startupMinimumBuild,
                  value: minimumLabel,
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: _BuildMetric(
                    label: messages.startupInstalledBuild,
                    value: installedLabel,
                  ),
                ),
                const SizedBox(width: PaperPassMetrics.md),
                Expanded(
                  child: _BuildMetric(
                    label: messages.startupMinimumBuild,
                    value: minimumLabel,
                  ),
                ),
              ],
            ),
          if (updateUri != null) ...[
            const SizedBox(height: PaperPassMetrics.sm),
            Divider(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: PaperPassMetrics.sm),
            Text(
              messages.startupOfficialDownloadLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: PaperPassMetrics.xs),
            Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText(
                updateUri.toString(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: PaperPassMetrics.xs),
            Text(
              messages.startupOpensInBrowserNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
      inlineStatus: inlineStatus,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DawrPrimaryButton(
            label: messages.startupUpdateButton,
            onPressed: updateUri == null ? null : () => onOpenUpdate(updateUri),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          DawrSecondaryButton(
            label: isChecking
                ? messages.startupChecking
                : messages.startupCheckAgain,
            onPressed: isChecking ? null : onCheckAgain,
          ),
        ],
      ),
    );
  }
}

class _StartupGateScaffold extends StatelessWidget {
  const _StartupGateScaffold({
    required this.heroIcon,
    required this.heroIconColor,
    required this.badgeIcon,
    required this.badgeLabel,
    required this.title,
    required this.bodyCard,
    required this.footer,
    this.inlineStatus,
  });

  final IconData heroIcon;
  final Color heroIconColor;
  final IconData badgeIcon;
  final String badgeLabel;
  final String title;
  final Widget bodyCard;
  final Widget? inlineStatus;
  final Widget footer;

  static const _maxContentWidth = 420.0;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final passColors = theme.extension<PaperPassColors>()!;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minHeight = (constraints.maxHeight - PaperPassMetrics.md * 2)
                .clamp(0.0, double.infinity);
            final badgeIconSize = MediaQuery.textScalerOf(context)
                .scale(16)
                .clamp(16.0, 24.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: PaperPassMetrics.pageMargin,
                vertical: PaperPassMetrics.md,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _maxContentWidth,
                    minHeight: minHeight,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand header lockup (unmirrored Logo B + localized name).
                      Row(
                        children: [
                          DawrLogo(size: 36, semanticLabel: messages.logoLabel),
                          const SizedBox(width: PaperPassMetrics.sm),
                          Expanded(
                            child: Text(
                              messages.appName,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: PaperPassMetrics.md,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: ExcludeSemantics(
                                child: Container(
                                  width: 72,
                                  height: 72,
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainer,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: scheme.outlineVariant,
                                    ),
                                  ),
                                  child: Icon(
                                    heroIcon,
                                    size: 36,
                                    color: heroIconColor,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: PaperPassMetrics.sm),
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: PaperPassMetrics.md,
                                  vertical: PaperPassMetrics.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: passColors.warning,
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(
                                      PaperPassMetrics.fullRadius,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      badgeIcon,
                                      size: badgeIconSize,
                                      color: passColors.onWarning,
                                    ),
                                    const SizedBox(width: PaperPassMetrics.xs),
                                    Flexible(
                                      child: Text(
                                        badgeLabel,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: passColors.onWarning,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: PaperPassMetrics.sm),
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: theme.textTheme.headlineLarge,
                                textAlign: TextAlign.center,
                              ),
                            ),
                            const SizedBox(height: PaperPassMetrics.md),
                            bodyCard,
                            if (inlineStatus != null) ...[
                              const SizedBox(height: PaperPassMetrics.sm),
                              inlineStatus!,
                            ],
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: PaperPassMetrics.sm,
                        ),
                        child: footer,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GateCard extends StatelessWidget {
  const _GateCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(PaperPassMetrics.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _BuildMetric extends StatelessWidget {
  const _BuildMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            value,
            style: PaperPassTypography.identifier.copyWith(
              color: scheme.onSurface,
              fontSize: 18,
              height: 26 / 18,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _InlineStatus extends StatelessWidget {
  const _InlineStatus({required this.text, required this.isAlert});

  final String text;
  final bool isAlert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = isAlert ? scheme.error : scheme.onSurfaceVariant;
    final icon = isAlert
        ? Icons.error_outline_rounded
        : Icons.info_outline_rounded;
    return Semantics(
      role: isAlert ? SemanticsRole.alert : SemanticsRole.status,
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.md,
          vertical: PaperPassMetrics.sm,
        ),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: const BorderRadius.all(
            Radius.circular(PaperPassMetrics.largeRadius),
          ),
          border: Border.all(
            color: isAlert ? scheme.error : scheme.outlineVariant,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: PaperPassMetrics.sm),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
