// The just_audio streaming API lets the player seek without downloading a track.
// ignore_for_file: experimental_member_use

import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

/// Supplies a seekable stream to Media3 from bounded CDN requests.
class MusicStream extends StreamAudioSource {
  MusicStream(this._http, this._uri, this._length, this._contentType);

  static const _chunkSize = 512 * 1024;

  final http.Client _http;
  final Uri _uri;
  final int _length;
  final String _contentType;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final from = start ?? 0;
    final to = math.min(end ?? _length, _length);
    if (from < 0 || from >= to) {
      throw RangeError('Invalid audio byte range.');
    }
    return StreamAudioResponse(
      sourceLength: start == null ? null : _length,
      contentLength: to - from,
      offset: start,
      contentType: _contentType,
      stream: _read(from, to),
    );
  }

  Stream<List<int>> _read(int from, int end) async* {
    for (var start = from; start < end; start += _chunkSize) {
      final last = math.min(start + _chunkSize, end) - 1;
      final request = http.Request('GET', _uri)
        ..headers['Range'] = 'bytes=$start-$last';
      final response = await _http
          .send(request)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 206 ||
          response.headers['content-range'] != 'bytes $start-$last/$_length') {
        await response.stream.listen(null).cancel();
        throw http.ClientException(
          'Audio range returned HTTP ${response.statusCode}.',
        );
      }
      yield* response.stream.timeout(const Duration(seconds: 10));
    }
  }
}
