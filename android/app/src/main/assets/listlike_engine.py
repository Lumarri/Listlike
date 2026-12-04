"""One warm extractor process with bounded download and WAV lanes.

The Android host publishes each file and acknowledges it before it is deleted.
Only JSON events go to stdout; extractor diagnostics go to stderr.
"""
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import queue
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
import unicodedata
import wave

_output_lock = threading.Lock()
_conversion = threading.Semaphore(1)
_wav_conversion = threading.Semaphore(2 if (os.cpu_count() or 1) >= 4 else 1)
_match_locks = {}


def emit(event, **data):
    with _output_lock:
        print(json.dumps(dict(event=event, **data), ensure_ascii=False), flush=True)


class Logger:
    def debug(self, message):
        pass

    def warning(self, message):
        pass

    def error(self, message):
        print(str(message)[-2000:], file=sys.stderr, flush=True)


def words(value):
    text = ''.join(c for c in unicodedata.normalize('NFD', value.lower()) if not unicodedata.combining(c))
    return {w for w in re.sub(r'[^\w\s]', ' ', text).split() if len(w) > 1 and w not in {'the', 'feat', 'ft', 'official', 'audio', 'video'}}


def match_url(ydl, track, cache):
    # Cache by the metadata used to match, not the playlist's local track ID.
    identity = [track['artist'].strip().casefold(), track['title'].strip().casefold(), track.get('durationSeconds') or 0]
    key = hashlib.sha256(json.dumps(identity, ensure_ascii=False).encode()).hexdigest()
    # Both download lanes may encounter the same song at once.
    with _match_locks.setdefault(key, threading.Lock()):
        return _match_cached(ydl, track, cache, key)


def _match_cached(ydl, track, cache, key):
    cached = cache / (key + '.json')
    try:
        data = json.loads(cached.read_text())
        if time.time() - data['time'] < 7 * 86400:
            return data['url']
    except (OSError, ValueError, KeyError):
        pass
    result = ydl.extract_info(f"ytsearch5:{track['artist']} {track['title']} audio", download=False, process=False)
    title, artist = words(track['title']), words(track['artist'])
    expected = track.get('durationSeconds', 0)
    best, score = None, -1
    for candidate in result.get('entries', []):
        if not candidate:
            continue
        title_score = len(title & words(candidate.get('title', ''))) / max(len(title), 1)
        by = ' '.join(str(candidate.get(k) or '') for k in ('channel', 'uploader', 'title'))
        artist_score = len(artist & words(by)) / max(len(artist), 1)
        duration = candidate.get('duration') or 0
        close = not expected or (duration and abs(duration - expected) <= max(20, expected * .15))
        rank = title_score * .7 + artist_score * .3
        if title_score >= .7 and artist_score >= .5 and close and rank > score:
            best, score = candidate, rank
    if not best or not re.fullmatch(r'[\w-]{11}', best.get('id', '')):
        raise ValueError('No se encontró una coincidencia suficientemente cercana en YouTube.')
    url = 'https://www.youtube.com/watch?v=' + best['id']
    temp = cached.with_suffix('.tmp')
    temp.write_text(json.dumps({'url': url, 'time': time.time()}))
    temp.replace(cached)
    return url


def compatible_wav(source):
    """Only bypass conversion for a complete PCM WAV matching our output."""
    if source.suffix.lower() != '.wav':
        return False
    try:
        with wave.open(str(source), 'rb') as audio:
            frames = audio.getnframes()
            if not (audio.getcomptype() == 'NONE' and audio.getsampwidth() == 2
                    and audio.getframerate() == 44100 and audio.getnchannels() == 2
                    and frames > 0):
                return False
            audio.setpos(frames - 1)
            return len(audio.readframes(1)) == 4
    except (OSError, EOFError, wave.Error):
        return False


def convert_audio(source, target, track, ffmpeg):
    args = [ffmpeg, '-nostdin', '-y', '-v', 'error', '-i', str(source), '-vn']
    if target.suffix == '.mp3':
        args += ['-c:a', 'libmp3lame', '-b:a', '320k', '-ar', '44100']
    elif target.suffix == '.wav':
        args += ['-c:a', 'pcm_s16le', '-ar', '44100', '-ac', '2']
    elif source.suffix.lower() in ('.m4a', '.aac'):
        args += ['-c:a', 'copy']
    else:
        args += ['-c:a', 'aac', '-b:a', '256k']
    args += ['-metadata', 'title=' + track['title'], '-metadata', 'artist=' + track['artist'], str(target)]
    result = subprocess.run(args, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=900)
    if result.returncode:
        raise RuntimeError(result.stderr.decode(errors='replace')[-1500:])
    if not target.is_file() or not target.stat().st_size:
        raise RuntimeError('El conversor no devolvió audio.')


def run(config):
    from yt_dlp import YoutubeDL
    work = Path(config['work'])
    cache = Path(config['cache'])
    matches = cache / 'matches'
    matches.mkdir(parents=True, exist_ok=True)
    tracks = config['tracks']
    tasks = queue.Queue()
    for index, track in enumerate(tracks):
        tasks.put((index, track))
    cancel = work / 'cancel'
    finished = threading.Event()

    # Children (QuickJS and FFmpeg) inherit this private process group.
    isolated = False
    if os.name != 'nt':
        try:
            os.setsid()
            isolated = True
        except OSError:
            pass
    # The Android host must not signal the process group before setsid().
    emit('ready', isolated=isolated, pid=os.getpid())

    def watch_cancel():
        while not finished.wait(.1):
            if cancel.exists():
                if isolated:
                    os.killpg(os.getpgrp(), signal.SIGTERM)
                os._exit(130)

    threading.Thread(target=watch_cancel, daemon=True).start()

    def lane(number):
        lane_dir = work / f'lane-{number}'
        lane_dir.mkdir(exist_ok=True)
        state = {'index': -1, 'last': 0}

        def progress(data):
            now = time.monotonic()
            if now - state['last'] < .25 and data['status'] != 'finished':
                return
            state['last'] = now
            total = data.get('total_bytes') or data.get('total_bytes_estimate') or 0
            fraction = min(data.get('downloaded_bytes', 0) / total, 1) if total else 0
            emit('progress', index=state['index'], fraction=.8 if data['status'] == 'finished' else fraction * .8,
                 phase='Descargando', speed=data.get('speed'), eta=data.get('eta'))

        options = {
            'format': 'bestaudio[ext=m4a]/bestaudio/best' if config['format'] == 'm4a' else 'bestaudio/best',
            'outtmpl': str(lane_dir / 'source.%(ext)s'),
            'cachedir': str(cache / 'extractor'),
            'noplaylist': True, 'overwrites': True, 'quiet': True, 'no_warnings': True,
            'socket_timeout': 15, 'retries': 1, 'extractor_retries': 1,
            'concurrent_fragment_downloads': 2, 'max_filesize': 100 * 1024 * 1024,
            'ffmpeg_location': config['ffmpeg'],
            'progress_hooks': [progress], 'logger': Logger(),
            'remote_components': ['ejs:github'],
        }
        if config.get('quickjs'):
            options['js_runtimes'] = {'quickjs': {'path': config['quickjs']}}
        with YoutubeDL(options) as ydl:
            while not cancel.exists():
                try:
                    index, track = tasks.get_nowait()
                except queue.Empty:
                    return
                state.update(index=index, last=0)
                started = time.monotonic()
                try:
                    emit('progress', index=index, fraction=0, phase='Preparando')
                    if track.get('localPath'):
                        source, info = Path(track['localPath']), {}
                    else:
                        url = track.get('audioUrl') or track.get('sourceUrl', '')
                        if 'open.spotify.com/' in url or 'deezer.com/' in url:
                            emit('progress', index=index, fraction=0, phase='Buscando coincidencia')
                            url = match_url(ydl, track, matches)
                        info = ydl.extract_info(url, download=True)
                        if not info:
                            raise ValueError('No hay audio público disponible.')
                        downloads = info.get('requested_downloads') or []
                        source = Path(downloads[0]['filepath'] if downloads and downloads[0].get('filepath') else ydl.prepare_filename(info))
                        if not source.is_file() or not source.stat().st_size:
                            raise ValueError('No se pudo descargar el archivo de audio completo.')
                    downloaded = time.monotonic()
                    emit('progress', index=index, fraction=.8, phase='Esperando conversión')
                    if ((config['format'] == 'm4a' and source.suffix.lower() == '.m4a')
                            or (config['format'] == 'wav' and compatible_wav(source))):
                        # The source is already in the chosen format; publish it
                        # directly without launching FFmpeg or copying it twice.
                        target = source
                        emit('progress', index=index, fraction=.95, phase='Guardando')
                    else:
                        target = lane_dir / ('output.' + config['format'])
                        with (_wav_conversion if config['format'] == 'wav' else _conversion):
                            emit('progress', index=index, fraction=.85, phase='Convirtiendo a ' + config['format'].upper())
                            convert_audio(source, target, track, config['ffmpeg'])
                            emit('progress', index=index, fraction=.95, phase='Guardando')
                    emit('file', index=index, path=str(target), audioTitle=info.get('title', track['title']),
                         audioUrl=info.get('webpage_url', track.get('sourceUrl', '')),
                         prepareSeconds=round(downloaded - started, 3), seconds=round(time.monotonic() - started, 3))
                    ack = work / f'ack-{index}.json'
                    deadline = time.monotonic() + 120
                    while not ack.exists():
                        if cancel.exists() or time.monotonic() > deadline:
                            raise TimeoutError('No se pudo confirmar el guardado del archivo.')
                        time.sleep(.025)
                    saved = json.loads(ack.read_text())
                    if not saved.get('ok'):
                        raise OSError(saved.get('error', 'No se pudo guardar la canción.'))
                except Exception as error:
                    emit('error', index=index, message=str(error)[-1000:])
                finally:
                    for path in lane_dir.iterdir():
                        if path.is_file():
                            path.unlink(missing_ok=True)
                    tasks.task_done()
    try:
        workers = max(1, min(3, config.get('workers', 2), len(tracks)))
        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            futures = [pool.submit(lane, i) for i in range(workers)]
            for future in futures:
                future.result()
        emit('done')
    finally:
        finished.set()


if __name__ == '__main__':
    config = json.loads(Path(sys.argv[1]).read_text())
    if config.get('ytDlp'):
        sys.path.insert(0, config['ytDlp'])
    try:
        run(config)
    except Exception as error:
        emit('fatal', message=str(error)[-1500:])
        sys.exit(1)
