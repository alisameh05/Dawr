import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/deletion_page.dart';
import 'package:dawr/features/settings/presentation/status_news.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asks the person to sign in again, the way they usually do, because API-03
/// and API-06 only accept a recent sign-in (SC-03).
class DeletionSignInView extends ConsumerStatefulWidget {
  const DeletionSignInView({
    required this.usesPassword,
    required this.notice,
    required this.isNews,
    required this.onSignedIn,
    required this.onClose,
    this.title,
    this.body,
    this.appBarTitle,
    this.scaffoldKey,
    super.key,
  });

  /// Otherwise the account signs in with Google.
  final bool usesPassword;

  /// What led here, until the person tries to sign in.
  final DeletionNotice? notice;

  /// Whether this step replaced another one, so the person has to hear why.
  final bool isNews;

  /// Called even if this step is gone by then.
  final VoidCallback onSignedIn;
  final VoidCallback onClose;

  /// Overrides the default account deletion title when reused by Organization
  /// deletion.
  final String? title;

  /// Overrides the default account deletion body when reused by Organization
  /// deletion.
  final String? body;

  /// Overrides the default app bar title when reused by Organization deletion.
  final String? appBarTitle;

  /// Overrides the default scaffold key when reused by Organization deletion.
  final Key? scaffoldKey;

  @override
  ConsumerState<DeletionSignInView> createState() => _DeletionSignInViewState();
}

class _DeletionSignInViewState extends ConsumerState<DeletionSignInView> {
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _showErrors = false;
  bool _isBusy = false;
  Object? _failure;

  bool get _isIncomplete =>
      widget.usesPassword && !isValidPassword(_password.text);

  @override
  void dispose() {
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_isBusy || !ref.read(offlineGuardProvider).canMutate) return;
    setState(() {
      _showErrors = true;
      _failure = null;
    });
    if (_isIncomplete) return _passwordFocus.requestFocus();
    setState(() => _isBusy = true);
    final repository = ref.read(authRepositoryProvider);
    final onSignedIn = widget.onSignedIn;
    Object? failure;
    try {
      await (widget.usesPassword
          ? repository.reauthenticateWithPassword(password: _password.text)
          : repository.reauthenticateWithGoogle());
    } catch (error) {
      failure = error;
    }
    if (mounted) {
      setState(() {
        _isBusy = false;
        _failure = failure;
      });
    }
    if (failure == null) onSignedIn();
  }

  String _failureCopy(AppLocalizations messages, Object failure) {
    if (!widget.usesPassword) {
      return messages.deleteAccountGoogleFailed(_google(messages));
    }
    return switch (failure) {
      ApiFailure(errorCode: 'unauthenticated' || 'invalid_input') =>
        messages.deleteAccountWrongPassword,
      _ => failureCopy(messages, failure),
    };
  }

  String _google(AppLocalizations messages) =>
      PaperPassFormat(messages.localeName).identifier('Google');

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final connection = ref.watch(offlineGuardProvider);
    final onSignIn = _isBusy || !connection.canMutate ? null : _signIn;
    final failure = _failure;
    final (status, isAlert) = switch (failure) {
      _ when _isBusy => (
        widget.usesPassword
            ? messages.signInPending
            : messages.googlePending(_google(messages)),
        false,
      ),
      null => (widget.notice?.copy(messages), widget.notice?.isAlert ?? false),
      final failure => (_failureCopy(messages, failure), true),
    };
    return DeletionPage(
      title: widget.title ?? messages.deleteAccountSignInTitle,
      appBarTitle: widget.appBarTitle,
      scaffoldKey: widget.scaffoldKey,
      onClose: widget.onClose,
      busy: _isBusy,
      children: [
        StatusNews(
          status: _isBusy ? _isBusy : failure,
          isNew: widget.isNews,
          builder: (_, isNews) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              InlineStatus(
                text:
                    widget.body ??
                    messages.deleteAccountSignInBody(
                      format.durationMinutes(recentSignInWindow.inMinutes),
                    ),
                isAlert: false,
                isAnnounced: isNews && status == null,
              ),
              if (status != null)
                InlineStatus(
                  text: status,
                  isAlert: isAlert,
                  isAnnounced: isNews,
                ),
            ],
          ),
        ),
        // The app's offline banner already announces the change.
        if (connection.isOffline)
          InfoNote(
            icon: Icons.cloud_off_outlined,
            text: messages.signInOffline,
          ),
        if (widget.usesPassword) ...[
          PasswordField(
            controller: _password,
            focusNode: _passwordFocus,
            error: _showErrors && _isIncomplete ? messages.passwordError : null,
            enabled: !_isBusy,
            onChanged: (_) => setState(() {}),
            onSubmitted: _signIn,
          ),
          DawrPrimaryButton(
            label: _isBusy
                ? messages.signInPending
                : messages.deleteAccountSignInAction,
            onPressed: onSignIn,
          ),
        ] else
          GoogleSignInButton(onPressed: onSignIn),
      ],
    );
  }
}
