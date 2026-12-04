import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:listlike/domain/models.dart';
import 'package:listlike/services/download_service.dart';
import 'package:listlike/services/folder_storage.dart';
import 'package:listlike/state/app_controller.dart';

class DelayedDownload extends DownloadService {
  final done = Completer<void>();
  late void Function() progress;

  @override
  Future<void> downloadToFolder(
    DownloadJob job,
    void Function() onProgress,
  ) async {
    progress = onProgress;
    await done.future;
  }
}

class MemoryFolder implements FolderStorage {
  final files = <String, Uint8List>{};
  @override
  String get path => '/Downloads/Listlike/Test';
  @override
  Future<void> write(String name, Uint8List bytes) async {
    files[name] = bytes;
  }
}

MusicPlaylist playlist({
  int count = 1,
  String? url = 'https://example.org/song.wav',
}) => MusicPlaylist(
  id: 'test',
  title: 'Mi música',
  source: MusicSource.files,
  tracks: List.generate(
    count,
    (i) => Track(
      id: '$i',
      title: '../Canción $i',
      artist: 'Artista',
      durationSeconds: 12,
      audioUrl: url == null ? null : '$url?track=$i',
    ),
  ),
);

void main() {
  test(
    'a running download can report and finish after the controller closes',
    () async {
      final download = DelayedDownload();
      final app = AppController(downloader: download);
      app.enqueue(playlist());
      await Future<void>.delayed(Duration.zero);
      app.dispose();
      download.progress();
      download.done.complete();
      await Future<void>.delayed(Duration.zero);
    },
  );
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
  tearDown(() => debugDefaultTargetPlatformOverride = null);
  test(
    'writes playable files directly in a folder and preserves playlist order',
    () async {
      final folder = MemoryFolder();
      final audio = [82, 73, 70, 70, 1, 2, 3, 4];
      final service = DownloadService(
        folderFactory: (_) async => folder,
        clientFactory: () => MockClient(
          (_) async => http.Response.bytes(
            audio,
            200,
            headers: {'content-type': 'audio/wav'},
          ),
        ),
      );
      addTearDown(service.dispose);
      final job = DownloadJob(playlist());
      await service.downloadToFolder(job, () {});
      final name = folder.files.keys.firstWhere((n) => n.endsWith('.wav'));
      expect(folder.files[name], audio);
      expect(name.contains('/'), isFalse);
      expect(folder.files.keys.any((n) => n.endsWith('.zip')), isFalse);
      expect(utf8.decode(folder.files['playlist.m3u']!), contains(name));
      expect(job.savedPath, folder.path);
      expect(job.finishedTracks, 1);
      expect(job.progress, 1);
    },
  );

  test(
    'two lanes overlap requests and save a finished song before the slow song',
    () async {
      final folder = MemoryFolder();
      final first = Completer<http.Response>();
      final started = <String>[];
      final service = DownloadService(
        folderFactory: (_) async => folder,
        clientFactory: () => MockClient((request) async {
          final id = request.url.queryParameters['track']!;
          started.add(id);
          if (id == '0') return first.future;
          return http.Response.bytes([1, 2, 3], 200);
        }),
      );
      addTearDown(service.dispose);
      final job = DownloadJob(playlist(count: 3));
      final result = service.downloadToFolder(job, () {});
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(started, ['0', '1', '2']);
      expect(job.finishedTracks, 2);
      expect(folder.files.keys.where((n) => n.endsWith('.wav')).length, 2);
      first.complete(http.Response.bytes([1, 2, 3], 200));
      await result;
      final m3u = utf8.decode(folder.files['playlist.m3u']!);
      expect(m3u.indexOf('001 -'), lessThan(m3u.indexOf('002 -')));
    },
  );

  test(
    'rejects HTML, unsafe source protocols and reference-only tracks',
    () async {
      final service = DownloadService(
        folderFactory: (_) async => MemoryFolder(),
        clientFactory: () => MockClient(
          (_) async => http.Response(
            '<html>Error</html>',
            200,
            headers: {'content-type': 'text/html'},
          ),
        ),
      );
      addTearDown(service.dispose);
      for (final list in [
        playlist(),
        playlist(url: 'http://example.org/song.mp3'),
        playlist(url: null),
      ]) {
        await expectLater(
          service.downloadToFolder(DownloadJob(list), () {}),
          throwsStateError,
        );
      }
    },
  );

  test(
    'cancellation preserves songs already saved and stops remaining writes',
    () async {
      final folder = MemoryFolder();
      final slow = Completer<http.Response>();
      final service = DownloadService(
        folderFactory: (_) async => folder,
        clientFactory: () => MockClient(
          (request) async => request.url.queryParameters['track'] == '0'
              ? http.Response.bytes([1, 2, 3], 200)
              : slow.future,
        ),
      );
      addTearDown(service.dispose);
      final job = DownloadJob(playlist(count: 2));
      final result = service.downloadToFolder(job, () {});
      final expectation = expectLater(
        result,
        throwsA(isA<DownloadCancelled>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(job.finishedTracks, 1);
      service.cancel(job);
      slow.complete(http.Response.bytes([4, 5, 6], 200));
      await expectation;
      expect(job.status, DownloadStatus.cancelled);
      expect(folder.files.keys.where((n) => n.endsWith('.wav')).length, 1);
      expect(folder.files['playlist.m3u'], isNotNull);
    },
  );
}
