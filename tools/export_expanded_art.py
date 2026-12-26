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

def smooth(v):
    v=np.clip(v,0,1); return v*v*(3-2*v)

def shaped_hero(img,dark):
    """Extract wreath/champagne outline by chromatic contrast and preserve the
    folder body by silhouette. The matte and neighboring window are transparent."""
    a=np.asarray(img.convert('RGB'),dtype=np.float32)
    r,g,b=a[:,:,0],a[:,:,1],a[:,:,2]
    h,w=r.shape
    x,y=np.meshgrid(np.arange(w),np.arange(h))
    # Gold/olive artwork has a yellow-green opponent signal; navy wall or
    # cream paper does not. Avoid capturing the title divider at upper left.
    chroma=g-b
    alpha=smooth((chroma-(7 if dark else 18))/(18 if dark else 23))
    allowed=(y>12)|((x>198)&(x<221))
    alpha*=allowed
    # Solid folder body with broad curved corners; include exact tab silhouette.
    shape=Image.new('L',(w,h),0);d=ImageDraw.Draw(shape)
    d.rounded_rectangle((106,82,315,229),radius=19,fill=255)
    d.rounded_rectangle((114,60,194,107),radius=19,fill=255)
    d.polygon([(177,61),(202,83),(304,83),(312,101),(184,105)],fill=255)
    # Bound shadow naturally to the physical folder edge; not the crop frame.
    soft=np.asarray(shape.filter(ImageFilter.GaussianBlur(1.5)),dtype=np.float32)/255
    alpha=np.maximum(alpha,soft)
    alpha*=smooth((x-2)/10)*smooth((w-1-x)/10)*smooth((h-1-y)/9)
    out=img.convert('RGBA');out.putalpha(Image.fromarray(np.uint8(alpha*255)))
    return out

def blend_strip(bg,patch,x,y,top=50,bottom=50,left=0,right=0):
    # Smoothstep rather than linear/rectangular masks for continuous atmosphere.
    w,h=patch.size; xx,yy=np.meshgrid(np.arange(w),np.arange(h))
    m=np.ones((h,w),np.float32)
    for coords,n in [(xx,left),(w-1-xx,right),(yy,top),(h-1-yy,bottom)]:
        if n: m*=smooth(coords/n)
    if patch.mode=='RGBA':m*=np.asarray(patch.getchannel('A'),dtype=np.float32)/255
    p=patch.convert('RGBA'); p.putalpha(Image.fromarray(np.uint8(m*255)));put(bg,p,x,y)

def foliage_patch(img,dark):
    # Retain colored botanical leaves/branches and their pale flowers while
    # smoothly rejecting the wall. Explicit connected-mask feathering preserves
    # organic edges, no full rectangular source background.
    a=np.asarray(img.convert('RGB'),dtype=np.float32);r,g,b=a[:,:,0],a[:,:,1],a[:,:,2]
    if dark:
        m=smooth((g-b-3)/19)
        m=np.maximum(m,smooth((np.maximum(r,g)-95)/85)*smooth((r-b-5)/15))
    else:
        m=smooth((g-b-10)/25)
        m=np.maximum(m,smooth((228-r)/65)*smooth((r-b-14)/22))
    mask=Image.fromarray(np.uint8(m*255)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.4))
    out=img.convert('RGBA');out.putalpha(mask);return out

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
    cottage_crop=crop(images['detail'],(500,168 if dark else 166,934,412 if dark else 408))
    write(theme+'_expand_collection_landscape',feather(cottage_crop,l=110,r=0,t=26,b=30))
    cottage=feather(cottage_crop,l=125,r=0,t=48,b=48)
    # Existing accepted backdrop window is already strictly text-free.
    window=crop(main,(438,0,934,472));write(theme+'_expand_window',window)
    # Hero includes only illustrated folder, wreath and arc. Feathered edge
    # eliminates the source wall rectangle without altering the central artwork.
    hero=shaped_hero(crop(images['create'],(256,278,669,526)),dark)
    write(theme+'_expand_create_hero',hero)
    # The Save Folder pair are independent gold botanical ornaments. Estimate
    # the local olive/navy matte from the two plain crop edges per scanline,
    # recover the foreground color and alpha, and keep the art independent
    # of any button border, text, icon, hit target or background.
    for side,box in [('left',(149,1521,218,1585)),('right',(714,1521,783,1585))]:
        tile_rgb=np.asarray(crop(images['create'],box).convert('RGB'),dtype=np.float32)
        hh,ww,_=tile_rgb.shape
        frac=np.linspace(0,1,ww,dtype=np.float32)[None,:,None]
        bg_l=np.median(tile_rgb[:,:5,:],axis=1)[:,None,:]
        bg_r=np.median(tile_rgb[:,-5:,:],axis=1)[:,None,:]
        matte=bg_l*(1-frac)+bg_r*frac
        positive=np.maximum(tile_rgb-matte,0)
        bright=0.45*positive[:,:,0]+0.5*positive[:,:,1]+0.05*positive[:,:,2]
        alpha=smooth((bright-4)/(47 if dark else 36))
        # Undo the old matte on fractional edge pixels to avoid a halo.
        rgb=np.clip((tile_rgb-matte*(1-alpha[:,:,None]))/np.maximum(alpha[:,:,None],0.03),0,255)
        out=Image.fromarray(np.uint8(np.dstack((rgb,alpha*255))))
        write(theme+'_expand_save_sprig_'+side,out)
    # A small description-field leaf sprig is independent artwork, not a
    # screenshot of a text input. The source crop excludes its gold outline
    # and counters; the low-contrast olive botanical ink is unmatted.
    desc=crop(images['create'],(777,1136,853,1219)).convert('RGB')
    a=np.asarray(desc,dtype=np.float32)
    h,w,_=a.shape; yy,xx=np.meshgrid(np.arange(h),np.arange(w),indexing='ij')
    # Plain top scanlines give a robust local paper/night background.
    matte=np.median(a[:5,:,:],axis=0)[None,:,:]
    matte=np.repeat(matte,h,axis=0)
    if dark:
        delta=np.maximum(a-matte,0)
        strength=.42*delta[:,:,0]+.48*delta[:,:,1]+.10*delta[:,:,2]
        alpha=smooth((strength-2)/24)
    else:
        delta=np.maximum(matte-a,0)
        strength=.15*delta[:,:,0]+.38*delta[:,:,1]+.47*delta[:,:,2]
        alpha=smooth((strength-2)/23)
    alpha*=smooth((w-1-xx)/4)
    alpha*=np.where((xx<26)&(yy>55),0,1)
    alpha*=smooth(yy/4)*smooth((h-1-yy)/3)
    rgb=np.clip((a-matte*(1-alpha[:,:,None]))/np.maximum(alpha[:,:,None],.03),0,255)
    write(theme+'_expand_description_sprig',Image.fromarray(np.uint8(np.dstack((rgb,alpha*255)))))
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
    # Explicit optional note art choices. Preserve legacy automatic indices
    # 0–7 exactly; the new 8/9 choices retain the same motif in each theme.
    write(theme+'_expand_thumb_8',tile(images['search'],
        (116,1084,270,1164) if not dark else (116,1076,270,1159)))
    write(theme+'_expand_thumb_9',tile(images['favorites'],
        (61,1256,233,1339) if not dark else (56,1206,232,1290)))
    # Smart Collections use their own reference illustrations; they are not
    # arbitrary note-cover thumbnails. Crop strictly inside each rounded
    # picture so the independent native card draws the border and corners.
    smart_y=(673,804,933,1064) if dark else (678,807,936,1065)
    for kind,y in zip(('today','favorites','recent','archived'),smart_y):
        write(theme+'_expand_smart_'+kind,tile(images['tags'],(94,y,247,y+82)))
    for page,img in images.items():
        # Place approved artwork and untouched atmospheric gradients in a
        # fresh blank scene; no screenshot is copied into an interactive area.
        # A continuously resized, undecorated wall is the base. Scene
        # details are blended onto it using soft masks, never tiled panels.
        wall=Image.open(anddir/(theme+'_folders_scene.png')).convert('RGB')
        blank=crop(wall,(0,500,934,1060)) if dark else crop(main,(0,550,934,1110))
        bg=resize(blank,(934,1684))
        if page=='create':
            if dark:
                # Exact approved arched moon/lantern window as an uninterrupted
                # full-width upper band; remove the patch-edge discontinuity.
                top=crop(wall,(0,0,934,440));blend_strip(bg,top,0,0,top=0,bottom=110)
            else:
                # Create Folder is calm ivory paper with fine upright frame
                # lines, not the Home curtain's broad diagonal sunbeams.
                # Use only the clear middle wall of the accepted Folders art.
                bg=resize(crop(wall,(0,594,934,1092)),(934,1684))
                # The original botanical branch reaches the top of the page.
                # Retain its upper stem; exclude the top OS symbols and the
                # entire circular help action explicitly before blending.
                branch=foliage_patch(crop(img,(608,22,934,354)),dark)
                excluded=Image.new('L',branch.size,255)
                m=ImageDraw.Draw(excluded)
                m.rectangle((100,0,325,38),fill=0)
                m.rectangle((188,36,280,137),fill=0)
                # Avoid the subtitle's terminal glyph near x608.
                m.rectangle((0,208,15,245),fill=0)
                branch.putalpha(Image.fromarray(np.minimum(np.array(branch.getchannel('A')),np.array(excluded.filter(ImageFilter.GaussianBlur(4))))))
                blend_strip(bg,branch,608,22,top=10,bottom=22,left=18)
            # Only true foliage; color mask rejects the original surrounding
            # paper/night wall, preventing visible rectangular corner patches.
            edge=foliage_patch(crop(img,(0,1415,80,1684)),dark)
            blend_strip(bg,edge,0,1415,top=30,bottom=0,right=18)
            edge=foliage_patch(crop(img,(865,1468,934,1684)),dark)
            blend_strip(bg,edge,865,1468,top=25,bottom=0,left=18)
            # The reference also has an organic sprig at the left of the hero.
            sprig=foliage_patch(crop(img,(0,288,156,514)),dark)
            blend_strip(bg,sprig,0,288,top=24,bottom=24,right=33)
        else:
            # Absolute clean artwork boundaries measured on the supplied
            # reference artboards. Direct source placement means the physical
            # books, lantern, cup and open notebook are never re-scaled or
            # lifted relative to their approved 934×1684 positions.
            bounds = ({'search':(1192,1450),'tags':(1190,1430),
                       'collection':(1314,1502),'favorites':(1370,1515),
                       'detail':(1324,1500)} if not dark else
                      {'search':(1189,1447),'tags':(1183,1440),
                       'collection':(1288,1497),'favorites':(1318,1493),
                       'detail':(1295,1501)})
            deskY,railY=bounds[page]
            if page in ('search','tags'):
                if dark:
                    # Use a clean continuous dark background for the whole
                    # header and overlap the original moon crop while masking
                    # away all OS symbols/button pixels exactly.
                    moon=crop(images['search'],(478,0,934,319));mask=Image.new('L',moon.size,0)
                    ImageDraw.Draw(mask).polygon([(0,0),(222,0),(222,157),(455,157),(455,307),(0,307)],fill=255)
                    moon=feather(moon,l=62,r=0,t=0,b=32)
                    moon.putalpha(Image.fromarray(np.minimum(np.array(moon.getchannel('A')),np.array(mask.filter(ImageFilter.GaussianBlur(8))))))
                    blend_strip(bg,moon,478,0,top=0,bottom=34,left=15)
                else:
                    top=resize(crop(main,(0,0,934,535)),(934,460))
                    blend_strip(bg,top,0,0,top=0,bottom=105)
            else:
                y={'collection':140,'favorites':115,'detail':165}[page]
                blend_strip(bg,cottage,500,y,top=15,bottom=35,left=25)
                branch=foliage_patch(crop(images['collection'],(486,0,723,88)),dark)
                blend_strip(bg,branch,486,0,top=0,bottom=16,left=15,right=17)
            # Exactly registered independent desk illustration. No
            # neighboring row shadows, navigation pills, or FAB pixels.
            desk2=crop(img,(0,deskY,934,railY))
            if page=='favorites':
                # Favorites has a real floating plus at the right, so use its
                # original left books/desk and a matching clean right-hand
                # scenery patch from Detail. The crop blend finishes before
                # the reference FAB begins; it can never contain that button.
                shift=railY-bounds['detail'][1]
                right=crop(images['detail'],(655,deskY-shift,934,railY-shift))
                blend_strip(desk2,right,655,0,top=0,bottom=0,left=75,right=0)
            if not dark:
                # The expanded references have clean pale wood under the rail,
                # not Home's out-of-focus bottom corner foliage. Reuse only
                # Home's isolated bare mid-panel, with the wood edge intact.
                foot2=resize(crop(foot,(180,0,873,229)),(934,1684-railY+12))
                blend_strip(bg,foot2,0,railY-12,top=14,bottom=0)
            topfade=min(29,(railY-deskY)//5)
            blend_strip(bg,desk2,0,deskY,top=topfade,bottom=0)
            if dark:
                foliage=foliage_patch(crop(desk2,(0,0,934,topfade)),True)
                blend_strip(bg,foliage,0,deskY,top=0,bottom=4)
        write(theme+'_expanded_'+page+'_scene',bg)
