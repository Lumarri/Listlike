import 'dart:async';

import 'package:audioplayers/audioplayers.dart' as legacy;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as audio;

import 'media_engine.dart';

/// Keeps platform playback separate from playlist extraction and its queue.
abstract class PlaybackService {
  factory PlaybackService.platform() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidPlayback()
      : StandardPlayback();

  Stream<bool> get playing;
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<void> get completed;
  Stream<Object> get errors;
  Future<void> load(PlayableAudio source);
  Future<void> resume();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

class AndroidPlayback implements PlaybackService {
  // Native ExoPlayer headers avoid a local HTTP proxy and retain HTTPS.
  final _player = audio.AudioPlayer(useProxyForRequestHeaders: false);
  final _errors = StreamController<Object>.broadcast();
  @override
  Stream<bool> get playing => _player.playerStateStream.map(
    (s) => s.playing && s.processingState != audio.ProcessingState.completed,
  );
  @override
  Stream<Duration> get position => _player.positionStream;
  @override
  Stream<Duration> get duration =>
      _player.durationStream.map((v) => v ?? Duration.zero);
  @override
  Stream<void> get completed => _player.processingStateStream
      .where((s) => s == audio.ProcessingState.completed)
      .map((_) {});
  @override
  Stream<Object> get errors => _errors.stream;

  AndroidPlayback() {
    _player.errorStream.listen(_errors.add);
  }

  @override
  Future<void> load(PlayableAudio source) async {
    if (source.isAsset) {
      await _player.setAsset('assets/${source.url}');
    } else {
      await _player.setUrl(source.url, headers: source.headers);
    }
  }

  @override
  Future<void> resume() async {
    // just_audio's play Future ends when playback stops, not when it starts.
    unawaited(_player.play().catchError((Object e) => _errors.add(e)));
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> dispose() async {
    await _player.dispose();
    await _errors.close();
  }
}

/// Retains desktop/web playback and the existing bundled sample support.
class StandardPlayback implements PlaybackService {
  final _player = legacy.AudioPlayer();
  @override
  Stream<bool> get playing =>
      _player.onPlayerStateChanged.map((s) => s == legacy.PlayerState.playing);
  @override
  Stream<Duration> get position => _player.onPositionChanged;
  @override
  Stream<Duration> get duration => _player.onDurationChanged;
  @override
  Stream<void> get completed => _player.onPlayerComplete;
  @override
  Stream<Object> get errors => const Stream.empty();
  @override
  Future<void> load(PlayableAudio source) => _player.setSource(
    source.isAsset
        ? legacy.AssetSource(source.url)
        : legacy.UrlSource(source.url),
  );
  @override
  Future<void> resume() => _player.resume();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> dispose() => _player.dispose();
}
