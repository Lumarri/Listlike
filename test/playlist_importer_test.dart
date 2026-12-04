import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:listlike/domain/models.dart';
import 'package:listlike/services/media_engine.dart';
import 'package:listlike/services/playlist_importer.dart';

class FixtureEngine extends MediaEngine {
  FixtureEngine(this.data);
  final Map<String, dynamic> data;
  String? inspected;
  @override
  Future<Map<String, dynamic>> inspect(String url) async {
    inspected = url;
    return data;
  }
}

String spotifyHtml(List<Map<String, dynamic>> tracks) =>
    '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode({
      'props': {
        'pageProps': {
          'state': {
            'data': {
              'entity': {
                'title': 'Días de sol',
                'coverArt': {
                  'sources': [
                    {'url': 'https://i.scdn.co/image/a'},
                  ],
                },
                'trackList': tracks,
              },
            },
          },
        },
      },
    })}</script></html>';
Map<String, dynamic> spotifyTrack(int i) => {
  'entityType': 'track',
  'uri': 'spotify:track:id$i',
  'title': 'Brisa $i',
  'subtitle': 'Artista',
  'duration': 180000,
  'audioPreview': {'url': 'https://example.org/preview.mp3'},
};

void main() {
  test(
    'Deezer starts the playlist details and songs requests together',
    () async {
      final details = Completer<http.Response>();
      final firstPage = Completer<http.Response>();
      final requested = <String>[];
      final importer = PlaylistImporter(
        client: MockClient((request) {
          requested.add(request.url.path);
          return request.url.path.endsWith('/tracks')
              ? firstPage.future
              : details.future;
        }),
      );
      addTearDown(importer.dispose);
      final result = importer.importLink('https://deezer.com/playlist/1');
      await Future<void>.delayed(Duration.zero);
      expect(requested, containsAll(['/playlist/1', '/playlist/1/tracks']));
      details.complete(http.Response(jsonEncode({'title': 'Prueba'}), 200));
      firstPage.complete(
        http.Response(
          jsonEncode({
            'data': [
              {
                'id': 1,
                'title': 'Uno',
                'artist': {'name': 'Sol'},
              },
            ],
          }),
          200,
        ),
      );
      expect((await result).tracks.single.title, 'Uno');
    },
  );

  test(
    'accepts Spotify URIs and rejects unsafe protocols or credentials in URL',
    () {
      expect(
        PlaylistImporter.parseLink('spotify:playlist:abc123').toString(),
        'https://open.spotify.com/playlist/abc123',
      );
      for (final input in [
        '',
        'spotify',
        'file:///secret',
        'http://example.org/a.mp3',
        'https://user:password@example.org/a.mp3',
      ]) {
        expect(
          () => PlaylistImporter.parseLink(input),
          throwsA(isA<ImportFailure>()),
        );
      }
    },
  );

  test('Spotify public link imports without credentials and never uses previews as songs', () async {
    final requests = <http.Request>[];
    final importer = PlaylistImporter(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          spotifyHtml([spotifyTrack(1), spotifyTrack(2)]),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }),
    );
    addTearDown(importer.dispose);
    final result = await importer.importLink(
      'https://open.spotify.com/playlist/abc123?si=abc',
    );
    expect(result.title, 'Días de sol');
    expect(result.tracks.length, 2);
    expect(result.downloadableCount, 2);
    expect(result.tracks.first.audioUrl, isNull);
    expect(result.tracks.first.needsExtraction, isTrue);
    expect(result.tracks.first.durationSeconds, 180);
    expect(requests.single.url.path, '/embed/playlist/abc123');
    expect(requests.single.headers.containsKey('authorization'), isFalse);
    expect(requests.single.url.query, isEmpty);
  });

  test(
    'Spotify does not silently import a potentially truncated public view',
    () async {
      final importer = PlaylistImporter(
        client: MockClient(
          (_) async => http.Response(
            spotifyHtml(List.generate(100, spotifyTrack)),
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          ),
        ),
      );
      addTearDown(importer.dispose);
      await expectLater(
        importer.importLink('https://open.spotify.com/playlist/abc'),
        throwsA(
          isA<ImportFailure>().having(
            (e) => e.message,
            'message',
            contains('100'),
          ),
        ),
      );
    },
  );

  test('private or changed Spotify view produces a consumer error', () async {
    final importer = PlaylistImporter(
      client: MockClient(
        (_) async => http.Response('<html>Unavailable</html>', 200),
      ),
    );
    addTearDown(importer.dispose);
    await expectLater(
      importer.importLink('https://open.spotify.com/playlist/abc'),
      throwsA(
        isA<ImportFailure>().having(
          (e) => e.message,
          'message',
          contains('pública'),
        ),
      ),
    );
  });

  test('YouTube Music uses bundled extractor without an API key and preserves availability notices', () async {
    final engine = FixtureEngine({
      'id': 'PLabc',
      'title': 'Mi colección',
      'entries': [
        {
          'id': 'abcdefghijk',
          'title': 'Brisa',
          'channel': 'Artista',
          'duration': 123,
        },
        {'id': 'lmnopqrstuv', 'title': '[Private video]'},
      ],
    });
    final importer = PlaylistImporter(
      engine: engine,
      client: MockClient((_) async => http.Response('', 503)),
    );
    addTearDown(importer.dispose);
    final result = await importer.importLink(
      'https://music.youtube.com/playlist?list=PLabc&si=test',
    );
    expect(engine.inspected, 'https://www.youtube.com/playlist?list=PLabc');
    expect(
      result.tracks.single.sourceUrl,
      'https://www.youtube.com/watch?v=abcdefghijk',
    );
    expect(result.downloadableCount, 1);
    expect(result.description, contains('1 canciones privadas'));
    expect(result.tracks.single.durationSeconds, 123);
  });

  test('YouTube playlists larger than the native enumeration limit fail instead of truncating', () async {
    final importer = PlaylistImporter(
      engine: FixtureEngine({
        'entries': List.generate(
          501,
          (_) => {'id': 'abcdefghijk', 'title': 'Audio'},
        ),
      }),
      client: MockClient((_) async => http.Response('', 503)),
    );
    addTearDown(importer.dispose);
    await expectLater(
      importer.importLink('https://youtube.com/playlist?list=PLabc'),
      throwsA(isA<ImportFailure>()),
    );
  });

  test('Deezer paginates public lists without credentials and enables automatic matching', () async {
    final paths = <String>[];
    final importer = PlaylistImporter(
      client: MockClient((request) async {
        paths.add(request.url.toString());
        expect(request.headers.containsKey('authorization'), isFalse);
        if (request.url.path == '/playlist/1') {
          return http.Response(jsonEncode({'title': 'Mi lista'}), 200);
        }
        if (request.url.queryParameters['index'] == '1') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 2,
                  'title': 'Dos',
                  'artist': {'name': 'Sol'},
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 1,
                'title': 'Uno',
                'artist': {'name': 'Sol'},
                'preview': 'https://example.org/preview.mp3',
              },
            ],
            'next': 'http://api.deezer.com/playlist/1/tracks?index=1',
          }),
          200,
        );
      }),
    );
    addTearDown(importer.dispose);
    final result = await importer.importLink(
      'https://deezer.com/es/playlist/1',
    );
    expect(result.tracks.length, 2);
    expect(result.downloadableCount, 2);
    expect(result.tracks.first.audioUrl, isNull);
    expect(paths.last, startsWith('https://api.deezer.com/'));
  });

  test('does not trust lookalike platform domains', () async {
    final importer = PlaylistImporter();
    addTearDown(importer.dispose);
    await expectLater(
      importer.importLink(
        'https://open.spotify.com.attacker.test/playlist/abc',
      ),
      throwsA(isA<ImportFailure>()),
    );
    expect(
      const Track(
        id: 'x',
        title: 'x',
        artist: 'x',
        sourceUrl: 'https://evil.test/watch?v=x',
      ).canDownload,
      isFalse,
    );
  });

  test('direct HTTPS files preserve their signed query', () async {
    final importer = PlaylistImporter();
    addTearDown(importer.dispose);
    final result = await importer.importLink(
      'https://example.org/Una%20cancion.mp3?signature=test',
    );
    expect(result.title, 'Una cancion');
    expect(result.tracks.single.audioUrl, contains('?signature=test'));
  });

  test('JSON handles both direct files and music references', () {
    final importer = PlaylistImporter();
    addTearDown(importer.dispose);
    final result = importer.importText(
      jsonEncode({
        'title': 'Mi música',
        'tracks': [
          {'title': 'Brisa', 'audioUrl': 'https://example.org/brisa.wav'},
          {'title': 'Luz', 'sourceUrl': 'https://open.spotify.com/track/abc'},
        ],
      }),
      'list.json',
    );
    expect(result.downloadableCount, 2);
    expect(result.tracks.last.needsExtraction, isTrue);
  });

  test('extended M3U resolves relative remote paths and metadata', () {
    final importer = PlaylistImporter();
    addTearDown(importer.dispose);
    final result = importer.importText(
      '#EXTM3U\n#PLAYLIST:Un día\n#EXTINF:125,Artista - Canción\naudio/song.mp3\n',
      'test.m3u',
      baseUri: Uri.parse('https://example.org/music/list.m3u'),
    );
    expect(
      result.tracks.single.audioUrl,
      'https://example.org/music/audio/song.mp3',
    );
    expect(result.tracks.single.durationSeconds, 125);
  });

  test('rejects HLS, local paths, empty and invalid files', () {
    final importer = PlaylistImporter();
    addTearDown(importer.dispose);
    for (final text in [
      '#EXTM3U\n#EXT-X-TARGETDURATION:10\nsegment.ts',
      '#EXTM3U\nC:\\Music\\song.mp3',
      '',
      '{"tracks":true}',
      '{"tracks":[{"audioUrl":"javascript:alert(1)"}]}',
    ]) {
      expect(
        () => importer.importText(text, 'test.m3u'),
        throwsA(isA<ImportFailure>()),
      );
    }
  });

  test('file playlists cannot exceed 500 tracks', () {
    final importer = PlaylistImporter();
    addTearDown(importer.dispose);
    expect(
      () => importer.importText(
        jsonEncode({
          'tracks': List.generate(501, (i) => {'title': '$i'}),
        }),
        'test.json',
      ),
      throwsA(isA<ImportFailure>()),
    );
  });

  test('filenames cannot introduce ZIP directories', () {
    expect(safeFilename('../../evil\\file:<x>?'), isNot(contains('/')));
    expect(safeFilename('...'), 'playlist');
  });
}
