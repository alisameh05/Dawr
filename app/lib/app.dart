import 'package:dawr/core/core.dart';
import 'package:dawr/features/settings/settings.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Root widget for the DAWR mobile application.
class DawrApp extends ConsumerStatefulWidget {
  const DawrApp({super.key});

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
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appName,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: preferences?.locale,
      localeListResolutionCallback: (locales, _) =>
          Locale(locales?.firstOrNull?.languageCode == 'ar' ? 'ar' : 'en'),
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
            child: StartupGate(child: child!),
          ),
        );
      },
      home: Builder(
        builder: (context) => LaunchScreen(
          onOpenSettings: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const SettingsScreen()),
          ),
        ),
      ),
    );
  }
}
