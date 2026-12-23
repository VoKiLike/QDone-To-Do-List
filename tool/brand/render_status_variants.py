"""Generate each Android status silhouette from the checked-in QBiX/launcher artwork.

SystemUI owns the tint, so reverse-ink variants use negative space. Winter uses
the actual Santa hat and Q crop, not a second full-colour large icon.
"""
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw

root = Path(__file__).resolve().parents[2]
res = root / 'android/app/src/main/res'
def alpha(path):
    mask = Image.open(path).convert('RGBA').getchannel('A')
    return mask.crop(mask.getbbox())

q = alpha(root/'assets/images/qbix_q.png')
cube = alpha(root/'tool/brand/official-cube.png')
winter = Image.open(res/'mipmap-xxxhdpi/ic_launcher_winter_foreground.png').convert('RGBA')
# The lower fifth of the adaptive foreground is a full-bleed snowdrift,
# unsuitable for the small system glyph. Use the Q + hat from the upper area.
winter = winter.getchannel('A').crop((80,45,350,315))
winter = winter.crop(winter.getbbox())
for key, mask, inverse in [('inverse',q,True), ('winter',winter,False),
                           ('cube',cube,False), ('cube_inverse',cube,True)]:
    canvas = Image.new('L',(384,384),0)
    mark = mask.copy()
    mark.thumbnail((238,238) if inverse else (329,329),Image.Resampling.LANCZOS)
    pos = ((384-mark.width)//2,(384-mark.height)//2)
    if inverse:
        ImageDraw.Draw(canvas).rounded_rectangle((16,16,367,367), radius=75, fill=255)
        canvas.paste(ImageChops.invert(mark),pos)
    else:
        canvas.paste(mark,pos)
    for density,px in [('mdpi',24),('hdpi',36),('xhdpi',48),('xxhdpi',72),('xxxhdpi',96)]:
        out = Image.new('RGBA',(px,px),'white')
        out.putalpha(canvas.resize((px,px), Image.Resampling.LANCZOS))
        out.save(res/f'drawable-{density}'/f'ic_stat_qdone_{key}.png', optimize=True)
