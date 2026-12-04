"""Fetch bundled photos/fonts and create original, freely usable demo audio."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import math
import struct
import urllib.request
import wave

ROOT = Path(__file__).resolve().parents[1]
PHOTOS = {
    'coast': 'photo-1500375592092-40eb2168fd21',
    'forest': 'photo-1441974231531-c6227db76b6e',
    'road': 'photo-1500530855697-b586d89ba3ee',
    'sunset': 'photo-1470252649378-9c29740c9fa8',
}

def fetch(pair):
    name, photo = pair
    path = ROOT / f'assets/images/{name}.jpg'
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        urllib.request.urlretrieve(f'https://images.unsplash.com/{photo}?auto=format&fit=crop&w=1000&q=85', path)
    print(f'Photo: {name} ({path.stat().st_size} bytes)')

with ThreadPoolExecutor(max_workers=4) as pool:
    list(pool.map(fetch, PHOTOS.items()))
font = ROOT / 'assets/fonts/DMSans.ttf'
font.parent.mkdir(parents=True, exist_ok=True)
urllib.request.urlretrieve('https://raw.githubusercontent.com/google/fonts/main/ofl/dmsans/DMSans%5Bopsz,wght%5D.ttf', font)
urllib.request.urlretrieve('https://raw.githubusercontent.com/google/fonts/main/ofl/dmsans/OFL.txt', font.parent / 'OFL.txt')

audio = ROOT / 'assets/audio'
audio.mkdir(parents=True, exist_ok=True)
rate = 22050
for collection in range(4):
    for track in range(3):
        samples = bytearray()
        root = [48, 50, 55, 53][collection] + track * 2
        notes = [0, 7, 12, 16, 19, 16, 12, 7]
        for n in range(rate * 16):
            t = n / rate
            step = int(t / 0.5)
            local = t % 0.5
            midi = root + notes[step % len(notes)]
            freq = 440 * 2 ** ((midi - 69) / 12)
            pluck = math.sin(2 * math.pi * freq * local) * math.exp(-local * 6)
            bass = math.sin(2 * math.pi * 440 * 2 ** ((root - 12 - 69) / 12) * t)
            pad = sum(math.sin(2 * math.pi * 440 * 2 ** ((root + k - 69) / 12) * t) for k in [0, 7, 12]) / 3
            fade = min(t / 1.2, 1, (16 - t) / 2)
            value = (0.30 * pluck + 0.13 * bass + 0.12 * pad) * max(fade, 0)
            samples.extend(struct.pack('<h', int(value * 25000)))
        with wave.open(str(audio / f'session_{collection}_{track}.wav'), 'wb') as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(rate)
            out.writeframes(samples)
print('12 original demo tracks generated.')
