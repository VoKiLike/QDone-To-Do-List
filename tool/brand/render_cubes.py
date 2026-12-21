"""Generate launcher assets from the unmodified official QBiX cube alpha."""
from pathlib import Path
from PIL import Image

root = Path(__file__).resolve().parents[2]
res = root / 'android/app/src/main/res'
alpha = Image.open(root / 'tool/brand/official-cube.png').convert('RGBA').getchannel('A')
alpha = alpha.crop(alpha.getbbox())
for key, foreground, background in [('cube_black', '#101114', '#ffffff'), ('cube_white', '#ffffff', '#101114')]:
    def icon(side, adaptive):
        mask = alpha.copy()
        # Fits the guaranteed 66dp safe circle on the 108dp adaptive canvas.
        diameter = round(side * (.44 if adaptive else .61))
        mask.thumbnail((diameter, diameter), Image.Resampling.LANCZOS)
        ink = Image.new('RGBA', mask.size, foreground)
        ink.putalpha(mask)
        tile = Image.new('RGBA', (side, side), (0,0,0,0) if adaptive else background)
        tile.alpha_composite(ink, ((side-mask.width)//2,(side-mask.height)//2))
        return tile
    icon(192,False).save(root / f'assets/images/launcher/{key}.png')
    for density, factor in [('mdpi',1),('hdpi',1.5),('xhdpi',2),('xxhdpi',3),('xxxhdpi',4)]:
        path = res / f'mipmap-{density}'
        icon(round(48*factor),False).save(path / f'ic_launcher_{key}.png')
        icon(round(108*factor),True).save(path / f'ic_launcher_{key}_foreground.png')
    for v in [26,33]:
        xml = (res/f'mipmap-anydpi-v{v}/ic_launcher_accent.xml').read_text().replace('@color/qdone_launcher_accent', '@color/qdone_'+key+'_bg').replace('ic_launcher_accent_foreground', f'ic_launcher_{key}_foreground').replace('ic_launcher_monochrome', f'ic_launcher_{key}_foreground')
        (res/f'mipmap-anydpi-v{v}/ic_launcher_{key}.xml').write_text(xml)
