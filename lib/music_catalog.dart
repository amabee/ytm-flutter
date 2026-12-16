import 'dart:convert';

import 'package:http/http.dart' as http;

import 'music_stream.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class Track {
  const Track(this.id, this.title, this.artist, this.artwork);

  final String id;
  final String title;
  final String artist;
  final Uri? artwork;
}

class MusicCatalog {
  final _http = http.Client();
  final _streamHttp = _StreamHttpClient();
  late final _youtube = YoutubeExplode(httpClient: _streamHttp);

  Future<List<Track>> search(String query) async {
    const origin = 'https://music.youtube.com';
    final response = await _http
        .post(
          Uri.parse('$origin/youtubei/v1/search?prettyPrint=false'),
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
            'query': query,
            'params': 'EgWKAQIIAWoKEAkQChAFEAMQBA%3D%3D',
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw StateError('Music search returned HTTP ${response.statusCode}.');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map || !data.containsKey('contents')) {
      throw const FormatException('Unexpected music search response.');
    }

    final tracks = <String, Track>{};
    for (final row in _renderers(data)) {
      final columns = _list(row['flexColumns']);
      final titleRun = _runs(columns.firstOrNull).firstOrNull;
      final title = titleRun?['text'];
      final id =
          _map(_map(row['playlistItemData']))['videoId'] ??
          _map(
            _map(titleRun?['navigationEndpoint'])['watchEndpoint'],
          )['videoId'];
      if (title is! String || id is! String || id.isEmpty) continue;

      final artistRuns = _runs(columns.skip(1).firstOrNull);
      final linkedArtists = artistRuns
          .where((run) {
            final browse = _map(
              _map(run['navigationEndpoint'])['browseEndpoint'],
            );
            return browse['browseId']?.toString().startsWith('UC') ?? false;
          })
          .map((run) => run['text'])
          .whereType<String>()
          .join(', ');
      final firstCredit = artistRuns.firstOrNull?['text'];
      final artist = linkedArtists.isNotEmpty
          ? linkedArtists
          : firstCredit is String
          ? firstCredit
          : 'Unknown artist';

      final thumbnail = _map(_map(row['thumbnail'])['musicThumbnailRenderer']);
      final thumbs = _list(_map(thumbnail['thumbnail'])['thumbnails']);
      final image = _map(thumbs.firstOrNull)['url'];
      tracks.putIfAbsent(
        id,
        () => Track(
          id,
          title,
          artist,
          image is String ? Uri.tryParse(image) : null,
        ),
      );
      if (tracks.length == 30) break;
    }
    return tracks.values.toList(growable: false);
  }

  Future<MusicStream> resolve(Track track) async {
    final original = await _availableAudio(
      track.id,
      YoutubeApiClient.androidSdkless,
    );
    if (original != null) return original;

    // Music can return a limited album upload while the artist's official
    // video for the same song has a complete audio rendition.
    final matches = await _youtube.search
        .search('${track.artist} ${track.title}')
        .timeout(const Duration(seconds: 10));
    final artist = _normalize(track.artist);
    final title = _recordingTitle(track.title);
    for (final video in matches.take(8)) {
      if (video.id.value == track.id ||
          artist.isEmpty ||
          _normalize(video.author) != artist) {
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
    r'\s*[\[(](?:official(?: music)? (?:video|audio)|audio|hd|(?:[0-9k]+\s+)?remaster(?:ed)?(?:\s+in\s+[0-9k]+)?)[\])]\s*',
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
