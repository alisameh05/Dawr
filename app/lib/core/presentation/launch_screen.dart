import 'package:dawr/core/presentation/dawr_logo.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Shares a single M1 turn animation across the loading and allowed launch
/// surfaces so clearing the startup gate never restarts the mark's motion.
class LaunchMotionScope extends InheritedWidget {
  const LaunchMotionScope({
    required this.turns,
    required super.child,
    super.key,
  });

  final Animation<double> turns;

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LaunchMotionScope>()?.turns;

  /// Non-registering check safe to call outside `build`/`didChangeDependencies`.
  static bool hasScope(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LaunchMotionScope>() != null;

  @override
  bool updateShouldNotify(LaunchMotionScope oldWidget) =>
      turns != oldWidget.turns;
}

/// The first Flutter surface after the native launch screen.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen({
    super.key,
    this.onOpenSettings,
    this.reserveSettingsSpace = false,
    this.status,
  });

  final VoidCallback? onOpenSettings;

  /// Keeps the bottom slot height reserved while startup gates are still
  /// resolving so the brand mark never shifts when Settings becomes reachable.
  final bool reserveSettingsSpace;

  /// What the app is waiting for, shown in the reserved bottom slot. It is
  /// scaled down to one line rather than growing the slot and moving the mark.
  final String? status;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final messages =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));

    final bottomBar = switch ((onOpenSettings, reserveSettingsSpace)) {
      (final VoidCallback open, _) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            heightFactor: 1,
            child: TextButton(
              onPressed: open,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.onSurface,
                textStyle: textTheme.labelLarge,
              ),
              child: Text(messages.settingsTitle),
            ),
          ),
        ),
      ),
      (null, true) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: SizedBox(
            height: PaperPassMetrics.minimumTarget,
            child: switch (status) {
              final status? => Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Semantics(
                    liveRegion: true,
                    child: Text(status, style: textTheme.bodySmall),
                  ),
                ),
              ),
              null => null,
            },
          ),
        ),
      ),
      (null, false) => null,
    };

    return Scaffold(
      bottomNavigationBar: bottomBar,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: PaperPassMetrics.pageMargin,
              vertical: PaperPassMetrics.lg,
            ),
            child: Column(
              key: const Key('dawr_launch_marker'),
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _LaunchMark(label: messages.logoLabel),
                const SizedBox(height: PaperPassMetrics.md),
                Wrap(
                  spacing: PaperPassMetrics.sm,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(messages.appName, style: textTheme.headlineLarge),
                    Text(
                      messages.alternateAppName,
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                Text(
                  messages.launchSubtitle,
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LaunchMark extends StatefulWidget {
  const _LaunchMark({required this.label});

  final String label;

  @override
  State<_LaunchMark> createState() => _LaunchMarkState();
}

class _LaunchMarkState extends State<_LaunchMark>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void initState() {
    super.initState();
    // Paint the upright mark first and leave time for the turn to remain
    // visible while Android dismisses its native splash.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !LaunchMotionScope.hasScope(context) &&
          _turn.isDismissed) {
        _turn.forward();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.value = 1;
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logo = DawrLogo(size: 64, semanticLabel: widget.label);
    final sharedTurns = LaunchMotionScope.maybeOf(context);
    if (sharedTurns != null) {
      return RotationTransition(turns: sharedTurns, child: logo);
    }
    return RotationTransition(
      turns: _turn.drive(CurveTween(curve: Curves.easeInOutCubic)),
      child: logo,
    );
  }
}
