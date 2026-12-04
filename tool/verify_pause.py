"""Exercise process-group pause, resume and cancellation on a POSIX host.

Run with Python 3 on Linux/WSL after preparing build/verification/yt-dlp-bundled.zip.
Uses only an original generated WAV on a throttled local HTTP server.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from queue import Queue
from threading import Thread
import io
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import wave

if os.name == 'nt':
    raise SystemExit('Run this test on Linux or WSL.')

root = Path(__file__).resolve().parents[1]
bundle = root / 'build/verification/yt-dlp-bundled.zip'
assert bundle.exists(), 'Prepare the bundled yt-dlp archive first.'
buffer = io.BytesIO()
with wave.open(buffer, 'wb') as audio:
    audio.setnchannels(2)
    audio.setsampwidth(2)
    audio.setframerate(44100)
    audio.writeframes(bytes(44100 * 4 * 4))
payload = buffer.getvalue()

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.send_response(200)
        self.send_header('Content-Type', 'audio/wav')
        self.send_header('Content-Length', str(len(payload)))
        self.end_headers()
        try:
            for offset in range(0, len(payload), 4096):
                self.wfile.write(payload[offset:offset + 4096])
                self.wfile.flush()
                time.sleep(.02)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            pass

server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
Thread(target=server.serve_forever, daemon=True).start()

def run(cancel):
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        config = {'work': str(work), 'cache': str(work / 'cache'), 'format': 'wav', 'workers': 1,
                  'ffmpeg': '/bin/false', 'ytDlp': str(bundle),
                  'tracks': [{'title': 'Original', 'artist': 'Listlike',
                              'audioUrl': f'http://127.0.0.1:{server.server_port}/test.wav'}]}
        request = work / 'request.json'
        request.write_text(json.dumps(config))
        process = subprocess.Popen([sys.executable, '-u', str(root / 'android/app/src/main/assets/listlike_engine.py'), str(request)],
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding='utf-8')
        events = Queue()
        Thread(target=lambda: [events.put(json.loads(line)) for line in process.stdout], daemon=True).start()
        try:
            ready = events.get(timeout=30)
            assert ready == {'event': 'ready', 'isolated': True, 'pid': process.pid}, ready
            while True:
                event = events.get(timeout=30)
                if event['event'] == 'progress' and event.get('phase') == 'Descargando':
                    break
                assert event['event'] not in ('error', 'fatal', 'done'), event
            os.killpg(process.pid, signal.SIGSTOP)
            time.sleep(.7)
            assert process.poll() is None
            state = Path(f'/proc/{process.pid}/status').read_text()
            assert any(line.startswith('State:') and 'T' in line for line in state.splitlines()), state
            assert not (work / 'ack-0.json').exists()
            if cancel:
                (work / 'cancel').touch()
            os.killpg(process.pid, signal.SIGCONT)
            if cancel:
                assert process.wait(timeout=10) != 0
            else:
                while True:
                    event = events.get(timeout=30)
                    assert event['event'] not in ('error', 'fatal'), event
                    if event['event'] == 'file':
                        assert Path(event['path']).read_bytes() == payload
                        (work / 'ack-0.json').write_text('{"ok":true}')
                    if event['event'] == 'done':
                        break
                assert process.wait(timeout=10) == 0
        finally:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGCONT)
                os.killpg(process.pid, signal.SIGTERM)
                process.wait(timeout=10)

try:
    run(False)
    run(True)
    print('Process-group pause/resume preserves audio; cancel after pause stops the engine.')
finally:
    server.shutdown()
    server.server_close()
