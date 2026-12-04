"""Inspect only Listlike's foreground UI through an already authorized adb device."""
import argparse
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

ADB = r'D:\DevTools\Android\sdk\platform-tools\adb.exe'
PACKAGE = 'app.listlike.listlike'

def adb(*args):
    return subprocess.check_output([ADB, *args], timeout=30)

def foreground():
    state = adb('shell', 'dumpsys', 'window').decode(errors='replace')
    focus = [line for line in state.splitlines() if 'mCurrentFocus=' in line]
    if not any(PACKAGE in line for line in focus):
        raise RuntimeError('Listlike must be in the foreground and the phone unlocked.')

def snapshot():
    foreground()
    adb('shell', 'uiautomator', 'dump', '/sdcard/listlike-ui.xml')
    raw = adb('exec-out', 'cat', '/sdcard/listlike-ui.xml')
    root = ET.fromstring(raw)
    nodes = []
    for n in root.iter('node'):
        if n.get('package') == PACKAGE:
            text = n.get('text') or n.get('content-desc')
            if text or n.get('class') == 'android.widget.EditText':
                nodes.append((text, n.get('class'), n.get('bounds')))
    return nodes

def tap_label(label):
    nodes = snapshot()
    exact = [n for n in nodes if n[0] == label]
    if len(exact) != 1: raise RuntimeError(f'Expected one exact UI match: {label!r}; got {exact!r}')
    x1,y1,x2,y2 = map(int,re.findall(r'\d+', exact[0][2]))
    adb('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2))

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--tap')
    parser.add_argument('--capture')
    args=parser.parse_args()
    if args.tap: tap_label(args.tap)
    elif args.capture:
        foreground()
        Path(args.capture).write_bytes(adb('exec-out','screencap','-p'))
    else:
        for n in snapshot(): print(repr(n))

