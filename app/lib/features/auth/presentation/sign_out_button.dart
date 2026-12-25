import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Signs out and says so if that fails. The router leaves the screen.
class SignOutButton extends ConsumerStatefulWidget {
  const SignOutButton({this.enabled = true, this.signOut, super.key})
    : isCancel = false;

  /// Signing out as a way to back out of a step that was just started.
  const SignOutButton.cancel({this.enabled = true, super.key})
    : isCancel = true,
      signOut = null;

  final bool enabled;
  final bool isCancel;

  /// Replaces the plain sign-out where the app has more to let go of.
  final Future<void> Function()? signOut;

  @override
  ConsumerState<SignOutButton> createState() => _SignOutButtonState();
}

class _SignOutButtonState extends ConsumerState<SignOutButton> {
  bool _signingOut = false;

  Future<void> _signOut() async {
    if (_signingOut || ref.read(offlineGuardProvider).isOffline) return;
    setState(() => _signingOut = true);
    try {
      await (widget.signOut ?? ref.read(authRepositoryProvider).signOut)();
    } catch (failure) {
      if (!mounted) return;
      final copy = failureCopy(AppLocalizations.of(context)!, failure);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(copy)));
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    // A refused read rules out canMutate, but must not keep anyone signed in.
    final isOffline = ref.watch(offlineGuardProvider).isOffline;
    final onPressed = widget.enabled && !_signingOut && !isOffline
        ? _signOut
        : null;
    return widget.isCancel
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
