#!/usr/bin/env python3
"""Export original new cover paintings with unchanged approved indices 0–9.

Each new cover is one artistically coherent selectable image; its artwork
identity remains identical when switching light/dark theme. Theme and paper
colors are independent. Output is the 768×450 native preview target; high-quality cropped art.
"""
from pathlib import Path
from PIL import Image, ImageOps
import argparse,hashlib,json

ROOT=Path(__file__).resolve().parents[1]
ANDROID=ROOT/'android/app/src/main/res/drawable-nodpi'
IOS=ROOT/'ios/App/NotesArt.xcassets'
ART_SIZE=(768,450)
def sha(data):return hashlib.sha256(data).hexdigest()
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--originals',type=Path,required=True)
    args=parser.parse_args()
    catalog=json.loads((ROOT/'catalogs/note-personalization.json').read_text())
    receipt={'version':1,'source':'Original built-in image generation, independent landscape paintings','dimensions':list(ART_SIZE),'old_approved':[],'new':[]}
    for i in range(10):
        for theme in ('light','dark'):
            name=f'{theme}_expand_thumb_{i}'
            a=ANDROID/(name+'.png');b=IOS/(name+'.imageset')/(name+'.png')
            assert a.read_bytes()==b.read_bytes(),name
            receipt['old_approved'].append({'index':i,'theme':theme,'sha256':sha(a.read_bytes())})
    source_rows={row['index']:row for row in json.loads((args.originals/'source-receipts.json').read_text())}
    for i in range(10,20):
        source=source_rows[i]
        raw_path=args.originals/f'cover-{i}.png'
        p=raw_path if raw_path.exists() else args.originals/f'derived-{i}.jpg'
        raw=p.read_bytes()
        raw_full_resolution=p==raw_path
        if raw_full_resolution:
            assert sha(raw)==source['sourceSha256'] and len(raw)==source['sourceBytes'],i
        else:
            assert len(raw)==source['derivedBytes'] and source['derivedQuality']==95,i
        with Image.open(p) as im:
            im.verify()
        with Image.open(p) as im:
            assert im.width>=768 and im.height>=450,(i,im.size)
            original_size=[source['sourceWidth'],source['sourceHeight']]
            oriented=ImageOps.exif_transpose(im)
            painting=ImageOps.fit(oriented.convert('RGB'),ART_SIZE,method=Image.Resampling.LANCZOS,centering=(.5,.5))
            a=ANDROID/f'light_expand_thumb_{i}.png'
            painting.save(a,optimize=True,compress_level=9)
        exported=a.read_bytes()
        for theme in ('light','dark'):
            name=f'{theme}_expand_thumb_{i}'
            (ANDROID/(name+'.png')).write_bytes(exported)
            image_set=IOS/(name+'.imageset');image_set.mkdir(parents=True,exist_ok=True)
            (image_set/(name+'.png')).write_bytes(exported)
            (image_set/'Contents.json').write_text(json.dumps({'images':[{'filename':name+'.png','idiom':'universal'}],'info':{'author':'xcode','version':1}},indent=2)+'\n')
            assert (ANDROID/(name+'.png')).read_bytes()==(image_set/(name+'.png')).read_bytes()
        receipt['new'].append({'index':i,'title':catalog['covers'][i]['title'],'original_size':original_size,'original_sha256':source['sourceSha256'],'original_bytes':source['sourceBytes'],'transfer_full_resolution_png':raw_full_resolution,'transfer_encoding':'original PNG' if raw_full_resolution else 'area-resized JPEG quality95; no additional lossy export','transfer_sha256':sha(raw),'exported_sha256':sha(exported),'exported_bytes':len(exported),'themes_identical_cover_identity':True})
    assert len(set(x['original_sha256'] for x in receipt['new']))==10
    assert len(set(x['exported_sha256'] for x in receipt['new']))==10
    (ROOT/'assets/cover-export-receipt.json').write_text(json.dumps(receipt,indent=2)+'\n')
    print('Validated 20 light/dark pairs, 10 original new paintings, unchanged approved 0–9.')
if __name__=='__main__':main()
