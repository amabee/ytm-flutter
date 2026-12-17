import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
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
            if (_generation != finishedTrack ||
                _player.processingState != ProcessingState.completed) {
              return;
            }
            if (_followingRoom) {
              await _finish();
              return;
            }
            if (_repeat == AudioServiceRepeatMode.one) {
              await _restartCurrent();
              return;
            }
            final next = _nextIndex;
            if (next != null && next == _index) {
              await _restartCurrent();
            } else if (next != null) {
              await _load(next, retries: 3);
            } else if (_autoplay && !_followingRoom) {
              _requestAutoplay();
            } else {
              await _finish();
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
  List<String>? _unshuffledOrder;
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  Future<void> _pending = Future.value();
  int? _index;
  int _generation = 0;
  int _pauseRevision = 0;
  bool _loading = false;
  bool _ready = false;
  bool _ended = false;
  bool _autoplay = false;
  bool _followingRoom = false;
  int? _autoplayGeneration;
  String? _autoplaySeed;
  final _radioHistory = <String>{};
  final autoplay = ValueNotifier(false);
  final followingRoom = ValueNotifier(false);

  Stream<Duration> get position => _player.positionStream;
  Track? get currentTrack => _index == null ? null : _tracks[_index!];
  List<Track> get tracks => List.unmodifiable(_tracks);

  void setAutoplay(bool enabled) {
    _autoplay = enabled;
    _autoplaySeed = null;
    autoplay.value = enabled;
  }

  Future<void> _finish() async {
    _ended = true;
    await _player.pause();
    _publish();
  }

  void _requestAutoplay() {
    final seed = currentTrack;
    final generation = _generation;
    if (seed == null || _autoplayGeneration == generation) return;
    _autoplayGeneration = generation;
    _autoplaySeed = seed.id;
    unawaited(() async {
      var recommendations = <Track>[];
      try {
        recommendations = await catalog.radio(seed);
      } catch (_) {
        // Allow the user to try again after a network failure.
      }
      await _schedule(() async {
        if (_autoplayGeneration == generation) _autoplayGeneration = null;
        if (generation != _generation || _followingRoom) return;
        if (!_autoplay || _autoplaySeed == null) {
          if (_player.processingState == ProcessingState.completed) {
            await _finish();
          }
          return;
        }
        final next = _nextIndex;
        if (next != null) {
          await _load(next, retries: 3);
          return;
        }
        final seen = {..._radioHistory, ..._tracks.map((track) => track.id)};
        final fresh = recommendations
            .where((track) => seen.add(track.id))
            .take(10)
            .toList();
        if (fresh.isEmpty) {
          if (_player.processingState == ProcessingState.completed) {
            await _finish();
          }
          return;
        }
        _radioHistory.addAll(
          _tracks.take((_index ?? 0) + 1).map((track) => track.id),
        );
        final start = _tracks.length;
        if (start > 50) {
          _tracks.removeRange(0, start - 25);
          _index = 24;
        }
        final first = _tracks.length;
        if (_unshuffledOrder != null) fresh.shuffle();
        _tracks.addAll(fresh);
        _publishQueue();
        await _load(first, retries: 3);
      });
    }());
  }

  int? get _nextIndex {
    final next = (_index ?? -1) + 1;
    if (next < _tracks.length) return next;
    if (_tracks.isNotEmpty && _repeat == AudioServiceRepeatMode.all) return 0;
    return null;
  }

  MediaItem _item(Track track, {Duration? duration}) => MediaItem(
    id: track.id,
    title: track.title,
    artist: track.artist,
    artUri: track.artwork,
    duration: duration,
    album: track.album,
    extras: {'artistId': ?track.artistId, 'albumId': ?track.albumId},
  );

  Future<void> playTrack(Track track) => _schedule(() async {
    if (_followingRoom) return;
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
      if (_followingRoom) return;
      if (_tracks.any((item) => item.id == track.id)) return;
      _tracks.add(track);
      added = true;
      _publishQueue();
      _publish();
    });
    return added;
  }

  Future<void> playCollection(
    List<Track> tracks, {
    String? startId,
    bool isRadio = false,
  }) => _schedule(() async {
    if (_followingRoom || tracks.isEmpty) return;
    final unique = {for (final track in tracks) track.id: track};
    _index = null;
    _tracks
      ..clear()
      ..addAll(unique.values);
    final index = _tracks.indexWhere((track) => track.id == startId);
    _radioHistory.clear();
    if (_unshuffledOrder != null) {
      _unshuffledOrder = unique.keys.toList();
      final start = _tracks.removeAt(index < 0 ? 0 : index);
      _tracks.shuffle();
      _tracks.insert(0, start);
    }
    _publishQueue();
    await _load(
      _unshuffledOrder != null || index < 0 ? 0 : index,
      retries: isRadio ? 3 : 0,
    );
  });

  Future<void> enqueueCollection(List<Track> tracks) => _schedule(() async {
    if (_followingRoom) return;
    final seen = _tracks.map((track) => track.id).toSet();
    _tracks.addAll(tracks.where((track) => seen.add(track.id)));
    _publishQueue();
    _publish();
  });

  void followRoom(bool following, {bool pauseOnLeave = false}) {
    final wasFollowing = _followingRoom;
    _followingRoom = following;
    followingRoom.value = following;
    if (following || wasFollowing && pauseOnLeave) {
      unawaited(_schedule(_player.pause));
    }
  }

  Future<void> syncRoomTrack(
    Track track,
    Duration position, {
    required bool playing,
  }) {
    final received = Stopwatch()..start();
    return _schedule(() async {
      if (!_followingRoom) return;
      final changed = currentTrack?.id != track.id;
      if (changed || !_ready && !_ended) {
        _tracks
          ..clear()
          ..add(track);
        _unshuffledOrder = null;
        _publishQueue();
        await _load(0, start: false);
      }
      if (!_ready || !_followingRoom) return;
      final target = playing ? position + received.elapsed : position;
      final limit = _player.duration;
      final bounded = limit != null && target > limit ? limit : target;
      if (!playing) await _player.pause();
      if (changed ||
          (_player.position - bounded).abs() >
              const Duration(milliseconds: 650)) {
        _ended = false;
        await _player.seek(bounded);
      }
      if (playing && !_player.playing) _startPlayback();
      _publish();
    });
  }

  Future<void> pauseRoom() => _schedule(() async {
    if (_followingRoom) await _player.pause();
  });

  Future<void> removeAt(int index, String id) => _schedule(() async {
    if (_followingRoom) return;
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

  Future<void> moveQueueItem(String id, {required String? beforeId}) =>
      _schedule(() async {
        if (_followingRoom) return;
        final from = _tracks.indexWhere((track) => track.id == id);
        if (from < 0 || id == beforeId) return;
        final anchor = beforeId == null
            ? _tracks.length
            : _tracks.indexWhere((track) => track.id == beforeId);
        if (anchor < 0) return;

        final currentId = _index == null ? null : _tracks[_index!].id;
        final track = _tracks.removeAt(from);
        _tracks.insert(anchor > from ? anchor - 1 : anchor, track);
        if (currentId != null) {
          _index = _tracks.indexWhere((track) => track.id == currentId);
        }
        _publishQueue();
        _publish();
      });

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _schedule(() async {
        if (_followingRoom) return;
        _repeat = repeatMode == AudioServiceRepeatMode.group
            ? AudioServiceRepeatMode.all
            : repeatMode;
        _publish();
      });

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) =>
      _schedule(() async {
        if (_followingRoom) return;
        final order = _unshuffledOrder;
        final enabled = shuffleMode != AudioServiceShuffleMode.none;
        if (enabled == (order != null)) return;

        final firstUpcoming = (_index ?? -1) + 1;
        final upcoming = _tracks.sublist(firstUpcoming);
        if (enabled) {
          _unshuffledOrder = _tracks.map((track) => track.id).toList();
          upcoming.shuffle();
        } else {
          final byId = {for (final track in upcoming) track.id: track};
          upcoming
            ..clear()
            ..addAll(order!.map(byId.remove).whereType<Track>())
            ..addAll(byId.values);
          _unshuffledOrder = null;
        }
        _tracks.replaceRange(firstUpcoming, _tracks.length, upcoming);
        _publishQueue();
        _publish();
      });

  @override
  Future<void> play() => _schedule(() async {
    if (_followingRoom) return;
    if (_tracks.isEmpty) return;
    if (!_ready || _ended) {
      await _load(_index ?? 0);
    } else {
      _startPlayback();
    }
  });

  @override
  Future<void> pause() => _schedule(() async {
    if (_followingRoom) return;
    _pauseRevision++;
    _autoplaySeed = null;
    if (_player.processingState == ProcessingState.completed) _ended = true;
    await _player.pause();
  });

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
    if (!_ready || _followingRoom) return;
    _ended = false;
    await _player.seek(position);
  });

  @override
  Future<void> skipToQueueItem(int index) => _schedule(() async {
    if (!_followingRoom && index >= 0 && index < _tracks.length) {
      await _load(index);
    }
  });

  @override
  Future<void> skipToNext() => _schedule(() async {
    if (_followingRoom) return;
    final next = _nextIndex;
    if (next != null) {
      await _load(next);
    } else if (_autoplay) {
      _requestAutoplay();
    }
  });

  @override
  Future<void> skipToPrevious() => _schedule(() async {
    if (_followingRoom) return;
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

  Future<void> _load(int index, {bool start = true, int retries = 0}) async {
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
      if (start) _startPlayback();
      _publish();
    } catch (_) {
      _loading = false;
      await _player.stop();
      _reportPlaybackError();
      if (retries > 0 && index + 1 < _tracks.length) {
        final failed = _generation;
        final pauseRevision = _pauseRevision;
        unawaited(
          _schedule(() async {
            if (_generation == failed &&
                _pauseRevision == pauseRevision &&
                !_followingRoom &&
                _index != null &&
                _index! + 1 < _tracks.length) {
              await _load(_index! + 1, retries: retries - 1);
            }
          }),
        );
      }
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

  Future<void> _restartCurrent() async {
    await _player.pause();
    await _player.seek(Duration.zero);
    _ended = false;
    _startPlayback();
    _publish();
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
        systemActions: const {
          MediaAction.seek,
          MediaAction.setRepeatMode,
          MediaAction.setShuffleMode,
        },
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
        repeatMode: _repeat,
        shuffleMode: _unshuffledOrder == null
            ? AudioServiceShuffleMode.none
            : AudioServiceShuffleMode.all,
        errorMessage: message,
      ),
    );
  }
}
