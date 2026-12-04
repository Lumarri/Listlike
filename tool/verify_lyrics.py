"""Exercise matching and caching without contacting a lyrics service."""
import importlib.util
import io
import json
from pathlib import Path
import tempfile
from unittest.mock import patch

root = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('listlike_engine', root / 'android/app/src/main/assets/listlike_engine.py')
engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)

track = {'title': 'Canción de prueba', 'artist': 'Artista muestra', 'durationSeconds': 120}
lyrics = '[00:01.20]Primera línea\n[00:02.34]Segunda línea'
record = {'trackName': track['title'], 'artistName': track['artist'],
          'duration': 120, 'syncedLyrics': lyrics}

def response(data):
    return io.BytesIO(json.dumps(data).encode())

with tempfile.TemporaryDirectory() as directory:
    cache = Path(directory)
    with patch.object(engine.urllib.request, 'urlopen', return_value=response(record)) as request:
        assert engine.load_synced_lyrics(track, cache) == lyrics
        assert engine.load_synced_lyrics(track, cache) == lyrics
        assert request.call_count == 1
        assert 'lrclib.net/api/get?' in request.call_args.args[0].full_url
    for field, value in [('duration', 130), ('artistName', 'Otro artista'), ('syncedLyrics', 'sin tiempos')]:
        changed = dict(record, **{field: value})
        engine._lyrics_last = 0
        with tempfile.TemporaryDirectory() as empty, patch.object(engine.urllib.request, 'urlopen', return_value=response(changed)):
            assert engine.load_synced_lyrics(track, Path(empty)) is None
    assert engine.load_synced_lyrics(dict(track, artist='YouTube'), cache) is None
print('Lyrics require matching metadata and timestamps; successful results are cached.')
