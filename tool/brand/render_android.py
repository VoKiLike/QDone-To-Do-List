"""Rebuild QDone Android brand resources from the exact QBiX standalone Q. Requires Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / 'android/app/src/main/res'
INK = '#171719'
raw = Image.open(Path(__file__).with_name('Q_white_brand.png')).convert('RGBA')
# Remove only the transparent padding/near-invisible matte of the original PNG.
alpha = raw.getchannel('A').point(lambda a: 0 if a <= 5 else a)
raw.putalpha(alpha)
mark = raw.crop(alpha.getbbox())

def placed(size, width, tint=None, tile=False, squircle=False):
    n = max(512, size*2)
    art = Image.new('RGBA',(n,n)); layer = Image.new('RGBA',(n,n))
    if tile:
        draw = ImageDraw.Draw(art)
        draw.rounded_rectangle((0,0,n-1,n-1), radius=int(n*.225) if squircle else 0,fill=INK)
    m=mark.copy()
    if tint:
        m=Image.new('RGBA',m.size,tint); m.putalpha(mark.getchannel('A'))
    w=round(n*width); h=round(w*m.height/m.width)
    m=m.resize((w,h),Image.Resampling.LANCZOS)
    layer.alpha_composite(m,((n-w)//2,(n-h)//2))
    return Image.alpha_composite(art,layer).resize((size,size),Image.Resampling.LANCZOS)

def write(im, path):
    path.parent.mkdir(parents=True,exist_ok=True); im.save(path,optimize=True)

write(mark,ROOT/'assets/images/qbix_q.png')
for name, density in [('mdpi',1),('hdpi',1.5),('xhdpi',2),('xxhdpi',3),('xxxhdpi',4)]:
    p=RES/f'mipmap-{name}'; n=round(108*density)
    write(placed(round(48*density),.64,tile=True,squircle=True),p/'ic_launcher.png')
    write(placed(n,.44),p/'ic_launcher_foreground.png')
    write(placed(n,.44,tint='white'),p/'ic_launcher_monochrome.png')
    write(placed(round(24*density),.82,tint='white'),RES/f'drawable-{name}'/'ic_stat_qdone.png')
write(placed(136,.85),RES/'drawable-nodpi/qdone_widget_brand.png')
write(placed(384,1),RES/'drawable-nodpi/qdone_splash_logo.png')
write(placed(576,1/3),RES/'drawable-nodpi/qdone_splash_android12.png')
write(placed(512,.64,tile=True,squircle=True),ROOT/'docs/preview/QDone-QBiX-icon.png')
