import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The thunk of a rubber stamp landing (`assets/sounds/stamp_thunk.wav`).
abstract interface class StampSound {
  Future<void> play();
}

/// Plays the bundled thunk. A missing audio plugin or a muted device is
/// never an error: the stamp still lands, just silently.
class AssetStampSound implements StampSound {
  AudioPlayer? _player;

  @override
  Future<void> play() async {
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource('sounds/stamp_thunk.wav'), volume: 0.9);
    } catch (_) {
      // No sound this time.
    }
  }
}

/// For tests and anywhere the thunk must stay quiet.
class SilentStampSound implements StampSound {
  const SilentStampSound();

  @override
  Future<void> play() async {}
}

final stampSoundProvider = Provider<StampSound>((ref) => AssetStampSound());
