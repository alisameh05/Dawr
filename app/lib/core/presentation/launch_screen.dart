import 'package:dawr/core/presentation/dawr_logo.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// The first Flutter surface after the native launch screen.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final messages =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));

    return Scaffold(
      bottomNavigationBar: onOpenSettings == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  heightFactor: 1,
                  child: TextButton(
                    onPressed: onOpenSettings,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                      textStyle: textTheme.labelLarge,
                    ),
                    child: Text(messages.settingsTitle),
                  ),
                ),
              ),
            ),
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
      if (mounted && _turn.isDismissed) _turn.forward();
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
  Widget build(BuildContext context) => RotationTransition(
    turns: _turn.drive(CurveTween(curve: Curves.easeInOutCubic)),
    child: DawrLogo(size: 64, semanticLabel: widget.label),
  );
}
