import 'dart:async';

import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/device_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared by fake repositories for the lifetime of this app scope.
final fakeBackendProvider = Provider<FakeBackend>((ref) {
  final backend = FakeBackend(clock: ref.watch(clockProvider));
  final timer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => backend.tick(),
  );
  ref.onDispose(timer.cancel);
  ref.onDispose(backend.close);
  return backend;
});
