import 'package:flutter/widgets.dart';

/// Tells [builder] whether [status] is still news, and so to be announced.
///
/// It is once it changes. It stops being news in another language or once the
/// screen was covered, when the same status would be read out again.
class StatusNews extends StatefulWidget {
  const StatusNews({
    this.status,
    required this.builder,
    this.isNew = true,
    super.key,
  });

  final Object? status;

  /// Whether the first [status] is news as well.
  final bool isNew;
  final Widget Function(BuildContext context, bool isNews) builder;

  @override
  State<StatusNews> createState() => _StatusNewsState();
}

class _StatusNewsState extends State<StatusNews> {
  late bool _isNews = widget.isNew;
  Locale? _locale;

  @override
  void didUpdateWidget(StatusNews oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.status != oldWidget.status) {
      _isNews = widget.isNew;
    } else if (!widget.isNew) {
      _isNews = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    final isOnTop = TickerMode.valuesOf(context).enabled;
    if (!isOnTop || (_locale != null && locale != _locale)) _isNews = false;
    _locale = locale;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _isNews);
}
