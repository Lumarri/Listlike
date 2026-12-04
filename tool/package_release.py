"""Package the current Android build and its Flutter source for review."""
from pathlib import Path
import hashlib
import json
import re
import shutil
import zipfile

root = Path(__file__).resolve().parents[1]
version = re.search(r'^version:\s*([^+\s]+)', (root/'pubspec.yaml').read_text(encoding='utf-8'), re.M)[1]
apk = root/'build/app/outputs/flutter-apk/app-release.apk'
metadata = root/'build/app/outputs/apk/release/output-metadata.json'
if not apk.exists() or not metadata.exists() or json.loads(metadata.read_text())['elements'][0]['versionName'] != version:
    raise RuntimeError('Build a release APK matching pubspec.version before packaging.')
dest = root/'dist'
dest.mkdir(exist_ok=True)
output = dest/f'Listlike-{version}-arm64.apk'
shutil.copy2(apk, output)
source = dest/f'Listlike-{version}-source.zip'
skip_dirs = {'.gradle', '.kotlin', '.dart_tool', '.git', '.idea', 'build', 'ephemeral', '__pycache__', 'dist'}
paths = []
for folder in ['lib', 'android', 'ios', 'windows', 'web', 'assets', 'test', 'tool', 'examples', 'screenshots']:
    for p in (root/folder).rglob('*'):
        if p.is_file() and not any(part in skip_dirs for part in p.relative_to(root).parts) and p.name not in {'local.properties', 'key.properties', 'Generated.xcconfig', 'flutter_export_environment.sh'} and p.suffix not in {'.log', '.keystore', '.jks', '.pyc'}:
            paths.append(p)
for name in ['pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml', '.gitignore', '.metadata', 'README.md', 'LICENSE', 'THIRD_PARTY_NOTICES.md']:
    if (root/name).exists(): paths.append(root/name)
with zipfile.ZipFile(source, 'w', zipfile.ZIP_DEFLATED) as z:
    for p in sorted(paths): z.write(p, f'Listlike/{p.relative_to(root).as_posix()}')
with zipfile.ZipFile(output) as z:
    assert z.testzip() is None
sums = []
for p in [output, source]:
    digest = hashlib.sha256(p.read_bytes()).hexdigest()
    sums.append(f'{digest}  {p.name}')
    print(p.name, p.stat().st_size, 'bytes')
(dest/f'Listlike-{version}-SHA256SUMS.txt').write_text('\n'.join(sums)+'\n', encoding='utf-8')
