import 'package:flutter/material.dart';

import 'melody_library.dart';
import 'music_catalog.dart';
import 'music_player.dart';
import 'music_theme.dart';

class DiscoveryShelves extends StatefulWidget {
  const DiscoveryShelves({
    super.key,
    required this.catalog,
    required this.library,
    required this.player,
    required this.onOpen,
  });

  final MusicCatalog catalog;
  final MelodyLibrary library;
  final MusicPlayer player;
  final ValueChanged<MusicLink> onOpen;

  @override
  State<DiscoveryShelves> createState() => _DiscoveryShelvesState();
}

typedef _Discovery = ({
  List<MusicShelf> source,
  List<Track> mix,
  List<MusicLink> albums,
  List<MusicLink> community,
  List<MusicLink> trending,
});

class _DiscoveryShelvesState extends State<DiscoveryShelves> {
  late Future<_Discovery> _feed;
  bool _hadTaste = false;

  @override
  void initState() {
    super.initState();
    _feed = _load();
  }

  @override
  void didUpdateWidget(covariant DiscoveryShelves oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_hadTaste &&
        (widget.library.recent.isNotEmpty || widget.library.saved.isNotEmpty)) {
      _feed = _load();
    }
  }

  Future<List<T>> _available<T>(Future<List<T>> request) async {
    try {
      return await request;
    } catch (_) {
      return const [];
    }
  }

  Future<List<MusicShelf>> _source() async {
    final first = await widget.catalog.home();
    final token = first.continuation;
    if (token == null) return first.shelves;
    return [
      ...first.shelves,
      ...await _available(
        widget.catalog.home(continuation: token).then((page) => page.shelves),
      ),
    ];
  }

  Future<_Discovery> _load() async {
    final catalog = widget.catalog;
    final seed =
        widget.library.recent.firstOrNull ?? widget.library.saved.firstOrNull;
    _hadTaste = seed != null;
    final source = _available(_source());
    final explore = _available(catalog.explore());
    final mix = seed == null
        ? Future.value(<Track>[])
        : _available(catalog.radio(seed));
    final albums = seed == null
        ? explore.then(
            (shelves) => shelves
                .where((shelf) => shelf.title == 'New albums & singles')
                .expand((shelf) => shelf.links)
                .toList(),
          )
        : _available(catalog.findPages(seed.artist, MusicPageKind.album));
    final community = _available(
      catalog.findPages(seed?.artist ?? 'music mix', MusicPageKind.playlist),
    );
    final trending = explore.then((shelves) {
      final artists = shelves
          .where((shelf) => shelf.title.toLowerCase() == 'trending')
          .expand((shelf) => shelf.tracks)
          .map((track) => track.artist)
          .where((artist) => artist.isNotEmpty && artist != 'Unknown artist')
          .toSet()
          .take(3)
          .toList();
      if (artists.isEmpty) return Future.value(<MusicLink>[]);
      return Future.wait(
        artists.map(
          (artist) =>
              _available(catalog.findPages(artist, MusicPageKind.playlist)),
        ),
      ).then((results) => results.expand((links) => links.take(3)).toList());
    });
    return (
      source: await source,
      mix: await mix,
      albums: await albums,
      community: await community,
      trending: await trending,
    );
  }

  @override
  Widget build(BuildContext context) {
    final recent = widget.library.recent;
    final saved = widget.library.saved;
    final recentIds = recent.take(5).map((track) => track.id).toSet();
    final forgotten = [
      ...saved.reversed.where((track) => !recentIds.contains(track.id)),
      ...recent.skip(5).toList().reversed,
    ];
    return FutureBuilder<_Discovery>(
      future: _feed,
      builder: (context, snapshot) {
        final feed = snapshot.data;
        final source = {
          for (final shelf in feed?.source ?? <MusicShelf>[])
            shelf.title.toLowerCase(): shelf,
        };
        MusicShelf? upstream(String title) => source[title.toLowerCase()];
        final mixes = upstream('Mixed for you') ?? upstream('Song mixes');
        final newAlbums = upstream('Albums for you');
        final community = upstream('From the community');
        final trending = upstream('Trending community playlists');
        final albumCards = {
          for (final track in [...saved, ...recent])
            if (track.albumId != null && track.album != null)
              track.albumId!: MusicLink(
                track.albumId!,
                track.album!,
                MusicPageKind.album,
                subtitle: track.artist,
                artwork: track.artwork,
              ),
          for (final link in newAlbums?.links ?? feed?.albums ?? <MusicLink>[])
            link.id: link,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DiscoveryShelf(
              title: 'Mixed for you',
              subtitle: feed?.mix.isNotEmpty == true
                  ? null
                  : 'Song mixes from YouTube Music',
              tracks: feed?.mix.isNotEmpty == true
                  ? feed!.mix
                  : mixes?.tracks ?? const [],
              links: mixes?.links ?? const [],
              player: widget.player,
              onOpen: widget.onOpen,
            ),
            DiscoveryShelf(
              title: 'Forgotten favorites',
              tracks: {
                for (final track in forgotten) track.id: track,
              }.values.toList(),
              player: widget.player,
              onOpen: widget.onOpen,
            ),
            DiscoveryShelf(
              title: 'Albums for you',
              subtitle: !_hadTaste && newAlbums == null
                  ? 'New releases from Explore'
                  : null,
              links: albumCards.values.toList(),
              player: widget.player,
              onOpen: widget.onOpen,
            ),
            DiscoveryShelf(
              title: 'From your library',
              tracks: saved,
              player: widget.player,
              onOpen: widget.onOpen,
            ),
            DiscoveryShelf(
              title: 'From the community',
              links: community?.links ?? feed?.community ?? const [],
              player: widget.player,
              onOpen: widget.onOpen,
            ),
            DiscoveryShelf(
              title: 'Trending community playlists',
              subtitle: trending == null
                  ? 'Community picks for artists on Trending'
                  : null,
              links: trending?.links ?? feed?.trending ?? const [],
              player: widget.player,
              onOpen: widget.onOpen,
            ),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: LinearProgressIndicator(),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _feed = _load()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Refresh recommendations'),
                ),
              ),
          ],
        );
      },
    );
  }
}

class DiscoveryShelf extends StatelessWidget {
  const DiscoveryShelf({
    super.key,
    required this.title,
    this.subtitle,
    this.tracks = const [],
    this.links = const [],
    required this.player,
    required this.onOpen,
  });

  final String title;
  final String? subtitle;
  final List<Track> tracks;
  final List<MusicLink> links;
  final MusicPlayer player;
  final ValueChanged<MusicLink> onOpen;

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (final link in {for (final link in links) link.id: link}.values)
        (link.title, link.subtitle, link.artwork, () => onOpen(link)),
      for (final track in tracks)
        (
          track.title,
          track.artist,
          track.artwork,
          () {
            player.playCollection(tracks, startId: track.id);
          },
        ),
    ].take(15).toList();
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          if (subtitle != null)
            Text(subtitle!, style: const TextStyle(color: muted)),
          const SizedBox(height: 10),
          SizedBox(
            height: 156,
            child: ListView.separated(
              primary: false,
              scrollDirection: Axis.horizontal,
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(width: 11),
              itemBuilder: (context, index) {
                final (name, credit, artwork, open) = cards[index];
                return SizedBox(
                  width: 111,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: open,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MusicArtwork(uri: artwork, size: 111),
                        const SizedBox(height: 6),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (credit != null && credit.isNotEmpty)
                          Text(
                            credit,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
