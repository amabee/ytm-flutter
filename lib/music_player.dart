import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import 'music_catalog.dart';

class MusicPlayer extends BaseAudioHandler with SeekHandler {
  MusicPlayer(this.catalog) {
    _player.playbackEventStream.listen((_) => _publish());
    _player.playingStream.listen((_) => _publish());
    _player.errorStream.listen((_) => _reportPlaybackError());
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed && !_loading && _index != null) {
        final finishedTrack = _generation;
        unawaited(
          _schedule(() async {
            if (_generation != finishedTrack) return;
            if (_index! + 1 < _tracks.length) {
              await _load(_index! + 1);
            } else {
              _ended = true;
              await _player.pause();
              _publish();
            }
          }),
        );
      }
    });
  }

  final MusicCatalog catalog;
  final _player = AudioPlayer(
    useProxyForRequestHeaders: false,
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(seconds: 8),
        maxBufferDuration: Duration(seconds: 20),
        bufferForPlaybackDuration: Duration(milliseconds: 750),
        bufferForPlaybackAfterRebufferDuration: Duration(seconds: 2),
        targetBufferBytes: 2 * 1024 * 1024,
        prioritizeTimeOverSizeThresholds: false,
      ),
    ),
  );
  final _tracks = <Track>[];
  Future<void> _pending = Future.value();
  int? _index;
  int _generation = 0;
  bool _loading = false;
  bool _ready = false;
  bool _ended = false;

  Stream<Duration> get position => _player.positionStream;

  MediaItem _item(Track track, {Duration? duration}) => MediaItem(
    id: track.id,
    title: track.title,
    artist: track.artist,
    artUri: track.artwork,
    duration: duration,
  );

  Future<void> playTrack(Track track) => _schedule(() async {
    final existing = _tracks.indexWhere((item) => item.id == track.id);
    if (existing >= 0) {
      await _load(existing);
    } else {
      final insertAt = (_index ?? (_tracks.length - 1)) + 1;
      _tracks.insert(insertAt, track);
      _publishQueue();
      await _load(insertAt);
    }
  });

  Future<bool> enqueue(Track track) async {
    var added = false;
    await _schedule(() async {
      if (_tracks.any((item) => item.id == track.id)) return;
      _tracks.add(track);
      added = true;
      _publishQueue();
      _publish();
    });
    return added;
  }

  Future<void> removeAt(int index, String id) => _schedule(() async {
    if (index < 0 ||
        index >= _tracks.length ||
        index == _index ||
        _tracks[index].id != id) {
      return;
    }
    _tracks.removeAt(index);
    if (_index != null && index < _index!) _index = _index! - 1;
    _publishQueue();
    _publish();
  });

  @override
  Future<void> play() => _schedule(() async {
    if (_tracks.isEmpty) return;
    if (!_ready || _ended) {
      await _load(_index ?? 0);
    } else {
      _startPlayback();
    }
  });

  @override
  Future<void> pause() => _schedule(_player.pause);

  @override
  Future<void> stop() => _schedule(() async {
    _generation++;
    _ready = false;
    _ended = false;
    await _player.stop();
    _publish();
    await super.stop();
  });

  @override
  Future<void> seek(Duration position) => _schedule(() async {
    if (!_ready) return;
    _ended = false;
    await _player.seek(position);
  });

  @override
  Future<void> skipToQueueItem(int index) => _schedule(() async {
    if (index >= 0 && index < _tracks.length) await _load(index);
  });

  @override
  Future<void> skipToNext() => _schedule(() async {
    final next = (_index ?? -1) + 1;
    if (next < _tracks.length) await _load(next);
  });

  @override
  Future<void> skipToPrevious() => _schedule(() async {
    final current = _index;
    if (current == null) return;
    if (_ready && _player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
    } else if (current > 0) {
      await _load(current - 1);
    }
  });

  Future<void> _schedule(Future<void> Function() operation) {
    _pending = _pending.then((_) async {
      try {
        await operation();
      } catch (_) {
        _reportPlaybackError();
      }
    });
    return _pending;
  }

  Future<void> _load(int index) async {
    _generation++;
    _index = index;
    _loading = true;
    _ready = false;
    _ended = false;
    final track = _tracks[index];
    mediaItem.add(_item(track));
    _publish();
    try {
      await _player.stop();
      final source = await catalog.resolve(track);
      final duration = await _player
          .setAudioSource(source)
          .timeout(const Duration(seconds: 20));
      mediaItem.add(_item(track, duration: duration));
      _ready = true;
      _loading = false;
      _startPlayback();
      _publish();
    } catch (_) {
      _loading = false;
      await _player.stop();
      _reportPlaybackError();
    }
  }

  void _startPlayback() {
    final generation = _generation;
    unawaited(
      _player.play().catchError((Object error) {
        if (_generation == generation) _reportPlaybackError();
      }),
    );
  }

  void _publishQueue() =>
      queue.add(_tracks.map((track) => _item(track)).toList());

  void _reportPlaybackError() {
    if (_loading) return;
    _ready = false;
    _publish(error: 'Couldn’t play this track. Try again or skip to another.');
  }

  void _publish({String? error}) {
    final previous = playbackState.value;
    final retainedError =
        !_ready &&
            !_loading &&
            previous.processingState == AudioProcessingState.error
        ? previous.errorMessage
        : null;
    final message = error ?? retainedError;
    final controls = [
      MediaControl.skipToPrevious,
      if (_player.playing && !_ended) MediaControl.pause else MediaControl.play,
      MediaControl.skipToNext,
    ];
    playbackState.add(
      PlaybackState(
        controls: controls,
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: _loading
            ? AudioProcessingState.loading
            : message != null
            ? AudioProcessingState.error
            : AudioProcessingState.values.byName(_player.processingState.name),
        playing: _player.playing && _ready && !_ended,
        updatePosition: _ready ? _player.position : Duration.zero,
        bufferedPosition: _ready ? _player.bufferedPosition : Duration.zero,
        queueIndex: _index,
        errorMessage: message,
      ),
    );
  }
}
