import 'package:dawr/core/domain/app_identity.dart';
import 'package:flutter/material.dart';

/// Minimal launch surface verifying the Flutter Android baseline before
/// product screens and the design system are implemented.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen({super.key});

  static const String _baselineSubtitle = 'Virtual Queue Management';

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              key: const Key('dawr_launch_marker'),
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  AppIdentity.englishName,
                  style: textTheme.displaySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  AppIdentity.arabicName,
                  style: textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  _baselineSubtitle,
                  style: textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
