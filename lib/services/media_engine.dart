import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PlayableAudio {
  const PlayableAudio(
    this.url, {
    this.headers = const {},
    this.isAsset = false,
  });

  final String url;
  final Map<String, String> headers;
  final bool isAsset;
}

/// The extractor is shipped in the APK. No account keys or companion server.
class MediaEngine {
  MediaEngine({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('app.listlike/media');

  static final instance = MediaEngine();
  final MethodChannel _channel;
  final Map<String, void Function(Map<String, dynamic>)> _listeners = {};
  bool _listening = false;

  bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _checkPlatform() {
    if (!available) {
      throw StateError(
        'Para descargar desde estas plataformas, usa la app de Android. El motor viene incluido en el APK.',
      );
    }
  }

  Future<Map<String, dynamic>> inspect(String url) async {
    _checkPlatform();
    final value = await _channel.invokeMethod<String>('inspect', {'url': url});
    return Map<String, dynamic>.from(jsonDecode(value!) as Map);
  }

  Future<PlayableAudio> stream(
    Map<String, dynamic> track, {
    required String id,
  }) async {
    _checkPlatform();
    try {
      final value = (await _channel.invokeMapMethod<String, dynamic>('stream', {
        ...track,
        'id': id,
      }))!;
      return PlayableAudio(
        value['url'] as String,
        headers: Map<String, String>.from(value['headers'] as Map? ?? {}),
      );
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'No se pudo preparar la reproducción.');
    }
  }

  Future<Map<String, dynamic>> download({
    required String id,
    required String title,
    required String source,
    required List<Map<String, dynamic>> tracks,
    required String format,
    bool demo = false,
    required void Function(Map<String, dynamic>) onProgress,
  }) async {
    _checkPlatform();
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'progress' || call.method == 'pauseState') {
          final event = Map<String, dynamic>.from(call.arguments as Map);
          _listeners[event['id']]?.call(event);
        }
      });
    }
    _listeners[id] = onProgress;
    try {
      return Map<String, dynamic>.from(
        (await _channel.invokeMapMethod<String, dynamic>('download', {
          'id': id,
          'title': title,
          'source': source,
          'tracks': tracks,
          'format': format,
          'demo': demo,
        }))!,
      );
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'No se pudo completar la descarga.');
    } finally {
      _listeners.remove(id);
    }
  }

  Future<void> cancel(String id) async {
    if (available) await _channel.invokeMethod<void>('cancel', {'id': id});
  }

  Future<void> setPaused(String id, bool paused) async {
    _checkPlatform();
    try {
      await _channel.invokeMethod<void>(paused ? 'pause' : 'resume', {
        'id': id,
      });
    } on PlatformException catch (e) {
      throw StateError(
        e.message ?? 'No se pudo cambiar el estado de la descarga.',
      );
    }
  }

  Future<void> openDownloads() async {
    _checkPlatform();
    await _channel.invokeMethod<void>('openDownloads');
  }

  Future<String> update() async {
    _checkPlatform();
    try {
      return (await _channel.invokeMethod<String>('update'))!;
    } on PlatformException catch (e) {
      throw StateError(
        e.message ?? 'No se pudo actualizar. Revisa tu conexión.',
      );
    }
  }
}
