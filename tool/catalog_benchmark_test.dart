// flutter test tool/catalog_benchmark_test.dart --dart-define=PLAYLIST_ID=...
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:listlike/services/youtube_catalog.dart';

void main() {
  test(
    'read a live public playlist without initializing the audio engine',
    () async {
      const id = String.fromEnvironment('PLAYLIST_ID');
      expect(id, isNotEmpty, reason: 'Pass --dart-define=PLAYLIST_ID=...');
      final client = http.Client();
      addTearDown(client.close);
      final watch = Stopwatch()..start();
      final result = await YoutubeCatalog(client).inspect(id);
      final count = (result['entries'] as List).length;
      expect(count, inInclusiveRange(1, 500));
      final evidence = {
        'tracks': count,
        'milliseconds': watch.elapsedMilliseconds,
        'audioEngineStarted': false,
      };
      final output = File('build/verification/catalog-result.json');
      await output.parent.create(recursive: true);
      await output.writeAsString(jsonEncode(evidence));
      // ignore: avoid_print
      print(evidence);
    },
  );
}
