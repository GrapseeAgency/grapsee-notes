#!/usr/bin/env python3
"""Build native vector resources from the licensed SVGs in an approved handover.

Usage: python3 tools/generate_grapsee_paper_icons.py /path/to/extracted/assets/icons
Uses only the supplied simple 24×24 geometry; no UI screenshot or new icon artwork.
"""
import json
import pathlib
import sys
import xml.etree.ElementTree as ET
from copy import deepcopy

REPO = pathlib.Path(__file__).resolve().parents[1]
SOURCE = pathlib.Path(sys.argv[1])
ANDROID = REPO / 'android/app/src/main/res/drawable'
IOS = REPO / 'ios/App/NotesArt.xcassets'
NS = 'http://schemas.android.com/apk/res/android'
SVG = 'http://www.w3.org/2000/svg'
NAV = {'FileText', 'Folder', 'Tag', 'LayoutGrid'}
ANDROID.mkdir(parents=True, exist_ok=True)
ET.register_namespace('android', NS)
ET.register_namespace('', SVG)

def fmt(x):
    return format(x, '.8g')

def path(node):
    """Convert SVG simple primitives exactly to VectorDrawable path commands."""
    tag = node.tag.rsplit('}', 1)[-1]
    if tag == 'path':
        return node.attrib['d']
    n = {k: float(v) for k,v in node.attrib.items() if k not in ('fill','stroke')}
    if tag == 'circle':
        x,y,r=n['cx'],n['cy'],n['r']
        return f'M{fmt(x+r)},{fmt(y)} A{fmt(r)},{fmt(r)} 0 1,0 {fmt(x-r)},{fmt(y)} A{fmt(r)},{fmt(r)} 0 1,0 {fmt(x+r)},{fmt(y)} Z'
    if tag == 'line':
        return f'M{fmt(n["x1"])},{fmt(n["y1"])} L{fmt(n["x2"])},{fmt(n["y2"])}'
    if tag == 'rect':
        x,y,w,h=[n.get(k,0) for k in ('x','y','width','height')]
        rx=min(w/2,n.get('rx',n.get('ry',0))); ry=min(h/2,n.get('ry',n.get('rx',0)))
        if rx==0 or ry==0:
            return f'M{fmt(x)},{fmt(y)} H{fmt(x+w)} V{fmt(y+h)} H{fmt(x)} Z'
        arc=f'A{fmt(rx)},{fmt(ry)} 0 0,1'
        return f'M{fmt(x+rx)},{fmt(y)} H{fmt(x+w-rx)} {arc} {fmt(x+w)},{fmt(y+ry)} V{fmt(y+h-ry)} {arc} {fmt(x+w-rx)},{fmt(y+h)} H{fmt(x+rx)} {arc} {fmt(x)},{fmt(y+h-ry)} V{fmt(y+ry)} {arc} {fmt(x+rx)},{fmt(y)} Z'
    raise ValueError(f'Unsupported SVG node: {tag}')

def render(source, name, stroke_width='1.85', fill_only=False):
    root = deepcopy(source)
    if fill_only:
        # These 4 designs specify the outer outline fill independently of the ink.
        if name != 'paper_icon_layoutgrid_fill':
            for n in list(root)[1:]: root.remove(n)
        root.attrib.update(fill='#000000', stroke='none')
        for n in root: n.attrib.pop('fill',None)
    else:
        root.attrib.update(stroke='#000000', **{'stroke-width':stroke_width})
        for n in root:
            if n.get('fill')=='currentColor': n.set('fill','#000000')
    vector = ET.Element('vector', {f'{{{NS}}}{k}':v for k,v in dict(width='24dp',height='24dp',viewportWidth='24',viewportHeight='24').items()})
    for n in root:
        attrs=dict(pathData=path(n),fillColor='#FF000000' if fill_only or n.get('fill')=='#000000' else '#00000000')
        if not fill_only and n.get('stroke')!='none':
            attrs.update(strokeColor='#FF000000',strokeWidth=stroke_width,strokeLineCap='round',strokeLineJoin='round')
        ET.SubElement(vector,'path',{f'{{{NS}}}{k}':v for k,v in attrs.items()})
    ET.indent(vector,space='    ')
    (ANDROID/(name+'.xml')).write_text(ET.tostring(vector,encoding='unicode')+'\n')
    imageset=IOS/(name+'.imageset');imageset.mkdir(exist_ok=True)
    (imageset/'icon.svg').write_text(ET.tostring(root,encoding='unicode')+'\n')
    (imageset/'Contents.json').write_text(json.dumps({'images':[{'filename':'icon.svg','idiom':'universal'}], 'info':{'author':'xcode','version':1}, 'properties':{'preserves-vector-representation':True,'template-rendering-intent':'template'}},indent=2)+'\n')

files=sorted(SOURCE.glob('*.svg'))
if len(files)!=130: raise SystemExit(f'Expected 130 supplied SVG utility icons; got {len(files)}')
for f in files:
    root=ET.parse(f).getroot()
    assert root.get('viewBox')=='0 0 24 24',f
    name='paper_icon_'+f.stem.lower()
    render(root,name)
    if f.stem in NAV:
        render(root,name+'_nav','1.75')
        render(root,name+'_fill',fill_only=True)
print(f'Generated {len(files)} utility icons and {len(NAV)*2} tab variants on each platform.')

# 09 and other supplied screens draw overflow as three circles in paint order,
# rather than one of the 130 utility SVGs. Normalise exact 20-unit editor
# dots (3.04 diameter, 5.4 pitch) into the standard 24-unit view box.
ellipsis = ET.Element(f'{{{SVG}}}svg', {'viewBox':'0 0 24 24','width':'24','height':'24','fill':'none','stroke':'currentColor','stroke-width':'1.85','stroke-linecap':'round','stroke-linejoin':'round'})
for x in ('5.52','12','18.48'):
    ET.SubElement(ellipsis, f'{{{SVG}}}circle', {'cx':x,'cy':'12','r':'1.824','fill':'currentColor','stroke':'none'})
render(ellipsis, 'paper_icon_ellipsis')
# Non-reference runtime state: retain the supplied eye paths and add the
# conventional visible diagonal slash for hidden layers (no color-only cue).
eye_off = ET.parse(SOURCE/'Eye.svg').getroot()
ET.SubElement(eye_off,f'{{{SVG}}}path',{'d':'M3 3L21 21'})
render(eye_off,'paper_icon_eyeoff')
print('Generated 2 additional state icons: measured overflow and hidden-layer EyeOff.')
