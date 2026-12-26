import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/domain/queue_code.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Uppercases as typed and leaves the cursor where it was.
final _uppercase = TextInputFormatter.withFunction((previous, typed) {
  final upper = typed.text.toUpperCase();
  return upper.length == typed.text.length
      ? typed.copyWith(text: upper)
      : typed;
});

/// The one field for a Fallback Queue Code. A character no code contains is
/// named at once; a code too short or long only once [showIncomplete].
class QueueCodeField extends StatelessWidget {
  const QueueCodeField({
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    this.showIncomplete = false,
    this.suppressErrors = false,
    super.key,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final bool showIncomplete;

  /// True when an outer guard (such as the R-01 Staff invite message) owns the
  /// feedback for the current value.
  final bool suppressErrors;

  @override
  Widget build(BuildContext context) {
    final m = AppLocalizations.of(context)!;
    final format = PaperPassFormat(m.localeName);
    return Focus(
      canRequestFocus: false,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          return PaperPassTheme.focusRing(
            Theme.of(context).colorScheme.surface,
            TextFormField(
              style: PaperPassTypography.identifier,
              controller: controller,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              textDirection: TextDirection.ltr,
              inputFormatters: [_uppercase],
              textInputAction: TextInputAction.done,
              onChanged: (_) => onChanged(),
              onFieldSubmitted: (_) => onSubmitted(),
              autovalidateMode: AutovalidateMode.always,
              validator: (value) {
                if (suppressErrors) return null;
                final typed = value ?? '';
                if (disallowedQueueCodeCharacter(typed) case final character?) {
                  return m.joinCodeDisallowed(format.identifier(character));
                }
                return showIncomplete && !isQueueCode(typed)
                    ? m.ticketInvalid
                    : null;
              },
              decoration: InputDecoration(
                labelText: m.ticketCode,
                hintText: m.ticketDemo(format.identifier('K7M4P9')),
                hintTextDirection: TextDirection.ltr,
                errorMaxLines: 6,
                suffixIcon: IconButton(
                  tooltip: m.ticketPaste,
                  onPressed: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    if (!context.mounted || data?.text == null) return;
                    controller.text = normalizeQueueCode(data!.text!);
                    onChanged();
                  },
                  icon: const Icon(Icons.content_paste_rounded),
                ),
              ),
            ),
            focused: focused,
          );
        },
      ),
    );
  }
}
