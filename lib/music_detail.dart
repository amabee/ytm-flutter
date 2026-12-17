import 'package:flutter/material.dart';

import 'discovery_view.dart';
import 'music_catalog.dart';
import 'music_player.dart';
import 'music_theme.dart';

class MusicDetail extends StatefulWidget {
  const MusicDetail({
    super.key,
    required this.link,
    required this.player,
    required this.onBack,
    required this.onOpen,
    required this.songRow,
    required this.onRadio,
  });

  final MusicLink link;
  final MusicPlayer player;
  final VoidCallback onBack;
  final ValueChanged<MusicLink> onOpen;
  final Widget Function(Track, VoidCallback) songRow;
  final void Function(Track, String?) onRadio;

  @override
  State<MusicDetail> createState() => _MusicDetailState();
}

class _MusicDetailState extends State<MusicDetail> {
  late Future<MusicPage> _page;

  @override
  void initState() {
    super.initState();
    _page = widget.player.catalog.browse(widget.link);
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [wine, ink],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: BackButton(onPressed: widget.onBack),
          ),
          Expanded(
            child: FutureBuilder<MusicPage>(
              future: _page,
              builder: (context, snapshot) {
                final page = snapshot.data;
                final link = page?.header ?? widget.link;
                final tracks = page?.tracks ?? const <Track>[];
                final isArtist = link.kind == MusicPageKind.artist;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                  children: [
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(isArtist ? 90 : 12),
                        child: MusicArtwork(uri: link.artwork, size: 160),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      link.title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    if (page?.artist case final artist?)
                      Center(
                        child: TextButton(
                          onPressed: () => widget.onOpen(artist),
                          child: Text('Go to ${artist.title}'),
                        ),
                      ),
                    const SizedBox(height: 5),
                    Text(
                      link.subtitle?.isNotEmpty == true
                          ? link.subtitle!
                          : switch (link.kind) {
                              MusicPageKind.artist => 'Artist',
                              MusicPageKind.album => 'Album',
                              MusicPageKind.playlist => 'Playlist',
                            },
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: muted),
                    ),
                    const SizedBox(height: 16),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else if (snapshot.hasError)
                      Center(
                        child: OutlinedButton.icon(
                          onPressed: () => setState(
                            () => _page = widget.player.catalog.browse(link),
                          ),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry loading tracks'),
                        ),
                      ),
                    if (tracks.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () =>
                                widget.player.playCollection(tracks),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Play'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () =>
                                widget.onRadio(tracks.first, page?.radioId),
                            icon: const Icon(Icons.radio_rounded),
                            label: const Text('Radio'),
                          ),
                          IconButton(
                            tooltip: 'Add all to queue',
                            onPressed: () async {
                              if (widget.player.followingRoom.value) return;
                              await widget.player.enqueueCollection(tracks);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Queue updated'),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.playlist_add_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        isArtist ? 'Top songs' : 'Tracks',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      for (final track in tracks)
                        widget.songRow(
                          track,
                          () => widget.player.playCollection(
                            tracks,
                            startId: track.id,
                          ),
                        ),
                    ],
                    for (final shelf in page?.shelves ?? <MusicShelf>[])
                      DiscoveryShelf(
                        title: shelf.title,
                        tracks: shelf.tracks,
                        links: shelf.links,
                        player: widget.player,
                        onOpen: widget.onOpen,
                      ),
                    if (page?.description case final description?) ...[
                      const SizedBox(height: 20),
                      Text(
                        'About',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(description, style: const TextStyle(color: muted)),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class SongMenu extends StatelessWidget {
  const SongMenu({
    super.key,
    required this.track,
    required this.onOpen,
    required this.onRadio,
  });

  final Track track;
  final ValueChanged<MusicLink> onOpen;
  final ValueChanged<Track> onRadio;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'More options for ${track.title}',
    onSelected: (action) {
      switch (action) {
        case 'artist':
          onOpen(
            MusicLink(track.artistId!, track.artist, MusicPageKind.artist),
          );
        case 'album':
          onOpen(
            MusicLink(
              track.albumId!,
              track.album ?? 'Album',
              MusicPageKind.album,
              subtitle: track.artist,
              artwork: track.artwork,
            ),
          );
        case 'radio':
          onRadio(track);
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'radio', child: Text('Start radio')),
      if (track.artistId != null)
        const PopupMenuItem(value: 'artist', child: Text('Go to artist')),
      if (track.albumId != null)
        const PopupMenuItem(value: 'album', child: Text('Go to album')),
    ],
  );
}
