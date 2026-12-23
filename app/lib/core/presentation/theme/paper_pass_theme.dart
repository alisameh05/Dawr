import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:flutter/material.dart';

/// Material and Paper Pass color roles from DESIGN.md §3.
abstract final class PaperPassTheme {
  static const _white = Colors.white;
  static const _ink = Color(0xFF121212);
  static const _charcoal = Color(0xFF222222);
  static const _coral = Color(0xFFFF385C);
  static const _group = Color(0xFFF7F7F7);
  static const _darkDivider = Color(0xFF3A3A3A);
  static const _passColors = PaperPassColors(
    primaryPressed: Color(0xFFE31C5F),
    onPrimaryPressed: _white,
    pass: Color(0xFF181818),
    onPass: _white,
    passMuted: Color(0xFFBDBDBD),
    passDivider: _darkDivider,
    success: Color(0xFFE8F7EF),
    onSuccess: Color(0xFF116747),
    warning: Color(0xFFFFF4DB),
    onWarning: Color(0xFF854600),
    star: Color(0xFFC27803),
  );

  static final light = _theme(
    const ColorScheme.light(
      primary: _coral,
      onPrimary: _ink,
      surface: _white,
      onSurface: _charcoal,
      onSurfaceVariant: Color(0xFF606060),
      surfaceContainer: _group,
      outline: Color(0xFF767676),
      outlineVariant: Color(0xFFDDDDDD),
      error: Color(0xFFAC2334),
      onError: _white,
      secondary: _group,
      onSecondary: _charcoal,
      surfaceTint: Colors.transparent,
      inverseSurface: _charcoal,
      onInverseSurface: _white,
      inversePrimary: _coral,
    ),
    _passColors,
  );

  static final dark = _theme(
    const ColorScheme.dark(
      primary: _coral,
      onPrimary: _ink,
      surface: _ink,
      onSurface: Color(0xFFF5F5F5),
      onSurfaceVariant: Color(0xFFB3B3B3),
      surfaceContainer: _charcoal,
      outline: Color(0xFF6E6E6E),
      outlineVariant: _darkDivider,
      error: Color(0xFFFF8A95),
      onError: _ink,
      secondary: _charcoal,
      onSecondary: Color(0xFFF5F5F5),
      surfaceTint: Colors.transparent,
      inverseSurface: _white,
      onInverseSurface: _charcoal,
      inversePrimary: _charcoal,
    ),
    _passColors.copyWith(
      pass: _charcoal,
      success: const Color(0xFF0F2E22),
      onSuccess: const Color(0xFF7FD8A8),
      warning: const Color(0xFF33260A),
      onWarning: const Color(0xFFFFC266),
    ),
  );

  static ThemeData _theme(ColorScheme scheme, PaperPassColors colors) =>
      ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        extensions: [colors],
        scaffoldBackgroundColor: scheme.surface,
        dividerColor: scheme.outlineVariant,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        radioTheme: RadioThemeData(
          fillColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return null;
            return states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.outline;
          }),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: _buttonStyle(scheme).copyWith(
            backgroundColor: _primaryColor(
              scheme.primary,
              colors.primaryPressed,
            ),
            foregroundColor: _primaryColor(
              scheme.onPrimary,
              colors.onPrimaryPressed,
            ),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            // Switch both colors together so the label stays legible on press.
            animationDuration: Duration.zero,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: _buttonStyle(scheme).copyWith(
            backgroundColor: enabledValue(scheme.surface),
            foregroundColor: enabledValue(scheme.onSurface),
            side: enabledValue(BorderSide(color: scheme.outline)),
          ),
        ),
        textButtonTheme: TextButtonThemeData(style: _buttonStyle(scheme)),
        iconButtonTheme: IconButtonThemeData(
          style: _buttonStyle(scheme).copyWith(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.all(PaperPassMetrics.sm),
            ),
          ),
        ),
        inputDecorationTheme: const InputDecorationThemeData(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(PaperPassMetrics.largeRadius),
            ),
          ),
        ),
        appBarTheme: const AppBarThemeData(
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: scheme.surface,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(PaperPassMetrics.largeRadius),
            ),
          ),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(PaperPassMetrics.passRadius),
            ),
          ),
        ),
      );

  /// Lets Material supply the component's default when disabled.
  static WidgetStateProperty<T?> enabledValue<T>(T value) =>
      WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? null : value,
      );

  static WidgetStateProperty<Color?> _primaryColor(Color idle, Color pressed) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return null;
        return states.contains(WidgetState.pressed) ? pressed : idle;
      });

  static ButtonStyle _buttonStyle(ColorScheme scheme) => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(
      Size.square(PaperPassMetrics.minimumTarget),
    ),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.md,
        vertical: PaperPassMetrics.sm,
      ),
    ),
    shape: const WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
      ),
    ),
    elevation: const WidgetStatePropertyAll(0),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    overlayColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return scheme.onSurface.withValues(alpha: 0.12);
      }
      if (states.contains(WidgetState.hovered)) {
        return scheme.onSurface.withValues(alpha: 0.08);
      }
      return Colors.transparent;
    }),
    splashFactory: NoSplash.splashFactory,
    animationDuration: PaperPassMetrics.stateChange,
    backgroundBuilder: _focusBackground,
  );

  /// A white gap separates the charcoal ring from the control. Reverse the
  /// pair on charcoal, dark canvas and coral surfaces.
  static ({Color ring, Color gap}) focusColorsFor(Color surface) {
    final inverted = surface == _coral || surface.computeLuminance() < 0.18;
    return inverted
        ? (ring: _white, gap: _charcoal)
        : (ring: _charcoal, gap: _white);
  }

  /// Applies the shared focus treatment to non-button controls.
  static Widget focusRing(
    Color surface,
    Widget child, {
    required bool focused,
  }) {
    final colors = focusColorsFor(surface);
    return CustomPaint(
      foregroundPainter: focused
          ? _FocusRing(ring: colors.ring, gap: colors.gap)
          : null,
      child: child,
    );
  }

  static Widget _focusBackground(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) {
    if (!states.contains(WidgetState.focused)) return child!;
    final colors = focusColorsFor(_focusSurface(context));
    final painter = _FocusRing(ring: colors.ring, gap: colors.gap);
    final button = context.widget;
    if ((button is ButtonStyleButton && button.clipBehavior == Clip.none) ||
        Overlay.maybeOf(context) == null) {
      return CustomPaint(foregroundPainter: painter, child: child);
    }

    // A default Material button clips its layer builders to the button shape.
    // Paint in the route's overlay so the offset ring stays visible.
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: OverlayPortalController()..show(),
      overlayChildBuilder: (_, layout) => IgnorePointer(
        child: Align(
          alignment: Alignment.topLeft,
          child: Transform(
            transform: layout.childPaintTransform,
            child: SizedBox(
              width: layout.childSize.width,
              height: layout.childSize.height,
              child: CustomPaint(painter: painter),
            ),
          ),
        ),
      ),
      child: child,
    );
  }

  static Color _focusSurface(BuildContext context) {
    Color? surface;
    context.visitAncestorElements((ancestor) {
      final color = switch (ancestor.widget) {
        Material(:final color, :final type)
            when type != MaterialType.transparency =>
          color,
        ColoredBox(:final color) => color,
        DecoratedBox(
          decoration: BoxDecoration(:final color),
          position: DecorationPosition.background,
        ) =>
          color,
        _ => null,
      };
      if (color == null || color.a != 1) return true;
      surface = color;
      return false;
    });
    return surface ?? Theme.of(context).colorScheme.surface;
  }
}

class _FocusRing extends CustomPainter {
  const _FocusRing({required this.ring, required this.gap});

  final Color ring;
  final Color gap;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(PaperPassMetrics.largeRadius),
    );
    final gapEdge = shape.inflate(PaperPassMetrics.focusGap);
    final ringEdge = gapEdge.inflate(PaperPassMetrics.focusWidth);
    canvas.drawDRRect(gapEdge, shape, Paint()..color = gap);
    canvas.drawDRRect(ringEdge, gapEdge, Paint()..color = ring);
  }

  @override
  bool shouldRepaint(_FocusRing oldDelegate) =>
      ring != oldDelegate.ring || gap != oldDelegate.gap;
}
