import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:listlike/domain/models.dart';
import 'package:listlike/services/download_service.dart';
import 'package:listlike/services/media_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test.listlike/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('pause and resume address the active native download', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      expect(call.arguments, {'id': '123'});
      return null;
    });
    final engine = MediaEngine(channel: channel);
    await engine.setPaused('123', true);
    await engine.setPaused('123', false);
    expect(calls, ['pause', 'resume']);
  });

  test('a paused job stays active until it resumes', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    final service = DownloadService(engine: MediaEngine(channel: channel));
    final job = DownloadJob(demoPlaylists().first)
      ..status = DownloadStatus.downloading;
    await service.setPaused(job, true);
    expect(job.status, DownloadStatus.paused);
    expect(job.isActive, isTrue);
    await service.setPaused(job, false);
    expect(job.status, DownloadStatus.downloading);
    service.dispose();
  });

  test('notification pause and resume update the running job', () async {
    final completion = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'download');
      return completion.future;
    });
    final service = DownloadService(engine: MediaEngine(channel: channel));
    final job = DownloadJob(demoPlaylists().first)
      ..status = DownloadStatus.downloading;
    final running = service.downloadToFolder(job, () {});
    await Future<void>.delayed(Duration.zero);
    Future<void> state(bool paused) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('pauseState', {'id': job.id, 'paused': paused}),
        ),
        (_) {},
      );
    }

    await state(true);
    expect(job.status, DownloadStatus.paused);
    await state(false);
    expect(job.status, DownloadStatus.downloading);
    completion.complete({
      'path': 'Descargas/Listlike/test',
      'completed': 3,
      'bytes': 1,
      'failed': 0,
    });
    await running;
    service.dispose();
  });

  test(
    'stream preserves required audio headers and has a cancellable request id',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'stream');
        expect(call.arguments['id'], 'playback_test');
        return {
          'url': 'https://media.example/audio.webm',
          'headers': {
            'User-Agent': 'extractor-agent',
            'Referer': 'https://youtube.com/',
          },
        };
      });
      final audio = await MediaEngine(channel: channel).stream({
        'sourceUrl': 'https://youtube.com/watch?v=abcdefghijk',
      }, id: 'playback_test');
      expect(audio.url, endsWith('audio.webm'));
      expect(audio.headers['User-Agent'], 'extractor-agent');
      expect(audio.headers['Referer'], 'https://youtube.com/');
    },
  );

  test('public playlist inspection uses a bundled native channel without API credentials', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'inspect');
      expect(call.arguments, {
        'url': 'https://www.youtube.com/playlist?list=PLtest',
      });
      return jsonEncode({'title': 'Public playlist', 'entries': []});
    });
    final result = await MediaEngine(channel: channel)
        .inspect('https://www.youtube.com/playlist?list=PLtest');
    expect(result['title'], 'Public playlist');
  });

  test('native audio download captures the chosen format, automatic save and partial failures', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'download');
      final args = Map<String, dynamic>.from(call.arguments as Map);
      expect(args['format'], 'm4a');
      expect(
        args['tracks'][0]['sourceUrl'],
        'https://open.spotify.com/track/a',
      );
      expect(
        args.keys,
        unorderedEquals(['id', 'title', 'source', 'tracks', 'format', 'demo']),
      );
      return {
        'path': 'Descargas/Listlike/list',
        'completed': 1,
        'bytes': 3000,
        'failed': 1,
      };
    });
    final service = DownloadService(engine: MediaEngine(channel: channel));
    addTearDown(service.dispose);
    final job = DownloadJob(
      const MusicPlaylist(
        id: 'public',
        title: 'Lista pública',
        source: MusicSource.spotify,
        tracks: [
          Track(
            id: 'a',
            title: 'Uno',
            artist: 'Artista',
            sourceUrl: 'https://open.spotify.com/track/a',
          ),
          Track(
            id: 'b',
            title: 'Dos',
            artist: 'Artista',
            sourceUrl: 'https://open.spotify.com/track/b',
          ),
        ],
      ),
      format: 'm4a',
    );
    await service.downloadToFolder(job, () {});
    expect(job.savedPath, 'Descargas/Listlike/list');
    expect(job.finishedTracks, 1);
    expect(job.error, contains('1 canciones'));
    expect(job.bytesReceived, 3000);
  });

  test('native service errors remain understandable to the user', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'media',
        message: 'YouTube ha bloqueado temporalmente la petición.',
      );
    });
    await expectLater(
      MediaEngine(channel: channel).download(
        id: '1',
        title: 'List',
        source: 'youtube',
        tracks: [],
        format: 'mp3',
        onProgress: (_) {},
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('bloqueado'),
        ),
      ),
    );
  });

  test(
    'unsupported platforms explain where the included engine runs',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await expectLater(
        MediaEngine(channel: channel)
            .inspect('https://youtube.com/playlist?list=x'),
        throwsStateError,
      );
    },
  );
}
