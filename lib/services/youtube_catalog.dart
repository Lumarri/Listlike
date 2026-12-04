import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

Map<String, dynamic> _parseInitialPage(Uint8List bytes) {
  final html = utf8.decode(bytes);
  final data = YoutubeCatalog.objectAfter(html, 'ytInitialData');
  if (data == null) throw const FormatException('Unknown playlist page');
  final hasClassicList = YoutubeCatalog._find(
    data,
    'playlistVideoListRenderer',
  ).isNotEmpty;
  return {
    'data': data,
    'config': hasClassicList
        ? YoutubeCatalog.objectAfter(html, 'ytcfg.set(') ?? <String, dynamic>{}
        : <String, dynamic>{},
  };
}

/// Reads public playlist metadata without starting Python, QuickJS or FFmpeg.
class YoutubeCatalog {
  YoutubeCatalog(this.client);
  final http.Client client;
  static const headers = {
    'User-Agent': 'Mozilla/5.0',
    'Accept-Language': 'es,en;q=0.8',
  };

  Future<Map<String, dynamic>> inspect(String id) async {
    final response = await client
        .get(
          Uri.https('www.youtube.com', '/playlist', {'list': id, 'hl': 'es'}),
          headers: headers,
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 10 * 1024 * 1024) {
      throw const FormatException('Public page unavailable');
    }
    final pageData = await compute(_parseInitialPage, response.bodyBytes);
    final data = pageData['data'] as Map<String, dynamic>;
    final config = pageData['config'] as Map<String, dynamic>;
    final lists = _find(data, 'playlistVideoListRenderer');
    // YouTube currently serves either the classic list renderer or video
    // lockups. For lockups, verify the visible count before accepting the page.
    if (lists.isEmpty) {
      final sections = _find(data, 'itemSectionRenderer');
      final section = sections
          .where((s) => _find(s['contents'], 'lockupViewModel').isNotEmpty)
          .firstOrNull;
      final sidebars = _find(data, 'playlistSidebarPrimaryInfoRenderer');
      if (section == null || sidebars.isEmpty) {
        throw const FormatException('No public playlist');
      }
      final stats = sidebars.first['stats'] as List? ?? [];
      final label = stats.isEmpty ? '' : _text(stats.first);
      final rawCount = RegExp(r'^[\d\s.,]+')
          .firstMatch(label)
          ?.group(0)
          ?.replaceAll(RegExp(r'\D'), '');
      final expected = int.tryParse(rawCount ?? '');
      if (expected == null) {
        throw const FormatException('Unknown playlist length');
      }
      if (expected > 500) throw const CatalogLimit();
      final lockups = _find(section['contents'], 'lockupViewModel');
      if (lockups.length != expected) {
        throw const FormatException('Incomplete playlist');
      }
      final entries = <Map<String, dynamic>>[];
      for (final lockup in lockups) {
        final metadata = lockup['metadata']?['lockupMetadataViewModel'];
        final rows =
            metadata?['metadata']?['contentMetadataViewModel']?['metadataRows']
                as List? ??
            [];
        final parts = rows.isEmpty
            ? []
            : rows.first['metadataParts'] as List? ?? [];
        final badges = _find(lockup['contentImage'], 'thumbnailBadgeViewModel');
        final duration = badges.isEmpty
            ? ''
            : badges.first['text'] as String? ?? '';
        var seconds = 0;
        for (final part in duration.split(':')) {
          seconds = seconds * 60 + (int.tryParse(part) ?? 0);
        }
        entries.add({
          'id': lockup['contentId'],
          'title': metadata?['title']?['content'] ?? 'Sin título',
          'channel': parts.isEmpty
              ? 'YouTube'
              : parts.first['text']?['content'] ?? 'YouTube',
          'duration': seconds,
        });
      }
      final metadata = _find(data, 'playlistMetadataRenderer');
      final thumbnails = _find(sidebars.first, 'thumbnail');
      return {
        'title': metadata.isEmpty ? 'Mi playlist' : metadata.first['title'],
        'entries': entries,
        'thumbnails': thumbnails.isEmpty
            ? []
            : thumbnails.first['thumbnails'] ?? [],
      };
    }
    final entries = <Map<String, dynamic>>[];
    String? continuation;
    void addPage(dynamic content) {
      for (final video in _find(content, 'playlistVideoRenderer')) {
        final duration = _text(video['lengthText']);
        final parts = duration.split(':').map(int.tryParse).toList();
        var seconds = 0;
        for (final part in parts) {
          seconds = seconds * 60 + (part ?? 0);
        }
        entries.add({
          'id': video['videoId'],
          'title': video['isPlayable'] == false
              ? '[Private video]'
              : _text(video['title']),
          'channel': _text(video['shortBylineText']),
          'duration': seconds,
        });
      }
      final next = _find(content, 'continuationCommand');
      continuation = next.isEmpty ? null : next.last['token'] as String?;
      if (entries.length > 500 ||
          (entries.length >= 500 && continuation != null)) {
        throw const CatalogLimit();
      }
    }

    addPage(lists.first['contents']);
    final seen = <String>{};
    while (continuation != null) {
      if (!seen.add(continuation!)) {
        throw const FormatException('Repeated page');
      }
      final context = config['INNERTUBE_CONTEXT'];
      if (context is! Map) throw const FormatException('Missing page context');
      final page = await client
          .post(
            Uri.https('www.youtube.com', '/youtubei/v1/browse', {
              'prettyPrint': 'false',
            }),
            headers: {
              ...headers,
              'Content-Type': 'application/json',
              'Origin': 'https://www.youtube.com',
            },
            body: jsonEncode({
              'context': context,
              'continuation': continuation,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (page.statusCode != 200 || page.bodyBytes.length > 10 * 1024 * 1024) {
        throw const FormatException('Continuation unavailable');
      }
      final json = jsonDecode(utf8.decode(page.bodyBytes));
      final pages = _find(json, 'appendContinuationItemsAction');
      if (pages.isEmpty) throw const FormatException('Incomplete playlist');
      addPage(pages.first['continuationItems']);
    }
    if (entries.isEmpty) throw const FormatException('Empty playlist');
    final metadata = _find(data, 'playlistMetadataRenderer');
    final title = metadata.isEmpty ? 'Mi playlist' : metadata.first['title'];
    final thumbs = _find(lists.first, 'thumbnail');
    return {
      'title': title,
      'entries': entries,
      'thumbnails': thumbs.isEmpty ? [] : thumbs.first['thumbnails'] ?? [],
    };
  }

  static String _text(dynamic value) {
    if (value is! Map) return '';
    return value['simpleText'] as String? ??
        (value['runs'] as List? ?? []).map((r) => r['text'] ?? '').join();
  }

  static List<Map<String, dynamic>> _find(dynamic value, String key) {
    final result = <Map<String, dynamic>>[];
    void visit(dynamic current) {
      if (current is Map) {
        if (current[key] is Map) {
          result.add(Map<String, dynamic>.from(current[key] as Map));
        }
        for (final child in current.values) {
          visit(child);
        }
      } else if (current is List) {
        for (final child in current) {
          visit(child);
        }
      }
    }

    visit(value);
    return result;
  }

  /// Balanced JSON scanning also handles braces/semicolons inside song titles.
  static Map<String, dynamic>? objectAfter(String html, String marker) {
    var search = 0;
    while (true) {
      final markerIndex = html.indexOf(marker, search);
      if (markerIndex < 0) return null;
      search = markerIndex + marker.length;
      final offset = html.indexOf('{', search);
      if (offset < 0) return null;
      final first = html.substring(offset + 1).trimLeft();
      if (!first.startsWith('"') && !first.startsWith('}')) continue;
      var depth = 0;
      var quoted = false, escaped = false;
      for (var i = offset; i < html.length; i++) {
        final c = html[i];
        if (quoted) {
          if (escaped) {
            escaped = false;
          } else if (c == r'\') {
            escaped = true;
          } else if (c == '"') {
            quoted = false;
          }
        } else if (c == '"') {
          quoted = true;
        } else if (c == '{') {
          depth++;
        } else if (c == '}' && --depth == 0) {
          try {
            return Map<String, dynamic>.from(
              jsonDecode(html.substring(offset, i + 1)) as Map,
            );
          } on FormatException {
            break;
          }
        }
      }
    }
  }
}

class CatalogLimit implements Exception {
  const CatalogLimit();
}
