import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ytm_flutter/music_stream.dart';

void main() {
  test('splits an open-ended player request into bounded CDN ranges', () async {
    const length = 900000;
    final ranges = <String>[];
    final client = MockClient((request) async {
      final range = request.headers['range'];
      if (range == null) return http.Response('', 403);
      ranges.add(range);
      final ends = range.substring('bytes='.length).split('-');
      final start = int.parse(ends.first);
      final end = int.parse(ends.last);
      return http.Response.bytes(
        Uint8List(end - start + 1),
        206,
        headers: {'content-range': 'bytes $start-$end/$length'},
      );
    });
    addTearDown(client.close);

    final source = MusicStream(
      client,
      Uri.https('example.test', '/audio'),
      length,
      'audio/webm',
    );
    final result = await source.request(1000);
    final received = await result.stream.fold<int>(
      0,
      (sum, chunk) => sum + chunk.length,
    );

    expect(result.offset, 1000);
    expect(result.sourceLength, length);
    expect(received, length - 1000);
    expect(ranges, ['bytes=1000-525287', 'bytes=525288-899999']);
  });
}
