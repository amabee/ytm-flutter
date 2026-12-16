import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'music_catalog.dart';
import 'music_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final catalog = MusicCatalog();
  final player = await AudioService.init(
    builder: () => MusicPlayer(catalog),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'dev.ytmflutter.ytm_flutter.playback',
      androidNotificationChannelName: 'Music playback',
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidStopForegroundOnPause: false,
      artDownscaleWidth: 128,
      artDownscaleHeight: 128,
    ),
  );
  PaintingBinding.instance.imageCache
    ..maximumSize = 64
    ..maximumSizeBytes = 4 * 1024 * 1024;
  runApp(MusicApp(catalog: catalog, player: player));
}

class MusicApp extends StatelessWidget {
  const MusicApp({super.key, required this.catalog, required this.player});

  final MusicCatalog catalog;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) {
    const background = Color(0xff111512);
    return MaterialApp(
      title: 'YTM Flutter',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xffb9ef93),
          brightness: Brightness.dark,
          surface: background,
        ),
        scaffoldBackgroundColor: background,
        useMaterial3: true,
      ),
      home: MusicHome(catalog: catalog, player: player),
    );
  }
}

class MusicHome extends StatefulWidget {
  const MusicHome({super.key, required this.catalog, required this.player});

  final MusicCatalog catalog;
  final MusicPlayer player;

  @override
  State<MusicHome> createState() => _MusicHomeState();
}

class _MusicHomeState extends State<MusicHome> {
  final _query = TextEditingController();
  List<Track> _tracks = const [];
  bool _queue = false;
  bool _loading = false;
  bool _searched = false;
  bool _error = false;
  int _searchRevision = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    final revision = ++_searchRevision;
    setState(() {
      _loading = true;
      _searched = true;
      _error = false;
      _tracks = const [];
    });
    try {
      final result = await widget.catalog.search(query);
      if (!mounted || revision != _searchRevision) return;
      setState(() {
        _tracks = result;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || revision != _searchRevision) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  Icon(
                    Icons.graphic_eq_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'YTM Flutter',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Spacer(),
                  IconButton(
                    isSelected: _queue,
                    tooltip: _queue ? 'Back to search' : 'Open queue',
                    icon: const Icon(Icons.queue_music_rounded),
                    selectedIcon: const Icon(Icons.search_rounded),
                    onPressed: () => setState(() => _queue = !_queue),
                  ),
                ],
              ),
            ),
            Expanded(child: _queue ? _queueBody() : _searchBody()),
            _NowPlaying(player: widget.player),
          ],
        ),
      ),
    );
  }

  Widget _searchBody() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Search songs or artists',
              prefixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search_rounded),
                onPressed: _search,
              ),
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _error
              ? Center(
                  child: TextButton(
                    onPressed: _search,
                    child: const Text('Search failed. Tap to retry.'),
                  ),
                )
              : _tracks.isEmpty
              ? Center(
                  child: Text(
                    _loading
                        ? 'Searching…'
                        : _searched
                        ? 'No songs found.'
                        : 'Find a song to play.',
                  ),
                )
              : ListView.builder(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: _tracks.length,
                  itemBuilder: (context, index) {
                    final track = _tracks[index];
                    return ListTile(
                      leading: _Artwork(uri: track.artwork),
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => widget.player.playTrack(track),
                      trailing: IconButton(
                        tooltip: 'Add to queue',
                        icon: const Icon(Icons.playlist_add_rounded),
                        onPressed: () async {
                          final added = await widget.player.enqueue(track);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  added ? 'Added to queue' : 'Already in queue',
                                ),
                              ),
                            );
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _queueBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Text(
            'Queue',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        Expanded(
          child: StreamBuilder<List<MediaItem>>(
            stream: widget.player.queue,
            builder: (context, snapshot) {
              final items = snapshot.data ?? const <MediaItem>[];
              if (items.isEmpty) {
                return const Center(child: Text('Your queue is empty.'));
              }
              return StreamBuilder<PlaybackState>(
                stream: widget.player.playbackState,
                builder: (context, playback) => ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final current = playback.data?.queueIndex == index;
                    return ListTile(
                      selected: current,
                      leading: _Artwork(uri: item.artUri),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        item.artist ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => widget.player.skipToQueueItem(index),
                      trailing: current
                          ? const Icon(
                              Icons.graphic_eq_rounded,
                              semanticLabel: 'Current track',
                            )
                          : IconButton(
                              tooltip: 'Remove from queue',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () =>
                                  widget.player.removeAt(index, item.id),
                            ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.player});
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: player.playbackState,
      builder: (context, state) => StreamBuilder<MediaItem?>(
        stream: player.mediaItem,
        builder: (context, snapshot) {
          final item = snapshot.data;
          if (item == null) return const SizedBox.shrink();
          final playback = state.data ?? PlaybackState();
          final busy =
              playback.processingState == AudioProcessingState.loading ||
              playback.processingState == AudioProcessingState.buffering;
          final duration = item.duration;
          return Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  if (duration != null && duration > Duration.zero)
                    StreamBuilder<Duration>(
                      stream: player.position,
                      builder: (context, position) {
                        final milliseconds = duration.inMilliseconds.toDouble();
                        return Slider(
                          semanticFormatterCallback: (value) =>
                              _timeLabel(Duration(milliseconds: value.round())),
                          value: (position.data ?? Duration.zero).inMilliseconds
                              .toDouble()
                              .clamp(0.0, milliseconds),
                          max: milliseconds,
                          onChanged: busy
                              ? null
                              : (value) => player.seek(
                                  Duration(milliseconds: value.round()),
                                ),
                        );
                      },
                    )
                  else if (busy)
                    const LinearProgressIndicator(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 8, 8),
                    child: Row(
                      children: [
                        _Artwork(uri: item.artUri),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                playback.errorMessage ?? item.artist ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Previous',
                          onPressed: busy ? null : player.skipToPrevious,
                          icon: const Icon(Icons.skip_previous_rounded),
                        ),
                        IconButton.filled(
                          tooltip: playback.playing ? 'Pause' : 'Play',
                          onPressed: busy
                              ? null
                              : playback.playing
                              ? player.pause
                              : player.play,
                          icon: Icon(
                            playback.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next',
                          onPressed: busy ? null : player.skipToNext,
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _timeLabel(Duration position) =>
      '${position.inMinutes} minutes ${position.inSeconds.remainder(60)} seconds';
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.uri});
  final Uri? uri;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.music_note_rounded, size: 20)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: 44,
        child: uri == null
            ? placeholder
            : Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                cacheWidth: 96,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
