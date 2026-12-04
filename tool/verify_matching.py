"""Verify matching reuse across playlists and concurrent downloads."""
import importlib.util
from pathlib import Path
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor

root = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('listlike_engine', root / 'android/app/src/main/assets/listlike_engine.py')
engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)


class Extractor:
    def __init__(self):
        self.calls = 0
        self.lock = threading.Lock()

    def extract_info(self, query, **kwargs):
        with self.lock:
            self.calls += 1
        time.sleep(.05)
        return {'entries': [{'id': 'abcdefghijk', 'title': 'Artista Canción',
                             'channel': 'Artista', 'duration': 180}]}


with tempfile.TemporaryDirectory() as directory:
    cache = Path(directory)
    extractor = Extractor()
    tracks = [{'id': str(i), 'title': 'Canción', 'artist': 'Artista',
               'durationSeconds': 180, 'sourceUrl': f'https://example.test/{i}'} for i in range(2)]
    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(lambda track: engine.match_url(extractor, track, cache), tracks))
    assert results == ['https://www.youtube.com/watch?v=abcdefghijk'] * 2
    assert extractor.calls == 1, extractor.calls
    changed = dict(tracks[0], durationSeconds=240)
    try:
        engine.match_url(extractor, changed, cache)
    except ValueError:
        pass
    else:
        raise AssertionError('A different duration must not reuse the previous match')
    assert extractor.calls == 2
    print('Matching cache reuses equivalent songs and keeps different durations separate.')
