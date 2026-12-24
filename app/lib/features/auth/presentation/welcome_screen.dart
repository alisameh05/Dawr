import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/account_entry.dart';
import 'package:dawr/features/auth/presentation/auth_app_bar.dart';
import 'package:dawr/features/auth/presentation/google_sign_in_section.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-out front door: what Dawr does, then the ways in.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({
    required this.onOpenSettings,
    required this.onGetStarted,
    required this.onSignIn,
    required this.onOpenPrivacy,
    required this.languageSwitch,
    super.key,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onGetStarted;
  final VoidCallback onSignIn;
  final VoidCallback onOpenPrivacy;

  /// Passed in because Settings owns the language choice.
  final Widget languageSwitch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isBusy = ref.watch(accountEntryProvider).isBusy;

    return Scaffold(
      key: const Key('dawr_welcome_screen'),
      appBar: AuthAppBar(
        textScaler: MediaQuery.textScalerOf(context),
        onOpenSettings: onOpenSettings,
        showAlternateName: true,
        busy: isBusy,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: PaperPassMetrics.pageMargin,
              vertical: PaperPassMetrics.md,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - PaperPassMetrics.md * 2)
                    .clamp(0.0, double.infinity),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      languageSwitch,
                      const SizedBox(height: PaperPassMetrics.lg),
                      Semantics(
                        header: true,
                        child: Text(
                          messages.welcomeTitle,
                          style: theme.textTheme.headlineLarge,
                        ),
                      ),
                      const SizedBox(height: PaperPassMetrics.xs),
                      Text(
                        messages.welcomeBody,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: PaperPassMetrics.lg),
                      const _HowItWorks(),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: PaperPassMetrics.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Opening a form sends nothing, so both work offline.
                        DawrPrimaryButton(
                          label: messages.getStartedAction,
                          onPressed: isBusy ? null : onGetStarted,
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
                        DawrSecondaryButton(
                          label: messages.signInAction,
                          onPressed: isBusy ? null : onSignIn,
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
                        GoogleSignInSection(onSignInWithEmail: onSignIn),
                        const SizedBox(height: PaperPassMetrics.sm),
                        TextButton(
                          onPressed: onOpenPrivacy,
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.onSurfaceVariant,
                            textStyle: theme.textTheme.labelMedium?.copyWith(
                              decoration: TextDecoration.underline,
                            ),
                          ),
                          child: Text(
                            messages.privacyTitle,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The three steps of a visit, drawn on a pass.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return PassSurface(
      stub: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.md,
        children: [
          for (final (icon, title, body) in [
            (
              Icons.qr_code_scanner_rounded,
              messages.welcomeScanTitle,
              messages.welcomeScanBody,
            ),
            (
              Icons.schedule_rounded,
              messages.welcomeWaitTitle,
              messages.welcomeWaitBody,
            ),
            (
              Icons.notifications_active_outlined,
              messages.welcomeCalledTitle,
              messages.welcomeCalledBody,
            ),
          ])
            MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: PaperPassMetrics.md,
                children: [
                  IconBadge(
                    icon,
                    fill: colors.passDivider,
                    foreground: colors.onPass,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onPass,
                          ),
                        ),
                        Text(
                          body,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.passMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      child: Semantics(
        header: true,
        child: Text(
          messages.welcomeHowTitle,
          style: theme.textTheme.labelLarge?.copyWith(color: colors.onPass),
        ),
      ),
    );
  }
}
