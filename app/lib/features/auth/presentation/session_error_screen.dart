import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_app_bar.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shown when the signed-in account's profile could not be read, so the app
/// knows neither its role nor whether it is registered.
class SessionErrorScreen extends ConsumerStatefulWidget {
  const SessionErrorScreen({required this.onOpenSettings, super.key});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<SessionErrorScreen> createState() => _SessionErrorScreenState();
}

class _SessionErrorScreenState extends ConsumerState<SessionErrorScreen> {
  bool _signingOut = false;
  Object? _failure;

  /// Leaves the unreadable account first; the router then opens sign-in.
  Future<void> _signIn() async {
    if (_signingOut || ref.read(offlineGuardProvider).isOffline) return;
    setState(() {
      _signingOut = true;
      _failure = null;
    });
    Object? failure;
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    setState(() {
      _signingOut = false;
      _failure = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // The failed read itself rules out canMutate here.
    final isOffline = ref.watch(offlineGuardProvider).isOffline;
    final failure = _failure;
    return Scaffold(
      key: const Key('dawr_session_error'),
      appBar: AuthAppBar(
        textScaler: MediaQuery.textScalerOf(context),
        onOpenSettings: widget.onOpenSettings,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: PaperPassMetrics.lg),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: IconBadge(
                  Icons.error_outline_rounded,
                  fill: scheme.surfaceContainer,
                  foreground: scheme.error,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.md),
              Semantics(
                header: true,
                child: Text(
                  messages.sessionErrorTitle,
                  style: theme.textTheme.headlineLarge,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.sm),
              // An alert may not be a live region itself, so the text is.
              Semantics(
                role: SemanticsRole.alert,
                container: true,
                explicitChildNodes: true,
                child: Semantics(
                  // A newer failure below is announced instead.
                  liveRegion: failure == null,
                  child: Text(
                    messages.sessionErrorBody,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: PaperPassMetrics.xl),
              if (failure != null) ...[
                InlineStatus(
                  text: failureCopy(messages, failure),
                  isAlert: true,
                ),
                const SizedBox(height: PaperPassMetrics.md),
              ],
              if (isOffline) ...[
                InfoNote(
                  icon: Icons.cloud_off_outlined,
                  text: messages.signInOffline,
                ),
                const SizedBox(height: PaperPassMetrics.md),
              ],
              DawrPrimaryButton(
                label: messages.retryAction,
                onPressed: _signingOut
                    ? null
                    : () => ref.invalidate(userProfileProvider),
              ),
              const SizedBox(height: PaperPassMetrics.sm),
              DawrSecondaryButton(
                label: messages.signInAction,
                onPressed: isOffline || _signingOut ? null : _signIn,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
