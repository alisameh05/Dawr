import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/deletion_page.dart';
import 'package:dawr/features/settings/presentation/status_news.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The deletion was sent. Nothing can be done or left until it is answered.
class DeletionPendingView extends StatelessWidget {
  const DeletionPendingView({super.key});

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return DeletionPage(
      title: messages.deleteAccountTitle,
      children: [
        StatusNews(
          builder: (_, isNews) => InlineStatus(
            text: messages.deleteAccountPending,
            isAlert: false,
            isAnnounced: isNews,
          ),
        ),
        Text(messages.deleteAccountPendingBody),
      ],
    );
  }
}

/// The deletion was sent and its reply never came. Only reading the account
/// tells what happened.
class DeletionUnconfirmedView extends ConsumerWidget {
  const DeletionUnconfirmedView({
    required this.check,
    required this.isSigningOut,
    required this.onCheck,
    super.key,
  });

  final DeletionCheck check;

  /// Rules out a check, which could take the sign-out for a deleted account.
  final bool isSigningOut;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final isOffline = ref.watch(offlineGuardProvider).isOffline;
    final isChecking = check == DeletionCheck.running;
    final found = switch (check) {
      DeletionCheck.none => null,
      DeletionCheck.running => messages.deleteAccountCheckPending,
      DeletionCheck.failed => messages.deleteAccountCheckFailed,
      DeletionCheck.unfinished => messages.deleteAccountUnfinished,
    };
    return DeletionPage(
      title: messages.deleteAccountUnknownTitle,
      children: [
        StatusNews(
          status: check,
          builder: (_, isNews) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              InlineStatus(
                text: messages.deleteAccountUnknownBody,
                isAlert: true,
                isAnnounced: isNews && found == null,
              ),
              if (found != null)
                InlineStatus(
                  text: found,
                  isAlert: check == DeletionCheck.failed,
                  isAnnounced: isNews,
                ),
            ],
          ),
        ),
        // The app's offline banner already announces the change.
        if (isOffline)
          InfoNote(
            icon: Icons.cloud_off_outlined,
            text: messages.deleteAccountCheckOffline,
          ),
        DawrPrimaryButton(
          label: isChecking
              ? messages.deleteAccountCheckPending
              : messages.deleteAccountCheckAction,
          onPressed: isChecking || isSigningOut || isOffline ? null : onCheck,
        ),
        // Without it, a check that never settles anything would trap the
        // person here, as when their sign-in has ended.
        if (check == DeletionCheck.failed || check == DeletionCheck.unfinished)
          SignOutButton(
            enabled: !isSigningOut,
            signOut: ref.read(accountDeletionProvider.notifier).signOut,
          ),
      ],
    );
  }
}
