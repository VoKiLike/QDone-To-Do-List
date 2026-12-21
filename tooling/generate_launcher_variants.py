"""Generate Android adaptive/legacy textures and in-app swatches from QDone's original Q.
Run from the repository root with Pillow and Inkscape. The app builds from the checked-in icons.
"""
from pathlib import Path
from argparse import ArgumentParser
from functools import lru_cache
import subprocess
from tempfile import TemporaryDirectory
from PIL import Image, ImageDraw

RES = Path('android/app/src/main/res')
ASSETS = Path('assets/images/launcher')
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
PALETTES = {'inverse': ('#F5F3EE', '#171719'), 'winter': ('#10232D', '#F3F9FA'),
            'accent': ('#273323', '#EAF3CA')}

def transparent(size):
    return Image.new('RGBA', (size, size))

def fit_mark(canvas, color, target_width):
    alpha = mark.getchannel('A')
    box = alpha.getbbox()
    alpha = alpha.crop(box)
    h = round(alpha.height * target_width / alpha.width)
    alpha = alpha.resize((target_width, h), Image.Resampling.LANCZOS)
    colored = Image.new('RGBA', alpha.size, color)
    colored.putalpha(alpha)
    canvas.alpha_composite(colored, ((canvas.width - target_width) // 2, (canvas.height - h) // 2))

@lru_cache(maxsize=2)
def winter_overlay(name):
    with TemporaryDirectory() as tmp:
        target = Path(tmp) / 'layer.png'
        subprocess.run(
            ['inkscape', f'tool/brand/winter-{name}.svg',
             '--export-type=png', f'--export-filename={target}'],
            check=True,
        )
        with Image.open(target) as f:
            return f.convert('RGBA')


def winter_layer(size, adaptive):
    work = transparent(1000)
    if adaptive:
        # Keep the original Q and hat within adaptive masks; snow bleeds
        # through the visible bottom edge instead of ending in a rectangle.
        art_size, x, y = 664, 168, 147
        drift_y = -181
        ImageDraw.Draw(work).rectangle(
            (0, 1000 + drift_y - 2, 999, 999), fill='#d6e8f7')
        work.alpha_composite(winter_overlay('drifts'), (0, drift_y))
    else:
        art_size, x, y = 1000, 0, 0
        work.alpha_composite(winter_overlay('drifts'))
    source = winter_mark.getchannel('A')
    source = source.crop(source.getbbox())
    width = round(.571 * art_size)
    height = round(width * source.height / source.width)
    badge = Image.new('RGBA', (width, height), '#F3F9FA')
    badge.putalpha(source.resize(badge.size, Image.Resampling.LANCZOS))
    work.alpha_composite(badge, (x + round(.211 * art_size), y + round(.232 * art_size)))
    details = winter_overlay('details').resize((art_size, art_size), Image.Resampling.LANCZOS)
    work.alpha_composite(details, (x, y))
    return work.resize((size, size), Image.Resampling.LANCZOS)


def paint_layer(variant, color, size, width):
    out = transparent(size)
    if variant == 'winter':
        return winter_layer(size, adaptive=True)
    fit_mark(out, color, width)
    return out

def rounded_icon(variant, bg, fg, size):
    out = transparent(432)
    d = ImageDraw.Draw(out)
    d.rounded_rectangle((0, 0, 431, 431), radius=96, fill=bg)
    if variant == 'winter':
        tone = Image.new('RGBA', (432, 432), '#10232D')
        tone.alpha_composite(winter_layer(432, adaptive=False))
        tone.putalpha(out.getchannel('A'))
        out = tone
    else:
        out.alpha_composite(paint_layer(variant, fg, 432, 256))
    return out.resize((size, size), Image.Resampling.LANCZOS)

def xml(name, mono):
    fg = f'@mipmap/ic_launcher_{name}_foreground'
    lines = ['<?xml version="1.0" encoding="utf-8"?>',
             '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">',
             f'    <background android:drawable="@color/qdone_launcher_{name}"/>',
             f'    <foreground android:drawable="{fg}"/>']
    if mono:
        lines.append('    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>')
    return '\n'.join(lines + ['</adaptive-icon>', ''])

parser = ArgumentParser()
parser.add_argument('--winter-only', action='store_true')
options = parser.parse_args()
winter_mark = Image.open('assets/images/qbix_q.png').convert('RGBA')
mark = Image.open(RES / 'mipmap-xxxhdpi/ic_launcher_foreground.png').convert('RGBA')
ASSETS.mkdir(parents=True, exist_ok=True)
original = Image.open(RES / 'mipmap-xxxhdpi/ic_launcher.png').convert('RGBA')
if not options.winter_only:
    original.resize((96,96), Image.Resampling.LANCZOS).save(ASSETS / 'original.png', optimize=True)
colors = ['<resources>']
for name, (bg, fg) in PALETTES.items():
    colors.append(f'    <color name="qdone_launcher_{name}">{bg}</color>')
    if options.winter_only and name != 'winter':
        continue
    layer = paint_layer(name, fg, 432, 195)
    for density, factor in DENSITIES.items():
        path = RES / f'mipmap-{density}'
        size = int(108 * factor)
        layer.resize((size,size), Image.Resampling.LANCZOS).save(
            path / f'ic_launcher_{name}_foreground.png', optimize=True)
        rounded_icon(name, bg, fg, int(48*factor)).save(
            path / f'ic_launcher_{name}.png', optimize=True)
    for sdk in [26, 33]:
        (RES / f'mipmap-anydpi-v{sdk}' / f'ic_launcher_{name}.xml').write_text(xml(name, sdk == 33))
    rounded_icon(name, bg, fg, 96).save(ASSETS / f'{name}.png', optimize=True)
(RES / 'values/qdone_launcher_colors.xml').write_text('\n'.join(colors + ['</resources>', '']))
