import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_flutter/main.dart';
import 'package:ytm_flutter/melody_library.dart';
import 'package:ytm_flutter/music_catalog.dart';
import 'package:ytm_flutter/music_player.dart';
import 'package:ytm_flutter/music_theme.dart';
import 'package:ytm_flutter/player_view.dart';

const _song = Track('test-song', 'Night Drive', 'Example Artist', null);
const _artist = MusicLink('UC-example', 'Example Artist', MusicPageKind.artist);
const _album = MusicLink('MPRE-example', 'Midnight', MusicPageKind.album);

class _Catalog extends MusicCatalog {
  @override
  Future<List<Track>> search(String query) async => [_song];

  @override
  Future<MusicFeed> home({String? continuation}) async =>
      (shelves: const <MusicShelf>[], continuation: null);

  @override
  Future<List<MusicShelf>> explore() async => [];

  @override
  Future<List<MusicLink>> findPages(String query, MusicPageKind kind) async =>
      switch (kind) {
        MusicPageKind.artist => [_artist],
        MusicPageKind.album => [_album],
        MusicPageKind.playlist => [],
      };

  @override
  Future<MusicPage> browse(MusicLink link) async => (
    tracks: [_song],
    shelves: link.kind == MusicPageKind.artist
        ? <MusicShelf>[
            (title: 'Albums', tracks: <Track>[], links: [_album]),
          ]
        : <MusicShelf>[],
    radioId: null,
    description: null,
    header: link,
    artist: link.kind == MusicPageKind.album ? _artist : null,
  );

  @override
  Future<List<Track>> radio(Track seed, {String? playlistId}) async => [];
}

class _Player extends MusicPlayer {
  _Player(super.catalog);

  @override
  Future<bool> enqueue(Track track) async {
    queue.add([
      MediaItem(id: track.id, title: track.title, artist: track.artist),
    ]);
    return true;
  }

  @override
  Future<void> playTrack(Track track) async {
    mediaItem.add(
      MediaItem(id: track.id, title: track.title, artist: track.artist),
    );
    playbackState.add(
      PlaybackState(playing: true, processingState: AudioProcessingState.ready),
    );
  }
}

void main() {
  testWidgets('artists open album pages while retaining the search', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalog = _Catalog();
    await tester.pumpWidget(
      MusicApp(
        catalog: catalog,
        player: _Player(catalog),
        library: MelodyLibrary(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Example Artist');
    await tester.tap(find.byTooltip('Submit search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TrackRow, 'Example Artist'));
    await tester.pumpAndSettle();
    expect(find.text('Top songs'), findsOneWidget);
    await tester.ensureVisible(find.text('Midnight'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Midnight'));
    await tester.pumpAndSettle();
    expect(find.text('Tracks'), findsOneWidget);
    expect(find.text('Go to Example Artist'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TrackRow, 'Example Artist'), findsOneWidget);
  });
  testWidgets(
    'search results survive opening and closing Now Playing and Queue',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final catalog = _Catalog();
      final player = _Player(catalog);
      final library = MelodyLibrary();
      await tester.pumpWidget(
        MusicApp(catalog: catalog, player: player, library: library),
      );
      await tester.pumpAndSettle();
      expect(find.text('Night Drive'), findsOneWidget);
      expect(find.text('Quick picks'), findsOneWidget);

      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Night Drive');
      await tester.tap(find.byTooltip('Submit search'));
      await tester.pumpAndSettle();
      expect(find.text('Songs'), findsOneWidget);

      await tester.tap(find.byTooltip('Add Night Drive to queue'));
      await tester.pumpAndSettle();
      expect(player.queue.value.single.id, _song.id);

      await tester.tap(
        find.descendant(
          of: find.byType(TrackRow),
          matching: find.text('Night Drive'),
        ),
      );
      await tester.pumpAndSettle();
      final miniTitle = find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text('Night Drive'),
      );
      await tester.tap(miniTitle);
      await tester.pumpAndSettle();
      expect(find.text('Now Playing'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);

      await tester.tap(find.byTooltip('Save song'));
      await tester.pumpAndSettle();
      expect(library.isSaved(_song.id), isTrue);
      await tester.tap(find.text('Related'));
      await tester.pumpAndSettle();
      expect(find.text('No related songs found'), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);
      await tester.tap(find.byTooltip('Return to artwork'));
      await tester.pumpAndSettle();
      expect(find.text('Now Playing'), findsOneWidget);

      await tester.tap(find.byTooltip('Minimize player'));
      await tester.pumpAndSettle();
      expect(find.text('Songs'), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);

      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('Remove Night Drive from saved songs'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Open queue'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Night Drive from queue'), findsOneWidget);
      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      expect(find.text('Songs'), findsOneWidget);
    },
  );
}
