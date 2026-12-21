import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:dawr/core/domain/device_services.dart';

final class AssetChimePlayer implements ChimePlayer {
  AudioPlayer? _player;

  @override
  Future<void> play(String eventId) async {
    final player = _player ??= AudioPlayer();
    await player.play(
      AssetSource('audio/turn_chime.wav'),
      ctx: AudioContext(
        android: const AudioContextAndroid(
          usageType: AndroidUsageType.notification,
          contentType: AndroidContentType.sonification,
          audioFocus: AndroidAudioFocus.none,
        ),
      ),
    );
  }

  void dispose() {
    final player = _player;
    if (player != null) unawaited(player.dispose().catchError((Object _) {}));
  }
}
