import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/features/auth/presentation/google_sign_in_button.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Signed-out Welcome placeholder replaced by full Auth UI in SPEC-3.2.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({required this.onOpenSettings, super.key});

  final VoidCallback onOpenSettings;

  Future<void> _signInWithGoogle(BuildContext context, WidgetRef ref) async {
    if (!ref.read(offlineGuardProvider).canMutate) return;
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on ApiFailure catch (failure) {
      if (!context.mounted) return;
      final copy = errorPresenterFor(AppLocalizations.of(context)!)
          .present(failure);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(copy)));
    }
  }

  void _showPlaceholderNotice(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(messages.authPlaceholderAction)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canMutate = ref.watch(offlineGuardProvider).canMutate;

    return Scaffold(
      key: const Key('dawr_welcome_screen'),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: PaperPassMetrics.sm),
            child: TextButton.icon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.settings_outlined, size: 20),
              label: Text(messages.settingsTitle),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurface,
                minimumSize: const Size(
                  PaperPassMetrics.minimumTarget,
                  PaperPassMetrics.minimumTarget,
                ),
                textStyle: theme.textTheme.labelLarge,
              ),
            ),
          ),
        ],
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
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const SizedBox(height: PaperPassMetrics.lg),
                      const DawrLogo(size: 56),
                      const SizedBox(height: PaperPassMetrics.md),
                      Wrap(
                        spacing: PaperPassMetrics.sm,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            messages.appName,
                            style: theme.textTheme.headlineLarge,
                          ),
                          Text(
                            messages.alternateAppName,
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: PaperPassMetrics.sm),
                      Semantics(
                        header: true,
                        child: Text(
                          messages.welcomeTitle,
                          style: theme.textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: PaperPassMetrics.xs),
                      Text(
                        messages.welcomeBody,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: PaperPassMetrics.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        GoogleSignInButton(
                          onPressed: canMutate
                              ? () => _signInWithGoogle(context, ref)
                              : null,
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
                        DawrSecondaryButton(
                          label: messages.signInWithEmail,
                          onPressed: canMutate
                              ? () => _showPlaceholderNotice(context)
                              : null,
                        ),
                        const SizedBox(height: PaperPassMetrics.sm),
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
