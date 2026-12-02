"""Rasterize the original vector identity for native icons. Requires Pillow.

No remote image service or third-party branding is used.
"""
import json
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
FOREST = '#173e34'
IVORY = '#f4f2e7'
GOLD = '#ad9052'

def mark(size, background=None, inset=0.20):
    scale = 4
    image = Image.new('RGBA', (size * scale, size * scale), background or (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    extent = size * scale
    unit = extent * (1 - inset * 2) / 48
    origin = extent * inset
    def point(x, y): return (origin + x * unit, origin + y * unit)
    draw.rounded_rectangle([point(6, 8), point(42, 36)], radius=4 * unit, outline=IVORY, width=round(2.6 * unit))
    draw.polygon([point(8.7, 34), point(21, 34), point(8.7, 44)], fill=IVORY)
    draw.polygon([point(11.3, 35), point(17, 35), point(11.3, 39.5)], fill=background or (0, 0, 0, 0))
    for x1, y1, x2, y2 in [(15, 18, 33, 18), (15, 25, 27, 25)]:
        draw.line([point(x1, y1), point(x2, y2)], fill=IVORY, width=max(1, round(2.6 * unit)))
    draw.rectangle([point(31, 23), point(35, 27)], fill=GOLD)
    return image.resize((size, size), Image.Resampling.LANCZOS)

for density, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    target = ROOT / f'android/app/src/main/res/mipmap-{density}/ic_launcher.png'
    mark(size, FOREST).convert('RGB').save(target)

icons = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
for entry in json.loads((icons / 'Contents.json').read_text())['images']:
    size = round(float(entry['size'].split('x')[0]) * float(entry['scale'].rstrip('x')))
    mark(size, FOREST).convert('RGB').save(icons / entry['filename'])
launch = ROOT / 'ios/Runner/Assets.xcassets/LaunchImage.imageset'
for factor, suffix in [(1, ''), (2, '@2x'), (3, '@3x')]:
    mark(120 * factor, inset=0.15).save(launch / f'LaunchImage{suffix}.png')
mark(512, FOREST).convert('RGB').save(ROOT / 'assets/brand/app-icon.png')
print('Generated Android and iOS icons and iOS splash assets.')
