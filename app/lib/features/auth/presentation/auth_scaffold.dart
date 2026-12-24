import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/presentation/auth_app_bar.dart';
import 'package:flutter/material.dart';

/// Header, title and scrolling content shared by the screens before a person
/// reaches their role's shell.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    required this.title,
    required this.body,
    required this.onOpenSettings,
    required this.children,
    this.busy = false,
    this.announcesBody = false,
    super.key,
  });

  final String title;
  final String body;
  final VoidCallback onOpenSettings;
  final List<Widget> children;

  /// Holds the person here while a submission is pending.
  final bool busy;

  /// Reads [body] out when it is the news, as once a request is accepted.
  final bool announcesBody;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget bodyText = Text(
      body,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    if (announcesBody) {
      // A status may not be a live region itself, so the text is.
      bodyText = Semantics(
        role: SemanticsRole.status,
        container: true,
        explicitChildNodes: true,
        child: Semantics(liveRegion: true, child: bodyText),
      );
    }
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AuthAppBar(
          textScaler: MediaQuery.textScalerOf(context),
          onOpenSettings: onOpenSettings,
          busy: busy,
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: PaperPassMetrics.lg),
                Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.headlineLarge),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                bodyText,
                const SizedBox(height: PaperPassMetrics.xl),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
