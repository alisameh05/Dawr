import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/settings/settings.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Root widget for the DAWR mobile application.
class DawrApp extends ConsumerStatefulWidget {
  const DawrApp({this.debugTools, super.key});

  /// Wraps the whole app, including the startup gate and offline banner, with
  /// debug-only tools. `main` passes it in debug builds only.
  final Widget Function({required Widget child})? debugTools;

  @override
  ConsumerState<DawrApp> createState() => _DawrAppState();
}

class _DawrAppState extends ConsumerState<DawrApp> with WidgetsBindingObserver {
  late bool _disableAnimations;

  @override
  void initState() {
    super.initState();
    _disableAnimations = _readDisableAnimations();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAccessibilityFeatures() {
    final next = _readDisableAnimations();
    if (next != _disableAnimations) {
      setState(() => _disableAnimations = next);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  static bool _readDisableAnimations() => WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(displayPreferencesProvider).value;
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      routerConfig: router,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appName,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: preferences?.locale,
      localeListResolutionCallback: (locales, _) =>
          resolveDeviceLocale(locales),
      debugShowCheckedModeBanner: false,
      theme: PaperPassTheme.light,
      darkTheme: PaperPassTheme.dark,
      themeMode: preferences?.appearance ?? ThemeMode.system,
      themeAnimationDuration: _disableAnimations
          ? Duration.zero
          : PaperPassMetrics.stateChange,
      themeAnimationCurve: PaperPassMetrics.stateChangeCurve,
      builder: (context, child) {
        final theme = Theme.of(context);
        final shell = Column(
          // Paint banners after the Navigator so a route's modal
          // semantics cannot hide their live regions from TalkBack.
          verticalDirection: VerticalDirection.up,
          children: [
            Expanded(
              child: StartupGate(
                // Inside the gate, so a blocked app sends nothing.
                child: AccountLanguageKeeper(
                  child: Column(
                    verticalDirection: VerticalDirection.up,
                    children: [
                      Expanded(child: child!),
                      const CustomerAlerts(),
                    ],
                  ),
                ),
              ),
            ),
            const OfflineBanner(),
          ],
        );
        final iconBrightness = theme.brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarBrightness: theme.brightness,
            statusBarIconBrightness: iconBrightness,
            statusBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: iconBrightness,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarContrastEnforced: false,
          ),
          child: Theme(
            data: PaperPassTypography.localize(
              theme,
              Localizations.localeOf(context),
            ),
            child: widget.debugTools?.call(child: shell) ?? shell,
          ),
        );
      },
    );
  }
}
