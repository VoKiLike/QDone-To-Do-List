"""Reproduce the tiny RemoteViews marks from shipped, unmodified QBiX/launcher artwork.

Do not draw the Q or use OEM adaptive-icon masks. Only the alpha of the tile's
outermost corners is clipped for the five alternate choices.
"""
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw

root = Path(__file__).resolve().parents[2]
res = root / 'android/app/src/main/res'
dest = res / 'drawable-nodpi'
q = Image.open(root / 'assets/images/qbix_q.png').convert('RGBA')
mask = q.getchannel('A')
mask.thumbnail((128,128), Image.Resampling.LANCZOS)
for stem, color in [('qdone_widget_q_mark', '#FFFFFF'), ('qdone_widget_q_mark_light', '#1B1B1D')]:
    layer = Image.new('RGBA', mask.size, color)
    layer.putalpha(mask)
    layer.save(dest / (stem + '.png'), optimize=True)
for key in ('winter', 'inverse', 'accent', 'cube_black', 'cube_white'):
    tile = Image.open(res / 'mipmap-xxxhdpi' / f'ic_launcher_{key}.png').convert('RGBA')
    n = tile.width * 4
    outline = Image.new('L', (n, n), 0)
    ImageDraw.Draw(outline).rounded_rectangle((0, 0, n-1, n-1), radius=n*.26, fill=255)
    tile.putalpha(ImageChops.multiply(tile.getchannel('A'), outline.resize(tile.size, Image.Resampling.LANCZOS)))
    tile.resize((128,128), Image.Resampling.LANCZOS).save(dest / f'qdone_widget_mark_{key}.png', optimize=True)
