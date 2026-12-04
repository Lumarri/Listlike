import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../domain/models.dart';
import 'folder_storage.dart';
import 'media_engine.dart';

enum DownloadStatus { queued, downloading, paused, saved, cancelled, failed }

class DownloadJob {
  DownloadJob(this.playlist, {this.format = 'mp3'})
    : id = DateTime.now().microsecondsSinceEpoch.toString();
  final String id;
  final MusicPlaylist playlist;
  final String format;
  DownloadStatus status = DownloadStatus.queued;
  double progress = 0;
  int finishedTracks = 0;
  int bytesReceived = 0;
  String? error;
  String? phase;
  String? savedPath;
  bool get isActive =>
      status == DownloadStatus.queued ||
      status == DownloadStatus.downloading ||
      status == DownloadStatus.paused;
}

class DownloadCancelled implements Exception {}

class DownloadService {
  DownloadService({
    http.Client Function()? clientFactory,
    Future<ByteData> Function(String)? loadAsset,
    Future<FolderStorage> Function(String)? folderFactory,
    MediaEngine? engine,
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _loadAsset = loadAsset ?? rootBundle.load,
       _folderFactory = folderFactory ?? createDownloadFolder,
       engine = engine ?? MediaEngine.instance;
  final MediaEngine engine;
  final http.Client Function() _clientFactory;
  final Future<ByteData> Function(String) _loadAsset;
  final Future<FolderStorage> Function(String) _folderFactory;
  final Map<String, http.Client> _clients = {};
  final Set<String> _cancelled = {};
  static const maxFileBytes = 50 * 1024 * 1024;

  void cancel(DownloadJob job) {
    _cancelled.add(job.id);
    _clients[job.id]?.close();
    job.status = DownloadStatus.cancelled;
    unawaited(engine.cancel(job.id).catchError((_) {}));
  }

  Future<void> setPaused(DownloadJob job, bool paused) async {
    final expected = paused
        ? DownloadStatus.downloading
        : DownloadStatus.paused;
    if (job.status != expected) return;
    await engine.setPaused(job.id, paused);
    if (job.status == expected) {
      job.status = paused ? DownloadStatus.paused : DownloadStatus.downloading;
    }
  }

  void _checkCancelled(DownloadJob job) {
    if (_cancelled.contains(job.id)) throw DownloadCancelled();
  }

  Future<void> downloadToFolder(
    DownloadJob job,
    void Function() onProgress,
  ) async {
    final tracks = job.playlist.tracks.where((t) => t.canDownload).toList();
    if (tracks.isEmpty) {
      throw StateError(
        'Esta playlist aún no tiene fuentes de audio descargables.',
      );
    }
    if (engine.available) {
      try {
        final result = await engine.download(
          id: job.id,
          title: job.playlist.title,
          source: job.playlist.source.name,
          tracks: tracks.map((t) => t.toJson()).toList(),
          format: job.format,
          demo: job.playlist.isDemo,
          onProgress: (event) {
            if (event['paused'] is bool) {
              if (job.status == DownloadStatus.downloading ||
                  job.status == DownloadStatus.paused) {
                job.status = event['paused'] == true
                    ? DownloadStatus.paused
                    : DownloadStatus.downloading;
                onProgress();
              }
              return;
            }
            job.progress = (event['progress'] as num).toDouble().clamp(0, 1);
            job.finishedTracks = (event['completed'] as num).toInt();
            job.bytesReceived = (event['bytes'] as num).toInt();
            job.phase = event['phase'] as String?;
            job.savedPath = event['path'] as String? ?? job.savedPath;
            onProgress();
          },
        );
        job.savedPath = result['path'] as String;
        job.finishedTracks = (result['completed'] as num).toInt();
        job.bytesReceived = (result['bytes'] as num).toInt();
        final failed = (result['failed'] as num).toInt();
        if (failed > 0) {
          job.error =
              '$failed canciones no se pudieron descargar. Consulta LEEME.txt en la carpeta.';
        }
        _checkCancelled(job);
        if (result['cancelled'] == true) throw DownloadCancelled();
        job.progress = 1;
        return;
      } finally {
        _cancelled.remove(job.id);
      }
    }
    if (tracks.any((t) => t.needsExtraction)) {
      throw StateError(
        'Usa el APK de Android para descargar desde las plataformas musicales.',
      );
    }
    final folder = await _folderFactory(job.playlist.title);
    job.savedPath = folder.path;
    final client = _clients[job.id] = _clientFactory();
    final fractions = List<double>.filled(tracks.length, 0);
    final saved = <int, String>{};
    final failures = <String>[];
    var next = 0;
    void update() {
      job.progress = fractions.fold<double>(0, (a, b) => a + b) / tracks.length;
      onProgress();
    }

    Future<void> lane() async {
      while (next < tracks.length) {
        _checkCancelled(job);
        final index = next++;
        final track = tracks[index];
        final url = track.audioUrl!;
        try {
          Uint8List bytes;
          if (job.playlist.isDemo && url.startsWith('asset:audio/session_')) {
            final data = await _loadAsset('assets/${url.substring(6)}');
            bytes = data.buffer.asUint8List(
              data.offsetInBytes,
              data.lengthInBytes,
            );
          } else {
            final uri = Uri.parse(url);
            if (uri.scheme != 'https' ||
                uri.host.isEmpty ||
                uri.userInfo.isNotEmpty) {
              throw StateError(
                'La fuente de «${track.title}» debe usar HTTPS.',
              );
            }
            final response = await client
                .send(http.Request('GET', uri))
                .timeout(const Duration(seconds: 25));
            if (response.statusCode != 200) {
              throw StateError(
                'No se pudo descargar «${track.title}» (HTTP ${response.statusCode}).',
              );
            }
            final type = response.headers['content-type']?.toLowerCase() ?? '';
            if (type.startsWith('text/') ||
                type.contains('json') ||
                type.contains('mpegurl')) {
              throw StateError(
                'La fuente de «${track.title}» no devuelve audio.',
              );
            }
            if ((response.contentLength ?? 0) > maxFileBytes) {
              throw StateError('El archivo supera los 50 MB.');
            }
            final builder = BytesBuilder(copy: false);
            await for (final chunk in response.stream.timeout(
              const Duration(seconds: 25),
            )) {
              _checkCancelled(job);
              if (builder.length + chunk.length > maxFileBytes) {
                throw StateError('El archivo supera los 50 MB.');
              }
              builder.add(chunk);
              if ((response.contentLength ?? 0) > 0) {
                fractions[index] =
                    builder.length / response.contentLength! * .95;
                update();
              }
            }
            bytes = builder.takeBytes();
          }
          _checkCancelled(job);
          if (bytes.isEmpty) {
            throw StateError('La fuente devolvió un archivo vacío.');
          }
          final extension =
              RegExp(
                r'\.(mp3|wav|ogg|m4a|flac|aac)$',
                caseSensitive: false,
              ).firstMatch(Uri.parse(url).path)?[1]?.toLowerCase() ??
              'audio';
          final name =
              '${(index + 1).toString().padLeft(3, '0')} - ${safeFilename(track.artist)} - ${safeFilename(track.title)}.$extension';
          await folder.write(name, bytes);
          saved[index] = name;
          job.finishedTracks++;
          job.bytesReceived += bytes.length;
          job.phase = 'Guardada: ${track.title}';
        } catch (error) {
          _checkCancelled(job);
          failures.add('${track.title}: $error');
        }
        fractions[index] = 1;
        update();
      }
    }

    try {
      await Future.wait(
        List.generate(tracks.length > 1 ? 2 : 1, (_) => lane()),
      );
      _checkCancelled(job);
      if (saved.isEmpty) {
        throw StateError(
          failures.firstOrNull ?? 'No se pudo descargar el audio.',
        );
      }
      if (failures.isNotEmpty) {
        job.error =
            '${failures.length} canciones no se pudieron descargar. Consulta LEEME.txt en la carpeta.';
      }
    } finally {
      client.close();
      _clients.remove(job.id);
      _cancelled.remove(job.id);
      if (saved.isNotEmpty) {
        final order = saved.keys.toList()..sort();
        final m3u = StringBuffer('#EXTM3U\n');
        for (final index in order) {
          final t = tracks[index];
          m3u.writeln('#EXTINF:${t.durationSeconds},${t.artist} - ${t.title}');
          m3u.writeln(saved[index]);
        }
        await folder.write(
          'playlist.m3u',
          Uint8List.fromList(utf8.encode(m3u.toString())),
        );
        await folder.write(
          'LEEME.txt',
          Uint8List.fromList(
            utf8.encode(
              '${saved.length}/${tracks.length} canciones guardadas con su formato original.\n${failures.join('\n')}',
            ),
          ),
        );
      }
    }
  }

  void dispose() {
    for (final entry in _clients.entries) {
      _cancelled.add(entry.key);
      entry.value.close();
    }
    _clients.clear();
  }
}
