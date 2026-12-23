import 'dart:math' as math;

import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Brand header with the Settings action, and Back where there is somewhere to
/// go, shared by the screens before a person reaches their role's shell.
class AuthAppBar extends StatelessWidget implements PreferredSizeWidget {
  AuthAppBar({
    required TextScaler textScaler,
    required this.onOpenSettings,
    this.showAlternateName = false,
    this.busy = false,
    super.key,
  }) : preferredSize = Size.fromHeight(
         math.max(
           kToolbarHeight,
           textScaler.scale(_labelLineHeight) + PaperPassMetrics.md,
         ),
       );

  /// The tallest labelLarge line, set by the Arabic font.
  static const _labelLineHeight = 28.0;

  final VoidCallback onOpenSettings;

  /// Whether the name also appears in the other script, as on Welcome.
  final bool showAlternateName;

  /// Disables Back and Settings while a submission is pending.
  final bool busy;

  @override
  final Size preferredSize;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final canGoBack = ModalRoute.canPopOf(context) ?? false;
    return AppBar(
      automaticallyImplyLeading: false,
      leading: canGoBack
          ? IconButton(
              onPressed: busy ? null : () => Navigator.maybePop(context),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const BackButtonIcon(),
            )
          : null,
      toolbarHeight: preferredSize.height,
      titleSpacing: canGoBack ? 0 : PaperPassMetrics.pageMargin,
      // Large text gives the labeled Settings action the room it needs.
      title: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          spacing: PaperPassMetrics.sm,
          children: [
            const DawrLogo(size: 32),
            Text(messages.appName),
            if (showAlternateName)
              Text(
                messages.alternateAppName,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: PaperPassMetrics.sm),
          child: TextButton.icon(
            onPressed: busy ? null : onOpenSettings,
            icon: const Icon(Icons.settings_outlined, size: 20),
            label: Text(messages.settingsTitle),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurface,
              minimumSize: const Size.square(PaperPassMetrics.minimumTarget),
              textStyle: theme.textTheme.labelLarge,
            ),
          ),
        ),
      ],
    );
  }
}
