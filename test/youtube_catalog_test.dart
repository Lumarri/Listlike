import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:listlike/services/media_engine.dart';
import 'package:listlike/services/playlist_importer.dart';
import 'package:listlike/services/youtube_catalog.dart';

Map<String, dynamic> video(String id, {bool playable = true}) => {
  'playlistVideoRenderer': {
    'videoId': id,
    'title': {
      'runs': [
        {'text': 'Canción }; { "uno"'},
      ],
    },
    'shortBylineText': {
      'runs': [
        {'text': 'Artista'},
      ],
    },
    'lengthText': {'simpleText': '4:03'},
    'isPlayable': playable,
  },
};
Map<String, dynamic> continuation(String token) => {
  'continuationItemRenderer': {
    'continuationEndpoint': {
      'continuationCommand': {'token': token},
    },
  },
};
String page(List<dynamic> items) =>
    '''<script>ytcfg.set({data_: true});</script>
<script>ytcfg.set(${jsonEncode({
      'INNERTUBE_CONTEXT': {
        'client': {'clientName': 'WEB', 'clientVersion': 'test'},
      },
    })});</script>
<script>var ytInitialData = ${jsonEncode({
      'metadata': {
        'playlistMetadataRenderer': {'title': 'Mi colección'},
      },
      'contents': {
        'playlistVideoListRenderer': {'contents': items},
      },
    })};</script>''';
http.Response html(String body) => http.Response(
  body,
  200,
  headers: {'content-type': 'text/html; charset=utf-8'},
);

class FallbackEngine extends MediaEngine {
  int calls = 0;
  @override
  Future<Map<String, dynamic>> inspect(String url) async {
    calls++;
    return {
      'title': 'Completa',
      'entries': [
        {'id': 'abcdefghijk', 'title': 'Uno'},
      ],
    };
  }
}

void main() {
  test('reads current YouTube video lockups only when the visible count is complete', () async {
    final model = {
      'contentId': 'abcdefghijk',
      'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
      'metadata': {
        'lockupMetadataViewModel': {
          'title': {'content': 'Una canción'},
          'metadata': {
            'contentMetadataViewModel': {
              'metadataRows': [
                {
                  'metadataParts': [
                    {
                      'text': {'content': 'Artista'},
                    },
                  ],
                },
              ],
            },
          },
        },
      },
      'contentImage': {
        'thumbnailBadgeViewModel': {'text': '3:20'},
      },
    };
    final data = {
      'metadata': {
        'playlistMetadataRenderer': {'title': 'Actual'},
      },
      'sidebar': {
        'playlistSidebarPrimaryInfoRenderer': {
          'stats': [
            {
              'runs': [
                {'text': '1'},
                {'text': ' videos'},
              ],
            },
          ],
        },
      },
      'contents': {
        'itemSectionRenderer': {
          'contents': [
            {'lockupViewModel': model},
          ],
        },
      },
    };
    final client = MockClient(
      (_) async =>
          html('<script>var ytInitialData = ${jsonEncode(data)};</script>'),
    );
    final result = await YoutubeCatalog(client).inspect('PLtest');
    final entry = (result['entries'] as List).single;
    expect(entry['id'], 'abcdefghijk');
    expect(entry['title'], 'Una canción');
    expect(entry['channel'], 'Artista');
    expect(entry['duration'], 200);
    expect(result['title'], 'Actual');
  });

  test(
    'reads public HTML without starting the engine and reuses recent metadata',
    () async {
      final engine = FallbackEngine();
      var requests = 0;
      final importer = PlaylistImporter(
        engine: engine,
        client: MockClient((r) async {
          requests++;
          expect(r.url.path, '/playlist');
          expect(r.headers['authorization'], isNull);
          return html(
            page([video('abcdefghijk'), video('lmnopqrstuv', playable: false)]),
          );
        }),
      );
      addTearDown(importer.dispose);
      final playlist = await importer.importLink(
        'https://music.youtube.com/playlist?list=PLtest&si=one',
      );
      expect(playlist.title, 'Mi colección');
      expect(playlist.tracks.single.durationSeconds, 243);
      expect(playlist.tracks.single.title, 'Canción }; { "uno"');
      expect(playlist.description, contains('1 canciones privadas'));
      await importer.importLink(
        'https://music.youtube.com/playlist?list=PLtest&si=two',
      );
      expect(requests, 1);
      expect(engine.calls, 0);
    },
  );

  test(
    'loads every continuation in order without requesting user credentials',
    () async {
      final seen = <String>[];
      final catalog = YoutubeCatalog(
        MockClient((r) async {
          seen.add(r.method);
          if (r.method == 'GET') {
            return html(page([video('abcdefghijk'), continuation('next')]));
          }
          final body = jsonDecode(r.body);
          expect(body['continuation'], 'next');
          expect(body['context']['client']['clientName'], 'WEB');
          expect(r.url.queryParameters.containsKey('key'), isFalse);
          return http.Response(
            jsonEncode({
              'onResponseReceivedActions': [
                {
                  'appendContinuationItemsAction': {
                    'continuationItems': [video('lmnopqrstuv')],
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final data = await catalog.inspect('PLtest');
      expect((data['entries'] as List).map((e) => e['id']), [
        'abcdefghijk',
        'lmnopqrstuv',
      ]);
      expect(seen, ['GET', 'POST']);
    },
  );

  test('a changed or incomplete public page falls back without returning a truncated list', () async {
    final engine = FallbackEngine();
    final importer = PlaylistImporter(
      engine: engine,
      client: MockClient(
        (r) async => r.method == 'GET'
            ? html(page([video('abcdefghijk'), continuation('broken')]))
            : http.Response('{}', 200),
      ),
    );
    addTearDown(importer.dispose);
    final result = await importer.importLink(
      'https://youtube.com/playlist?list=PLtest',
    );
    expect(result.title, 'Completa');
    expect(engine.calls, 1);
  });

  test('the catalog refuses a playlist above the supported limit', () async {
    final catalog = YoutubeCatalog(
      MockClient(
        (_) async =>
            html(page(List.generate(501, (_) => video('abcdefghijk')))),
      ),
    );
    await expectLater(catalog.inspect('PLtest'), throwsA(isA<CatalogLimit>()));
  });

  test('concurrent requests share their in-flight public page', () async {
    var calls = 0;
    final importer = PlaylistImporter(
      client: MockClient((_) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return html(page([video('abcdefghijk')]));
      }),
    );
    addTearDown(importer.dispose);
    final lists = await Future.wait(
      List.generate(
        3,
        (_) => importer.importLink('https://youtube.com/playlist?list=PLtest'),
      ),
    );
    expect(calls, 1);
    expect(lists.every((p) => p.tracks.length == 1), isTrue);
  });
}
