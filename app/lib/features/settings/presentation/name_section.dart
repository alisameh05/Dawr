import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/display_preferences.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _NameSave { idle, saving, saved, failed }

/// Edits the account's display name (API-02). Key it by uid, so another
/// account never starts from this one's text.
class NameSection extends ConsumerStatefulWidget {
  const NameSection({required this.profile, super.key});

  final UserAccount profile;

  @override
  ConsumerState<NameSection> createState() => _NameSectionState();
}

class _NameSectionState extends ConsumerState<NameSection> {
  late final _name = TextEditingController(text: _savedName);
  final _focus = FocusNode();

  /// Ahead of the profile between a save's reply and its snapshot.
  late String _savedName = widget.profile.displayName;
  _NameSave _save = _NameSave.idle;
  Object? _failure;
  bool _showErrors = false;

  /// Whether the save's status is still to be announced. In another language
  /// it would be read out again, on top of that change's own status.
  bool _isNews = false;
  Locale? _locale;

  bool get _isChanged => _name.text.trim() != _savedName;

  @override
  void didUpdateWidget(NameSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final name = widget.profile.displayName;
    if (name == oldWidget.profile.displayName) return;
    final wasChanged = _isChanged;
    _savedName = name;
    if (!wasChanged) {
      _name.text = name;
    } else if (_save == _NameSave.failed && !_isChanged) {
      // Only the reply was lost.
      _save = _NameSave.saved;
      _isNews = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    if (locale != _locale) _isNews = false;
    _locale = locale;
    // Coming back to the screen would announce it a second time.
    if (!TickerMode.valuesOf(context).enabled && _save == _NameSave.saved) {
      _save = _NameSave.idle;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_save == _NameSave.saving ||
        !_isChanged ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    if (!isValidDisplayName(_name.text)) {
      setState(() {
        _save = _NameSave.idle;
        _showErrors = true;
      });
      return _focus.requestFocus();
    }
    final name = _name.text.trim();
    setState(() {
      _save = _NameSave.saving;
      _isNews = true;
      _showErrors = false;
    });
    Object? failure;
    try {
      await ref
          .read(authRepositoryProvider)
          .updateUserProfile(displayName: name);
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    // The profile may already show the name although its reply was lost.
    final saved = failure == null || widget.profile.displayName == name;
    setState(() {
      _save = saved ? _NameSave.saved : _NameSave.failed;
      _failure = failure;
      _isNews = true;
      if (saved) _name.text = _savedName = name;
    });
    if (!saved && isRejectedField(failure, 'displayName')) {
      // The field takes focus again once it is rebuilt as enabled.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final connection = ref.watch(offlineGuardProvider);
    // A focused field announces its error, which a new language would repeat.
    ref.listen(
      displayPreferencesProvider.select((it) => it.value?.locale),
      (_, _) => _focus.unfocus(),
    );
    final isSaving = _save == _NameSave.saving;
    final rejected =
        _save == _NameSave.failed && isRejectedField(_failure, 'displayName');
    final outcome = switch (_save) {
      _NameSave.saving => messages.settingsNameSaving,
      _NameSave.saved => messages.settingsNameSaved,
      _NameSave.failed when !rejected => failureCopy(messages, _failure!),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        DisplayNameField(
          controller: _name,
          focusNode: _focus,
          error: rejected || _showErrors && !isValidDisplayName(_name.text)
              ? messages.nameError
              : null,
          enabled: !isSaving,
          onChanged: (_) => setState(() => _save = _NameSave.idle),
          onSubmitted: _submit,
        ),
        // A failure stays in place until it is dealt with.
        if (outcome != null && (_isNews || _save == _NameSave.failed))
          InlineStatus(
            text: outcome,
            isAlert: _save == _NameSave.failed,
            isAnnounced: _isNews,
          ),
        // The app's offline banner already announces the change.
        if (connection.isOffline)
          InfoNote(
            icon: Icons.cloud_off_outlined,
            text: messages.settingsNameOffline,
          ),
        DawrSecondaryButton(
          label: isSaving
              ? messages.settingsNameSaving
              : messages.settingsNameSave,
          onPressed: isSaving || !_isChanged || !connection.canMutate
              ? null
              : _submit,
        ),
      ],
    );
  }
}
