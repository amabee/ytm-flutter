import 'dart:convert';

import 'package:http/http.dart' as http;

import 'music_stream.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class Track {
  const Track(
    this.id,
    this.title,
    this.artist,
    this.artwork, {
    this.artistId,
    this.albumId,
    this.album,
  });

  final String id;
  final String title;
  final String artist;
  final Uri? artwork;
  final String? artistId;
  final String? albumId;
  final String? album;
}

enum MusicPageKind { artist, album, playlist }

class MusicLink {
  const MusicLink(
    this.id,
    this.title,
    this.kind, {
    this.subtitle,
    this.artwork,
  });

  final String id;
  final String title;
  final MusicPageKind kind;
  final String? subtitle;
  final Uri? artwork;
}

typedef MusicShelf = ({
  String title,
  List<Track> tracks,
  List<MusicLink> links,
});
typedef MusicFeed = ({List<MusicShelf> shelves, String? continuation});
typedef MusicPage = ({
  List<Track> tracks,
  List<MusicShelf> shelves,
  String? radioId,
  String? description,
  MusicLink header,
  MusicLink? artist,
});

class MusicCatalog {
  MusicCatalog({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  final _streamHttp = _StreamHttpClient();
  late final _youtube = YoutubeExplode(httpClient: _streamHttp);

  Future<Map> _request(String endpoint, Map<String, Object?> arguments) async {
    const origin = 'https://music.youtube.com';
    final response = await _http
        .post(
          Uri.parse('$origin/youtubei/v1/$endpoint?prettyPrint=false'),
          headers: {
            'Content-Type': 'application/json',
            'Origin': origin,
            'Referer': '$origin/',
          },
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'WEB_REMIX',
                'clientVersion': '1.20260406.01.00',
                'hl': 'en',
              },
            },
            ...arguments,
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw StateError('Music $endpoint returned HTTP ${response.statusCode}.');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map) throw const FormatException('Unexpected music response.');
    return data;
  }

  Future<List<Track>> search(String query) async {
    final data = await _request('search', {
      'query': query,
      'params': 'EgWKAQIIAWoKEAkQChAFEAMQBA%3D%3D',
    });
    if (!data.containsKey('contents')) {
      throw const FormatException('Unexpected music search response.');
    }
    return _distinctTracks(_renderers(data).map(_song)).take(30).toList();
  }

  Future<List<MusicLink>> findPages(String query, MusicPageKind kind) async {
    final params = switch (kind) {
      MusicPageKind.artist => 'EgWKAQIgAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D',
      MusicPageKind.album => 'EgWKAQIYAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D',
      MusicPageKind.playlist => 'EgeKAQQoAEABahIQAxAEEAkQDhAKEAUQERAQEBU%3D',
    };
    final data = await _request('search', {'query': query, 'params': params});
    return _cards(data).where((link) => link.kind == kind).take(12).toList();
  }

  Future<MusicFeed> home({String? continuation}) async {
    final data = await _request('browse', {
      if (continuation == null)
        'browseId': 'FEmusic_home'
      else
        'continuation': continuation,
    });
    final section =
        _named(data, 'sectionListContinuation').firstOrNull ??
        _named(data, 'sectionListRenderer').firstOrNull;
    if (section == null) throw const FormatException('Home feed unavailable.');
    return (
      shelves: _shelves(section),
      continuation:
          _named(
                section['continuations'],
                'nextContinuationData',
              ).firstOrNull?['continuation']
              as String?,
    );
  }

  Future<List<MusicShelf>> explore() async =>
      _shelves(await _request('browse', {'browseId': 'FEmusic_explore'}));

  Future<MusicPage> browse(MusicLink link) async {
    if (link.kind == MusicPageKind.playlist && link.id.startsWith('RD')) {
      final tracks = await radio(
        const Track('', '', '', null),
        playlistId: link.id,
      );
      return (
        tracks: tracks,
        shelves: const <MusicShelf>[],
        radioId: link.id,
        description: null,
        header: link,
        artist: null,
      );
    }
    final data = await _request('browse', {'browseId': link.id});
    final rawHeader = _map(
      _named(data, 'musicImmersiveHeaderRenderer').firstOrNull ??
          _named(data, 'musicVisualHeaderRenderer').firstOrNull ??
          _named(data, 'musicResponsiveHeaderRenderer').firstOrNull ??
          _named(data, 'musicDetailHeaderRenderer').firstOrNull,
    );
    final headerArtist = _list(_map(rawHeader['straplineTextOne'])['runs'])
        .whereType<Map>()
        .map((run) => _link(run['navigationEndpoint'], run['text']))
        .whereType<MusicLink>()
        .where((link) => link.kind == MusicPageKind.artist)
        .firstOrNull;
    final header = MusicLink(
      link.id,
      _text(rawHeader['title']) ?? link.title,
      link.kind,
      subtitle:
          headerArtist?.title ?? link.subtitle ?? _text(rawHeader['subtitle']),
      artwork: _image(rawHeader['thumbnail']) ?? link.artwork,
    );
    final sections = _shelves(data, page: header);
    final trackShelf = _named(data, 'musicPlaylistShelfRenderer').firstOrNull;
    final artistSongs = _named(data, 'musicShelfRenderer').firstOrNull;
    final songs = _distinctTracks(
      _renderers(
        trackShelf ?? artistSongs ?? data,
      ).map((row) => _song(row, page: header, headerArtist: headerArtist)),
    ).toList();
    final mix =
        [
              ..._named(rawHeader['startRadioButton'], 'watchEndpoint'),
              ..._named(rawHeader['buttons'], 'watchPlaylistEndpoint'),
            ]
            .map((endpoint) => endpoint['playlistId'])
            .whereType<String>()
            .firstWhere(
              (id) => id.startsWith('RD') && !id.startsWith('RDAMVM'),
              orElse: () => '',
            );
    if (songs.isEmpty && sections.isEmpty) {
      throw const FormatException('Music page unavailable.');
    }
    return (
      tracks: songs,
      shelves: sections,
      radioId: mix.isEmpty ? null : mix,
      header: header,
      artist: headerArtist,
      description:
          _text(
            _named(
              data,
              'musicDescriptionShelfRenderer',
            ).firstOrNull?['description'],
          ) ??
          _text(
            _named(
              data,
              'musicImmersiveHeaderRenderer',
            ).firstOrNull?['description'],
          ),
    );
  }

  Future<List<Track>> radio(Track seed, {String? playlistId}) async {
    final data = await _request('next', {
      'playlistId': playlistId ?? 'RDAMVM${seed.id}',
      'params': playlistId == null ? 'wAEB8gECeAE%3D' : 'wAEB',
      'enablePersistentPlaylistPanel': true,
      'isAudioOnly': true,
      if (playlistId == null) 'tunerSettingValue': 'AUTOMIX_SETTING_NORMAL',
    });
    return _distinctTracks(
          _named(data, 'playlistPanelVideoRenderer').map(_song),
        )
        .where((track) => playlistId != null || track.id != seed.id)
        .take(25)
        .toList();
  }

  static Iterable<Track> _distinctTracks(Iterable<Track?> tracks) sync* {
    final seen = <String>{};
    for (final track in tracks.whereType<Track>()) {
      if (seen.add(track.id)) yield track;
    }
  }

  static List<MusicShelf> _shelves(Object? data, {MusicLink? page}) {
    final shelves = <MusicShelf>[];
    for (final candidate in _named(data, 'musicCarouselShelfRenderer')) {
      final header = _map(
        _map(candidate['header'])['musicCarouselShelfBasicHeaderRenderer'],
      );
      final title = _text(header['title']);
      if (title == null) continue;
      final contents = candidate['contents'];
      final tracks = _distinctTracks([
        ..._renderers(contents).map((row) => _song(row, page: page)),
        ..._named(contents, 'musicTwoRowItemRenderer').map(_song),
      ]).toList();
      final links = _cards(contents).toList();
      if (tracks.isNotEmpty || links.isNotEmpty) {
        shelves.add((title: title, tracks: tracks, links: links));
      }
    }
    return shelves;
  }

  static Iterable<MusicLink> _cards(Object? data) sync* {
    final seen = <String>{};
    for (final row in [
      ..._named(data, 'musicTwoRowItemRenderer'),
      ..._renderers(data),
    ]) {
      final columns = _list(row['flexColumns']);
      final firstRun = _runs(columns.firstOrNull).firstOrNull;
      final card = _link(
        row['navigationEndpoint'] ??
            firstRun?['navigationEndpoint'] ??
            _named(row['title'], 'navigationEndpoint').firstOrNull,
        _text(row['title']) ?? firstRun?['text'],
        subtitle:
            _text(row['subtitle']) ??
            _runs(
              columns.skip(1).firstOrNull,
            ).map((run) => run['text']).whereType<String>().join(),
        artwork: _image(row['thumbnailRenderer'] ?? row['thumbnail']),
      );
      if (card != null && seen.add(card.id)) yield card;
    }
  }

  static MusicLink? _link(
    Object? endpoint,
    Object? title, {
    String? subtitle,
    Uri? artwork,
  }) {
    final playlist = _map(
      _map(endpoint)['watchPlaylistEndpoint'],
    )['playlistId'];
    if (playlist is String &&
        playlist.isNotEmpty &&
        title is String &&
        title.isNotEmpty) {
      return MusicLink(
        playlist.startsWith('RD') ? playlist : 'VL$playlist',
        title,
        MusicPageKind.playlist,
        subtitle: subtitle,
        artwork: artwork,
      );
    }
    final browse = _map(_map(endpoint)['browseEndpoint']);
    final id = browse['browseId'];
    if (id is! String || title is! String || title.isEmpty) return null;
    final config = _map(
      _map(
        browse['browseEndpointContextSupportedConfigs'],
      )['browseEndpointContextMusicConfig'],
    );
    final kind = switch (config['pageType']) {
      'MUSIC_PAGE_TYPE_ARTIST' ||
      'MUSIC_PAGE_TYPE_USER_CHANNEL' => MusicPageKind.artist,
      'MUSIC_PAGE_TYPE_ALBUM' ||
      'MUSIC_PAGE_TYPE_AUDIOBOOK' => MusicPageKind.album,
      'MUSIC_PAGE_TYPE_PLAYLIST' => MusicPageKind.playlist,
      _ when id.startsWith('UC') => MusicPageKind.artist,
      _ when id.startsWith('MPRE') => MusicPageKind.album,
      _ when id.startsWith('VL') => MusicPageKind.playlist,
      _ => null,
    };
    if (kind == null) return null;
    return MusicLink(id, title, kind, subtitle: subtitle, artwork: artwork);
  }

  static String? _text(Object? data) {
    final fields = _map(data);
    final text =
        fields['simpleText'] ??
        _list(
          fields['runs'],
        ).whereType<Map>().map((run) => run['text']).whereType<String>().join();
    return text is String && text.trim().isNotEmpty ? text : null;
  }

  static Uri? _image(Object? data) {
    var thumbnails = _map(data)['thumbnails'];
    thumbnails ??= _named(data, 'thumbnail').firstOrNull?['thumbnails'];
    final images = _list(thumbnails).whereType<Map>();
    final preferred = images
        .where(
          (image) => image['width'] is int && (image['width'] as int) <= 480,
        )
        .lastOrNull;
    final url = (preferred ?? images.firstOrNull)?['url'];
    return url is String ? Uri.tryParse(url) : null;
  }

  static Iterable<Map> _named(Object? data, String key) sync* {
    if (data is Map) {
      final value = data[key];
      if (value is Map) {
        yield value;
        return;
      }
      for (final child in data.values) {
        yield* _named(child, key);
      }
    } else if (data is List) {
      for (final child in data) {
        yield* _named(child, key);
      }
    }
  }

  static Track? _song(Map row, {MusicLink? page, MusicLink? headerArtist}) {
    final columns = _list(row['flexColumns']);
    final titleRun = _runs(columns.firstOrNull).firstOrNull;
    final title = titleRun?['text'] ?? _text(row['title']);
    final id =
        _map(row['playlistItemData'])['videoId'] ??
        row['videoId'] ??
        _map(
          _map(titleRun?['navigationEndpoint'])['watchEndpoint'],
        )['videoId'] ??
        _map(_map(row['navigationEndpoint'])['watchEndpoint'])['videoId'];
    if (title is! String ||
        id is! String ||
        id.isEmpty ||
        row['musicItemRendererDisplayPolicy'] ==
            'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT') {
      return null;
    }
    final credits = [
      ...columns.skip(1).expand(_runs),
      ..._list(_map(row['longBylineText'])['runs']).whereType<Map>(),
      ..._list(_map(row['subtitle'])['runs']).whereType<Map>(),
    ];
    final links = credits
        .map((run) => _link(run['navigationEndpoint'], run['text']))
        .whereType<MusicLink>();
    final artists = links.where((link) => link.kind == MusicPageKind.artist);
    final album = links
        .where((link) => link.kind == MusicPageKind.album)
        .firstOrNull;
    final artistName = artists.isNotEmpty
        ? artists.map((link) => link.title).join(', ')
        : page?.kind == MusicPageKind.artist
        ? page!.title
        : page?.kind == MusicPageKind.album && page?.subtitle != null
        ? page!.subtitle!
        : credits.firstOrNull?['text']?.toString() ?? 'Unknown artist';
    return Track(
      id,
      title,
      artistName,
      _image(row['thumbnail'] ?? row['thumbnailRenderer']) ?? page?.artwork,
      artistId:
          artists.firstOrNull?.id ??
          headerArtist?.id ??
          (page?.kind == MusicPageKind.artist ? page?.id : null),
      albumId:
          album?.id ?? (page?.kind == MusicPageKind.album ? page?.id : null),
      album:
          album?.title ??
          (page?.kind == MusicPageKind.album ? page?.title : null),
    );
  }

  Future<MusicStream> resolve(Track track) async {
    final original =
        await _availableAudio(track.id, YoutubeApiClient.androidSdkless) ??
        await _availableAudio(track.id, YoutubeApiClient.androidVr);
    if (original != null) return original;

    // Music can return a limited album upload while the artist's official
    // video for the same song has a complete audio rendition.
    final matches = await _youtube.search
        .search('${track.artist} ${track.title}')
        .timeout(const Duration(seconds: 10));
    final artist = _normalize(track.artist);
    final title = _recordingTitle(track.title);
    for (final video in matches.take(8)) {
      final author = _normalize(video.author);
      if (video.id.value == track.id ||
          artist.isEmpty ||
          ![
            artist,
            '$artist topic',
            '$artist vevo',
            '${artist.replaceAll(' ', '')}vevo',
          ].contains(author)) {
        continue;
      }
      final candidate = _recordingTitle(video.title);
      if (candidate == title || candidate == '$artist $title') {
        final alternate =
            await _availableAudio(video.id.value, YoutubeApiClient.androidVr) ??
            await _availableAudio(
              video.id.value,
              YoutubeApiClient.androidSdkless,
            );
        if (alternate != null) return alternate;
      }
    }
    throw StateError('No complete audio stream is available for this track.');
  }

  Future<MusicStream?> _availableAudio(
    String id,
    YoutubeApiClient client,
  ) async {
    try {
      final manifest = await _youtube.videos.streamsClient
          .getManifest(id, ytClients: [client], requireWatchPage: false)
          .timeout(const Duration(seconds: 8));
      final streams =
          manifest.audioOnly
              .where(
                (stream) =>
                    stream.url.scheme == 'https' && stream.url.hasAuthority,
              )
              .toList()
            ..sort((a, b) => b.bitrate.compareTo(a.bitrate));

      for (final stream in streams.take(2)) {
        final length = stream.size.totalBytes;
        if (length < 2) continue;
        final tail = await _streamHttp.probe(stream.url, length - 1);
        final type = tail.headers['content-type'];
        if (tail.statusCode == 206 &&
            type != null &&
            tail.headers['content-range'] ==
                'bytes ${length - 1}-${length - 1}/$length') {
          return MusicStream(_http, stream.url, length, type);
        }
      }
    } catch (_) {
      // Let the caller try another matching rendition.
    }
    return null;
  }

  static final _releaseLabels = RegExp(
    r'\s*[\[(](?:official(?: music| hd| 4k)? (?:video|audio)|audio|hd|(?:[0-9k]+\s+)?remaster(?:ed)?(?:\s+(?:in\s+)?[0-9k]+)?)[\])]\s*',
    caseSensitive: false,
  );

  static String _recordingTitle(String value) =>
      _normalize(value.replaceAll(_releaseLabels, ' '));

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static Map _map(Object? value) => value is Map ? value : const {};
  static List _list(Object? value) => value is List ? value : const [];

  static Iterable<Map> _runs(Object? column) {
    final renderer = _map(
      _map(column)['musicResponsiveListItemFlexColumnRenderer'],
    );
    return _list(_map(renderer['text'])['runs']).whereType<Map>();
  }

  static Iterable<Map> _renderers(Object? value) sync* {
    if (value is Map) {
      final row = value['musicResponsiveListItemRenderer'];
      if (row is Map) {
        yield row;
        return;
      }
      for (final child in value.values) {
        yield* _renderers(child);
      }
    } else if (value is List) {
      for (final child in value) {
        yield* _renderers(child);
      }
    }
  }
}

/// Check whether the CDN serves bytes, using the same HTTP method as playback.
class _StreamHttpClient extends YoutubeHttpClient {
  @override
  Future<http.Response> head(Uri url, {Map<String, String>? headers}) async {
    if (!url.hasAuthority) return http.Response('', 403);
    if (!url.host.endsWith('.googlevideo.com')) {
      return super.head(url, headers: headers);
    }
    return probe(url, 0, headers: headers);
  }

  Future<http.Response> probe(
    Uri url,
    int offset, {
    Map<String, String>? headers,
  }) async {
    final request = http.Request('GET', url)
      ..headers.addAll({...?headers, 'Range': 'bytes=$offset-$offset'});
    final response = await send(request).timeout(const Duration(seconds: 5));
    await response.stream.listen(null).cancel();
    return http.Response('', response.statusCode, headers: response.headers);
  }
}
