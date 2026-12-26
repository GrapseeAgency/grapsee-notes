"""Extract illustration-only tiles and compose UI-free scene resources from the
approved artboards. Status bars, navigation, text, cards, badges and controls
are never rasterized. Uses approved Home illustration as the continuous base."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter
import numpy as np, json, sys
root=Path(__file__).resolve().parent.parent
refs=Path(sys.argv[1])
anddir=root/'android/app/src/main/res/drawable-nodpi'
iosdir=root/'ios/App/NotesArt.xcassets'
def ref(n):return Image.open(refs/f'{n}.png').convert('RGB').resize((934,1684))
def write(name,img):
    p=anddir/(name+'.png')
    img.save(p,compress_level=3)
    d=iosdir/(name+'.imageset');d.mkdir(exist_ok=True)
    (d/(name+'.png')).write_bytes(p.read_bytes())
    (d/'Contents.json').write_text(json.dumps({'images':[{'filename':name+'.png','idiom':'universal'}],'info':{'author':'xcode','version':1}},indent=2)+'\n')
def feather(img,l=24,r=24,t=24,b=24):
    w,h=img.size
    x=np.arange(w);y=np.arange(h)
    ramp=lambda v,a:np.clip(v/max(a,1),0,1) if a else np.ones(v.shape)
    alpha=np.minimum(ramp(x,l),ramp(w-1-x,r))[None,:]*np.minimum(ramp(y,t),ramp(h-1-y,b))[:,None]
    out=img.convert('RGBA');out.putalpha(Image.fromarray(np.uint8(alpha*255)));return out
def put(bg,patch,x,y):
    bg.paste(patch,(x,y),patch if patch.mode=='RGBA' else None)
def crop(src,region):return src.crop(region)
def base(theme):
    main=Image.open(anddir/(theme+'_scene_main.png')).convert('RGB')
    foot=Image.open(anddir/(theme+'_scene_footer.png')).convert('RGB')
    return main,foot
def resize(img,size):return img.resize(size,Image.Resampling.LANCZOS)
def tile(img,box,size=(176,104)):
    return resize(crop(img,box),size)
spec={'light':dict(create=30255,search=30257,tags=30260,collection=30262,favorites=30264,detail=30265),
      'dark':dict(create=30256,search=30258,tags=30261,collection=30263,favorites=30267,detail=30266)}
for theme,ids in spec.items():
    main,foot=base(theme);dark=theme=='dark'
    images={k:ref(v) for k,v in ids.items()}
    # Both references have a clear desk illustration between the last list row
    # and bottom navigation. Use a crop from the Tags scene, no rails or FAB.
    desk=crop(images['tags'],(0,1190 if dark else 1192,934,1422 if dark else 1432))
    write(theme+'_expand_desk',desk)
    # Landscape from the detail header, below every top action, right of title
    # and word-count metadata, above the content panel.
    cottage=feather(crop(images['detail'],(500,168 if dark else 166,934,412 if dark else 408)),l=110,r=0,t=26,b=30)
    write(theme+'_expand_collection_landscape',cottage)
    # Existing accepted backdrop window is already strictly text-free.
    window=crop(main,(438,0,934,472));write(theme+'_expand_window',window)
    # Hero includes only illustrated folder, wreath and arc. Feathered edge
    # eliminates the source wall rectangle without altering the central artwork.
    hero=feather(crop(images['create'],(256,278,669,526)),l=26,r=26,t=12,b=20)
    write(theme+'_expand_create_hero',hero)
    # Swatches use interior art only; selected checkmark is outside the crop.
    c=images['create']
    coverrect=[(278,1343,352,1423),(440,1311,547,1423),(590,1311,695,1423),(738,1311,842,1423)] if not dark else [(275,1343,350,1422),(437,1312,548,1424),(590,1312,694,1424),(737,1312,844,1424)]
    for i,box in enumerate(coverrect):write(theme+f'_expand_cover_{i}',tile(c,box,(120,120)))
    # Decorative thumbnails, never their note titles or example content.
    if dark:
        cuts=[('collection',(55,743,223,846)),('collection',(55,893,223,994)),('collection',(55,1038,227,1130)),('collection',(55,1174,226,1263)),
              ('favorites',(58,748,247,840)),('favorites',(59,944,247,1026)),('favorites',(59,1070,247,1160)),('tags',(87,665,252,766))]
    else:
        cuts=[('collection',(55,750,229,854)),('collection',(55,902,230,1001)),('collection',(55,1042,230,1142)),('collection',(55,1181,230,1284)),
              ('favorites',(60,766,239,856)),('favorites',(60,981,239,1075)),('favorites',(60,1108,239,1200)),('tags',(83,670,254,770))]
    for i,(key,box) in enumerate(cuts):write(theme+f'_expand_thumb_{i}',tile(images[key],box))
    for page,img in images.items():
        # Place approved artwork and untouched atmospheric gradients in a
        # fresh blank scene; no screenshot is copied into an interactive area.
        bg=Image.new('RGB',(934,1684))
        if page=='create':
            middle=crop(main,(0,590,934,1000));bg.paste(resize(middle,(934,1684)))
            if dark:
                win=Image.open(anddir/'dark_folders_scene.png').convert('RGB')
                patch=feather(crop(win,(475,0,934,329)),l=94,r=0,t=0,b=35)
                put(bg,patch,475,0)
            else:
                branch=feather(crop(img,(606,145,934,351)),l=32,r=0,t=20,b=24)
                put(bg,branch,606,145)
            # Edge leaves are separated from controls (save occupies center).
            edge=feather(crop(img,(0,1420,72,1684)),l=0,r=18,t=26,b=0);put(bg,edge,0,1420)
            edge=feather(crop(img,(871,1470,934,1684)),l=18,r=0,t=26,b=0);put(bg,edge,871,1470)
        else:
            deskY={'search':1188,'tags':1174,'collection':1300,'favorites':1366,'detail':1318}[page]
            railY={'search':1455,'tags':1433,'collection':1508,'favorites':1518,'detail':1508}[page]
            topH=420 if page in ('search','tags') else 410
            top=resize(crop(main,(0,0,934,520)),(934,topH))
            if dark and page in ('search','tags'):
                # Exact moon/window portion of the supplied Search artboard.
                # Exclude all status indicators and the right action button.
                top=resize(crop(main,(0,545,934,965)),(934,topH))
                moon=crop(images['search'],(478,0,934,319))
                mask=Image.new('L',moon.size,0)
                ImageDraw.Draw(mask).polygon([(0,0),(226,0),(226,150),(455,150),(455,310),(0,310)],fill=255)
                moon=feather(moon,l=45,r=0,t=0,b=22)
                moon.putalpha(Image.fromarray(np.minimum(np.array(moon.getchannel('A')),np.array(mask.filter(ImageFilter.GaussianBlur(12))))))
                put(top,moon,478,0)
            # Scenic cottage is clean and partially transparent; no window
            # behind it. The sky/wall base is sampled from undecorated Home.
            if page in ('collection','favorites','detail'):
                plain=crop(main,(0,530,934,955));top=resize(plain,(934,topH))
            bg.paste(top,(0,0))
            mid=resize(crop(main,(0,520,934,1110)),(934,railY-topH))
            # Use cross-fade at the transition to maintain one atmosphere.
            bg.paste(mid,(0,topH))
            if page in ('collection','favorites','detail'):
                # Exact actual cottage region; scaled to header depth, feathered.
                y={'collection':140,'favorites':115,'detail':165}[page]
                cpatch=resize(cottage,(434,244 if dark else 242))
                put(bg,cpatch,500,y)
                # Native header buttons occupy y≈75–150; crop only the
                # clear floral arch above them and left of the status icons.
                branch=feather(crop(images['collection'],(486,0,723,88)),l=22,r=22,t=0,b=14)
                put(bg,branch,486,0)
            # Reference-matched footer; feather upper edge onto continuous wall.
            desk2=resize(desk,(934,railY-deskY+20))
            put(bg,feather(desk2,l=0,r=0,t=38,b=0),0,deskY-20)
            bg.paste(resize(foot,(934,1684-railY)),(0,railY))
        write(theme+'_expanded_'+page+'_scene',bg)
