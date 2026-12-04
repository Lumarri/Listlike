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
import urllib.error
import urllib.parse
import urllib.request
import wave

_output_lock = threading.Lock()
_conversion = threading.Semaphore(1)
_wav_conversion = threading.Semaphore(2 if (os.cpu_count() or 1) >= 4 else 1)
_match_locks = {}
_art_locks = {}
_lyrics_lock = threading.Lock()
_lyrics_slots = threading.BoundedSemaphore(3)
_lyrics_last = 0.0
_lyrics_blocked_until = 0.0


def _safe_art_url(url):
    try:
        parsed = urllib.parse.urlsplit(url)
        host = (parsed.hostname or '').lower()
        return (parsed.scheme == 'https' and not parsed.username and not parsed.password
                and (host in ('i.ytimg.com', 'img.youtube.com', 'i.scdn.co')
                     or host == 'dzcdn.net' or host.endswith('.dzcdn.net')))
    except (TypeError, ValueError):
        return False


class _ArtworkRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not _safe_art_url(newurl):
            raise ValueError('Invalid artwork redirect')
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def load_artwork(track, info, cache):
    """Get a small known-provider JPEG/PNG, without delaying audio on failure."""
    candidates = [track.get('coverUrl'), info.get('thumbnail')]
    for url in dict.fromkeys(value for value in candidates if value and _safe_art_url(value)):
        key = hashlib.sha256(url.encode()).hexdigest()
        with _art_locks.setdefault(key, threading.Lock()):
            path = cache / (key + '.image')
            try:
                if path.exists() and time.time() - path.stat().st_mtime < 30 * 86400:
                    data = path.read_bytes()
                else:
                    opener = urllib.request.build_opener(_ArtworkRedirect())
                    request = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'})
                    with opener.open(request, timeout=3) as response:
                        data = response.read(2 * 1024 * 1024 + 1)
                    if len(data) > 2 * 1024 * 1024:
                        continue
                    if data.startswith(b'\xff\xd8\xff') or data.startswith(b'\x89PNG\r\n\x1a\n'):
                        cache.mkdir(parents=True, exist_ok=True)
                        path.write_bytes(data)
                if data.startswith(b'\xff\xd8\xff'):
                    return data, 'image/jpeg'
                if data.startswith(b'\x89PNG\r\n\x1a\n'):
                    return data, 'image/png'
            except (OSError, ValueError):
                continue
    return None


def parse_lrc(lyrics):
    timed = []
    for line in (lyrics or '').splitlines():
        stamps = list(re.finditer(r'\[(\d{1,3}):(\d{2}(?:[.:]\d+)?)\]', line))
        text = re.sub(r'\[\d{1,3}:\d{2}(?:[.:]\d+)?\]', '', line).strip()
        for stamp in stamps:
            seconds = float(stamp.group(2).replace(':', '.'))
            timed.append((text, int((int(stamp.group(1)) * 60 + seconds) * 1000)))
    return sorted(timed, key=lambda pair: pair[1])


def embed_metadata(path, artwork, lyrics):
    """Attach cover and lyrics without re-encoding audio."""
    timed = parse_lrc(lyrics)
    if artwork is None and not timed:
        return False
    working = path.with_name(path.stem + '.tagging' + path.suffix)
    try:
        # Keep the downloaded audio intact if tagging fails or storage runs out.
        shutil.copyfile(path, working)
        if working.suffix.lower() == '.m4a':
            from mutagen.mp4 import MP4, MP4Cover
            audio = MP4(str(working))
            if audio.tags is None:
                audio.add_tags()
            if artwork is not None:
                data, mime = artwork
                audio['covr'] = [MP4Cover(data, imageformat=MP4Cover.FORMAT_JPEG if mime == 'image/jpeg' else MP4Cover.FORMAT_PNG)]
            if timed:
                audio['\xa9lyr'] = ['\n'.join(text for text, _ in timed)]
            audio.save()
        else:
            from mutagen.id3 import APIC, ID3, ID3NoHeaderError, SYLT, USLT
            if working.suffix.lower() == '.wav':
                from mutagen.wave import WAVE
                audio = WAVE(str(working))
                if audio.tags is None:
                    audio.add_tags()
                tags = audio.tags
            else:
                try:
                    tags = ID3(str(working))
                except ID3NoHeaderError:
                    tags = ID3()
            if artwork is not None:
                data, mime = artwork
                tags.delall('APIC')
                tags.add(APIC(encoding=3, mime=mime, type=3, desc='Cover', data=data))
            if timed:
                tags.delall('SYLT')
                tags.delall('USLT')
                tags.add(SYLT(encoding=3, lang='und', format=2, type=1, desc='', text=timed))
                tags.add(USLT(encoding=3, lang='und', desc='', text='\n'.join(text for text, _ in timed)))
            if working.suffix.lower() == '.wav':
                audio.save()
            else:
                tags.save(str(working), v2_version=3)
        working.replace(path)
        return True
    except Exception as error:
        print('Metadata unavailable: ' + str(error)[-300:], file=sys.stderr, flush=True)
        return False
    finally:
        try:
            working.unlink(missing_ok=True)
        except OSError:
            pass


def embed_artwork(path, artwork):
    return embed_metadata(path, artwork, None)


def load_synced_lyrics(track, cache):
    """Fetch conservative, duration-matched LRC from LRCLIB; no key required."""
    global _lyrics_last, _lyrics_blocked_until
    title, artist = track.get('title', '').strip(), track.get('artist', '').strip()
    duration = track.get('durationSeconds') or 0
    if not title or not artist or artist.lower() in ('youtube', 'unknown') or not 1 <= duration <= 3600:
        return None
    identity = json.dumps([title.casefold(), artist.casefold(), duration], ensure_ascii=False)
    path = cache / (hashlib.sha256(identity.encode()).hexdigest() + '.lrc')
    try:
        if path.exists() and time.time() - path.stat().st_mtime < 30 * 86400:
            return path.read_text(encoding='utf-8')
    except OSError:
        pass
    params = urllib.parse.urlencode({'track_name': title, 'artist_name': artist, 'duration': duration})
    request = urllib.request.Request('https://lrclib.net/api/get?' + params,
        headers={'User-Agent': 'Listlike v1.8.0 (https://github.com/Lumarri/Listlike)'})
    try:
        with _lyrics_lock:
            now = time.monotonic()
            if now < _lyrics_blocked_until:
                return None
            delay = .35 - (now - _lyrics_last)
            if delay > 0:
                time.sleep(delay)
            try:
                with urllib.request.urlopen(request, timeout=4) as response:
                    body = response.read(512 * 1024 + 1)
                    if len(body) > 512 * 1024:
                        return None
                    record = json.loads(body)
            except urllib.error.HTTPError as error:
                if error.code == 429:
                    try:
                        delay = max(1, min(3600, int(error.headers.get('Retry-After', '60'))))
                    except ValueError:
                        delay = 60
                    _lyrics_blocked_until = time.monotonic() + delay
                return None
            finally:
                _lyrics_last = time.monotonic()
        lyrics = record.get('syncedLyrics')
        result_title, result_artist = words(record.get('trackName') or ''), words(record.get('artistName') or '')
        requested_title, requested_artist = words(title), words(artist)
        if (not isinstance(lyrics, str) or not re.search(r'\[\d{1,3}:\d{2}(?:[.:]\d+)?\]', lyrics)
                or not requested_title or not requested_artist
                or len(requested_title & result_title) / len(requested_title) < .7
                or len(requested_artist & result_artist) / len(requested_artist) < .7
                or abs(float(record.get('duration') or 0) - duration) > 2):
            return None
        cache.mkdir(parents=True, exist_ok=True)
        path.write_text(lyrics, encoding='utf-8')
        return lyrics
    except (OSError, ValueError, TypeError, json.JSONDecodeError):
        return None


def start_lyrics_lookup(track, cache):
    if not _lyrics_slots.acquire(blocking=False):
        return None
    done, result = threading.Event(), [None]
    def lookup():
        try:
            result[0] = load_synced_lyrics(track, cache)
        finally:
            done.set()
            _lyrics_slots.release()
    threading.Thread(target=lookup, daemon=True).start()
    return done, result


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
                    source_url = track.get('audioUrl') or track.get('sourceUrl') or ''
                    lyric_lookup = start_lyrics_lookup(track, cache / 'lyrics') if source_url.startswith('https://') else None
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
                    artwork = load_artwork(track, info, cache / 'artwork')
                    lyrics_path = None
                    lyrics = None
                    if lyric_lookup is not None:
                        done, found = lyric_lookup
                        if done.wait(timeout=1) and found[0]:
                            lyrics = found[0]
                            try:
                                lyrics_path = lane_dir / 'lyrics.lrc'
                                lyrics_path.write_text(lyrics, encoding='utf-8')
                            except OSError:
                                lyrics_path = None
                    tagged = embed_metadata(target, artwork, lyrics)
                    emit('file', index=index, path=str(target), audioTitle=info.get('title', track['title']),
                         audioUrl=info.get('webpage_url', track.get('sourceUrl', '')),
                         hasArtwork=tagged and artwork is not None, hasLyrics=tagged and lyrics is not None,
                         lyricsPath=str(lyrics_path) if lyrics_path else None,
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
