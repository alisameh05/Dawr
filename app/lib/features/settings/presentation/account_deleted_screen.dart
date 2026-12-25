import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/deletion_page.dart';
import 'package:dawr/features/settings/presentation/language_switch.dart';
import 'package:dawr/features/settings/presentation/status_news.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The receipt of a deletion, shown signed out. Leaving it ends it.
class AccountDeletedScreen extends ConsumerStatefulWidget {
  const AccountDeletedScreen({
    required this.onSignIn,
    required this.onOpenPrivacy,
    required this.onClose,
    super.key,
  });

  final VoidCallback onSignIn;
  final VoidCallback onOpenPrivacy;

  /// System Back, which has nothing beneath to return to.
  final VoidCallback onClose;

  @override
  ConsumerState<AccountDeletedScreen> createState() =>
      _AccountDeletedScreenState();
}

class _AccountDeletedScreenState extends ConsumerState<AccountDeletedScreen> {
  /// Kept here because leaving forgets it while this is still on its way out.
  late final DeletionReceipt? _receipt = switch (ref.read(
    accountDeletionProvider,
  )) {
    final DeletionReceipt receipt => receipt,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final receipt = _receipt;
    if (receipt == null) return const Scaffold();
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(messages.localeName);
    final canceled = receipt.canceledTickets;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, _) => widget.onClose(),
      child: Scaffold(
        key: const Key('dawr_account_deleted'),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.md,
              children: [
                const LanguageSwitch(),
                Semantics(
                  header: true,
                  child: Text(
                    messages.accountDeletedTitle,
                    style: theme.textTheme.headlineLarge,
                  ),
                ),
                StatusNews(
                  builder: (_, isNews) => InlineStatus(
                    text: messages.accountDeletedBody,
                    isAlert: false,
                    isAnnounced: isNews,
                  ),
                ),
                if (receipt.role == AccountRole.customer) ...[
                  DeletionPoint(
                    icon: Icons.confirmation_number_outlined,
                    text: canceled == null
                        ? messages.accountDeletedTicketsUnknown
                        : messages.accountDeletedTickets(
                            canceled,
                            format.count(canceled),
                          ),
                  ),
                  DeletionPoint(
                    icon: Icons.visibility_off_outlined,
                    text: messages.accountDeletedHistory,
                  ),
                ],
                DeletionPoint(
                  icon: Icons.schedule_rounded,
                  text: messages.deleteAccountErasure(
                    format.count(accountErasureWindow.inHours),
                  ),
                ),
                DawrPrimaryButton(
                  label: messages.signInAction,
                  onPressed: widget.onSignIn,
                ),
                DawrSecondaryButton(
                  label: messages.privacyTitle,
                  onPressed: widget.onOpenPrivacy,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
