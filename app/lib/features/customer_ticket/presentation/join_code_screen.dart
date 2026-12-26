import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/presentation/join_rate_limits.dart';
import 'package:dawr/features/customer_ticket/presentation/rate_limit_notice.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Code entry. It sends nothing itself: [onPreview] looks the code up.
class JoinCodeScreen extends ConsumerStatefulWidget {
  const JoinCodeScreen({
    required this.onBack,
    required this.onPreview,
    super.key,
  });

  final VoidCallback onBack;
  final ValueChanged<String> onPreview;

  @override
  ConsumerState<JoinCodeScreen> createState() => _JoinCodeScreenState();
}

class _JoinCodeScreenState extends ConsumerState<JoinCodeScreen> {
  final _code = TextEditingController();

  /// Set by a submit of an unfinished code, until it is edited.
  bool _incomplete = false;

  /// A lookup limit that had run out before this screen opened, which is not
  /// told of.
  DateTime? _over;

  @override
  void initState() {
    super.initState();
    final repo = ref.read(customerTicketRepositoryProvider);
    if (repo == null) return;
    final deadline = ref.read(joinRateLimitsProvider(repo)).lookup;
    if (timeLeft(deadline, ref.read(clockProvider)) == Duration.zero) {
      _over = deadline;
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final repo = ref.read(customerTicketRepositoryProvider);
    if (repo == null ||
        ref.read(offlineGuardProvider).isOffline ||
        ref.read(joinRateLimitsProvider(repo).notifier).lookupWait >
            Duration.zero) {
      return;
    }
    if (isInviteCode(_code.text)) return;
    if (!isQueueCode(_code.text)) {
      setState(() => _incomplete = true);
      return;
    }
    FocusScope.of(context).unfocus();
    widget.onPreview(normalizeQueueCode(_code.text));
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final repo = ref.watch(customerTicketRepositoryProvider);
    final limit = repo == null
        ? null
        : ref.watch(joinRateLimitsProvider(repo)).lookup;
    final deadline = limit == _over ? null : limit;
    final wait = timeLeft(deadline, ref.read(clockProvider));
    if (wait > Duration.zero) ref.watch(ticketClockProvider);
    final looksLikeInvite = isInviteCode(_code.text);
    return Scaffold(
      key: const Key('join_code_screen'),
      appBar: AppBar(
        leading: BackButton(onPressed: widget.onBack),
        title: Text(messages.joinCodeTitle),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              Text(messages.joinCodeHelp),
              QueueCodeField(
                controller: _code,
                showIncomplete: _incomplete,
                suppressErrors: looksLikeInvite,
                onChanged: () => setState(() => _incomplete = false),
                onSubmitted: _submit,
              ),
              if (looksLikeInvite) ...[
                InlineStatus(
                  key: const Key('customer_invite_guard'),
                  text: messages.errorCustomerCannotRedeemInvite,
                  isAlert: true,
                  isAnnounced: !offline,
                ),
                const SignOutButton(),
              ],
              // The offline banner announces the outage itself.
              if (offline) Text(messages.joinCodeOffline),
              if (deadline != null && !looksLikeInvite)
                RateLimitNotice(wait: wait, announce: !offline),
              DawrPrimaryButton(
                label: messages.joinPreviewAction,
                onPressed: offline || looksLikeInvite || wait > Duration.zero
                    ? null
                    : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
