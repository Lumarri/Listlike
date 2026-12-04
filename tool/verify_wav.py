"""Check that only complete WAVs with the exact output format skip conversion."""
import importlib.util
from pathlib import Path
import tempfile
import wave

root = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('listlike_engine', root / 'android/app/src/main/assets/listlike_engine.py')
engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'audio.wav'
    def create(rate=44100, channels=2, width=2):
        with wave.open(str(path), 'wb') as output:
            output.setnchannels(channels)
            output.setsampwidth(width)
            output.setframerate(rate)
            output.writeframes(bytes(100 * channels * width))

    create()
    assert engine.compatible_wav(path)
    data = path.read_bytes()
    path.write_bytes(data[:-1])
    assert not engine.compatible_wav(path)
    for kwargs in ({'rate': 48000}, {'channels': 1}, {'width': 3}):
        create(**kwargs)
        assert not engine.compatible_wav(path), kwargs
    path.write_bytes(b'not a wave')
    assert not engine.compatible_wav(path)
    print('WAV pass-through accepts only complete 44.1 kHz stereo PCM16 files.')
