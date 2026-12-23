import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The localized copy for a failed Ticket read or command.
String ticketErrorMessage(BuildContext context, Object error) {
  final messages = AppLocalizations.of(context)!;
  return error is ApiFailure
      ? errorPresenterFor(messages).present(error)
      : messages.errorGeneric;
}

/// Warns a Waiting Customer whose app is offline. Not a live region, because
/// the offline banner already announces the outage.
class MayHaveBeenCalledNote extends StatelessWidget {
  const MayHaveBeenCalledNote({super.key});

  @override
  Widget build(BuildContext context) => InfoNote(
    icon: Icons.warning_amber_rounded,
    text: AppLocalizations.of(context)!.ticketMayHaveBeenCalled,
    warning: true,
  );
}

/// Offline with nothing cached, which is not the same as having no Ticket.
class NoSavedTicketsState extends StatelessWidget {
  const NoSavedTicketsState({super.key});

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return TicketMessageState(
      icon: Icons.cloud_off_outlined,
      title: messages.ticketNoSavedTitle,
      body: messages.ticketNoSavedBody,
      // The offline banner speaks for the outage.
      announce: false,
    );
  }
}

/// Signing out is what lets the Customer sign in again. It needs a connection
/// but not the guard's permission for Queue commands, which the refused read
/// keeps locked.
class SessionExpiredState extends ConsumerStatefulWidget {
  const SessionExpiredState({super.key});

  @override
  ConsumerState<SessionExpiredState> createState() =>
      _SessionExpiredStateState();
}

class _SessionExpiredStateState extends ConsumerState<SessionExpiredState> {
  bool _signingOut = false;

  Future<void> _signIn() async {
    if (_signingOut || ref.read(offlineGuardProvider).isOffline) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ticketErrorMessage(context, error))),
      );
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    return TicketMessageState(
      icon: Icons.lock_outline,
      title: messages.ticketSessionExpiredTitle,
      body: messages.ticketSessionExpiredBody,
      actions: [
        DawrPrimaryButton(
          label: messages.ticketSignIn,
          onPressed: _signingOut || offline ? null : _signIn,
        ),
      ],
    );
  }
}
