"""Verify the Android yt-dlp MP3 options on our original low-rate sample.

Run with yt-dlp importable (or installed into build/verification/python),
plus FFmpeg and ffprobe on PATH. Uses only a local HTTP fixture.
"""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import json
import subprocess
import sys
from threading import Thread

root = Path(__file__).resolve().parents[1]
vendor = root / 'build/verification/python'
if vendor.exists():
    sys.path.insert(0, str(vendor))
from yt_dlp import YoutubeDL

output = root / 'build/verification/audio'
output.mkdir(parents=True, exist_ok=True)
server = ThreadingHTTPServer(
    ('127.0.0.1', 0),
    partial(SimpleHTTPRequestHandler, directory=str(root / 'assets/audio')),
)
Thread(target=server.serve_forever, daemon=True).start()
try:
    # Equivalent to native --audio-format mp3 --audio-quality 320K and
    # --postprocessor-args ExtractAudio+ffmpeg_o:-ar 44100 -b:a 320k.
    with YoutubeDL({
        'format': 'bestaudio/best',
        'outtmpl': str(output / 'sample.%(ext)s'),
        'overwrites': True,
        'postprocessors': [{'key': 'FFmpegExtractAudio', 'preferredcodec': 'mp3', 'preferredquality': '320'}],
        'postprocessor_args': {'extractaudio+ffmpeg_o': ['-ar', '44100', '-b:a', '320k']},
    }) as dl:
        dl.download([f'http://127.0.0.1:{server.server_port}/session_0_0.wav'])
    audio = output / 'sample.mp3'
    probe = json.loads(subprocess.check_output([
        'ffprobe', '-v', 'error', '-select_streams', 'a:0',
        '-show_entries', 'stream=codec_name,sample_rate,bit_rate', '-of', 'json', str(audio),
    ]))['streams'][0]
    assert probe['codec_name'] == 'mp3', probe
    assert probe['bit_rate'] == '320000', probe
    subprocess.run(['ffmpeg', '-v', 'error', '-i', str(audio), '-f', 'null', '-'], check=True)
    (output / 'result.json').write_text(json.dumps(probe, indent=2), encoding='utf-8')
    print('Verified:', probe)
finally:
    server.shutdown()
    server.server_close()
