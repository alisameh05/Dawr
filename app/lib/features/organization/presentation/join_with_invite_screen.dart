import 'package:dawr/core/core.dart';
import 'package:dawr/features/organization/presentation/invite_join.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Uppercases as typed and preserves cursor position.
final _uppercase = TextInputFormatter.withFunction((previous, typed) {
  final upper = typed.text.toUpperCase();
  return upper.length == typed.text.length
      ? typed.copyWith(text: upper)
      : typed;
});

/// Service Provider screen for redeeming an eight-character Staff invite code
/// (R-04, API-09, SC-01, SC-11).
class JoinWithInviteScreen extends ConsumerStatefulWidget {
  const JoinWithInviteScreen({required this.onBack, super.key});

  final VoidCallback onBack;

  @override
  ConsumerState<JoinWithInviteScreen> createState() =>
      _JoinWithInviteScreenState();
}

class _JoinWithInviteScreenState extends ConsumerState<JoinWithInviteScreen> {
  late final TextEditingController _code;
  bool _incomplete = false;

  /// A rate-limit deadline that had already elapsed before this screen opened,
  /// so reopening the screen does not announce an old expiry.
  DateTime? _expiredRateLimit;

  @override
  void initState() {
    super.initState();
    final invite = ref.read(inviteJoinProvider);
    _code = TextEditingController(text: invite.keptCode ?? '');
    final deadline = invite.rateLimitDeadline;
    if (inviteTimeLeft(deadline, ref.read(clockProvider)) == Duration.zero) {
      _expiredRateLimit = deadline;
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || data?.text == null) return;
    final normalized = normalizeInviteCode(data!.text!);
    _code.value = TextEditingValue(
      text: normalized,
      selection: TextSelection.collapsed(offset: normalized.length),
    );
    _onChanged();
  }

  void _onChanged() {
    if (_incomplete) setState(() => _incomplete = false);
    ref.read(inviteJoinProvider.notifier).clearFeedback();
  }

  void _submit() {
    final invite = ref.read(inviteJoinProvider);
    final offline = ref.read(offlineGuardProvider).isOffline;
    final wait = inviteTimeLeft(
      invite.rateLimitDeadline,
      ref.read(clockProvider),
    );
    if (invite is! InviteJoinIdle ||
        offline ||
        !ref.read(offlineGuardProvider).canMutate ||
        wait > Duration.zero) {
      return;
    }
    final normalized = normalizeInviteCode(_code.text);
    if (!isInviteCode(normalized)) {
      setState(() => _incomplete = true);
      return;
    }
    FocusScope.of(context).unfocus();
    ref.read(inviteJoinProvider.notifier).submit(normalized);
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(messages.localeName);
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final canMutate = ref.watch(
      offlineGuardProvider.select((status) => status.canMutate),
    );
    final invite = ref.watch(inviteJoinProvider);
    final deadline = invite.rateLimitDeadline == _expiredRateLimit
        ? null
        : invite.rateLimitDeadline;
    final wait = inviteTimeLeft(deadline, ref.read(clockProvider));
    if (wait > Duration.zero) ref.watch(inviteCountdownClockProvider);

    final isPending = invite is InviteJoinPending;
    final isCompleting = isPending || invite is InviteJoinReceipt;
    final isUnconfirmed = invite is InviteJoinUnconfirmed;
    final isAlreadyInOrg = invite is InviteJoinAlreadyInOrg;
    final isChecking =
        (invite is InviteJoinUnconfirmed &&
            invite.check == InviteMembershipCheck.running) ||
        (invite is InviteJoinAlreadyInOrg &&
            invite.check == InviteMembershipCheck.running);
    final fieldEnabled =
        !isCompleting && !isChecking && !isUnconfirmed && !isAlreadyInOrg;
    final canSubmit =
        invite is InviteJoinIdle &&
        canMutate &&
        !offline &&
        wait == Duration.zero;

    return PopScope(
      canPop: !isCompleting,
      child: Scaffold(
        key: const Key('join_with_invite_screen'),
        appBar: AppBar(
          leading: BackButton(onPressed: isCompleting ? null : widget.onBack),
          title: Text(messages.inviteJoinTitle),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.md,
              children: [
                Text(
                  messages.inviteJoinHelp,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                _InviteCodeField(
                  controller: _code,
                  enabled: fieldEnabled,
                  showIncomplete: _incomplete,
                  onPaste: fieldEnabled ? _paste : null,
                  onChanged: _onChanged,
                  onSubmitted: _submit,
                ),
                if (offline)
                  InfoNote(
                    key: const Key('invite_offline_note'),
                    icon: Icons.cloud_off_outlined,
                    text: messages.inviteJoinOffline,
                  ),
                if (deadline != null &&
                    invite is InviteJoinIdle &&
                    invite.failure == null)
                  _InviteRateLimitNotice(
                    wait: wait,
                    format: format,
                    announce: !offline,
                  ),
                if (invite is InviteJoinIdle && invite.failure != null) ...[
                  InlineStatus(
                    key: Key('invite_error_${invite.failure!.errorCode}'),
                    text: invite.failure!.errorCode == 'staff_cap_reached'
                        ? messages.inviteStaffCapReached
                        : errorPresenterFor(messages).present(invite.failure!),
                    isAlert: true,
                    isAnnounced: !offline,
                  ),
                  if (invite.failure!.errorCode == 'staff_cap_reached')
                    DawrSecondaryButton(
                      label: messages.inviteJoinBackToEntry,
                      onPressed: widget.onBack,
                    ),
                ],
                if (invite is InviteJoinIdle &&
                    invite.notMemberAfterCheck &&
                    invite.failure == null &&
                    deadline == null)
                  InlineStatus(
                    key: const Key('invite_not_member_notice'),
                    text: messages.inviteNotMemberAfterCheck,
                    isAlert: false,
                    isAnnounced: !offline,
                  ),
                if (invite is InviteJoinUnconfirmed) ...[
                  InlineStatus(
                    key: const Key('invite_unconfirmed_status'),
                    text: switch (invite.check) {
                      InviteMembershipCheck.running =>
                        messages.inviteCheckingMembership,
                      InviteMembershipCheck.failed =>
                        messages.inviteCheckMembershipFailed,
                      InviteMembershipCheck.none =>
                        messages.inviteUnconfirmedStatus,
                    },
                    isAlert: true,
                    isAnnounced: !offline,
                  ),
                  DawrPrimaryButton(
                    label: invite.check == InviteMembershipCheck.running
                        ? messages.inviteCheckingMembership
                        : messages.inviteCheckMembershipAction,
                    onPressed:
                        offline || invite.check == InviteMembershipCheck.running
                        ? null
                        : () => ref
                              .read(inviteJoinProvider.notifier)
                              .checkMembership(),
                  ),
                ],
                if (invite is InviteJoinAlreadyInOrg) ...[
                  InlineStatus(
                    key: const Key('invite_already_in_org_status'),
                    text: switch (invite.check) {
                      InviteMembershipCheck.running =>
                        messages.inviteCheckingMembership,
                      InviteMembershipCheck.failed =>
                        messages.inviteCheckMembershipFailed,
                      InviteMembershipCheck.none =>
                        invite.stillNoOrg
                            ? messages.inviteAlreadyInOrgStillNone
                            : messages.errorAlreadyInOrganization,
                    },
                    isAlert: true,
                    isAnnounced: !offline,
                  ),
                  DawrPrimaryButton(
                    label: invite.check == InviteMembershipCheck.running
                        ? messages.inviteCheckingMembership
                        : messages.inviteAlreadyInOrgAction,
                    onPressed:
                        offline || invite.check == InviteMembershipCheck.running
                        ? null
                        : () => ref
                              .read(inviteJoinProvider.notifier)
                              .goToCurrentOrganization(),
                  ),
                ],
                if (!isUnconfirmed && !isAlreadyInOrg)
                  DawrPrimaryButton(
                    label: isCompleting
                        ? messages.inviteJoiningStatus
                        : messages.inviteJoinAction,
                    onPressed: canSubmit ? _submit : null,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InviteCodeField extends StatelessWidget {
  const _InviteCodeField({
    required this.controller,
    required this.enabled,
    required this.showIncomplete,
    required this.onPaste,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final bool enabled;
  final bool showIncomplete;
  final VoidCallback? onPaste;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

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
              key: const Key('invite_code_field'),
              style: PaperPassTypography.identifier,
              controller: controller,
              enabled: enabled,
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
                final typed = value ?? '';
                if (disallowedInviteCodeCharacter(typed)
                    case final character?) {
                  return character.trim().isEmpty
                      ? m.inviteCodeDisallowedSpace
                      : m.inviteCodeDisallowed(format.identifier(character));
                }
                if (isQueueLengthCode(typed)) {
                  return m.inviteCodeQueueLength;
                }
                return showIncomplete && !isInviteCode(typed)
                    ? m.inviteCodeIncomplete
                    : null;
              },
              decoration: InputDecoration(
                labelText: m.inviteCodeLabel,
                hintText: m.inviteCodeHint(format.identifier('W4L9R2NP')),
                hintTextDirection: TextDirection.ltr,
                errorMaxLines: 6,
                suffixIcon: IconButton(
                  tooltip: m.ticketPaste,
                  onPressed: onPaste,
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

/// Follows `join_cooldown` (`RateLimitNotice`): announces once when limited
/// and once when the countdown ends, never on every tick.
class _InviteRateLimitNotice extends StatelessWidget {
  const _InviteRateLimitNotice({
    required this.wait,
    required this.format,
    required this.announce,
  });

  final Duration wait;
  final PaperPassFormat format;
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final waiting = wait > Duration.zero;
    return Column(
      key: const Key('invite_rate_limit_notice'),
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
