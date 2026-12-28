import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/dawr_buttons.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/features/queue_ops/presentation/queue_ops_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One secondary desk action shown beside the primary action.
typedef DockAction = ({
  Key key,
  String label,
  VoidCallback? onPressed,
  bool destructive,
});

/// The Staff action dock (DESIGN.md §9): the primary action stays fixed at the
/// bottom of the desk while the waiting rows scroll and update above it.
/// Mark Absent and Close Queue sit apart from it.
///
/// Every control is disabled when [enabled] is false, which the desk derives
/// from `queueOpsCanMutateProvider` (the offline seam).
class StaffActionDock extends StatelessWidget {
  const StaffActionDock({
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondary,
    required this.enabled,
    required this.maxHeight,
    this.statusNote,
    super.key,
  });

  /// Label of the primary action, or `null` when the desk has none.
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final List<DockAction> secondary;
  final bool enabled;

  /// Optional non-live-region explanation shown above the primary action
  /// (for example why walk-ins or offline actions are disabled).
  final String? statusNote;

  /// Tallest the dock may grow; beyond it the dock content scrolls.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final normal = secondary.where((action) => !action.destructive).toList();
    final destructive = secondary.where((action) => action.destructive);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: messages.staffActionDockLabel,
      child: Material(
        key: const Key('staff_action_dock'),
        color: scheme.surface,
        elevation: 0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Secondary actions scroll when large text leaves no room,
                  // so the primary action below is always on screen.
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (normal.isNotEmpty) ...[
                            Wrap(
                              spacing: PaperPassMetrics.sm,
                              runSpacing: PaperPassMetrics.sm,
                              children: [
                                for (final action in normal)
                                  DawrSecondaryButton(
                                    key: action.key,
                                    label: action.label,
                                    onPressed: enabled
                                        ? action.onPressed
                                        : null,
                                  ),
                              ],
                            ),
                            const SizedBox(height: PaperPassMetrics.sm),
                          ],
                          if (destructive.isNotEmpty) ...[
                            Wrap(
                              spacing: PaperPassMetrics.sm,
                              runSpacing: PaperPassMetrics.sm,
                              children: [
                                for (final action in destructive)
                                  DawrDestructiveButton(
                                    key: action.key,
                                    label: action.label,
                                    onPressed: enabled
                                        ? action.onPressed
                                        : null,
                                  ),
                              ],
                            ),
                            const SizedBox(height: PaperPassMetrics.md),
                          ],
                          if (statusNote case final note?) ...[
                            Text(
                              note,
                              key: const Key('staff_dock_status_note'),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: PaperPassMetrics.sm),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // Last, so the primary action keeps its place while the
                  // secondary actions above it change with the desk state.
                  DawrPrimaryButton(
                    key: const Key('staff_primary_action'),
                    label: primaryLabel ?? messages.staffNoActiveTicket,
                    onPressed: enabled && primaryLabel != null
                        ? onPrimary
                        : null,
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

/// Collects an optional walk-in label and sends it through [submit].
///
/// [submit] resolves to `null` when the Walk-in was added, else the failure
/// text. The sheet then stays open with that text so the same submission can
/// be retried; it closes itself on success.
Future<void> showWalkInSheet(
  BuildContext context, {
  required Future<String?> Function(String label) submit,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _WalkInSheet(submit: submit),
);

class _WalkInSheet extends ConsumerStatefulWidget {
  const _WalkInSheet({required this.submit});

  final Future<String?> Function(String label) submit;

  @override
  ConsumerState<_WalkInSheet> createState() => _WalkInSheetState();
}

class _WalkInSheetState extends ConsumerState<_WalkInSheet> {
  final _controller = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || !ref.read(queueOpsCanMutateProvider)) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await widget.submit(_controller.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _sending = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final enabled = ref.watch(queueOpsCanMutateProvider);
    return SingleChildScrollView(
      key: const Key('staff_walkin_sheet'),
      padding: EdgeInsets.only(
        left: PaperPassMetrics.pageMargin,
        right: PaperPassMetrics.pageMargin,
        bottom: MediaQuery.viewInsetsOf(context).bottom + PaperPassMetrics.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              messages.staffWalkInTitle,
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.md),
          TextField(
            key: const Key('staff_walkin_label'),
            controller: _controller,
            maxLength: walkInLabelMaxLength,
            inputFormatters: [
              LengthLimitingTextInputFormatter(walkInLabelMaxLength),
            ],
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: messages.staffWalkInLabelField,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            messages.staffWalkInHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          if (_error case final error?) ...[
            Semantics(
              role: SemanticsRole.alert,
              container: true,
              child: Text(
                error,
                key: const Key('staff_walkin_error'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.sm),
          ],
          const SizedBox(height: PaperPassMetrics.md),
          DawrPrimaryButton(
            key: const Key('staff_walkin_submit'),
            label: messages.staffWalkInSubmit,
            onPressed: enabled && !_sending ? _send : null,
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          DawrSecondaryButton(
            key: const Key('staff_sheet_cancel'),
            label: messages.staffSheetCancel,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Confirms marking [ticketLabel] absent (C6); resolves to `true` on confirm.
Future<bool> showMarkAbsentSheet(
  BuildContext context, {
  required String ticketLabel,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _ConfirmSheet(
      key: const Key('staff_absent_sheet'),
      title: (messages) => messages.staffAbsentTitle(ticketLabel),
      body: (messages) => messages.staffAbsentBody,
      confirmLabel: (messages) => messages.staffActionMarkAbsent,
    ),
  );
  return confirmed ?? false;
}

class _ConfirmSheet extends ConsumerWidget {
  const _ConfirmSheet({
    required this.title,
    required this.body,
    required this.confirmLabel,
    super.key,
  });

  final String Function(AppLocalizations) title;
  final String Function(AppLocalizations) body;
  final String Function(AppLocalizations) confirmLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final enabled = ref.watch(queueOpsCanMutateProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PaperPassMetrics.pageMargin,
        0,
        PaperPassMetrics.pageMargin,
        PaperPassMetrics.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title(messages), style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          Text(body(messages), style: theme.textTheme.bodyMedium),
          const SizedBox(height: PaperPassMetrics.lg),
          DawrDestructiveButton(
            key: const Key('staff_sheet_confirm'),
            label: confirmLabel(messages),
            onPressed: enabled ? () => Navigator.of(context).pop(true) : null,
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          DawrSecondaryButton(
            key: const Key('staff_sheet_cancel'),
            label: messages.staffAbsentKeep,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}
