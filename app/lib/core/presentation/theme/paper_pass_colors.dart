import 'package:flutter/material.dart';

/// DESIGN.md §3 colors that have no dedicated Material color role.
@immutable
class PaperPassColors extends ThemeExtension<PaperPassColors> {
  const PaperPassColors({
    required this.primaryPressed,
    required this.onPrimaryPressed,
    required this.pass,
    required this.onPass,
    required this.passMuted,
    required this.passDivider,
    required this.success,
    required this.onSuccess,
    required this.warning,
    required this.onWarning,
    required this.star,
  });

  final Color primaryPressed;
  final Color onPrimaryPressed;
  final Color pass;
  final Color onPass;
  final Color passMuted;
  final Color passDivider;
  final Color success;
  final Color onSuccess;
  final Color warning;
  final Color onWarning;
  final Color star;

  @override
  PaperPassColors copyWith({
    Color? primaryPressed,
    Color? onPrimaryPressed,
    Color? pass,
    Color? onPass,
    Color? passMuted,
    Color? passDivider,
    Color? success,
    Color? onSuccess,
    Color? warning,
    Color? onWarning,
    Color? star,
  }) => PaperPassColors(
    primaryPressed: primaryPressed ?? this.primaryPressed,
    onPrimaryPressed: onPrimaryPressed ?? this.onPrimaryPressed,
    pass: pass ?? this.pass,
    onPass: onPass ?? this.onPass,
    passMuted: passMuted ?? this.passMuted,
    passDivider: passDivider ?? this.passDivider,
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    star: star ?? this.star,
  );

  @override
  PaperPassColors lerp(covariant PaperPassColors? other, double t) {
    if (other == null) return this;
    return PaperPassColors(
      primaryPressed: Color.lerp(primaryPressed, other.primaryPressed, t)!,
      onPrimaryPressed: Color.lerp(
        onPrimaryPressed,
        other.onPrimaryPressed,
        t,
      )!,
      pass: Color.lerp(pass, other.pass, t)!,
      onPass: Color.lerp(onPass, other.onPass, t)!,
      passMuted: Color.lerp(passMuted, other.passMuted, t)!,
      passDivider: Color.lerp(passDivider, other.passDivider, t)!,
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      star: Color.lerp(star, other.star, t)!,
    );
  }
}
