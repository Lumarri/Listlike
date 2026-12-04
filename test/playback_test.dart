import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:listlike/domain/models.dart';
import 'package:listlike/services/download_service.dart';
import 'package:listlike/services/media_engine.dart';
import 'package:listlike/services/playback_service.dart';
import 'package:listlike/state/app_controller.dart';

class FakePlayback implements PlaybackService {
  final states = StreamController<bool>.broadcast(sync: true);
  final failures = StreamController<Object>.broadcast(sync: true);
  final positions = StreamController<Duration>.broadcast(sync: true);
  final sources = <PlayableAudio>[];
  int resumes = 0;
  bool failNextLoad = false;
  @override
  Stream<bool> get playing => states.stream;
  @override
  Stream<Duration> get position => positions.stream;
  @override
  Stream<Duration> get duration => const Stream.empty();
  @override
  Stream<void> get completed => const Stream.empty();
  @override
  Stream<Object> get errors => failures.stream;
  @override
  Future<void> load(PlayableAudio source) async {
    if (failNextLoad) {
      failNextLoad = false;
      throw StateError('No se pudo conectar.');
    }
    sources.add(source);
  }

  @override
  Future<void> resume() async {
    resumes++;
    states.add(true);
  }

  @override
  Future<void> pause() async => states.add(false);
  @override
  Future<void> stop() async => states.add(false);
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> dispose() async {
    await states.close();
    await failures.close();
    await positions.close();
  }
}

class PendingEngine extends MediaEngine {
  final requests = <String, Completer<PlayableAudio>>{};
  final cancelled = <String>[];
  @override
  Future<PlayableAudio> stream(
    Map<String, dynamic> track, {
    required String id,
  }) {
    return (requests[id] = Completer<PlayableAudio>()).future;
  }

  @override
  Future<void> cancel(String id) async => cancelled.add(id);
}

const first = Track(
  id: '1',
  title: 'Uno',
  artist: 'Artista',
  sourceUrl: 'https://www.youtube.com/watch?v=aaaaaaaaaaa',
);
const second = Track(
  id: '2',
  title: 'Dos',
  artist: 'Artista',
  sourceUrl: 'https://www.youtube.com/watch?v=bbbbbbbbbbb',
);
const list = MusicPlaylist(
  id: 'list',
  title: 'Lista',
  source: MusicSource.youtube,
  tracks: [first, second],
);

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'position updates notify the player without rebuilding the library',
    () async {
      final player = FakePlayback();
      final app = AppController(createPlayer: () => player);
      addTearDown(app.dispose);
      const direct = Track(
        id: 'd',
        title: 'Directo',
        artist: 'A',
        audioUrl: 'https://media.example/song.mp3',
      );
      await app.play(list, direct);
      var libraryUpdates = 0;
      var playerUpdates = 0;
      app.addListener(() => libraryUpdates++);
      app.playerUpdates.addListener(() => playerUpdates++);
      player.positions.add(const Duration(seconds: 5));
      expect(app.position, const Duration(seconds: 5));
      expect(playerUpdates, 1);
      expect(libraryUpdates, 0);
    },
  );

  test(
    'switching tracks cancels extraction and ignores a stale result',
    () async {
      final engine = PendingEngine();
      final player = FakePlayback();
      final app = AppController(
        downloader: DownloadService(engine: engine),
        createPlayer: () => player,
      );
      addTearDown(app.dispose);
      final one = app.play(list, first);
      await flush();
      final firstId = engine.requests.keys.single;
      final two = app.play(list, second);
      await flush();
      final secondId = engine.requests.keys.last;
      expect(engine.cancelled, contains(firstId));
      engine.requests[secondId]!.complete(
        const PlayableAudio(
          'https://media.example/dos.m4a',
          headers: {'User-Agent': 'source-agent'},
        ),
      );
      await two;
      engine.requests[firstId]!.complete(
        const PlayableAudio('https://media.example/uno.m4a'),
      );
      await one;
      expect(player.sources.map((s) => s.url), [
        'https://media.example/dos.m4a',
      ]);
      expect(player.sources.single.headers['User-Agent'], 'source-agent');
      expect(app.currentTrack, second);
      expect(app.playing, isTrue);
      expect(app.playerLoading, isFalse);
    },
  );

  test(
    'play retries a failed source instead of resuming an empty player',
    () async {
      final engine = PendingEngine();
      final player = FakePlayback()..failNextLoad = true;
      final app = AppController(
        downloader: DownloadService(engine: engine),
        createPlayer: () => player,
      );
      addTearDown(app.dispose);
      final initial = app.play(list, first);
      await flush();
      engine.requests.values.single.complete(
        const PlayableAudio('https://media.example/one.m4a'),
      );
      await initial;
      expect(app.playbackError, contains('conectar'));
      expect(player.resumes, 0);
      final retry = app.togglePlayback();
      await flush();
      expect(engine.requests.length, 2);
      engine.requests.values.last.complete(
        const PlayableAudio('https://media.example/fresh.m4a'),
      );
      await retry;
      expect(app.playbackError, isNull);
      expect(app.playing, isTrue);
      expect(player.sources.single.url, contains('fresh'));
    },
  );

  test(
    'a runtime playback failure becomes retryable and pause stays usable',
    () async {
      final player = FakePlayback();
      final app = AppController(createPlayer: () => player);
      addTearDown(app.dispose);
      const direct = Track(
        id: 'd',
        title: 'Directo',
        artist: 'A',
        audioUrl: 'https://media.example/song.mp3',
      );
      await app.play(list, direct);
      await app.togglePlayback();
      expect(app.playing, isFalse);
      await app.togglePlayback();
      expect(player.sources.length, 1); // Resume uses the prepared source.
      player.failures.add(StateError('Conexión perdida.'));
      expect(app.playing, isFalse);
      expect(app.playbackError, contains('perdida'));
      await app.togglePlayback();
      expect(player.sources.length, 2);
      expect(app.playing, isTrue);
    },
  );
}
