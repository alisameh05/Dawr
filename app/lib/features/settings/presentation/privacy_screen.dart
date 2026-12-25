import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/domain/privacy_policy.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Short bilingual privacy summary (PRD R-22, DESIGN.md §10).
class PrivacyScreen extends ConsumerStatefulWidget {
  const PrivacyScreen({required this.onBack, super.key});

  final VoidCallback onBack;

  @override
  ConsumerState<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends ConsumerState<PrivacyScreen> {
  bool _opening = false;
  bool _openFailed = false;

  Future<void> _openFullPolicy() async {
    if (_opening) return;
    final uri = privacyPolicyUri(Localizations.localeOf(context).languageCode);
    setState(() {
      _opening = true;
      _openFailed = false;
    });
    final opened = await ref
        .read(externalLinkLauncherProvider)
        .openExternalHttps(uri);
    if (!mounted) return;
    setState(() {
      _opening = false;
      _openFailed = !opened;
    });
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final erasureHours = format.count(accountErasureWindow.inHours);
    final backupDays = format.count(30);

    return Scaffold(
      key: const Key('dawr_privacy'),
      appBar: AppBar(leading: BackButton(onPressed: widget.onBack)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  messages.privacyTitle,
                  style: theme.textTheme.headlineLarge,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.xs),
              Text(
                messages.privacyIntro,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.lg),
              for (final (icon, title, body) in [
                (
                  Icons.visibility_off_outlined,
                  messages.privacyEmailTitle,
                  messages.privacyEmailBody,
                ),
                (
                  Icons.badge_outlined,
                  messages.privacyTicketTitle,
                  messages.privacyTicketBody,
                ),
                (
                  Icons.delete_forever_outlined,
                  messages.privacyErasureTitle(erasureHours),
                  messages.privacyErasureBody(erasureHours),
                ),
                (
                  Icons.lock_outline_rounded,
                  messages.privacyBackupTitle(backupDays),
                  messages.privacyBackupBody(backupDays),
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: PaperPassMetrics.sm),
                  child: _PrivacyPoint(icon: icon, title: title, body: body),
                ),
              const SizedBox(height: PaperPassMetrics.md),
              DawrSecondaryButton(
                label: messages.privacyOpenFullAction,
                onPressed: _opening ? null : _openFullPolicy,
              ),
              if (_openFailed) ...[
                const SizedBox(height: PaperPassMetrics.sm),
                InlineStatus(text: messages.privacyOpenFailed, isAlert: true),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacyPoint extends StatelessWidget {
  const _PrivacyPoint({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: PaperPassMetrics.md,
            children: [
              IconBadge(
                icon,
                fill: scheme.surfaceContainer,
                foreground: scheme.onSurface,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: PaperPassMetrics.xs,
                  children: [
                    Text(title, style: theme.textTheme.labelLarge),
                    Text(
                      body,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
