import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Leaves an account that has no shell of its own yet.
class SignOutButton extends ConsumerWidget {
  const SignOutButton({this.enabled = true, super.key}) : isCancel = false;

  /// Signing out as a way to back out of a step that was just started.
  const SignOutButton.cancel({this.enabled = true, super.key})
    : isCancel = true;

  final bool enabled;
  final bool isCancel;

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    if (!ref.read(offlineGuardProvider).canMutate) return;
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (failure) {
      if (!context.mounted) return;
      final copy = failureCopy(AppLocalizations.of(context)!, failure);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(copy)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final onPressed = enabled && ref.watch(offlineGuardProvider).canMutate
        ? () => _signOut(context, ref)
        : null;
    return isCancel
        ? DawrSecondaryButton(
            label: messages.cancelAction,
            onPressed: onPressed,
          )
        : DawrDestructiveButton(
            label: messages.signOutAction,
            onPressed: onPressed,
          );
  }
}
