import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'music_catalog.dart';

class MelodyLibrary extends ChangeNotifier {
  MelodyLibrary([this._preferences]);

  static const _key = 'melodyx.library.v1';
  final SharedPreferencesAsync? _preferences;
  Future<void> _pending = Future.value();
  List<Track> _saved = const [];
  List<Track> _recent = const [];

  List<Track> get saved => _saved;
  List<Track> get recent => _recent;

  bool isSaved(String id) => _saved.any((track) => track.id == id);

  Future<void> restore() async {
    final serialized = await _preferences?.getString(_key);
    if (serialized == null) return;
    final data = jsonDecode(serialized);
    if (data is! Map) return;
    _saved = _readTracks(data['saved']);
    _recent = List.unmodifiable(_readTracks(data['recent']).take(30));
    notifyListeners();
  }

  Future<void> toggleSaved(Track track) => _edit(() async {
    final updated = [
      if (!isSaved(track.id)) track,
      ..._saved.where((entry) => entry.id != track.id),
    ];
    await _store(updated, _recent);
    _saved = List.unmodifiable(updated);
    notifyListeners();
  });

  Future<void> recordPlayed(MediaItem item) => _edit(() async {
    if (_recent.firstOrNull?.id == item.id) return;
    final updated = [
      Track(
        item.id,
        item.title,
        item.artist ?? '',
        item.artUri,
        artistId: item.extras?['artistId'] as String?,
        albumId: item.extras?['albumId'] as String?,
        album: item.album,
      ),
      ..._recent.where((entry) => entry.id != item.id).take(29),
    ];
    await _store(_saved, updated);
    _recent = List.unmodifiable(updated);
    notifyListeners();
  });

  Future<void> _edit(Future<void> Function() operation) {
    final next = _pending.then((_) => operation());
    _pending = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> _store(List<Track> saved, List<Track> recent) async {
    final preferences = _preferences;
    if (preferences == null) return;
    await preferences.setString(
      _key,
      jsonEncode({
        'saved': saved.map(_writeTrack).toList(),
        'recent': recent.map(_writeTrack).toList(),
      }),
    );
  }

  static Map<String, String?> _writeTrack(Track track) => {
    'id': track.id,
    'title': track.title,
    'artist': track.artist,
    'artwork': track.artwork?.toString(),
    'artistId': track.artistId,
    'albumId': track.albumId,
    'album': track.album,
  };

  static List<Track> _readTracks(Object? value) {
    if (value is! List) return const [];
    final tracks = <String, Track>{};
    for (final item in value.whereType<Map>()) {
      final id = item['id'];
      final title = item['title'];
      final artist = item['artist'];
      final artwork = item['artwork'];
      if (id is! String || id.isEmpty || title is! String || title.isEmpty) {
        continue;
      }
      tracks.putIfAbsent(
        id,
        () => Track(
          id,
          title,
          artist is String ? artist : '',
          artwork is String ? Uri.tryParse(artwork) : null,
          artistId: item['artistId'] is String
              ? item['artistId'] as String
              : null,
          albumId: item['albumId'] is String ? item['albumId'] as String : null,
          album: item['album'] is String ? item['album'] as String : null,
        ),
      );
    }
    return List.unmodifiable(tracks.values);
  }
}
