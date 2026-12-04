import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models.dart';
import '../services/download_service.dart';
import '../services/playlist_importer.dart';
import '../services/media_engine.dart';
import '../services/playback_service.dart';

class AppController extends ChangeNotifier {
  AppController({
    List<MusicPlaylist>? playlists,
    PlaylistImporter? importer,
    DownloadService? downloader,
    PlaybackService Function()? createPlayer,
  }) : playlists = playlists ?? demoPlaylists(),
       importer = importer ?? PlaylistImporter(),
       downloader = downloader ?? DownloadService(),
       _createPlayer = createPlayer ?? PlaybackService.platform;

  List<MusicPlaylist> playlists;
  final PlaylistImporter importer;
  final DownloadService downloader;
  final List<DownloadJob> jobs = [];

  /// Position updates should repaint the player, not the entire library.
  final ChangeNotifier playerUpdates = ChangeNotifier();
  SharedPreferences? _preferences;
  String audioFormat = 'mp3';
  String? startupNotice;
  bool _workerRunning = false;
  bool _disposed = false;
  final PlaybackService Function() _createPlayer;
  PlaybackService? _player;
  int _playbackRequest = 0;
  String? _streamRequest;
  bool _sourceReady = false;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Track? currentTrack;
  MusicPlaylist? currentPlaylist;
  bool playing = false;
  bool playerLoading = false;
  bool repeat = false;
  double volume = 0.7;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  String? playbackError;

  static Future<AppController> load() async {
    final app = AppController();
    try {
      app._preferences = await SharedPreferences.getInstance();
      final format = app._preferences!.getString('listlike.format');
      app.audioFormat = const {'mp3', 'm4a', 'wav'}.contains(format)
          ? format!
          : 'mp3';
      final saved = app._preferences!.getString('listlike.library.v1');
      if (saved != null) {
        app.playlists = (jsonDecode(saved) as List)
            .map(
              (e) =>
                  MusicPlaylist.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList();
      }
      final history = app._preferences!.getString('listlike.history.v1');
      if (history != null) {
        for (final raw in jsonDecode(history) as List) {
          final job = DownloadJob(
            MusicPlaylist.fromJson(
              Map<String, dynamic>.from(raw['playlist'] as Map),
            ),
            format: raw['format'] as String? ?? 'mp3',
          );
          job.status = DownloadStatus.values.firstWhere(
            (s) => s.name == raw['status'],
            orElse: () => DownloadStatus.saved,
          );
          job.finishedTracks = (raw['count'] as num).toInt();
          job.bytesReceived = (raw['bytes'] as num).toInt();
          job.progress = 1;
          job.savedPath = raw['path'] as String?;
          job.error = raw['warning'] as String?;
          app.jobs.add(job);
        }
      }
    } catch (_) {
      app.startupNotice = 'No se pudo leer parte de tu biblioteca guardada.';
    }
    return app;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> _persist() async {
    final ok = await _preferences?.setString(
      'listlike.library.v1',
      jsonEncode(playlists.map((p) => p.toJson()).toList()),
    );
    if (ok == false) {
      throw StateError(
        'No se pudieron guardar los cambios en este dispositivo.',
      );
    }
  }

  Future<void> addPlaylist(MusicPlaylist playlist) async {
    if (playlists.any((p) => p.id == playlist.id)) {
      throw const ImportFailure('Esta playlist ya está en tu biblioteca.');
    }
    playlists = [playlist, ...playlists];
    notifyListeners();
    await _persist();
  }

  Future<void> toggleFavorite(MusicPlaylist playlist) async {
    playlists = playlists
        .map((p) => p.id == playlist.id ? p.copyWith(favorite: !p.favorite) : p)
        .toList();
    notifyListeners();
    await _persist();
  }

  Future<void> removePlaylist(MusicPlaylist playlist) async {
    playlists = playlists.where((p) => p.id != playlist.id).toList();
    notifyListeners();
    await _persist();
  }

  Future<void> setAudioFormat(String format) async {
    if (!const {'mp3', 'm4a', 'wav'}.contains(format)) return;
    audioFormat = format;
    await _preferences?.setString('listlike.format', format);
    notifyListeners();
  }

  void enqueue(MusicPlaylist playlist) {
    if (playlist.downloadableCount == 0) {
      throw StateError(
        'Esta lista no tiene canciones disponibles para descargar.',
      );
    }
    if (playlist.tracks.any((t) => t.needsExtraction) &&
        !downloader.engine.available) {
      throw StateError(
        'Usa el APK de Android para descargar desde Spotify, YouTube Music o Deezer. No necesita claves ni configuración.',
      );
    }
    if (jobs.any((j) => j.playlist.id == playlist.id && j.isActive)) {
      throw StateError('Esta playlist ya está en la cola de descargas.');
    }
    if (jobs.where((j) => j.isActive).length >= 3) {
      throw StateError(
        'Espera o cancela una de las tres descargas pendientes antes de añadir otra.',
      );
    }
    jobs.insert(0, DownloadJob(playlist, format: audioFormat));
    notifyListeners();
    unawaited(_workQueue());
  }

  Future<void> _workQueue() async {
    if (_workerRunning) return;
    _workerRunning = true;
    try {
      while (!_disposed) {
        final waiting = jobs.where((j) => j.status == DownloadStatus.queued);
        if (waiting.isEmpty) break;
        final job = waiting.last;
        job.status = DownloadStatus.downloading;
        notifyListeners();
        try {
          await downloader.downloadToFolder(job, () {
            if (!_disposed) notifyListeners();
          });
          if (job.status != DownloadStatus.cancelled) {
            job.status = DownloadStatus.saved;
          }
        } catch (error) {
          if (error is DownloadCancelled) job.status = DownloadStatus.cancelled;
          if (job.status != DownloadStatus.cancelled) {
            job.status = DownloadStatus.failed;
            job.error = error is StateError ? error.message.toString() : 'No se pudo descargar el audio. Revisa tu conexión y que el servidor permita la descarga.';
          }
        }
        await _persistHistory();
        if (!_disposed) notifyListeners();
      }
    } finally {
      _workerRunning = false;
    }
  }

  void cancelDownload(DownloadJob job) {
    downloader.cancel(job);
    notifyListeners();
  }

  Future<void> setDownloadPaused(DownloadJob job, bool paused) async {
    await downloader.setPaused(job, paused);
    if (!_disposed) notifyListeners();
  }

  Future<void> _persistHistory() async {
    await _preferences?.setString(
      'listlike.history.v1',
      jsonEncode(
        jobs
            .where((j) => j.savedPath != null && j.finishedTracks > 0)
            .take(30)
            .map(
              (j) => {
                'playlist': j.playlist.toJson(),
                'bytes': j.bytesReceived,
                'count': j.finishedTracks,
                'path': j.savedPath,
                'warning': j.error,
                'status': j.status.name,
                'format': j.format,
              },
            )
            .toList(),
      ),
    );
  }

  Future<bool> exportPlaylist(MusicPlaylist playlist) async {
    final bytes = Uint8List.fromList(
      utf8.encode(
        const JsonEncoder.withIndent('  ').convert({
          'title': playlist.title,
          'tracks': playlist.tracks
              .map(
                (t) => {
                  'title': t.title,
                  'artist': t.artist,
                  'durationSeconds': t.durationSeconds,
                  if (t.audioUrl != null && !t.audioUrl!.startsWith('asset:'))
                    'audioUrl': t.audioUrl,
                  if (t.sourceUrl != null) 'sourceUrl': t.sourceUrl,
                  if (t.coverUrl != null) 'coverUrl': t.coverUrl,
                },
              )
              .toList(),
        }),
      ),
    );
    return await FilePicker.saveFile(
          fileName: '${safeFilename(playlist.title)}.json',
          bytes: bytes,
          mimeType: 'application/json',
        ) !=
        null;
  }

  void _ensurePlayer() {
    if (_player != null) return;
    final player = _player = _createPlayer();
    _subscriptions.addAll([
      player.playing.listen((s) {
        playing = s;
        notifyListeners();
      }),
      player.position.listen((v) {
        position = v;
        if (!_disposed) playerUpdates.notifyListeners();
      }),
      player.duration.listen((v) {
        duration = v;
        if (!_disposed) playerUpdates.notifyListeners();
      }),
      player.errors.listen((error) {
        if (!_disposed) _playbackFailed(error);
      }),
      player.completed.listen((_) {
        _sourceReady = false;
        if (repeat && currentTrack != null && currentPlaylist != null) {
          unawaited(play(currentPlaylist!, currentTrack!));
        } else {
          unawaited(skip(1, auto: true));
        }
      }),
    ]);
  }

  Future<void> play(MusicPlaylist playlist, Track track) async {
    if (!track.canDownload) {
      throw StateError('Esta canción no tiene audio disponible.');
    }
    _ensurePlayer();
    final request = ++_playbackRequest;
    final previous = _streamRequest;
    if (previous != null) unawaited(downloader.engine.cancel(previous));
    final id = _streamRequest =
        'playback_${DateTime.now().microsecondsSinceEpoch}';
    _sourceReady = false;
    playerLoading = true;
    playing = false;
    playbackError = null;
    currentTrack = track;
    currentPlaylist = playlist;
    position = Duration.zero;
    duration = Duration.zero;
    notifyListeners();
    try {
      await _player!.stop();
      if (_disposed || request != _playbackRequest) return;
      await _player!.setVolume(volume);
      final direct = track.audioUrl;
      final source = direct == null
          ? await downloader.engine.stream(track.toJson(), id: id)
          : PlayableAudio(
              playlist.isDemo && direct.startsWith('asset:')
                  ? direct.substring(6)
                  : direct,
              isAsset: playlist.isDemo && direct.startsWith('asset:'),
            );
      if (_disposed || request != _playbackRequest) return;
      if (!source.isAsset) PlaylistImporter.parseLink(source.url);
      await _player!.load(source);
      if (_disposed || request != _playbackRequest) return;
      _sourceReady = true;
      await _player!.resume();
    } catch (error) {
      if (!_disposed && request == _playbackRequest) {
        _playbackFailed(error);
      }
    } finally {
      if (!_disposed && request == _playbackRequest) {
        _streamRequest = null;
        playerLoading = false;
        notifyListeners();
      }
    }
  }

  void _playbackFailed(Object error) {
    debugPrint('Listlike playback: $error');
    playing = false;
    _sourceReady = false;
    playbackError = error is StateError
        ? error.message.toString()
        : 'No se pudo reproducir. Pulsa reproducir para reintentar.';
    notifyListeners();
  }

  Future<void> togglePlayback() async {
    if (_player == null || currentTrack == null || playerLoading) return;
    if (!_sourceReady || playbackError != null) {
      if (currentPlaylist != null) await play(currentPlaylist!, currentTrack!);
      return;
    }
    try {
      if (playing) {
        await _player!.pause();
      } else {
        await _player!.resume();
      }
    } catch (error) {
      _playbackFailed(error);
    }
  }

  Future<void> skip(int direction, {bool auto = false}) async {
    final playlist = currentPlaylist;
    if (playlist == null || currentTrack == null) return;
    final tracks = playlist.tracks.where((t) => t.canDownload).toList();
    final next = tracks.indexWhere((t) => t.id == currentTrack!.id) + direction;
    if (next >= tracks.length && auto) {
      playing = false;
      position = Duration.zero;
      notifyListeners();
      return;
    }
    if (tracks.isNotEmpty) {
      await play(
        playlist,
        tracks[(next % tracks.length + tracks.length) % tracks.length],
      );
    }
  }

  Future<void> seek(double milliseconds) async {
    await _player?.seek(Duration(milliseconds: milliseconds.toInt()));
  }

  Future<void> setVolume(double value) async {
    volume = value;
    await _player?.setVolume(value);
    if (!_disposed) playerUpdates.notifyListeners();
  }

  void toggleRepeat() {
    repeat = !repeat;
    if (!_disposed) playerUpdates.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _playbackRequest++;
    final stream = _streamRequest;
    if (stream != null) unawaited(downloader.engine.cancel(stream));
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player?.dispose());
    playerUpdates.dispose();
    importer.dispose();
    downloader.dispose();
    super.dispose();
  }
}
