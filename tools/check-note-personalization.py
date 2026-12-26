#!/usr/bin/env python3
"""Verify real shared note personalization and exact launcher source.

Offline source/resource gate only. It cannot establish native screenshot
accuracy or that the user's device renders the selected styles smoothly.
"""
import argparse, copy, hashlib, json, re, struct, sys
from pathlib import Path
from xml.etree import ElementTree as ET
ROOT=Path(__file__).resolve().parents[1]
COLOR=re.compile(r'#[0-9A-F]{6}\Z')
ICON_SHA='0a6f24953c909779777dcfefb16405d4ee1a5cd73eb790df98abf7f0b48dc12d'
def need(ok,why):
    if not ok:raise ValueError(why)
def luminance(color):
    a=[int(color[i:i+2],16)/255 for i in (1,3,5)]
    return sum(v*w for v,w in zip((x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in a),(.2126,.7152,.0722)))
def contrast(a,b):
    dark,light=sorted([luminance(a),luminance(b)])
    return (light+.05)/(dark+.05)
def unique(rows,key):need(len({r[key] for r in rows})==len(rows),'Duplicate '+key)
def validate(cat):
    need(cat.get('version')==1,'Unexpected catalog format')
    for field in ['covers','themes','templates']:need(len(cat[field])==20,'Expected exactly twenty '+field)
    for field in ['covers','themes']:
        need([x['index'] for x in cat[field]]==list(range(20)),'Incorrect stable indices: '+field)
        unique(cat[field],'title')
        need(all(x['title'].strip() and x['meaning'].strip() for x in cat[field]),'Unnamed choice or missing meaning')
    unique(cat['themes'],'id');min_ratio=100
    for theme in cat['themes']:
        for mode in ['light','dark']:
            colors=theme[mode]
            need(all(COLOR.fullmatch(colors[k]) for k in ['background','ink','muted','accent','edge','secondary']),'Malformed palette: '+theme['id'])
            for k in ['ink','muted','accent','secondary']:
                ratio=contrast(colors[k],colors['background']);min_ratio=min(min_ratio,ratio)
                need(ratio>=4.5,'Insufficient writing/control contrast: '+theme['id']+'/'+mode+'/'+k)
    for mode in ['light','dark']:need(len({t[mode]['background'] for t in cat['themes']})==20,'Duplicate paper appearance '+mode)
    unique(cat['templates'],'id');unique(cat['templates'],'title');unique(cat['templates'],'body');tasks=0
    for item in cat['templates']:
        body=item['body'];need(body.strip() and item['noteTitle'].strip() and item['description'].strip(),'Blank template')
        raw=body.encode('utf-16-le');length=len(raw)//2
        need(item['runs'],'No actual heading style in '+item['id'])
        pos=0;lines=[]
        for line in body.split('\n'):
            size=len(line.encode('utf-16-le'))//2
            lines.append((pos,pos+size+(1 if pos+size<length else 0),line));pos+=size+1
        for run in item['runs']:
            start,end=run['start'],run['end'];need(isinstance(start,int) and isinstance(end,int) and 0<=start<end<=length,'Invalid UTF16 span in '+item['id'])
            # Strict decoding fails on a split surrogate pair.
            raw[start*2:end*2].decode('utf-16-le')
            need(run['key']=='heading' and run['value']=='2' and any((start,end)==(a,b) and line.strip() for a,b,line in lines),'Template heading does not cover its actual paragraph: '+item['id'])
        task_lines=[x for x in body.split('\n') if x.startswith('- [ ] ')]
        need(bool(task_lines)==item['checklist'],'Task type/actual text mismatch in '+item['id']);tasks+=len(task_lines)
    need(tasks>0,'No real checklist template tasks')
    return min_ratio,tasks

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def png_size(path):
    f=path.open('rb');header=f.read(24);f.close()
    need(header[:8]==b'\x89PNG\r\n\x1a\n' and header[12:16]==b'IHDR','Not a PNG: '+str(path));return struct.unpack('>II',header[16:24])
def verify_assets():
    a=ROOT/'android/app/src/main/res/drawable-nodpi';i=ROOT/'ios/App/NotesArt.xcassets'
    for mode in ['light','dark']:
        for index in range(20):
            name=f'{mode}_expand_thumb_{index}'
            android=a/(name+'.png');ios=i/(name+'.imageset');entries=json.loads((ios/'Contents.json').read_text())['images'];actual=[x['filename'] for x in entries if x.get('filename')]
            need(len(actual)==1,'Ambiguous iOS artwork file '+name)
            size=png_size(android);size2=png_size(ios/actual[0]);need(size==size2 and sha(android)==sha(ios/actual[0]),'Native cover content differs '+name)
            need(size[0]>=176 and size[1]>=104,'Tiny or missing cover '+name)
            if index>=10:need(size[0]>=512 and size[1]>=300,'New cover below actual preview resolution '+name)
    vector=ROOT/'assets/icon/Grapsee-Notes-Gossamer-512.svg';need(sha(vector)==ICON_SHA,'Supplied original vector differs')
    tree=ET.parse(vector).getroot();need(tree.attrib.get('viewBox')=='0 0 512 512','Original icon artboard differs');tags=[x.tag.split('}')[-1] for x in tree.iter()]
    need(tags.count('path')==6777 and tags.count('linearGradient')==414 and not any(x in tags for x in ['image','script','foreignObject']),'Original vector unexpected object types')
    need(png_size(i/'AppIcon.appiconset/AppIcon-1024.png')==(1024,1024),'Missing real iOS icon')
    manifest=(ROOT/'android/app/src/main/AndroidManifest.xml').read_text();need('@mipmap/ic_launcher' in manifest and '@mipmap/ic_launcher_round' in manifest,'Launcher icon not registered')
    for density,n in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
        need(png_size(a.parent/f'mipmap-{density}/ic_launcher.png')==(n,n),'Wrong launcher density '+density)
    project=(ROOT/'ios/GrapseeNotes.xcodeproj/project.pbxproj').read_text()
    need(project.count('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;')==2 and 'Sources/NotesCore/Resources/note-personalization.json' in project,'iOS resource membership missing')
    print('20×2 actual cover assets, both platforms byte-identical; official 512px source icon and native derivatives verified')

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--catalog-only',action='store_true');parser.add_argument('--self-test',action='store_true');args=parser.parse_args()
    canonical=(ROOT/'catalogs/note-personalization.json').read_bytes()
    for path in ['android/app/src/main/assets/note-personalization.json','ios/Sources/NotesCore/Resources/note-personalization.json']:need((ROOT/path).read_bytes()==canonical,'Catalog diverges: '+path)
    cat=json.loads(canonical);ratio,tasks=validate(cat)
    if args.self_test:
        for mutate in [lambda x:x['covers'].pop(),lambda x:x['templates'][1].update(id=x['templates'][0]['id']),lambda x:x['themes'][0]['light'].update(ink=x['themes'][0]['light']['background']),lambda x:x['templates'][0]['runs'][0].update(end=999999)]:
            bad=copy.deepcopy(cat);mutate(bad)
            try:validate(bad)
            except ValueError:pass
            else:raise ValueError('Accepted deliberately damaged catalog')
        print('Negative catalog fixtures rejected')
    if not args.catalog_only:verify_assets()
    print(f'20 covers, 20 distinct paired palettes (minimum text contrast {ratio:.2f}:1), 20 distinct actual editable starter templates ({tasks} checklist tasks), canonical SHA256 {hashlib.sha256(canonical).hexdigest()}')
if __name__=='__main__':
    try:main()
    except (ValueError,KeyError,OSError,UnicodeError) as error:print('FAIL:',error,file=sys.stderr);sys.exit(1)
