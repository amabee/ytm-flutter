import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'lyrics_view.dart';
import 'melody_library.dart';
import 'music_catalog.dart';
import 'music_player.dart';
import 'music_theme.dart';

class AutoplaySwitch extends StatelessWidget {
  const AutoplaySwitch({super.key, required this.player});

  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: player.autoplay,
    builder: (context, enabled, _) => SwitchListTile(
      title: const Text('Autoplay'),
      subtitle: const Text('Keep playing similar songs when the queue ends'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
      value: enabled,
      onChanged: player.setAutoplay,
    ),
  );
}

bool _busy(PlaybackState state) =>
    state.processingState == AudioProcessingState.loading ||
    state.processingState == AudioProcessingState.buffering;

bool _hasNext(MusicPlayer player, PlaybackState state) =>
    (state.queueIndex ?? -1) + 1 < player.queue.value.length ||
    (state.repeatMode == AudioServiceRepeatMode.all &&
        player.queue.value.isNotEmpty);

String _clock(Duration duration) {
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (duration.inHours == 0) return '${duration.inMinutes}:$seconds';
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  return '${duration.inHours}:$minutes:$seconds';
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.player, required this.onOpen});

  final MusicPlayer player;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: player.mediaItem,
      initialData: player.mediaItem.value,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item == null) return const SizedBox.shrink();
        return StreamBuilder<PlaybackState>(
          stream: player.playbackState,
          initialData: player.playbackState.value,
          builder: (context, snapshot) {
            final state = snapshot.data!;
            final duration = item.duration;
            return Padding(
              padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
              child: Material(
                color: panel,
                borderRadius: BorderRadius.circular(9),
                clipBehavior: Clip.hardEdge,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onVerticalDragEnd: (details) {
                        if ((details.primaryVelocity ?? 0) < -150) onOpen();
                      },
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: onOpen,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    MusicArtwork(uri: item.artUri, size: 40),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: _TrackText(
                                        item: item,
                                        error: state.errorMessage,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          _PlayButton(player: player, state: state),
                          IconButton(
                            tooltip: 'Next track',
                            onPressed: !_busy(state) && _hasNext(player, state)
                                ? player.skipToNext
                                : null,
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                        ],
                      ),
                    ),
                    if (duration != null && duration.inMilliseconds > 0)
                      StreamBuilder<Duration>(
                        stream: player.position,
                        initialData: state.position,
                        builder: (context, position) => LinearProgressIndicator(
                          value:
                              (position.data!.inMilliseconds /
                                      duration.inMilliseconds)
                                  .clamp(0.0, 1.0),
                          minHeight: 2,
                          backgroundColor: outline,
                        ),
                      )
                    else if (_busy(state))
                      const LinearProgressIndicator(minHeight: 2),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

enum _PlayerPane { queue, lyrics, related }

class PlayerView extends StatefulWidget {
  const PlayerView({
    super.key,
    required this.player,
    required this.library,
    required this.onClose,
    required this.onQueue,
    required this.onSave,
    required this.onAddToQueue,
    this.songActions,
  });

  final MusicPlayer player;
  final MelodyLibrary library;
  final VoidCallback onClose;
  final VoidCallback onQueue;
  final ValueChanged<Track> onSave;
  final ValueChanged<Track> onAddToQueue;
  final Widget Function(Track)? songActions;

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  _PlayerPane? _pane;
  String? _lyricTrack;
  Future<List<LyricLine>>? _lyrics;
  String? _relatedTrack;
  Future<List<Track>>? _related;

  Future<List<LyricLine>> _lyricsFor(MediaItem item) {
    if (_lyricTrack != item.id) {
      _lyricTrack = item.id;
      _lyrics = loadLyrics(item);
    }
    return _lyrics!;
  }

  void _showArtwork() => setState(() => _pane = null);

  Future<List<Track>> _relatedFor(MediaItem item) {
    if (_relatedTrack != item.id) {
      _relatedTrack = item.id;
      final artist = item.artist?.trim();
      _related = artist == null || artist.isEmpty
          ? Future.value(const [])
          : widget.player.catalog.search(artist).then((tracks) {
              final normalized = artist.toLowerCase();
              return tracks
                  .where(
                    (track) =>
                        track.id != item.id &&
                        track.title.toLowerCase() != item.title.toLowerCase() &&
                        track.artist.toLowerCase().contains(normalized),
                  )
                  .take(12)
                  .toList();
            });
    }
    return _related!;
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final pane = _pane;
    if (pane != null) {
      return Column(
        children: [
          MiniPlayer(player: player, onOpen: _showArtwork),
          const SizedBox(height: 5),
          Expanded(
            child: Material(
              color: wine,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(22),
              ),
              clipBehavior: Clip.hardEdge,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [wine, panel, ink],
                  ),
                ),
                child: Column(
                  children: [
                    _PanelTabs(
                      selected: pane,
                      onSelect: (value) => setState(() => _pane = value),
                      onCollapse: _showArtwork,
                    ),
                    Expanded(child: _panelContent(pane)),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final window = MediaQuery.sizeOf(context);
    final coverSize = math
        .min(window.width - 36, window.height * .43)
        .clamp(92.0, 380.0);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, .54, 1],
          colors: [Color(0xff773b5c), wine, ink],
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 1),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Minimize player',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 29),
                ),
                Expanded(
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: Text(
                          'Now Playing',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Open queue',
                  onPressed: () => setState(() => _pane = _PlayerPane.queue),
                  icon: const Icon(Icons.queue_music_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<MediaItem?>(
              stream: player.mediaItem,
              initialData: player.mediaItem.value,
              builder: (context, track) {
                final item = track.data;
                if (item == null) {
                  return const Center(child: Text('Choose a song to play.'));
                }
                return StreamBuilder<PlaybackState>(
                  stream: player.playbackState,
                  initialData: player.playbackState.value,
                  builder: (context, playback) {
                    final state = playback.data!;
                    final song = Track(
                      item.id,
                      item.title,
                      item.artist ?? '',
                      item.artUri,
                      artistId: item.extras?['artistId'] as String?,
                      albumId: item.extras?['albumId'] as String?,
                      album: item.album,
                    );
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 13, 18, 14),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: MusicArtwork(
                                  uri: item.artUri,
                                  size: coverSize,
                                  radius: 9,
                                  resolution: 240,
                                ),
                              ),
                              const SizedBox(height: 17),
                              Row(
                                children: [
                                  widget.songActions?.call(song) ??
                                      const SizedBox(width: 48),
                                  Expanded(
                                    child: _TrackText(
                                      item: item,
                                      error: state.errorMessage,
                                      expanded: true,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: widget.library.isSaved(item.id)
                                        ? 'Remove from saved songs'
                                        : 'Save song',
                                    onPressed: () => widget.onSave(song),
                                    icon: Icon(
                                      widget.library.isSaved(item.id)
                                          ? Icons.favorite_rounded
                                          : Icons.favorite_border_rounded,
                                      color: accent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              _Timeline(
                                key: ValueKey(item.id),
                                player: player,
                                state: state,
                                duration: item.duration,
                              ),
                              const SizedBox(height: 6),
                              _Transport(player: player, state: state),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          Material(
            color: panel,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: _PanelTabs(
              onSelect: (value) => setState(() => _pane = value),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panelContent(_PlayerPane pane) {
    final player = widget.player;
    if (pane == _PlayerPane.queue) {
      return StreamBuilder<PlaybackState>(
        stream: player.playbackState,
        initialData: player.playbackState.value,
        builder: (context, state) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 3, 14, 14),
          child: Column(
            children: [
              AutoplaySwitch(player: player),
              _QueuePreview(
                player: player,
                current: state.data?.queueIndex,
                onOpen: widget.onQueue,
              ),
            ],
          ),
        ),
      );
    }
    return StreamBuilder<MediaItem?>(
      stream: player.mediaItem,
      initialData: player.mediaItem.value,
      builder: (context, snapshot) {
        final track = snapshot.data;
        if (track == null) {
          return const Center(child: Text('Choose a song to play.'));
        }
        if (pane == _PlayerPane.lyrics) {
          return LyricsView(
            key: ValueKey(track.id),
            lyrics: _lyricsFor(track),
            player: player,
          );
        }
        return FutureBuilder<List<Track>>(
          future: _relatedFor(track),
          builder: (context, suggestions) {
            if (suggestions.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final tracks = suggestions.data;
            if (tracks == null || tracks.isEmpty) {
              return Center(
                child: Text(
                  suggestions.hasError
                      ? 'Related songs couldn’t load'
                      : 'No related songs found',
                ),
              );
            }
            return ListView.builder(
              addRepaintBoundaries: false,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final song = tracks[index];
                return TrackRow(
                  title: song.title,
                  artist: song.artist,
                  leading: MusicArtwork(uri: song.artwork, size: 42),
                  onTap: () => player.playTrack(song),
                  trailing: IconButton(
                    tooltip: 'Add ${song.title} to queue',
                    onPressed: () => widget.onAddToQueue(song),
                    icon: const Icon(Icons.playlist_add_rounded),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _PanelTabs extends StatelessWidget {
  const _PanelTabs({required this.onSelect, this.selected, this.onCollapse});

  final ValueChanged<_PlayerPane> onSelect;
  final _PlayerPane? selected;
  final VoidCallback? onCollapse;

  @override
  Widget build(BuildContext context) {
    const labels = [
      (_PlayerPane.queue, 'Up next'),
      (_PlayerPane.lyrics, 'Lyrics'),
      (_PlayerPane.related, 'Related'),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onCollapse != null)
          InkWell(
            onTap: onCollapse,
            child: const Tooltip(
              message: 'Return to artwork',
              child: SizedBox(
                width: double.infinity,
                height: 25,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: muted,
                  size: 21,
                ),
              ),
            ),
          )
        else ...[
          const SizedBox(height: 7),
          Container(
            width: 24,
            height: 3,
            decoration: BoxDecoration(
              color: muted,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ],
        Row(
          children: [
            for (final (pane, label) in labels)
              Expanded(
                child: Semantics(
                  selected: selected == pane,
                  child: TextButton(
                    onPressed: () => onSelect(pane),
                    style: TextButton.styleFrom(
                      foregroundColor: selected == pane ? accent : white,
                    ),
                    child: Text(label, textAlign: TextAlign.center),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({required this.player, required this.state});

  final MusicPlayer player;
  final PlaybackState state;

  @override
  Widget build(BuildContext context) {
    final shuffled = state.shuffleMode != AudioServiceShuffleMode.none;
    final repeat = state.repeatMode;
    final repeatOne = repeat == AudioServiceRepeatMode.one;
    final repeatAll = repeat == AudioServiceRepeatMode.all;
    final nextRepeat = repeatOne
        ? AudioServiceRepeatMode.none
        : repeatAll
        ? AudioServiceRepeatMode.one
        : AudioServiceRepeatMode.all;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: IconButton(
            tooltip: shuffled ? 'Turn shuffle off' : 'Shuffle upcoming songs',
            onPressed: () => player.setShuffleMode(
              shuffled
                  ? AudioServiceShuffleMode.none
                  : AudioServiceShuffleMode.all,
            ),
            icon: Icon(Icons.shuffle_rounded, color: shuffled ? accent : muted),
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: 'Previous track',
            onPressed: _busy(state) ? null : player.skipToPrevious,
            iconSize: 28,
            icon: const Icon(Icons.skip_previous_rounded),
          ),
        ),
        _PlayButton(player: player, state: state, expanded: true),
        Flexible(
          child: IconButton(
            tooltip: 'Next track',
            onPressed: !_busy(state) && _hasNext(player, state)
                ? player.skipToNext
                : null,
            iconSize: 28,
            icon: const Icon(Icons.skip_next_rounded),
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: repeatOne
                ? 'Repeat one'
                : repeatAll
                ? 'Repeat queue'
                : 'Repeat off',
            onPressed: () => player.setRepeatMode(nextRepeat),
            icon: Icon(
              repeatOne ? Icons.repeat_one_rounded : Icons.repeat_rounded,
              color: repeatOne || repeatAll ? accent : muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.player,
    required this.state,
    this.expanded = false,
  });

  final MusicPlayer player;
  final PlaybackState state;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final busy = _busy(state);
    final icon = busy
        ? SizedBox.square(
            dimension: expanded ? 24 : 18,
            child: const CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded);
    final tooltip = busy
        ? 'Loading track'
        : state.playing
        ? 'Pause'
        : 'Play';
    final action = busy
        ? null
        : state.playing
        ? player.pause
        : player.play;
    if (!expanded) {
      return IconButton(tooltip: tooltip, onPressed: action, icon: icon);
    }
    return IconButton.filled(
      tooltip: tooltip,
      onPressed: action,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(60),
        backgroundColor: Colors.white.withValues(alpha: .13),
        foregroundColor: white,
      ),
      iconSize: 37,
      icon: icon,
    );
  }
}

class _TrackText extends StatelessWidget {
  const _TrackText({required this.item, this.error, this.expanded = false});

  final MediaItem item;
  final String? error;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: expanded
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.title,
          textAlign: expanded ? TextAlign.center : TextAlign.start,
          maxLines: expanded ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: expanded
              ? theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                )
              : theme.textTheme.titleMedium,
        ),
        Text(
          error ?? item.artist ?? '',
          textAlign: expanded ? TextAlign.center : TextAlign.start,
          maxLines: error == null ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: expanded
              ? theme.textTheme.bodyLarge?.copyWith(
                  color: error == null ? muted : theme.colorScheme.error,
                )
              : theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _Timeline extends StatefulWidget {
  const _Timeline({
    super.key,
    required this.player,
    required this.state,
    required this.duration,
  });

  final MusicPlayer player;
  final PlaybackState state;
  final Duration? duration;

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  double? _drag;

  void _seek(double value) =>
      widget.player.seek(Duration(milliseconds: value.round()));

  @override
  Widget build(BuildContext context) {
    final duration = widget.duration;
    if (duration == null || duration.inMilliseconds <= 0) {
      return _busy(widget.state)
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: LinearProgressIndicator(minHeight: 3),
            )
          : const SizedBox(height: 24);
    }
    final maximum = duration.inMilliseconds.toDouble();
    final enabled = !_busy(widget.state) && widget.state.errorMessage == null;
    return StreamBuilder<Duration>(
      stream: widget.player.position,
      initialData: widget.state.position,
      builder: (context, snapshot) {
        final position = (_drag ?? snapshot.data!.inMilliseconds.toDouble())
            .clamp(0.0, maximum);
        return Column(
          children: [
            Slider(
              value: position,
              max: maximum,
              onChangeStart: enabled
                  ? (value) => setState(() => _drag = value)
                  : null,
              onChanged: enabled
                  ? (value) {
                      if (_drag == null) {
                        _seek(value);
                      } else {
                        setState(() => _drag = value);
                      }
                    }
                  : null,
              onChangeEnd: enabled
                  ? (value) {
                      setState(() => _drag = null);
                      _seek(value);
                    }
                  : null,
              semanticFormatterCallback: (value) =>
                  _clock(Duration(milliseconds: value.round())),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _clock(Duration(milliseconds: position.round())),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    _clock(duration),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QueuePreview extends StatelessWidget {
  const _QueuePreview({
    required this.player,
    required this.current,
    required this.onOpen,
  });

  final MusicPlayer player;
  final int? current;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: surface,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 3, 12, 4),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.queue_music_rounded, color: accent, size: 21),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Up next',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton(onPressed: onOpen, child: const Text('Open queue')),
              ],
            ),
            StreamBuilder<List<MediaItem>>(
              stream: player.queue,
              initialData: player.queue.value,
              builder: (context, snapshot) {
                final queue = snapshot.data!;
                final start = (current ?? -1) + 1;
                if (start >= queue.length) {
                  return const Padding(
                    padding: EdgeInsets.only(bottom: 9),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'No upcoming songs',
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ),
                  );
                }
                final end = math.min(start + 2, queue.length);
                return Column(
                  children: [
                    const Divider(),
                    for (var index = start; index < end; index++)
                      TrackRow(
                        title: queue[index].title,
                        artist: queue[index].artist ?? '',
                        leading: MusicArtwork(
                          uri: queue[index].artUri,
                          size: 40,
                        ),
                        onTap: () => player.skipToQueueItem(index),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
