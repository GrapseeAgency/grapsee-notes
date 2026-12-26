"""Produce two decoration-only sheets from the two approved 934×1684 references.
Usage: python tools/folder-ornaments.py /absolute/path/to/30234.png /absolute/path/to/30235.png
Requires Pillow, NumPy and SciPy. No titles, filter labels, folder records, counts, status
bar, navigation labels, or page artwork belong in this sheet. Only raster
finishes and the four standalone illustrated symbols; the app owns the buttons.
"""
from pathlib import Path
import json, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy.fft import dstn, idstn

ROOT = Path(__file__).resolve().parent.parent
ATLAS = (824, 366)
# Destination cells include two-pixel gutters to avoid sampling adjacent cells.
CELLS = [(0,0,820,138),(0,142,196,112),(200,142,216,76),
         (420,142,190,74),(614,142,132,132),
         (0,278,70,70),(74,278,70,70),(148,278,70,70)]
for dark, source in enumerate(sys.argv[1:3]):
    theme = ('light','dark')[dark]
    image = Image.open(source).convert('RGB')
    assert image.size == (934,1684)
    # Absolute, half-open bounds; midnight and daylight frames are not identical.
    boxes = ([(57,1473,877,1613),(277,1489,463,1598),(65,335,277,406),
              (292,334,484,406),(732,1225,866,1359),(60,96,129,165),
              (717,79,788,151),(805,79,876,150)],
             [(54,1471,876,1610),(273,1486,471,1595),(58,332,276,409),
              (292,333,484,408),(735,1229,865,1358),(62,88,127,153),
              (718,85,786,152),(804,85,872,153)])[dark]
    def remove_horizontal(a, x0, x1, y0, y1):
        # Fill from UI-free neighboring material on each scanline: no glyph pixels survive.
        blend = np.linspace(0,1,x1-x0)[None,:,None]
        a[y0:y1,x0:x1] = (a[y0:y1,x0-1:x0]*(1-blend)+a[y0:y1,x1:x1+1]*blend)
    def repair(a,x0,x1,y0,y1):
        # Smooth Dirichlet interpolation: keep all four neighboring edges continuous.
        ny,nx=y1-y0,x1-x0; b=np.zeros((ny,nx,3))
        b[0]+=a[y0-1,x0:x1]; b[-1]+=a[y1,x0:x1]
        b[:,0]+=a[y0:y1,x0-1]; b[:,-1]+=a[y0:y1,x1]
        ey=2-2*np.cos(np.pi*np.arange(1,ny+1)/(ny+1))
        ex=2-2*np.cos(np.pi*np.arange(1,nx+1)/(nx+1))
        coeff=dstn(b,type=1,axes=(0,1),norm="ortho")/(ey[:,None]+ex[None,:])[:,:,None]
        a[y0:y1,x0:x1]=np.clip(idstn(coeff,type=1,axes=(0,1),norm="ortho"),0,255).round()

    atlas=Image.new('RGBA',ATLAS)
    for i, (box,cell) in enumerate(zip(boxes,CELLS)):
        a=np.array(image.crop(box));h,w,_=a.shape
        if i==0:
            for left,right in [(132,237),(256,484),(520,621),(703,804)]:
                remove_horizontal(a,left-box[0],right-box[0],8,h-8)
        elif i==1:
            # Clean the icon and caption separately; do not flatten the rounded ends.
            repair(a,62,139,12,66)
            repair(a,42,154,68,101)
        elif i in (2,3):
            repair(a,23,w-23,16,h-17)
        tile=Image.fromarray(a).convert('RGBA')
        factor=4; mask=Image.new('L',(w*factor,h*factor))
        ImageDraw.Draw(mask).rounded_rectangle((0,0,w*factor-1,h*factor-1),radius=h*factor//2,fill=255)
        tile.putalpha(mask.resize((w,h), Image.Resampling.LANCZOS))
        x,y,cw,ch=cell
        atlas.paste(tile.resize((cw,ch),Image.Resampling.LANCZOS),(x,y))
    name=theme+'_folder_finishes'
    android=ROOT/'android/app/src/main/res/drawable-nodpi'/(name+'.png')
    atlas.save(android,optimize=True)
    ios=ROOT/'ios/App/NotesArt.xcassets'/(name+'.imageset')
    ios.mkdir(exist_ok=True)
    (ios/(name+'.png')).write_bytes(android.read_bytes())
    (ios/'Contents.json').write_text(json.dumps({'images':[{'filename':name+'.png','idiom':'universal'}],'info':{'author':'xcode','version':1}})+'\n')
