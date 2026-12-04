import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';

import 'media_engine.dart';
import 'youtube_catalog.dart';

import '../domain/models.dart';

class ImportFailure implements Exception {
  const ImportFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class PlaylistImporter {
  PlaylistImporter({http.Client? client, MediaEngine? engine})
    : _client = client ?? http.Client(),
      _engine = engine ?? MediaEngine.instance;
  final MediaEngine _engine;
  final http.Client _client;
  final _cache = <String, ({DateTime time, MusicPlaylist playlist})>{};
  final _pending = <String, Future<MusicPlaylist>>{};
  static const maxTracks = 500;

  static Uri parseLink(String input) {
    var value = input.trim();
    if (value.startsWith('spotify:playlist:')) {
      value = 'https://open.spotify.com/playlist/${value.split(':').last}';
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const ImportFailure(
        'Pega un enlace HTTPS válido a una playlist o a un archivo de audio.',
      );
    }
    return uri;
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final response = await _client
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 25));
    if (response.statusCode == 401) {
      throw const ImportFailure(
        'Esta playlist no está disponible públicamente. Comparte un enlace público.',
      );
    }
    if (response.statusCode == 403) {
      throw const ImportFailure(
        'El servicio no permite acceder a esta playlist. Revisa su privacidad y los permisos de tu conexión.',
      );
    }
    if (response.statusCode == 429) {
      throw const ImportFailure(
        'El servicio está recibiendo muchas peticiones. Vuelve a intentarlo en unos minutos.',
      );
    }
    if (response.statusCode != 200) {
      throw ImportFailure(
        'No se pudo leer la playlist (HTTP ${response.statusCode}). Comprueba el enlace.',
      );
    }
    if (response.bodyBytes.length > 5 * 1024 * 1024) {
      throw const ImportFailure(
        'La playlist supera el tamaño permitido de 5 MB.',
      );
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! Map<String, dynamic>) {
      throw const ImportFailure(
        'La respuesta del servicio no es una playlist válida.',
      );
    }
    if (json['error'] != null) {
      throw const ImportFailure('No se encontró la playlist o no es pública.');
    }
    return json;
  }

  Future<MusicPlaylist> importLink(String input) async {
    final uri = parseLink(input);
    // Share repeated taps and reuse recent metadata; refresh after one minute.
    final youtube = const {
      'youtube.com',
      'www.youtube.com',
      'music.youtube.com',
      'youtu.be',
    }.contains(uri.host);
    final key =
        (youtube
                ? uri.replace(
                    queryParameters: {
                      if (uri.queryParameters['list'] != null)
                        'list': uri.queryParameters['list']!,
                      if (uri.queryParameters['v'] != null)
                        'v': uri.queryParameters['v']!,
                      if (uri.queryParameters['list'] == null &&
                          uri.queryParameters['v'] == null)
                        ...uri.queryParameters,
                    },
                  )
                : uri)
            .toString();
    final cached = _cache[key];
    if (cached != null &&
        DateTime.now().difference(cached.time).inSeconds < 60) {
      return cached.playlist;
    }
    final pending = _pending[key];
    if (pending != null) return pending;
    final future = _importUri(uri);
    _pending[key] = future;
    try {
      final playlist = await future;
      if (_cache.length >= 20) _cache.remove(_cache.keys.first);
      _cache[key] = (time: DateTime.now(), playlist: playlist);
      return playlist;
    } finally {
      _pending.remove(key);
    }
  }

  Future<MusicPlaylist> _importUri(Uri uri) async {
    final host = uri.host.toLowerCase();
    if (host == 'open.spotify.com') {
      final match = RegExp(r'/playlist/([a-zA-Z0-9]+)').firstMatch(uri.path);
      if (match == null) {
        throw const ImportFailure(
          'El enlace de Spotify debe ser de una playlist.',
        );
      }
      return _spotifyPublic(match[1]!, uri.toString());
    }
    if (const {
      'youtube.com',
      'www.youtube.com',
      'music.youtube.com',
      'youtu.be',
    }.contains(host)) {
      return _youtubePublic(uri);
    }
    if (const {
      'spoti.fi',
      'deezer.page.link',
      'link.deezer.com',
    }.contains(host)) {
      var expanded = uri;
      for (var i = 0; i < 5; i++) {
        final response = await _client
            .send(http.Request('GET', expanded)..followRedirects = false)
            .timeout(const Duration(seconds: 25));
        await response.stream.drain<void>();
        final location = response.headers['location'];
        if (location == null) break;
        expanded = parseLink(expanded.resolve(location).toString());
        if (const {
          'open.spotify.com',
          'www.deezer.com',
          'deezer.com',
        }.contains(expanded.host)) {
          return importLink(expanded.toString());
        }
        if (!const {
          'spoti.fi',
          'deezer.page.link',
          'link.deezer.com',
        }.contains(expanded.host)) {
          break;
        }
      }
      throw const ImportFailure(
        'No se pudo abrir el enlace corto. Copia el enlace completo desde Compartir.',
      );
    }
    if (host == 'deezer.com' || host == 'www.deezer.com') {
      final match = RegExp(r'/playlist/(\d+)').firstMatch(uri.path);
      if (match == null) {
        throw const ImportFailure(
          'El enlace de Deezer debe ser de una playlist pública.',
        );
      }
      return _deezer(match[1]!, uri.toString());
    }
    if (RegExp(
      r'\.(mp3|wav|ogg|m4a|flac|aac)$',
      caseSensitive: false,
    ).hasMatch(uri.path)) {
      final title = Uri.decodeComponent(uri.pathSegments.last)
          .replaceFirst(RegExp(r'\.[^.]+$'), '');
      return MusicPlaylist(
        id: 'audio:$uri',
        title: title,
        source: MusicSource.files,
        sourceUrl: uri.toString(),
        tracks: [
          Track(
            id: uri.toString(),
            title: title,
            artist: 'Audio importado',
            audioUrl: uri.toString(),
          ),
        ],
      );
    }
    if (RegExp(
      r'\.(json|m3u|m3u8)$',
      caseSensitive: false,
    ).hasMatch(uri.path)) {
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        throw const ImportFailure(
          'No se pudo abrir el archivo de la playlist.',
        );
      }
      if (response.bodyBytes.length > 5 * 1024 * 1024) {
        throw const ImportFailure('El archivo supera los 5 MB.');
      }
      return importText(
        utf8.decode(response.bodyBytes),
        uri.pathSegments.last,
        baseUri: uri,
      );
    }
    throw const ImportFailure(
      'Usa un enlace de Spotify, YouTube Music, Deezer o un archivo .json, .m3u o de audio. Comparte una playlist pública.',
    );
  }

  Future<MusicPlaylist> _spotifyPublic(String id, String url) async {
    final response = await _client
        .get(
          Uri.https('open.spotify.com', '/embed/playlist/$id'),
          headers: {'Accept': 'text/html'},
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 5 * 1024 * 1024) {
      throw const ImportFailure(
        'No se pudo abrir la playlist pública de Spotify. Comprueba que está compartida.',
      );
    }
    final data = RegExp(
      r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(utf8.decode(response.bodyBytes))?.group(1);
    if (data == null) {
      throw const ImportFailure(
        'Spotify no ha mostrado las canciones. Comprueba que la playlist sea pública e inténtalo más tarde.',
      );
    }
    try {
      final entity =
          jsonDecode(data)['props']['pageProps']['state']['data']['entity']
              as Map;
      final items = entity['trackList'] as List? ?? [];
      // The public embed can be limited to 100; never present that excerpt as a full playlist.
      if (items.length >= 100) {
        throw const ImportFailure(
          'Spotify solo muestra hasta 100 canciones en su vista pública. Usa una lista de menos de 100 canciones o su enlace equivalente de YouTube Music.',
        );
      }
      final tracks = <Track>[];
      for (final raw in items) {
        if (raw['entityType'] != 'track') continue;
        final trackId = (raw['uri'] as String).split(':').last;
        tracks.add(
          Track(
            id: 'spotify:$trackId',
            title: raw['title'] as String,
            artist: raw['subtitle'] as String? ?? 'Artista desconocido',
            durationSeconds: ((raw['duration'] as num? ?? 0) / 1000).round(),
            coverUrl: _trackImage(raw['coverArt']?['sources']),
            sourceUrl: 'https://open.spotify.com/track/$trackId',
          ),
        );
      }
      if (tracks.isEmpty) {
        throw const ImportFailure(
          'La playlist está vacía o Spotify no permite ver sus canciones públicamente.',
        );
      }
      return MusicPlaylist(
        id: 'spotify:$id',
        title: entity['title'] as String? ?? 'Mi playlist',
        source: MusicSource.spotify,
        cover: _image(entity['coverArt']?['sources']),
        description: 'Lista de Spotify · Audio buscado en YouTube',
        sourceUrl: url,
        tracks: tracks,
      );
    } on ImportFailure {
      rethrow;
    } catch (_) {
      throw const ImportFailure(
        'Spotify ha cambiado su vista pública. Prueba más tarde o usa el enlace de YouTube Music.',
      );
    }
  }

  Future<MusicPlaylist> _deezer(String id, String url) async {
    final initial = await Future.wait([
      _get(Uri.https('api.deezer.com', '/playlist/$id')),
      _get(
        Uri.https('api.deezer.com', '/playlist/$id/tracks', {'limit': '100'}),
      ),
    ]);
    final meta = initial[0];
    final tracks = <Track>[];
    Uri? next = Uri.https('api.deezer.com', '/playlist/$id/tracks', {
      'limit': '100',
    });
    Map<String, dynamic>? firstPage = initial[1];
    while (next != null) {
      if (next.host != 'api.deezer.com') {
        throw const ImportFailure('El servicio devolvió una página no válida.');
      }
      final page = firstPage ?? await _get(next.replace(scheme: 'https'));
      firstPage = null;
      for (final t in page['data'] as List? ?? []) {
        tracks.add(
          Track(
            id: 'deezer:${t['id']}',
            title: t['title'] as String? ?? 'Sin título',
            artist: t['artist']?['name'] as String? ?? 'Artista desconocido',
            durationSeconds: (t['duration'] as num?)?.toInt() ?? 0,
            coverUrl: t['album']?['cover_big'] as String?,
            sourceUrl:
                t['link'] as String? ??
                'https://www.deezer.com/track/${t['id']}',
          ),
        );
      }
      next = page['next'] == null ? null : Uri.parse(page['next'] as String);
      _checkLimit(tracks.length, next != null);
    }
    return MusicPlaylist(
      id: 'deezer:$id',
      title: meta['title'] as String? ?? 'Mi playlist',
      source: MusicSource.deezer,
      cover: meta['picture_big'] as String? ?? 'assets/images/forest.jpg',
      description: 'Lista de Deezer · Audio buscado en YouTube',
      sourceUrl: url,
      tracks: tracks,
    );
  }

  Future<MusicPlaylist> _youtubePublic(Uri uri) async {
    final playlistId = uri.queryParameters['list'];
    final videoId = uri.host == 'youtu.be'
        ? uri.pathSegments.firstOrNull
        : uri.queryParameters['v'];
    if (playlistId == null && videoId == null) {
      throw const ImportFailure(
        'Copia el enlace desde Compartir en YouTube o YouTube Music.',
      );
    }
    final id = playlistId ?? videoId!;
    if (!RegExp(r'^[\w-]+$').hasMatch(id)) {
      throw const ImportFailure('El enlace de YouTube no es válido.');
    }
    final url = playlistId != null
        ? 'https://www.youtube.com/playlist?list=$id'
        : 'https://www.youtube.com/watch?v=$id';
    try {
      Map<String, dynamic>? quick;
      if (playlistId != null) {
        try {
          quick = await YoutubeCatalog(_client).inspect(id);
        } on CatalogLimit {
          _checkLimit(maxTracks + 1, false);
        } catch (_) {
          // A public page change can fall back to the bundled flat extractor.
        }
      }
      final data = quick ?? await _engine.inspect(url);
      final entries = data['entries'] as List? ?? [data];
      _checkLimit(entries.length, false);
      final tracks = <Track>[];
      var unavailable = 0;
      for (final entry in entries) {
        if (entry == null ||
            const {
              'Deleted video',
              'Private video',
              '[Deleted video]',
              '[Private video]',
            }.contains(entry['title'])) {
          unavailable++;
          continue;
        }
        final video = entry['id'] as String?;
        if (video == null || !RegExp(r'^[\w-]{11}$').hasMatch(video)) {
          unavailable++;
          continue;
        }
        tracks.add(
          Track(
            id: 'youtube:$video:${tracks.length}',
            title: entry['title'] as String? ?? 'Sin título',
            artist:
                (entry['artist'] ??
                        entry['channel'] ??
                        entry['uploader'] ??
                        'YouTube')
                    as String,
            durationSeconds: (entry['duration'] as num?)?.round() ?? 0,
            coverUrl: 'https://i.ytimg.com/vi/$video/hqdefault.jpg',
            sourceUrl: 'https://www.youtube.com/watch?v=$video',
          ),
        );
      }
      if (tracks.isEmpty) {
        throw const ImportFailure(
          'No hay canciones públicas disponibles en este enlace.',
        );
      }
      return MusicPlaylist(
        id: 'youtube:$id',
        title: data['title'] as String? ?? 'Mi playlist',
        source: MusicSource.youtube,
        sourceUrl: url,
        tracks: tracks,
        cover: _image(data['thumbnails']),
        description: unavailable == 0
            ? 'Audio desde YouTube'
            : 'Audio desde YouTube · $unavailable canciones privadas o eliminadas no disponibles',
      );
    } on PlatformException catch (e) {
      throw ImportFailure(
        e.message ?? 'No se pudo abrir la playlist. Revisa tu conexión.',
      );
    } on StateError catch (e) {
      throw ImportFailure(e.message.toString());
    }
  }

  void _checkLimit(int count, bool hasNext) {
    if (count > maxTracks || (count >= maxTracks && hasNext)) {
      throw const ImportFailure(
        'Esta versión admite hasta 500 canciones por playlist. Divide la playlist e inténtalo de nuevo.',
      );
    }
  }

  String _image(dynamic images) => images is List && images.isNotEmpty
      ? images.first['url'] as String
      : 'assets/images/coast.jpg';

  String? _trackImage(dynamic images) => images is List && images.isNotEmpty
      ? images.first['url'] as String?
      : null;

  MusicPlaylist importText(String text, String filename, {Uri? baseUri}) {
    if (utf8.encode(text).length > 5 * 1024 * 1024) {
      throw const ImportFailure('El archivo supera los 5 MB.');
    }
    final trimmed = text.trim().replaceFirst('\ufeff', '');
    final importId = 'file:${DateTime.now().microsecondsSinceEpoch}';
    final tracks = <Track>[];
    var title = filename.replaceFirst(RegExp(r'\.[^.]+$'), '');
    String? resolve(String? value) {
      if (value == null || value.trim().isEmpty) return null;
      final candidate =
          baseUri?.resolve(value.trim()).toString() ?? value.trim();
      return parseLink(candidate).toString();
    }

    try {
      if (trimmed.startsWith('{')) {
        final json = jsonDecode(trimmed) as Map<String, dynamic>;
        title = json['title'] as String? ?? title;
        for (final t in json['tracks'] as List) {
          tracks.add(
            Track(
              id: '$importId:${tracks.length}',
              title: t['title'] as String? ?? 'Sin título',
              artist: t['artist'] as String? ?? 'Artista desconocido',
              durationSeconds: (t['durationSeconds'] as num?)?.toInt() ?? 0,
              audioUrl: resolve(t['audioUrl'] as String?),
              sourceUrl: resolve(t['sourceUrl'] as String?),
              coverUrl: resolve(t['coverUrl'] as String?),
            ),
          );
        }
      } else {
        String? label;
        var duration = 0;
        for (final raw in const LineSplitter().convert(trimmed)) {
          final line = raw.trim();
          if (line.startsWith('#EXT-X-')) {
            throw const ImportFailure(
              'Este archivo es un stream HLS, no una playlist de archivos de audio.',
            );
          }
          if (line.startsWith('#PLAYLIST:')) title = line.substring(10).trim();
          if (line.startsWith('#EXTINF:')) {
            final comma = line.indexOf(',');
            if (comma > 0) {
              label = line.substring(comma + 1);
              duration = int.tryParse(line.substring(8, comma)) ?? 0;
            }
          } else if (line.isNotEmpty && !line.startsWith('#')) {
            final audio = resolve(line)!;
            final parts = label?.split(' - ') ?? [];
            tracks.add(
              Track(
                id: '$importId:${tracks.length}',
                title: parts.length > 1
                    ? parts.skip(1).join(' - ')
                    : label ?? Uri.parse(audio).pathSegments.last,
                artist: parts.length > 1 ? parts.first : 'Audio importado',
                durationSeconds: duration < 0 ? 0 : duration,
                audioUrl: audio,
              ),
            );
            label = null;
            duration = 0;
          }
        }
      }
    } on ImportFailure {
      rethrow;
    } catch (_) {
      throw const ImportFailure(
        'El archivo no tiene un formato válido. Usa JSON con «title» y «tracks», o una playlist M3U con enlaces HTTPS.',
      );
    }
    if (tracks.isEmpty) {
      throw const ImportFailure('La playlist no contiene canciones.');
    }
    _checkLimit(tracks.length, false);
    return MusicPlaylist(
      id: importId,
      title: title.isEmpty ? 'Mi playlist' : title,
      source: MusicSource.files,
      tracks: tracks,
      description: 'Importada desde un archivo',
    );
  }

  void dispose() => _client.close();
}
