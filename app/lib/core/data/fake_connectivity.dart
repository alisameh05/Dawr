import 'dart:async';

import 'package:dawr/core/domain/device_services.dart';

/// Connectivity source whose offline state can be forced on top of the
/// device's own network state.
final class FakeConnectivity implements ConnectivitySource {
  FakeConnectivity(this._device);

  final ConnectivitySource _device;
  final _changes = StreamController<void>.broadcast();
  bool _forcedOffline = false;

  bool get forcedOffline => _forcedOffline;

  set forcedOffline(bool value) {
    _forcedOffline = value;
    _changes.add(null);
  }

  @override
  Stream<bool> watchOnline() => Stream.multi((output) {
    bool? deviceOnline;
    void publish() {
      if (deviceOnline case final online?) {
        output.add(online && !_forcedOffline);
      }
    }

    final device = _device.watchOnline().listen((online) {
      deviceOnline = online;
      publish();
    }, onError: output.addError);
    final forced = _changes.stream.listen((_) => publish());
    output.onCancel = () => Future.wait([device.cancel(), forced.cancel()]);
  });

  Future<void> close() => _changes.close();
}
