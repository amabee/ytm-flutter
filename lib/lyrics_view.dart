import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:http/http.dart' as http;

import 'music_player.dart';
import 'music_theme.dart';

typedef LyricLine = ({String text, Duration? at});

final _timestamp = RegExp(r'\[(\d+):(\d\d)(?:\.(\d{1,3}))?\]');

Future<List<LyricLine>> loadLyrics(MediaItem item) async {
  final artist = item.artist?.trim();
  if (artist == null || artist.isEmpty) return const [];
  final seconds = item.duration?.inSeconds;
  final response = await http
      .get(
        Uri.https('lrclib.net', '/api/get', {
          'track_name': item.title,
          'artist_name': artist,
          if (seconds != null && seconds > 0 && seconds <= 3600)
            'duration': seconds.toString(),
        }),
        headers: {
          'User-Agent':
              'Melodyx v0.1.0 (https://github.com/amabee/ytm-flutter)',
        },
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode == 404) return const [];
  if (response.statusCode != 200) {
    throw StateError('Lyrics request returned HTTP ${response.statusCode}.');
  }

  final record = jsonDecode(utf8.decode(response.bodyBytes));
  if (record is! Map || record['instrumental'] == true) return const [];
  final synced = record['syncedLyrics'];
  final recordedDuration = record['duration'];
  final matchesDuration =
      seconds != null &&
      recordedDuration is num &&
      (recordedDuration - seconds).abs() <= 2;
  if (synced is String && matchesDuration) {
    final lines = <LyricLine>[];
    for (final line in const LineSplitter().convert(synced)) {
      final stamps = _timestamp.allMatches(line).toList();
      if (stamps.isEmpty) continue;
      final text = line.substring(stamps.last.end).trim();
      if (text.isEmpty) continue;
      for (final stamp in stamps) {
        lines.add((
          text: text,
          at: Duration(
            minutes: int.parse(stamp[1]!),
            seconds: int.parse(stamp[2]!),
            milliseconds: int.parse((stamp[3] ?? '').padRight(3, '0')),
          ),
        ));
      }
    }
    if (lines.isNotEmpty) {
      lines.sort((left, right) => left.at!.compareTo(right.at!));
      return lines;
    }
  }

  final plain = record['plainLyrics'];
  if (plain is! String) return const [];
  return [
    for (final line in const LineSplitter().convert(plain))
      if (line.trim().isNotEmpty) (text: line.trim(), at: null),
  ];
}

class LyricsView extends StatelessWidget {
  const LyricsView({super.key, required this.lyrics, required this.player});

  final Future<List<LyricLine>> lyrics;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<LyricLine>>(
      future: lyrics,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final lines = snapshot.data;
        if (lines == null || lines.isEmpty) {
          return Center(
            child: Text(
              snapshot.hasError ? 'Lyrics couldn’t load' : 'Lyrics unavailable',
              style: const TextStyle(color: muted),
            ),
          );
        }
        if (lines.first.at == null) {
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
            addRepaintBoundaries: false,
            scrollCacheExtent: const ScrollCacheExtent.pixels(48),
            itemCount: lines.length + 1,
            itemBuilder: (context, index) => index == lines.length
                ? const _LyricsCredit()
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text(
                      lines[index].text,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
          );
        }
        return _SyncedLyrics(lines: lines, player: player);
      },
    );
  }
}

class _SyncedLyrics extends StatefulWidget {
  const _SyncedLyrics({required this.lines, required this.player});

  final List<LyricLine> lines;
  final MusicPlayer player;

  @override
  State<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<_SyncedLyrics> {
  final _scroll = ScrollController();
  late final StreamSubscription<Duration> _position;
  int _active = -1;

  @override
  void initState() {
    super.initState();
    _update(widget.player.playbackState.value.position);
    _position = widget.player.position.listen(_update);
  }

  void _update(Duration position) {
    final active = widget.lines.lastIndexWhere((line) => line.at! <= position);
    if (!mounted || active == _active) return;
    setState(() => _active = active);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final rowHeight = _rowHeight(context);
      final offset = math.max(0, _active - 1) * rowHeight;
      _scroll.jumpTo(math.min(offset, _scroll.position.maxScrollExtent));
    });
  }

  double _rowHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(68);

  @override
  void dispose() {
    _position.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: _scroll,
    padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
    addRepaintBoundaries: false,
    scrollCacheExtent: const ScrollCacheExtent.pixels(48),
    itemExtent: _rowHeight(context),
    itemCount: widget.lines.length + 1,
    itemBuilder: (context, index) {
      if (index == widget.lines.length) return const _LyricsCredit();
      final line = widget.lines[index];
      final active = index == _active;
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => widget.player.seek(line.at!),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            line.text,
            style: TextStyle(
              fontSize: 19,
              height: 1.1,
              fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              color: active ? white : muted,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    },
  );
}

class _LyricsCredit extends StatelessWidget {
  const _LyricsCredit();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: 12),
    child: Text(
      'Lyrics from LRCLIB',
      style: TextStyle(color: muted, fontSize: 12),
    ),
  );
}
