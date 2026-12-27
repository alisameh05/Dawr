import 'package:dawr/core/presentation/dawr_buttons.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Something a step has to say about the last thing the person did.
typedef DeletionNotice = ({
  String Function(AppLocalizations messages) copy,
  bool isAlert,
});

/// The frame every step of deleting an account or Organization shares. Each step
/// is a page of its own, so it starts at its [title] and not where the last was
/// scrolled to.
class DeletionPage extends StatelessWidget {
  const DeletionPage({
    required this.title,
    required this.children,
    this.appBarTitle,
    this.scaffoldKey,
    this.onClose,
    this.busy = false,
    super.key,
  });

  final String title;
  final List<Widget> children;

  /// Defaults to the account deletion title when omitted.
  final String? appBarTitle;

  /// Defaults to `Key('dawr_delete_account')` when omitted.
  final Key? scaffoldKey;

  /// Null while the deletion can't be left, which hides Back and Cancel.
  final VoidCallback? onClose;

  /// Disables them while a request of this step is pending.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final onClose = this.onClose;
    return PopScope(
      canPop: onClose != null && !busy,
      child: Scaffold(
        key: scaffoldKey ?? const Key('dawr_delete_account'),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: onClose == null
              ? null
              : IconButton(
                  onPressed: busy ? null : onClose,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: const BackButtonIcon(),
                ),
          title: Text(appBarTitle ?? messages.deleteAccountAction),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.md,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
                ...children,
                if (onClose != null)
                  DawrSecondaryButton(
                    label: messages.cancelAction,
                    onPressed: busy ? null : onClose,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One consequence line shown under an icon during a deletion flow.
class DeletionPoint extends StatelessWidget {
  const DeletionPoint({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: PaperPassMetrics.sm,
    children: [
      Icon(
        icon,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      Expanded(
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );
}
