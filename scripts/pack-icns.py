#!/usr/bin/env python3
"""Build Resources/AppIcon.icns from the single 1024px master icon.

Every size is downscaled from the same large artwork (so Finder's small and large
icons match) and packed with Apple's `iconutil`. Hand-written PNG `icp4`/`icp5`
chunks decode as noise for 16/32px on recent macOS, which is why this no longer
writes the ICNS container itself.
"""
import shutil
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
master = root / '.build' / 'ScreenTap.iconset' / 'icon_512x512@2x.png'
sizes = {
    'icon_16x16.png': 16, 'icon_16x16@2x.png': 32,
    'icon_32x32.png': 32, 'icon_32x32@2x.png': 64,
    'icon_128x128.png': 128, 'icon_128x128@2x.png': 256,
    'icon_256x256.png': 256, 'icon_256x256@2x.png': 512,
    'icon_512x512.png': 512, 'icon_512x512@2x.png': 1024,
}
with tempfile.TemporaryDirectory() as tmp:
    iconset = Path(tmp) / 'AppIcon.iconset'
    iconset.mkdir()
    for name, px in sizes.items():
        out = iconset / name
        if px == 1024:
            shutil.copyfile(master, out)
        else:
            subprocess.run(['sips', '-z', str(px), str(px), str(master), '--out', str(out)],
                           check=True, stdout=subprocess.DEVNULL)
    subprocess.run(['iconutil', '-c', 'icns', str(iconset), '-o', str(root / 'Resources' / 'AppIcon.icns')], check=True)
print('Created Resources/AppIcon.icns from the 1024px master')
