import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/deletion_blocked_views.dart';
import 'package:dawr/features/settings/presentation/deletion_facts.dart';
import 'package:dawr/features/settings/presentation/deletion_form_view.dart';
import 'package:dawr/features/settings/presentation/deletion_outcome_views.dart';
import 'package:dawr/features/settings/presentation/deletion_page.dart';
import 'package:dawr/features/settings/presentation/deletion_sign_in_view.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Deletes the signed-in account (PRD R-02): what it changes, a recent sign-in,
/// the typed confirmation and then the outcome.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({
    required this.onClose,
    this.onDeleteOrganization,
    super.key,
  });

  final VoidCallback onClose;
  final VoidCallback? onDeleteOrganization;

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen>
    with WidgetsBindingObserver {
  final _phrase = TextEditingController();

  /// When the person last proved who they are, by this device's clock once they
  /// did so here.
  DateTime? _signedInAt;
  Timer? _expiry;
  bool _needsSignIn = false;

  /// The server found an Organization this device doesn't know of.
  bool _ownsOrganization = false;
  DeletionNotice? _notice;

  /// Whether the step on screen replaced another one, which is news.
  bool _hasMoved = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _signedInAt = ref.read(authRepositoryProvider).currentUser?.lastAuthAt;
    _reviewSignIn();
    // The step it opens with is not a change.
    _hasMoved = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(_reviewSignIn);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiry?.cancel();
    _phrase.dispose();
    super.dispose();
  }

  /// Asks for a new sign-in once the last one is too old, and otherwise looks
  /// again the moment it will be.
  void _reviewSignIn() {
    final signedInAt = _signedInAt;
    if (signedInAt == null || _needsSignIn) return;
    final now = ref.read(clockProvider).now();
    if (!isRecentSignIn(signedInAt, now)) return _requireSignIn();
    _expiry?.cancel();
    _expiry = Timer(
      recentSignInWindow -
          now.difference(signedInAt) +
          const Duration(milliseconds: 1),
      () => setState(_reviewSignIn),
    );
  }

  void _requireSignIn() {
    _expiry?.cancel();
    _needsSignIn = true;
    _notice = null;
    _hasMoved = true;
    _phrase.clear();
  }

  /// Can come after the sign-in step made way for a failed check.
  void _signedInAgain() {
    if (!mounted) return;
    setState(() {
      _needsSignIn = false;
      _signedInAt = ref.read(clockProvider).now();
      _notice = (copy: _signedInCopy, isAlert: false);
      _reviewSignIn();
    });
  }

  Future<void> _submit() async {
    setState(_reviewSignIn);
    if (_needsSignIn ||
        _phrase.text != AuthContractLimits.deleteConfirmPhrase ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    setState(() {
      _notice = null;
      _hasMoved = false;
    });
    await ref.read(accountDeletionProvider.notifier).submit(_phrase.text);
  }

  /// Says how a deletion ended that left the account in place.
  void _showOutcome(DeletionIdle outcome) {
    if (outcome.refusal case final refusal?) {
      _explain(refusal);
    } else if (outcome.stillExists) {
      _phrase.clear();
      // This can end at the sign-in step, which has to say it as well.
      _reviewSignIn();
      _notice = (copy: _stillExistsCopy, isAlert: true);
    }
  }

  void _explain(Object failure) {
    switch (failure) {
      case ApiFailure(errorCode: 'reauth_required'):
        _requireSignIn();
      case ApiFailure(errorCode: 'org_must_be_deleted'):
        _ownsOrganization = true;
        _hasMoved = true;
      default:
        _notice = (
          copy: (messages) => failureCopy(messages, failure),
          isAlert: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    // Only a change is told, so a screen opened later repeats nothing. A link
    // may have replaced the screen that sent the deletion, so the outcome can't
    // come back through that one.
    ref.listen(accountDeletionProvider, (_, next) {
      if (next is DeletionIdle) setState(() => _showOutcome(next));
    });
    switch (ref.watch(accountDeletionProvider)) {
      // The receipt has a route of its own, which opens next.
      case DeletionPending() || DeletionReceipt():
        return const DeletionPendingView();
      case DeletionUnconfirmed(:final check, :final isSigningOut):
        return DeletionUnconfirmedView(
          check: check,
          isSigningOut: isSigningOut,
          onCheck: ref.read(accountDeletionProvider.notifier).checkStatus,
        );
      case DeletionIdle():
        break;
    }
    ref.listen(deletionFactsProvider, (before, _) {
      // What replaces a check or its failure has been waited for.
      if (before != null && (!before.hasValue || before.hasError)) {
        _hasMoved = true;
      }
    });
    final facts = ref.watch(deletionFactsProvider);
    final isAdmin = ref.watch(sessionStateProvider) is SessionAdmin;
    if (_ownsOrganization || isAdmin && !_isChecking(facts)) {
      return DeletionOwnerView(
        venue: _venueName(messages, facts.value),
        isNews: _hasMoved,
        onClose: widget.onClose,
        onDeleteOrganization: widget.onDeleteOrganization,
      );
    }
    // Nobody can sign in either until this is read, because canMutate is false.
    final known = facts.value;
    if (known == null || facts.hasError) {
      return DeletionFactsView(
        hasFailed: !_isChecking(facts),
        onRetry: () => retryDeletionFacts(ref),
        onClose: widget.onClose,
      );
    }
    if (_needsSignIn) {
      return DeletionSignInView(
        usesPassword:
            ref.read(authRepositoryProvider).currentUser?.hasPasswordProvider ??
            false,
        notice: _notice,
        isNews: _hasMoved,
        onSignedIn: _signedInAgain,
        onClose: widget.onClose,
      );
    }
    return DeletionFormView(
      facts: known,
      phrase: _phrase,
      notice: _notice,
      isNews: _hasMoved,
      onChanged: () => setState(() {
        _notice = null;
        _hasMoved = false;
      }),
      onSubmit: _submit,
      onClose: widget.onClose,
    );
  }

  static bool _isChecking(AsyncValue<DeletionFacts> facts) =>
      facts.isLoading && (facts.hasError || !facts.hasValue);

  /// Null rather than a placeholder where the Organization has no name.
  static String? _venueName(AppLocalizations messages, DeletionFacts? facts) {
    if (facts is! MemberDeletionFacts) return null;
    final name = facts.venue.resolve(messages.localeName, unnamed: '');
    return name.isEmpty ? null : name;
  }

  static String _signedInCopy(AppLocalizations messages) =>
      messages.deleteAccountSignInDone(
        PaperPassFormat(messages.localeName)
            .identifier(AuthContractLimits.deleteConfirmPhrase),
      );

  static String _stillExistsCopy(AppLocalizations messages) =>
      messages.deleteAccountStillExists;
}
