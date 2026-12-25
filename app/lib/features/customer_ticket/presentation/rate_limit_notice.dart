import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// A rate limit next to the button it holds back. What is announced changes
/// only once, when the [wait] is over; the ticking line is not live.
class RateLimitNotice extends StatelessWidget {
  const RateLimitNotice({required this.wait, this.announce = true, super.key});

  final Duration wait;

  /// False when something else speaks for this state.
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final waiting = wait > Duration.zero;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.sm,
      children: [
        InlineStatus(
          text: waiting ? messages.joinRateLimitTitle : messages.joinRetryNow,
          isAlert: waiting,
          isAnnounced: announce,
        ),
        if (waiting)
          Text(
            messages.joinRetryIn(format.isolatedCountdown(wait)),
            textAlign: TextAlign.center,
          ),
      ],
    );
  }
}
