import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Official black Google sign-in button per DESIGN.md §3.
///
/// Places the multicolor Google G on the left in English (LTR) and on the
/// right in Arabic (RTL) with a 10 dp gap, keeping "Google" in an LTR isolate.
class GoogleSignInButton extends StatefulWidget {
  const GoogleSignInButton({
    required this.onPressed,
    this.focusNode,
    super.key,
  });

  static const String iconAsset = 'assets/brand/google_g.svg';
  static const Color _background = Color(0xFF000000);
  static const Color _foreground = Color(0xFFFFFFFF);
  static const double _gap = 10;

  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final provider = PaperPassFormat(localeTag).identifier('Google');
    final enabled = widget.onPressed != null;
    final icon = SvgPicture.asset(
      GoogleSignInButton.iconAsset,
      width: 20,
      height: 20,
    );

    final button = Material(
      color: enabled
          ? GoogleSignInButton._background
          : GoogleSignInButton._background.withValues(alpha: 0.38),
      borderRadius: const BorderRadius.all(
        Radius.circular(PaperPassMetrics.largeRadius),
      ),
      child: InkWell(
        onTap: widget.onPressed,
        focusNode: widget.focusNode,
        onFocusChange: (focused) => setState(() => _focused = focused),
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: PaperPassMetrics.minimumTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PaperPassMetrics.md,
              vertical: PaperPassMetrics.sm,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ExcludeSemantics(
                  child: enabled ? icon : Opacity(opacity: 0.38, child: icon),
                ),
                const SizedBox(width: GoogleSignInButton._gap),
                Flexible(
                  child: Text(
                    messages.continueWithGoogle(provider),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: GoogleSignInButton._foreground.withValues(
                        alpha: enabled ? 1 : 0.38,
                      ),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return KeyedSubtree(
      key: const Key('google_sign_in_button'),
      child: PaperPassTheme.focusRing(
        theme.colorScheme.surface,
        MergeSemantics(
          child: Semantics(button: true, enabled: enabled, child: button),
        ),
        focused: _focused,
      ),
    );
  }
}
