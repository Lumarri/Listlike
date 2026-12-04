enum MusicSource {
  spotify('Spotify'),
  youtube('YouTube Music'),
  deezer('Deezer'),
  files('Archivos');

  const MusicSource(this.label);
  final String label;
}

class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    this.durationSeconds = 0,
    this.audioUrl,
    this.sourceUrl,
    this.coverUrl,
  });

  final String id;
  final String title;
  final String artist;
  final int durationSeconds;
  final String? audioUrl;
  final String? sourceUrl;
  final String? coverUrl;
  bool get needsExtraction => audioUrl == null && _isMusicLink(sourceUrl);
  bool get canDownload =>
      (audioUrl != null && audioUrl!.isNotEmpty) || needsExtraction;

  static bool _isMusicLink(String? url) {
    final uri = Uri.tryParse(url ?? '');
    return uri?.scheme == 'https' &&
        const {
          'open.spotify.com',
          'deezer.com',
          'www.deezer.com',
          'youtube.com',
          'www.youtube.com',
          'music.youtube.com',
          'youtu.be',
        }.contains(uri?.host);
  }

  Track withAudio(String url) => Track(
    id: id,
    title: title,
    artist: artist,
    durationSeconds: durationSeconds,
    audioUrl: url,
    sourceUrl: sourceUrl,
    coverUrl: coverUrl,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'durationSeconds': durationSeconds,
    'audioUrl': audioUrl,
    'sourceUrl': sourceUrl,
    'coverUrl': coverUrl,
  };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    id: json['id'] as String,
    title: json['title'] as String,
    artist: json['artist'] as String? ?? 'Artista desconocido',
    durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
    audioUrl: json['audioUrl'] as String?,
    sourceUrl: json['sourceUrl'] as String?,
    coverUrl: json['coverUrl'] as String?,
  );
}

class MusicPlaylist {
  const MusicPlaylist({
    required this.id,
    required this.title,
    required this.source,
    required this.tracks,
    this.description = '',
    this.cover = 'assets/images/coast.jpg',
    this.favorite = false,
    this.isDemo = false,
    this.sourceUrl,
  });

  final String id;
  final String title;
  final String description;
  final MusicSource source;
  final String cover;
  final List<Track> tracks;
  final bool favorite;
  final bool isDemo;
  final String? sourceUrl;
  int get downloadableCount => tracks.where((t) => t.canDownload).length;
  int get durationSeconds =>
      tracks.fold(0, (sum, t) => sum + t.durationSeconds);

  MusicPlaylist copyWith({bool? favorite, List<Track>? tracks}) =>
      MusicPlaylist(
        id: id,
        title: title,
        description: description,
        source: source,
        cover: cover,
        tracks: tracks ?? this.tracks,
        favorite: favorite ?? this.favorite,
        isDemo: isDemo,
        sourceUrl: sourceUrl,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'source': source.name,
    'cover': cover,
    'tracks': tracks.map((t) => t.toJson()).toList(),
    'favorite': favorite,
    'isDemo': isDemo,
    'sourceUrl': sourceUrl,
  };

  factory MusicPlaylist.fromJson(Map<String, dynamic> json) => MusicPlaylist(
    id: json['id'] as String,
    title: json['title'] as String,
    description: json['description'] as String? ?? '',
    source: MusicSource.values.byName(json['source'] as String),
    cover: json['cover'] as String? ?? 'assets/images/coast.jpg',
    tracks: (json['tracks'] as List)
        .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    favorite: json['favorite'] == true,
    isDemo: json['isDemo'] == true,
    sourceUrl: json['sourceUrl'] as String?,
  );
}

List<MusicPlaylist> demoPlaylists() {
  const titles = [
    'Un domingo sin prisa',
    'Un poco de enfoque',
    'La ruta es el destino',
    'Cuando baja el sol',
  ];
  const descriptions = [
    'Ventanas abiertas. Café recién hecho. Ningún plan.',
    'Un espacio tranquilo para tus mejores ideas.',
    'Para perder la noción de los kilómetros.',
    'Baja las revoluciones y quédate un rato.',
  ];
  const covers = ['coast', 'forest', 'road', 'sunset'];
  const songs = [
    ['Luz de mañana', 'A fuego lento', 'Sin mirar el reloj'],
    ['Entre líneas', 'Un lugar tranquilo', 'Casi en silencio'],
    ['Horizonte', 'Ventanilla abierta', 'El siguiente desvío'],
    ['Última luz', 'La ciudad descansa', 'Hasta mañana'],
  ];
  return List.generate(
    4,
    (i) => MusicPlaylist(
      id: 'demo-$i',
      title: titles[i],
      source: MusicSource.files,
      description: descriptions[i],
      cover: 'assets/images/${covers[i]}.jpg',
      favorite: i == 0,
      isDemo: true,
      tracks: List.generate(
        3,
        (j) => Track(
          id: 'demo-$i-$j',
          title: songs[i][j],
          artist: 'Listlike Sessions',
          durationSeconds: 16,
          audioUrl: 'asset:audio/session_${i}_$j.wav',
        ),
      ),
    ),
  );
}

String clockTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// A single safe path segment for ZIP entries and downloaded filenames.
String safeFilename(String value) {
  final safe = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'\.+$'), '')
      .trim();
  return safe.isEmpty
      ? 'playlist'
      : safe.substring(0, safe.length > 100 ? 100 : safe.length);
}
