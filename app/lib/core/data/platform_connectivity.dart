import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

final class PlatformConnectivity implements ConnectivitySource {
  @override
  Stream<bool> watchOnline() => Stream.multi((output) {
    final connectivity = Connectivity();
    var revision = 0;
    bool online(List<ConnectivityResult> results) =>
        results.any((result) => result != ConnectivityResult.none);

    Future<void> check() async {
      final before = revision;
      try {
        final results = await connectivity.checkConnectivity();
        if (before == revision && !output.isClosed) {
          output.add(online(results));
        }
      } on MissingPluginException {
        if (before == revision && !output.isClosed) output.add(false);
      } on PlatformException {
        if (before == revision && !output.isClosed) output.add(false);
      }
    }

    final subscription = connectivity.onConnectivityChanged.listen(
      (results) {
        revision++;
        output.add(online(results));
      },
      onError: (Object error) {
        if (error is! MissingPluginException) output.add(false);
      },
    );
    final lifecycle = AppLifecycleListener(onResume: check);
    unawaited(check());
    output.onCancel = () {
      lifecycle.dispose();
      return subscription.cancel();
    };
  });
}
