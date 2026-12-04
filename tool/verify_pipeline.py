"""Exercise the shipped Python download engine, conversions, overlap and cancellation.

Requires yt-dlp (or build/verification/python), FFmpeg and ffprobe.
All inputs are original Listlike audio served by a throttled localhost fixture.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import json
import os
import shutil
import subprocess
import sys
from threading import Lock, Thread
import time

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / 'build/verification/pipeline'
ENGINE = ROOT / 'android/app/src/main/assets/listlike_engine.py'
VENDOR = ROOT / 'build/verification/python'
BASE.mkdir(parents=True, exist_ok=True)
fixture = BASE / 'source.m4a'
subprocess.run(['ffmpeg', '-y', '-v', 'error', '-i', str(ROOT / 'assets/audio/session_0_0.wav'),
                '-ar', '44100', '-ac', '2', '-c:a', 'aac', '-b:a', '128k', str(fixture)], check=True)
audio = fixture.read_bytes()
wav_fixture = BASE / 'source.wav'
subprocess.run(['ffmpeg', '-y', '-v', 'error', '-i', str(ROOT / 'assets/audio/session_0_0.wav'),
                '-ar', '44100', '-ac', '2', '-c:a', 'pcm_s16le', str(wav_fixture)], check=True)
wav_audio = wav_fixture.read_bytes()
state = {'active': 0, 'peak': 0}
lock = Lock()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if 'missing' in self.path:
            self.send_error(404)
            return
        content = wav_audio if self.path.endswith('.wav') else audio
        self.send_response(200)
        self.send_header('Content-Type', 'audio/wav' if self.path.endswith('.wav') else 'audio/mp4')
        self.send_header('Content-Length', str(len(content)))
        self.end_headers()
        with lock:
            state['active'] += 1
            state['peak'] = max(state['peak'], state['active'])
        try:
            for offset in range(0, len(content), 8192):
                self.wfile.write(content[offset:offset + 8192])
                self.wfile.flush()
                time.sleep(.035)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            pass
        finally:
            with lock:
                state['active'] -= 1


server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
Thread(target=server.serve_forever, daemon=True).start()


def run(name, format, workers=2, cancel=False, partial=False, direct_wav=False):
    work = BASE / f'{name}-{time.time_ns()}'
    work.mkdir()
    saved = work / 'saved'
    saved.mkdir()
    count = 4
    tracks = [{'title': f'Original {i}', 'artist': 'Listlike Sessions', 'durationSeconds': 16,
               'audioUrl': f'http://127.0.0.1:{server.server_port}/{"missing" if partial and i == 2 else str(i)}.{"wav" if direct_wav else "m4a"}'} for i in range(count)]
    config = {'work': str(work), 'cache': str(BASE / 'cache'), 'tracks': tracks, 'format': format,
              'workers': workers, 'ffmpeg': shutil.which('ffmpeg')}
    bundled = ROOT / 'build/verification/yt-dlp-bundled.zip'
    if bundled.exists():
        config['ytDlp'] = str(bundled)
    request = work / 'request.json'
    request.write_text(json.dumps(config), encoding='utf-8')
    env = os.environ.copy()
    env['PYTHONPATH'] = str(VENDOR)
    env['PYTHONIOENCODING'] = 'utf-8'
    events, paths = [], []
    active_tracks, converters = set(), set()
    peak_tracks, peak_converters = 0, 0
    started = time.monotonic()
    process = subprocess.Popen([sys.executable, '-u', str(ENGINE), str(request)], env=env,
                               stdout=subprocess.PIPE, stderr=(work / 'stderr.log').open('w'),
                               text=True, encoding='utf-8')
    first_saved = None
    for line in process.stdout:
        event = json.loads(line)
        events.append(event)
        if event['event'] == 'progress':
            if event['phase'] == 'Preparando':
                active_tracks.add(event['index'])
                peak_tracks = max(peak_tracks, len(active_tracks))
            if event['phase'].startswith('Convirtiendo'):
                converters.add(event['index'])
                peak_converters = max(peak_converters, len(converters))
            if event['phase'] == 'Guardando':
                converters.discard(event['index'])
        if event['event'] in ('file', 'error'):
            active_tracks.discard(event['index'])
        if event['event'] == 'file':
            if cancel and paths:
                continue
            target = saved / f'{event["index"]:03}.{format}'
            shutil.copy2(event['path'], target)
            paths.append(target)
            if first_saved is None:
                first_saved = time.monotonic() - started
            ack = work / f'ack-{event["index"]}.json'
            temp = ack.with_suffix('.tmp')
            temp.write_text('{"ok":true}')
            temp.replace(ack)
            if cancel:
                (work / 'cancel').touch()
    code = process.wait(timeout=20)
    elapsed = time.monotonic() - started
    assert code == 0 or cancel, (code, (work / 'stderr.log').read_text(), events)
    assert len(paths) == (1 if cancel else count - (1 if partial else 0)), events
    assert not list(saved.glob('*.zip'))
    for path in paths:
        probe = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'a:0',
            '-show_entries', 'stream=codec_name,sample_rate,channels,bit_rate', '-of', 'json', str(path)]))['streams'][0]
        if format == 'mp3':
            assert probe['codec_name'] == 'mp3' and probe['bit_rate'] == '320000', probe
        elif format == 'wav':
            assert probe['codec_name'] == 'pcm_s16le' and probe['sample_rate'] == '44100' and probe['channels'] == 2, probe
            if direct_wav:
                assert path.read_bytes() == wav_audio
        else:
            assert probe['codec_name'] == 'aac', probe
        subprocess.run(['ffmpeg', '-v', 'error', '-i', str(path), '-f', 'null', '-'], check=True)
    if partial:
        assert any(e['event'] == 'error' and e['index'] == 2 for e in events)
    assert first_saved < elapsed, (first_saved, elapsed)
    max_converters = 0 if format == 'm4a' or direct_wav else (min(workers, 2) if format == 'wav' else 1)
    assert peak_tracks <= workers and peak_converters <= max_converters, events
    assert max_converters == 0 or peak_converters > 0, events
    return {'name': name, 'seconds': round(elapsed, 3), 'firstSavedSeconds': round(first_saved, 3),
            'peakTracks': peak_tracks, 'peakConversions': peak_converters, 'files': len(paths), 'codec': probe}


try:
    sequential = run('sequential', 'wav', workers=1)
    state['peak'] = 0
    parallel = run('parallel', 'wav')
    assert parallel['peakTracks'] == 2, parallel
    assert parallel['seconds'] < sequential['seconds'], (sequential, parallel)
    three = run('three-lanes', 'wav', workers=3)
    assert three['peakTracks'] == 3, three
    results = [sequential, parallel, three, run('mp3', 'mp3'), run('m4a-partial', 'm4a', partial=True), run('cancel', 'wav', cancel=True), run('wav-direct', 'wav', direct_wav=True)]
    report = {'downloadsPeak': parallel['peakTracks'], 'results': results,
              'controlledSpeedup': round(sequential['seconds'] / parallel['seconds'], 2)}
    (BASE / 'result.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(json.dumps(report, indent=2))
finally:
    server.shutdown()
    server.server_close()
