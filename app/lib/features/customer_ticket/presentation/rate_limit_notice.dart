import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// A rate limit next to the button it holds back. Only the unchanging title is
/// announced, not each tick.
class RateLimitNotice extends StatelessWidget {
  const RateLimitNotice({required this.wait, super.key});

  final Duration wait;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.sm,
      children: [
        InlineStatus(text: messages.joinRateLimitTitle, isAlert: true),
        Text(
          messages.joinRetryIn(format.identifier(format.countdown(wait))),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
