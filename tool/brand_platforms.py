"""Render Listlike's code-native mark into platform app icons."""
from pathlib import Path
import json
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]

def icon(size, rounded=True):
    scale = 4
    n = size * scale
    image = Image.new('RGB', (n, n), '#FAFAF7' if rounded else '#44634A')
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((n * .04, n * .04, n * .96, n * .96), radius=n * .25, fill='#44634A')
    for x, height in zip([.32, .5, .68], [.28, .53, .38]):
        draw.rounded_rectangle(((x - .05) * n, (.5 - height / 2) * n, (x + .05) * n, (.5 + height / 2) * n), radius=n * .05, fill='#E4EDBC')
    return image.resize((size, size), Image.Resampling.LANCZOS)

for density, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    icon(size).save(ROOT / f'android/app/src/main/res/mipmap-{density}/ic_launcher.png')
for size in [192, 512]:
    for prefix in ['Icon-', 'Icon-maskable-']:
        icon(size, rounded=False).save(ROOT / f'web/icons/{prefix}{size}.png')
icon(64).save(ROOT / 'web/favicon.png')
icon(256).save(ROOT / 'windows/runner/resources/app_icon.ico', sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
ios_dir = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
for asset in json.loads((ios_dir / 'Contents.json').read_text())['images']:
    if 'filename' in asset:
        size = round(float(asset['size'].split('x')[0]) * float(asset['scale'].replace('x', '')))
        icon(size, rounded=False).save(ios_dir / asset['filename'])

manifest_path = ROOT / 'web/manifest.json'
manifest = json.loads(manifest_path.read_text())
manifest.update(name='Listlike · Tu música, contigo', short_name='Listlike', background_color='#FAFAF7', theme_color='#44634A', description='Tus playlists, tus momentos. Importa y organiza tu música.', orientation='any')
manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')

path = ROOT / 'android/app/src/main/AndroidManifest.xml'
text = path.read_text()
if 'android.permission.INTERNET' not in text:
    text = text.replace('<application', '<uses-permission android:name="android.permission.INTERNET" />\n    <application', 1)
text = text.replace('android:label="listlike"', 'android:label="Listlike"')
path.write_text(text, encoding='utf-8')
path = ROOT / 'windows/runner/main.cpp'
path.write_text(path.read_text().replace('Size size(1280, 720)', 'Size size(1440, 960)').replace('L"listlike"', 'L"Listlike"'), encoding='utf-8')
path = ROOT / 'windows/runner/Runner.rc'
path.write_text(path.read_text().replace('"FileDescription", "listlike"', '"FileDescription", "Listlike"').replace('"ProductName", "listlike"', '"ProductName", "Listlike"'), encoding='utf-8')
print('Platform branding applied.')
