import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_flutter/listening_room.dart';
import 'package:ytm_flutter/music_catalog.dart';
import 'package:ytm_flutter/music_player.dart';

const _track = Track(
  'dQw4w9WgXcQ',
  'Never Gonna Give You Up',
  'Rick Astley',
  null,
);

class _RoomPlayer extends MusicPlayer {
  _RoomPlayer() : super(MusicCatalog());

  final synced = Completer<(Track, Duration, bool)>();
  final requested = Completer<Track>();

  @override
  Track get currentTrack => _track;

  @override
  List<Track> get tracks => [_track];

  @override
  Future<void> syncRoomTrack(
    Track track,
    Duration position, {
    required bool playing,
  }) async {
    if (!synced.isCompleted) synced.complete((track, position, playing));
  }

  @override
  Future<bool> enqueue(Track track) async {
    requested.complete(track);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a host broadcasts a v1 queue, a guest follows it and requests a song',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final relay = Uri(scheme: 'ws', host: '127.0.0.1', port: server.port);
      final hostPlayer = _RoomPlayer();
      final guestPlayer = _RoomPlayer();
      final host = ListeningRoom(hostPlayer, relay: relay);
      final guest = ListeningRoom(guestPlayer, relay: relay);
      final hostFrame = Completer<Map>();
      WebSocket? hostSocket;
      addTearDown(() async {
        host.dispose();
        guest.dispose();
        await server.close(force: true);
      });

      server.listen((request) async {
        expect(request.uri.path, matches(r'^/jam/[A-Z2-9]{6}$'));
        expect(request.uri.queryParameters['v'], '1');
        final starting = request.uri.queryParameters['create'] == '1';
        final socket = await WebSocketTransformer.upgrade(request);
        if (starting) hostSocket = socket;
        socket.add(
          jsonEncode({
            't': 'welcome',
            'you': starting ? 'h' : 'g',
            'host': 'h',
            'members': [
              {'id': 'h', 'name': 'Host'},
              if (!starting) {'id': 'g', 'name': 'Guest'},
            ],
            'now': DateTime.now().millisecondsSinceEpoch,
            'state': starting
                ? null
                : {...await hostFrame.future, 'pos': 12000, 'playing': true},
          }),
        );
        socket.listen((frame) {
          if (frame == 'ping') return;
          final message = jsonDecode(frame as String) as Map;
          if (message['t'] == 'state' && !hostFrame.isCompleted) {
            hostFrame.complete(message);
          } else if (message['t'] == 'req') {
            hostSocket!.add(jsonEncode(message));
          }
        });
      });

      await host.connect(name: 'Host');
      final state = await hostFrame.future.timeout(const Duration(seconds: 5));
      expect(host.hosting, isTrue);
      expect(state['by'], isA<Map>());
      expect(state['index'], 0);
      expect(state['vid'], _track.id);

      await guest.connect(name: 'Guest', roomCode: host.code!);
      final (track, position, playing) = await guestPlayer.synced.future
          .timeout(const Duration(seconds: 5));
      expect(guest.members, ['Host', 'Guest']);
      expect(guest.guest, isTrue);
      expect(track.id, _track.id);
      expect(position, const Duration(seconds: 12));
      expect(playing, isTrue);
      expect(guest.requestTrack(_track), isTrue);
      expect(
        (await hostPlayer.requested.future.timeout(
          const Duration(seconds: 5),
        )).id,
        _track.id,
      );
    },
  );
}
