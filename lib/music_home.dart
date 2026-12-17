import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import 'discovery_view.dart';
import 'listening_room.dart';
import 'listening_room_view.dart';
import 'melody_library.dart';
import 'music_catalog.dart';
import 'music_detail.dart';
import 'music_player.dart';
import 'music_theme.dart';
import 'player_view.dart';

enum _Page { home, search, library, queue, jam }

const _moods = [
  ('Feel good', 'feel good songs'),
  ('Chill', 'chill acoustic songs'),
  ('Focus', 'lofi instrumental focus'),
  ('Workout', 'workout music'),
];

class MusicHome extends StatefulWidget {
  const MusicHome({
    super.key,
    required this.catalog,
    required this.player,
    required this.library,
  });

  final MusicCatalog catalog;
  final MusicPlayer player;
  final MelodyLibrary library;

  @override
  State<MusicHome> createState() => _MusicHomeState();
}

class _MusicHomeState extends State<MusicHome> {
  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  final _recentSearches = <String>[];
  late final StreamSubscription<PlaybackState> _history;
  late final ListeningRoom _room;
  late Future<List<Track>> _quickPicks;
  final _details = <MusicLink>[];
  MusicPageKind? _searchKind;
  Future<List<MusicLink>>? _matchingPages;
  int _radioRevision = 0;
  List<Track> _results = const [];
  _Page _page = _Page.home;
  String? _submitted;
  bool _playerOpen = false;
  bool _searching = false;
  bool _searchError = false;
  bool _showHistory = false;
  String? _lastRecordedId;
  int _searchRevision = 0;

  MusicPlayer get _player => widget.player;

  @override
  void initState() {
    super.initState();
    _room = ListeningRoom(_player);
    _quickPicks = _loadQuickPicks();
    _history = _player.playbackState.listen((state) {
      final item = _player.mediaItem.value;
      if (!mounted ||
          !state.playing ||
          item == null ||
          _lastRecordedId == item.id) {
        return;
      }
      _lastRecordedId = item.id;
      unawaited(
        widget.library.recordPlayed(item).catchError((Object error) {
          if (_lastRecordedId == item.id) _lastRecordedId = null;
          debugPrint('Melodyx could not save play history: $error');
        }),
      );
    });
  }

  Future<List<Track>> _loadQuickPicks() async {
    return (await widget.catalog.search('pop rock classics')).take(6).toList();
  }

  @override
  void dispose() {
    _room.dispose();
    _history.cancel();
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _go(_Page page, {bool focusSearch = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _details.clear();
      _page = page;
      _playerOpen = false;
    });
    if (focusSearch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _page == _Page.search && !_playerOpen) {
          _searchFocus.requestFocus();
        }
      });
    }
  }

  Future<void> _search(String value) async {
    final query = value.trim();
    if (query.isEmpty) return;
    _searchFocus.unfocus();
    _query.text = query;
    final revision = ++_searchRevision;
    setState(() {
      _page = _Page.search;
      _playerOpen = false;
      _submitted = query;
      _searching = true;
      _searchError = false;
      _results = const [];
      _searchKind = null;
      _matchingPages = null;
      _recentSearches.removeWhere(
        (entry) => entry.toLowerCase() == query.toLowerCase(),
      );
      _recentSearches.insert(0, query);
      if (_recentSearches.length > 5) _recentSearches.removeLast();
    });
    try {
      final results = await widget.catalog.search(query);
      if (!mounted || revision != _searchRevision) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || revision != _searchRevision) return;
      setState(() {
        _searchError = true;
        _searching = false;
      });
    }
  }

  void _clearSearch() {
    _searchRevision++;
    _query.clear();
    setState(() {
      _submitted = null;
      _searching = false;
      _searchError = false;
      _results = const [];
      _searchKind = null;
      _matchingPages = null;
    });
    _searchFocus.requestFocus();
  }

  void _openPlayer() {
    FocusManager.instance.primaryFocus?.unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _playerOpen = true);
  }

  Future<void> _enqueue(Track track) async {
    if (_room.guest) {
      final requested = _room.requestTrack(track);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              requested
                  ? 'Song requested'
                  : 'The host has disabled song requests',
            ),
          ),
        );
      return;
    }
    final added = await _player.enqueue(track);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(added ? 'Added to queue' : 'Already in queue'),
          action: added
              ? SnackBarAction(label: 'View', onPressed: () => _go(_Page.queue))
              : null,
        ),
      );
  }

  void _openDetail(MusicLink link) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _playerOpen = false;
      if (_details.lastOrNull?.id != link.id) _details.add(link);
    });
  }

  void _closeDetail() => setState(() => _details.removeLast());

  Future<void> _radio(Track seed, [String? playlist]) async {
    final messenger = ScaffoldMessenger.of(context);
    if (_room.guest) {
      messenger.showSnackBar(
        const SnackBar(content: Text('The host controls playback')),
      );
      return;
    }
    final revision = ++_radioRevision;
    final current = _player.mediaItem.value?.id;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Loading radio…')));
    try {
      final mix = await widget.catalog.radio(seed, playlistId: playlist);
      if (!mounted || revision != _radioRevision) return;
      messenger.hideCurrentSnackBar();
      if (current != _player.mediaItem.value?.id || _room.guest) return;
      if (mix.isEmpty) throw StateError('Empty mix');
      _player.setAutoplay(true);
      await _player.playCollection([
        if (playlist == null) seed,
        ...mix,
      ], isRadio: true);
    } catch (_) {
      if (!mounted || revision != _radioRevision) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Radio unavailable. Try again.')),
        );
    }
  }

  void _selectSearchKind(MusicPageKind? kind) {
    final query = _submitted;
    if (query == null) return;
    setState(() {
      _searchKind = kind;
      _matchingPages = kind == null
          ? null
          : widget.catalog.findPages(query, kind);
    });
  }

  Future<void> _toggleSaved(Track track) async {
    try {
      await widget.library.toggleSaved(track);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t update your library')),
      );
    }
  }

  Widget _song(Track track, {bool showArtwork = true, VoidCallback? onPlay}) {
    return TrackRow(
      title: track.title,
      artist: track.artist,
      leading: showArtwork
          ? MusicArtwork(uri: track.artwork, size: 44)
          : const TrackGlyph(Icons.music_note_rounded),
      onTap: onPlay ?? () => _player.playTrack(track),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Add ${track.title} to queue',
            icon: const Icon(Icons.playlist_add_rounded, color: muted),
            onPressed: () => _enqueue(track),
          ),
          SongMenu(track: track, onOpen: _openDetail, onRadio: _radio),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_playerOpen && _details.isEmpty && _page == _Page.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_playerOpen) {
          setState(() => _playerOpen = false);
        } else if (_details.isNotEmpty) {
          _closeDetail();
        } else {
          _go(_Page.home);
        }
      },
      child: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) => Scaffold(
          body: SafeArea(
            bottom: _playerOpen,
            child: _playerOpen
                ? PlayerView(
                    player: _player,
                    library: widget.library,
                    onClose: () => setState(() => _playerOpen = false),
                    onQueue: () => _go(_Page.queue),
                    onSave: _toggleSaved,
                    onAddToQueue: _enqueue,
                    songActions: (track) => SongMenu(
                      track: track,
                      onOpen: _openDetail,
                      onRadio: _radio,
                    ),
                  )
                : _details.isNotEmpty
                ? MusicDetail(
                    key: ValueKey(_details.last.id),
                    link: _details.last,
                    player: _player,
                    onBack: _closeDetail,
                    onOpen: _openDetail,
                    songRow: (track, play) => _song(track, onPlay: play),
                    onRadio: _radio,
                  )
                : switch (_page) {
                    _Page.home => _home(),
                    _Page.search => _searchPage(),
                    _Page.library => _libraryPage(),
                    _Page.queue => _queuePage(),
                    _Page.jam => ListeningRoomView(
                      room: _room,
                      onBack: () => _go(_Page.home),
                    ),
                  },
          ),
          bottomNavigationBar: _playerOpen
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MiniPlayer(player: _player, onOpen: _openPlayer),
                    _Navigation(page: _page, onSelect: _go),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _home() {
    final recent = widget.library.recent;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomCenter,
          stops: [0, .38, 1],
          colors: [Color(0xff29223e), ink, Color(0xff1c0b1c)],
        ),
      ),
      child: ListView(
        key: const PageStorageKey('home'),
        addRepaintBoundaries: false,
        padding: const EdgeInsets.fromLTRB(16, 5, 16, 20),
        children: [
          Row(
            children: [
              const Expanded(child: _Brand()),
              IconButton(
                tooltip: 'Listen together',
                onPressed: () => _go(_Page.jam),
                icon: const Icon(Icons.groups_2_outlined),
              ),
              IconButton(
                tooltip: 'Search songs or artists',
                onPressed: () => _go(_Page.search, focusSearch: true),
                icon: const Icon(Icons.search_rounded),
              ),
            ],
          ),
          const SizedBox(height: 3),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (label, terms) in _moods)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(label),
                      backgroundColor: panel,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      side: BorderSide.none,
                      onPressed: () => _search(terms),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (recent.isNotEmpty) ...[
            const _SectionTitle('Listen again'),
            _CoverShelf(
              tracks: recent.take(6).toList(growable: false),
              onPlay: _player.playTrack,
              onQueue: _enqueue,
            ),
            const SizedBox(height: 17),
          ],
          const _SectionTitle('Quick picks'),
          FutureBuilder<List<Track>>(
            future: _quickPicks,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              final tracks = snapshot.data;
              if (tracks == null || tracks.isEmpty) {
                return OutlinedButton.icon(
                  onPressed: () =>
                      setState(() => _quickPicks = _loadQuickPicks()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Refresh quick picks'),
                );
              }
              final recentIds = recent.take(6).map((item) => item.id).toSet();
              final picks = tracks
                  .where((track) => !recentIds.contains(track.id))
                  .take(recentIds.isEmpty ? 6 : 3)
                  .toList(growable: false);
              return _CoverShelf(
                tracks: picks.isEmpty ? tracks.take(3).toList() : picks,
                onPlay: _player.playTrack,
                onQueue: _enqueue,
              );
            },
          ),
          DiscoveryShelves(
            catalog: widget.catalog,
            library: widget.library,
            player: _player,
            onOpen: _openDetail,
          ),
        ],
      ),
    );
  }

  Widget _searchPage() {
    return Column(
      key: const ValueKey('search'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 9),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: TextField(
            controller: _query,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            onSubmitted: _search,
            decoration: InputDecoration(
              hintText: 'Search songs or artists',
              prefixIcon: IconButton(
                tooltip: 'Submit search',
                onPressed: () => _search(_query.text),
                icon: const Icon(Icons.search_rounded),
              ),
              suffixIcon: ValueListenableBuilder(
                valueListenable: _query,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: _clearSearch,
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
              filled: true,
              fillColor: surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (_submitted != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (label, kind) in const [
                    ('Songs', null),
                    ('Artists', MusicPageKind.artist),
                    ('Albums', MusicPageKind.album),
                    ('Playlists', MusicPageKind.playlist),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: kind == _searchKind,
                        onSelected: (_) => _selectSearchKind(kind),
                      ),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Expanded(child: _searchContent()),
      ],
    );
  }

  Widget _searchContent() {
    final kind = _searchKind;
    if (kind != null) {
      return FutureBuilder<List<MusicLink>>(
        future: _matchingPages,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(),
            );
          }
          if (snapshot.hasError) {
            return _Message(
              icon: Icons.wifi_off_rounded,
              title: 'Search failed',
              action: TextButton(
                onPressed: () => _selectSearchKind(kind),
                child: const Text('Try again'),
              ),
            );
          }
          final results = snapshot.data ?? const [];
          if (results.isEmpty) {
            return const _Message(
              icon: Icons.search_off_rounded,
              title: 'No matches found',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: results.length,
            itemBuilder: (context, index) {
              final link = results[index];
              return TrackRow(
                title: link.title,
                artist: link.subtitle ?? '',
                leading: MusicArtwork(uri: link.artwork, size: 44),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openDetail(link),
              );
            },
          );
        },
      );
    }
    if (_searching) {
      return const Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: LinearProgressIndicator(),
        ),
      );
    }
    if (_searchError) {
      return _Message(
        icon: Icons.wifi_off_rounded,
        title: 'Search failed',
        action: TextButton(
          onPressed: () => _search(_submitted!),
          child: const Text('Try again'),
        ),
      );
    }
    if (_submitted == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        children: [
          if (_recentSearches.isNotEmpty) ...[
            const _SectionTitle('Recent searches'),
            for (final query in _recentSearches)
              ListTile(
                leading: const Icon(Icons.history_rounded, color: muted),
                title: Text(query),
                trailing: const Icon(
                  Icons.north_west_rounded,
                  size: 18,
                  color: muted,
                ),
                onTap: () => _search(query),
              ),
            const SizedBox(height: 18),
          ],
          const _SectionTitle('Browse by mood'),
          for (var row = 0; row < _moods.length; row += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                children: [
                  for (var column = 0; column < 2; column++) ...[
                    if (column > 0) const SizedBox(width: 9),
                    Expanded(
                      child: _MoodTile(
                        label: _moods[row + column].$1,
                        icon: const [
                          Icons.wb_sunny_outlined,
                          Icons.nightlight_outlined,
                          Icons.headphones_outlined,
                          Icons.bolt_outlined,
                        ][row + column],
                        onTap: () => _search(_moods[row + column].$2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    }
    if (_results.isEmpty) {
      return const _Message(
        icon: Icons.search_off_rounded,
        title: 'No songs found',
      );
    }
    return ListView.builder(
      key: PageStorageKey('results:$_submitted'),
      addRepaintBoundaries: false,
      scrollCacheExtent: const ScrollCacheExtent.pixels(64),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(18, 9, 18, 12),
      itemCount: _results.length,
      itemBuilder: (context, index) => index == 0
          ? Material(
              color: surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: outline),
              ),
              child: _song(_results.first),
            )
          : _song(_results[index], showArtwork: index < 3),
    );
  }

  Widget _libraryPage() {
    final tracks = _showHistory ? widget.library.recent : widget.library.saved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 7),
          child: Row(
            children: [
              const Expanded(child: _PageTitle('Library')),
              IconButton(
                tooltip: 'Open queue',
                onPressed: () => _go(_Page.queue),
                icon: const Icon(Icons.queue_music_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Saved songs'),
                selected: !_showHistory,
                onSelected: (_) => setState(() => _showHistory = false),
              ),
              ChoiceChip(
                label: const Text('History'),
                selected: _showHistory,
                onSelected: (_) => setState(() => _showHistory = true),
              ),
            ],
          ),
        ),
        Expanded(
          child: tracks.isEmpty
              ? _Message(
                  icon: _showHistory
                      ? Icons.history_rounded
                      : Icons.favorite_border_rounded,
                  title: _showHistory
                      ? 'Your listening history is empty'
                      : 'No saved songs yet',
                  action: TextButton(
                    onPressed: () => _go(_Page.search, focusSearch: true),
                    child: const Text('Find songs'),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  addRepaintBoundaries: false,
                  itemCount: tracks.length,
                  itemBuilder: (_, index) {
                    final track = tracks[index];
                    final saved = widget.library.isSaved(track.id);
                    return TrackRow(
                      title: track.title,
                      artist: track.artist,
                      leading: MusicArtwork(uri: track.artwork, size: 42),
                      onTap: () => _player.playTrack(track),
                      trailing: IconButton(
                        tooltip: saved
                            ? 'Remove ${track.title} from saved songs'
                            : 'Save ${track.title}',
                        onPressed: () => _toggleSaved(track),
                        icon: Icon(
                          saved
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: saved ? accent : muted,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _queuePage() {
    return Column(
      key: const ValueKey('queue'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 18, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back to Library',
                onPressed: () => _go(_Page.library),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const Expanded(child: _PageTitle('Queue')),
            ],
          ),
        ),
        AutoplaySwitch(player: _player),
        Expanded(
          child: StreamBuilder<List<MediaItem>>(
            stream: _player.queue,
            initialData: _player.queue.value,
            builder: (context, snapshot) {
              final items = snapshot.data!;
              if (items.isEmpty) {
                return _Message(
                  icon: Icons.queue_music_rounded,
                  title: 'Your queue is empty',
                  action: TextButton(
                    onPressed: () => _go(_Page.search, focusSearch: true),
                    child: const Text('Find songs'),
                  ),
                );
              }
              return StreamBuilder<PlaybackState>(
                stream: _player.playbackState,
                initialData: _player.playbackState.value,
                builder: (context, playback) {
                  final currentIndex = playback.data?.queueIndex;
                  return ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                    header: _SectionTitle(
                      '${items.length} ${items.length == 1 ? 'song' : 'songs'}',
                    ),
                    itemCount: items.length,
                    onReorderItem: (oldIndex, newIndex) {
                      final order = [...items];
                      final moved = order.removeAt(oldIndex);
                      final before = newIndex < order.length
                          ? order[newIndex].id
                          : null;
                      _player.moveQueueItem(moved.id, beforeId: before);
                    },
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final current = currentIndex == index;
                      return TrackRow(
                        key: ValueKey(item.id),
                        title: item.title,
                        artist: item.artist ?? '',
                        active: current,
                        leading: current
                            ? const TrackGlyph(
                                Icons.graphic_eq_rounded,
                                active: true,
                              )
                            : MusicArtwork(uri: item.artUri, size: 40),
                        onTap: () => current
                            ? _openPlayer()
                            : _player.playTrack(
                                Track(
                                  item.id,
                                  item.title,
                                  item.artist ?? '',
                                  item.artUri,
                                ),
                              ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!current)
                              IconButton(
                                tooltip: 'Remove ${item.title} from queue',
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: muted,
                                  size: 19,
                                ),
                                onPressed: () =>
                                    _player.removeAt(index, item.id),
                              ),
                            ReorderableDragStartListener(
                              index: index,
                              child: Tooltip(
                                message: 'Drag to reorder ${item.title}',
                                child: const SizedBox.square(
                                  dimension: 36,
                                  child: Icon(
                                    Icons.drag_handle_rounded,
                                    color: muted,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: accent,
          ),
          child: const Icon(
            Icons.graphic_eq_rounded,
            size: 21,
            color: accentInk,
          ),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            'Melodyx',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      ],
    );
  }
}

class _PageTitle extends StatelessWidget {
  const _PageTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(title, style: Theme.of(context).textTheme.headlineLarge),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

class _CoverShelf extends StatelessWidget {
  const _CoverShelf({
    required this.tracks,
    required this.onPlay,
    required this.onQueue,
  });

  final List<Track> tracks;
  final ValueChanged<Track> onPlay;
  final ValueChanged<Track> onQueue;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 9.0;
        final columns = constraints.maxWidth < 245 ? 2 : 3;
        final size = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 12,
          children: [
            for (final track in tracks)
              SizedBox(
                width: size,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onPlay(track),
                    onLongPress: () => onQueue(track),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MusicArtwork(
                          uri: track.artwork,
                          size: size,
                          resolution: 80,
                          radius: 5,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MoodTile extends StatelessWidget {
  const _MoodTile({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: surface,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: accent, size: 23),
            const SizedBox(height: 8),
            Text(label, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, this.action});

  final IconData icon;
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 37, color: muted),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        ?action,
      ],
    ),
  );
}

class _Navigation extends StatelessWidget {
  const _Navigation({required this.page, required this.onSelect});

  final _Page page;
  final ValueChanged<_Page> onSelect;

  @override
  Widget build(BuildContext context) {
    const entries = [
      (_Page.home, Icons.home_rounded, 'Home'),
      (_Page.search, Icons.explore_outlined, 'Explore'),
      (_Page.library, Icons.library_music_outlined, 'Library'),
    ];
    return Material(
      color: surface,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(),
            Row(
              children: [
                for (final (destination, icon, label) in entries)
                  Expanded(
                    child: Semantics(
                      selected:
                          destination ==
                          (page == _Page.queue ? _Page.library : page),
                      button: true,
                      child: InkWell(
                        onTap: () => onSelect(destination),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 7, 4, 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 23,
                                color:
                                    destination ==
                                        (page == _Page.queue
                                            ? _Page.library
                                            : page)
                                    ? accent
                                    : white,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  color:
                                      destination ==
                                          (page == _Page.queue
                                              ? _Page.library
                                              : page)
                                      ? accent
                                      : muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
