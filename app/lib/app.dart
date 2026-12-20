import 'package:dawr/core/core.dart';
import 'package:dawr/features/settings/settings.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Root widget for the DAWR mobile application.
class DawrApp extends ConsumerWidget {
  const DawrApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
      themeAnimationDuration:
          MediaQuery.maybeDisableAnimationsOf(context) == true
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
            child: child!,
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
