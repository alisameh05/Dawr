import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class QueueCodeField extends StatelessWidget {
  const QueueCodeField({
    required this.controller,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final m = AppLocalizations.of(context)!;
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
              enabled: enabled,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              textDirection: TextDirection.ltr,
              onChanged: (_) => onChanged(),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (value) =>
                  RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$')
                      .hasMatch(value!.trim().toUpperCase())
                  ? null
                  : m.ticketInvalid,
              decoration: InputDecoration(
                labelText: m.ticketCode,
                hintText: m.ticketDemo(
                  PaperPassFormat(m.localeName).identifier('K7M4P9'),
                ),
                hintTextDirection: TextDirection.ltr,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                errorMaxLines: 6,
                suffixIcon: IconButton(
                  tooltip: m.ticketPaste,
                  onPressed: !enabled
                      ? null
                      : () async {
                          final data = await Clipboard.getData(
                            Clipboard.kTextPlain,
                          );
                          if (!context.mounted || data?.text == null) return;
                          controller.text = data!.text!.trim().toUpperCase();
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
