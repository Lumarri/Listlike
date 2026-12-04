"""Check embedded artwork in all Android output formats with the bundled Mutagen."""
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / 'build/verification/python'))
from mutagen.id3 import ID3
from mutagen.mp4 import MP4
from mutagen.wave import WAVE

spec = importlib.util.spec_from_file_location('listlike_engine', root / 'android/app/src/main/assets/listlike_engine.py')
engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)

assert engine._safe_art_url('https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg')
assert not engine._safe_art_url('https://i.ytimg.com.attacker.test/cover.jpg')
assert not engine._safe_art_url('https://i.ytimg.com@localhost/cover.jpg')
image = (root / 'assets/images/coast.jpg').read_bytes()
assert image.startswith(b'\xff\xd8\xff')

with tempfile.TemporaryDirectory() as directory:
    lyrics = '[00:01.20]Primera línea\n[00:02.34]Segunda línea'
    expected = [('Primera línea', 1200), ('Segunda línea', 2340)]
    assert engine.parse_lrc(lyrics) == expected
    for extension, codec in [('mp3', 'libmp3lame'), ('m4a', 'aac'), ('wav', 'pcm_s16le')]:
        target = Path(directory) / ('audio.' + extension)
        subprocess.run(['ffmpeg', '-y', '-v', 'error', '-i', str(root / 'assets/audio/session_0_0.wav'),
                        '-c:a', codec, str(target)], check=True)
        assert engine.embed_metadata(target, (image, 'image/jpeg'), lyrics), extension
        if extension == 'mp3':
            tags = ID3(str(target))
            assert tags.getall('APIC')[0].data == image
            assert tags.getall('SYLT')[0].text == expected
            assert 'Primera línea' in tags.getall('USLT')[0].text
        elif extension == 'm4a':
            tags = MP4(str(target))
            assert bytes(tags['covr'][0]) == image
            assert 'Primera línea' in tags['\xa9lyr'][0]
        else:
            tags = WAVE(str(target)).tags
            assert tags.getall('APIC')[0].data == image
            assert tags.getall('SYLT')[0].text == expected
            assert 'Primera línea' in tags.getall('USLT')[0].text
        probe = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'a:0',
            '-show_entries', 'stream=codec_name', '-of', 'json', str(target)]))
        assert probe['streams'], extension
        subprocess.run(['ffmpeg', '-v', 'error', '-i', str(target), '-map', '0:a:0', '-f', 'null', '-'], check=True)
    print('MP3, M4A and WAV contain artwork and lyrics and remain decodable.')
