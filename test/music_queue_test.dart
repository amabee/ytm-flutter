import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_flutter/music_catalog.dart';
import 'package:ytm_flutter/music_player.dart';
import 'package:ytm_flutter/music_stream.dart';

class _UnavailableCatalog extends MusicCatalog {
  final attempted = <String>[];

  @override
  Future<MusicStream> resolve(Track track) async {
    attempted.add(track.id);
    throw StateError('No playable stream');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'radio skips unavailable streams and stops after bounded retries',
    () async {
      final catalog = _UnavailableCatalog();
      final player = MusicPlayer(catalog);
      final stopped = player.playbackState.firstWhere(
        (state) =>
            state.processingState == AudioProcessingState.error &&
            state.queueIndex == 3,
      );
      await player.playCollection([
        for (final id in ['seed', 'one', 'two', 'three', 'four'])
          Track(id, id, 'Example Artist', null),
      ], isRadio: true);
      await stopped.timeout(const Duration(seconds: 2));
      expect(catalog.attempted, ['seed', 'one', 'two', 'three']);
      expect(player.currentTrack?.id, 'three');
    },
  );

  test(
    'queue moves use song IDs and shuffle off restores the upcoming order',
    () async {
      final player = MusicPlayer(MusicCatalog());
      for (final id in ['one', 'two', 'three', 'four']) {
        await player.enqueue(Track(id, id, 'Example Artist', null));
      }

      List<String> queueIds() =>
          player.queue.value.map((item) => item.id).toList();

      await player.moveQueueItem('four', beforeId: 'two');
      await player.moveQueueItem('one', beforeId: null);
      await player.moveQueueItem('three', beforeId: 'removed');
      expect(queueIds(), ['four', 'two', 'three', 'one']);

      await player.setShuffleMode(AudioServiceShuffleMode.all);
      expect(
        player.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
      expect(queueIds(), unorderedEquals(['four', 'two', 'three', 'one']));
      await player.enqueue(const Track('five', 'five', '', null));
      await player.setShuffleMode(AudioServiceShuffleMode.none);
      expect(
        player.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.none,
      );
      expect(queueIds(), ['four', 'two', 'three', 'one', 'five']);

      for (final mode in [
        AudioServiceRepeatMode.all,
        AudioServiceRepeatMode.one,
        AudioServiceRepeatMode.none,
      ]) {
        await player.setRepeatMode(mode);
        expect(player.playbackState.value.repeatMode, mode);
      }
    },
  );
}
