import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import 'music_catalog.dart';
import 'music_player.dart';

class ListeningRoom extends ChangeNotifier {
  ListeningRoom(this.player, {Uri? relay})
    : _relay =
          relay ??
          Uri.parse(
            const String.fromEnvironment(
              'MELODYX_JAM_RELAY',
              defaultValue: 'wss://ytm-rs-jam.grapedjuice.workers.dev',
            ),
          );

  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final MusicPlayer player;
  final Uri _relay;
  WebSocket? _socket;
  StreamSubscription<PlaybackState>? _playback;
  Timer? _heartbeat;
  Timer? _welcomeTimeout;
  Timer? _broadcast;
  String? _you;
  String? _host;
  (Track, Duration, bool)? _latest;
  bool _syncing = false;
  int _revision = 0;
  int _clockOffset = 0;
  List<String> members = const [];
  List<Track> roomQueue = const [];
  String? code;
  String? status;
  bool joining = false;
  bool get connected => _you != null;
  bool get hosting => _you != null && _you == _host;
  bool get guest => connected && !hosting;
  bool canAdd = false;

  Future<void> connect({required String name, String? roomCode}) async {
    if (connected || joining) return;
    final random = Random.secure();
    final raw = roomCode?.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    final key = raw == null
        ? List.generate(
            6,
            (_) => _alphabet[random.nextInt(_alphabet.length)],
          ).join()
        : raw.length == 8 && raw.startsWith('JM')
        ? raw.substring(2)
        : raw;
    if (key.length != 6 ||
        key.split('').any((char) => !_alphabet.contains(char))) {
      status = 'Enter a valid six-character room code.';
      notifyListeners();
      return;
    }
    final revision = ++_revision;
    status = null;
    joining = true;
    notifyListeners();
    try {
      final uri = _relay.replace(
        path: '${_relay.path.replaceFirst(RegExp(r'/$'), '')}/jam/$key',
        queryParameters: {
          'create': roomCode == null ? '1' : '0',
          'name': name.trim(),
          'v': '1',
        },
      );
      final opening = WebSocket.connect(uri.toString());
      final socket = await opening.timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          unawaited(
            opening.then<void>(
              (socket) => socket.close(),
              onError: (Object _) {},
            ),
          );
          throw TimeoutException('Jam relay connection timed out.');
        },
      );
      if (revision != _revision) {
        await socket.close();
        return;
      }
      _socket = socket;
      code = key;
      _welcomeTimeout = Timer(const Duration(seconds: 6), () {
        if (joining) _close('The relay did not confirm the room.');
      });
      socket.listen(
        _message,
        onDone: () {
          if (revision == _revision) _close(status ?? 'The room disconnected.');
        },
        onError: (Object _) {
          if (revision == _revision) {
            _close('The room connection was interrupted.');
          }
        },
      );
    } catch (_) {
      if (revision == _revision) _close('Couldn’t reach the listening room.');
    }
  }

  void _message(Object? frame) {
    if (frame is! String || frame == 'pong') return;
    final Object? decoded;
    try {
      decoded = jsonDecode(frame);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    switch (decoded['t']) {
      case 'welcome':
        _welcomeTimeout?.cancel();
        final member = decoded['you'];
        if (member is! String || decoded['host'] is! String) {
          _close('The relay returned an invalid room.');
          return;
        }
        _you = member;
        final now = decoded['now'];
        if (now is int) {
          _clockOffset = now - DateTime.now().millisecondsSinceEpoch;
        }
        joining = false;
        canAdd = decoded['queue'] != false;
        _updateMembers(decoded);
        _receiveState(decoded['state']);
        _receiveState(decoded['tick']);
        _heartbeat = Timer.periodic(const Duration(seconds: 2), (_) {
          if (hosting) {
            final current = player.currentTrack;
            if (current != null) {
              final state = player.playbackState.value;
              _send({
                't': 'tick',
                'vid': current.id,
                'pos': state.position.inMilliseconds,
                'playing': state.playing,
              });
            }
          }
          _socket?.add('ping');
        });
      case 'members':
        _updateMembers(decoded);
      case 'control':
        canAdd = decoded['queue'] != false;
      case 'state' || 'tick':
        _receiveState(decoded);
      case 'req':
        if (!hosting || !canAdd) return;
        final command = decoded['cmd'];
        if (command is Map &&
            (command['k'] == 'add' || command['k'] == 'next')) {
          final track = _readTrack(command['track']);
          if (track != null && player.tracks.length < 100) {
            unawaited(player.enqueue(track));
          }
        }
      case 'ended':
        _close('The host ended the room.');
        return;
      case 'error':
        final error = decoded['code'];
        status = switch (error) {
          'not_found' => 'Room not found. Check the code with your host.',
          'full' => 'This listening room is full.',
          'taken' => 'This room code is in use. Try creating another room.',
          'denied' => 'The host has disabled that action.',
          _ => 'The relay declined the request.',
        };
    }
    notifyListeners();
  }

  void _updateMembers(Map message) {
    final inHostMode = hosting;
    final host = message['host'];
    if (host is! String) return;
    _host = host;
    final list = message['members'];
    if (list is List) {
      members = list
          .whereType<Map>()
          .map((member) => member['name'])
          .whereType<String>()
          .toList();
    }
    if (hosting && !inHostMode) {
      player.followRoom(false);
      _playback = player.playbackState.listen((_) => _broadcastSoon());
      _broadcastSoon();
    } else if (guest && !player.followingRoom.value) {
      player.followRoom(true);
    }
  }

  void _broadcastSoon() {
    if (!hosting || _broadcast?.isActive == true) return;
    _broadcast = Timer(const Duration(milliseconds: 400), () {
      final current = player.currentTrack;
      final state = player.playbackState.value;
      final tracks = player.tracks;
      final offset = max(
        0,
        tracks.indexWhere((track) => track.id == current?.id) - 50,
      );
      roomQueue = tracks.skip(offset).take(100).toList();
      _send({
        't': 'state',
        'queue': roomQueue.map(_writeTrack).toList(),
        'by': <String, String>{},
        'index': roomQueue
            .indexWhere((track) => track.id == current?.id)
            .clamp(0, 99),
        'vid': current?.id ?? '',
        'pos': state.position.inMilliseconds,
        'playing': state.playing,
      });
      notifyListeners();
    });
  }

  void _receiveState(Object? value) {
    if (!guest || value is! Map) return;
    final queue = value['queue'];
    if (queue is List) {
      roomQueue = queue.take(250).map(_readTrack).whereType<Track>().toList();
    }
    final id = value['vid'];
    if (id == '') {
      _latest = null;
      unawaited(player.pauseRoom());
      return;
    }
    final track = roomQueue.where((track) => track.id == id).firstOrNull;
    final position = value['pos'];
    final playing = value['playing'];
    final stamp = value['ts'];
    if (track == null || position is! int || playing is! bool) return;
    final elapsed = DateTime.now().millisecondsSinceEpoch + _clockOffset;
    final delay = playing && stamp is int
        ? (elapsed - stamp).clamp(0, 3000)
        : 0;
    _latest = (
      track,
      Duration(milliseconds: max(0, position) + delay),
      playing,
    );
    if (!_syncing) unawaited(_syncPlayback());
  }

  Future<void> _syncPlayback() async {
    _syncing = true;
    try {
      while (_latest != null) {
        final update = _latest!;
        _latest = null;
        final (track, position, playing) = update;
        await player.syncRoomTrack(track, position, playing: playing);
      }
    } finally {
      _syncing = false;
    }
  }

  bool requestTrack(Track track) {
    if (!guest || !canAdd) return false;
    _send({
      't': 'req',
      'cmd': {'k': 'add', 'track': _writeTrack(track)},
    });
    return true;
  }

  void leave({bool end = false}) {
    _send({'t': end && hosting ? 'end' : 'bye'});
    _close(null);
  }

  void _send(Map<String, Object?> message) {
    final socket = _socket;
    if (socket?.readyState == WebSocket.open) socket!.add(jsonEncode(message));
  }

  void _close(String? notice, {bool notify = true}) {
    _revision++;
    _welcomeTimeout?.cancel();
    _heartbeat?.cancel();
    _broadcast?.cancel();
    unawaited(_playback?.cancel());
    unawaited(_socket?.close());
    _socket = null;
    if (guest) player.followRoom(false, pauseOnLeave: true);
    _you = null;
    _host = null;
    _latest = null;
    joining = false;
    canAdd = false;
    code = null;
    members = const [];
    roomQueue = const [];
    status = notice;
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    _close(null, notify: false);
    super.dispose();
  }

  static Map<String, Object?> _writeTrack(Track track) => {
    'id': track.id,
    'title': track.title,
    'artists': [
      {'name': track.artist, 'id': track.artistId},
    ],
    'album': track.album == null
        ? null
        : {'name': track.album, 'id': track.albumId},
    'duration': null,
    'thumbs': [
      if (track.artwork != null)
        {'url': track.artwork.toString(), 'width': 240, 'height': 240},
    ],
    'track_nr': null,
    'plays': null,
  };

  static Track? _readTrack(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final title = value['title'];
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ||
        title is! String) {
      return null;
    }
    final artists = value['artists'];
    final credits = artists is List ? artists.whereType<Map>() : const <Map>[];
    final album = value['album'];
    final thumbnails = value['thumbs'];
    final thumbnail = thumbnails is List
        ? thumbnails.whereType<Map>().firstOrNull
        : null;
    final url = thumbnail?['url'];
    final uri = url is String ? Uri.tryParse(url) : null;
    final trustedArtwork =
        uri != null &&
        uri.scheme == 'https' &&
        [
          'ytimg.com',
          'googleusercontent.com',
          'ggpht.com',
        ].any((domain) => uri.host == domain || uri.host.endsWith('.$domain'));
    return Track(
      id,
      title,
      credits.map((artist) => artist['name']).whereType<String>().join(', '),
      trustedArtwork ? uri : null,
      artistId: credits.firstOrNull?['id'] is String
          ? credits.first['id'] as String
          : null,
      album: album is Map && album['name'] is String
          ? album['name'] as String
          : null,
      albumId: album is Map && album['id'] is String
          ? album['id'] as String
          : null,
    );
  }
}
