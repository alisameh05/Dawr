import 'package:firebase_app_check/firebase_app_check.dart';

/// Factory class isolating [AndroidDebugProvider] so release AOT builds
/// (`kReleaseMode == true`) tree-shake the entire library out (`SC-13`).
abstract final class DawrDebugAppCheckProvider {
  static AndroidAppCheckProvider create() => const AndroidDebugProvider();
}
