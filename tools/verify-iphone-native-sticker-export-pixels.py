#!/usr/bin/env python3
"""Independent actual iPhone ordinary-note sticker export geometry/pixel gate.

Uses the unchanged verified Android source-art/marker math only; iPhone export
coordinates are from actual PaperNoteExport: 612px PNG/PDF, body=540 at x36,
PNG text container height <=8192, PDF 612x792/36px margins, per-page sticker
raster slices at 640. For the actual two-art board (must fit one 640 slice),
require both original sources in the SAME actual PDF page, same shared board
origin, and actual PNG proof. Never concatenate pages or generate a reference
raster in actual mode. Native receipt/run attribution is checked separately.

--self-test is explicitly synthetic verifier testing only, never native proof.
"""
from __future__ import annotations
import argparse, hashlib, importlib.util, io, json, math, pathlib, subprocess, sys, tempfile, zlib
from dataclasses import replace
import numpy as np
from PIL import Image

HERE=pathlib.Path(__file__).resolve().parent
BASE=HERE/'verify-native-sticker-export-pixels.py'
BASE_SHA='9bb6b939ad7abfdc552584d3aaff9b66f62636b2236a95a970755652af251509'
assert hashlib.sha256(BASE.read_bytes()).hexdigest()==BASE_SHA, 'Exact approved source marker helper changed'
spec=importlib.util.spec_from_file_location('paper_exact_shared_sticker_markers',BASE)
core=importlib.util.module_from_spec(spec);sys.modules[spec.name]=core;spec.loader.exec_module(core)
require=core.require;sha=core.sha;Placement=core.Placement
BODY=540;MARGIN=36;PAGE_WIDTH=612;PAGE_HEIGHT=792;PDF_SLICE=640;MAX_PNG_HEIGHT=8192;MAX_EXPORT_BYTES=32*1024*1024

def board_height(items):
    height=math.ceil(min(16,max(p.bottom for p in items)+.025)*BODY)
    require(0<height<=PDF_SLICE,'Actual two-art board exceeds one real iPhone PDF sticker slice; multipage board needs a separate verified source mapping instead of guessing')
    return height

def png_proof(path,items):
    raw=path.read_bytes();require(0<len(raw)<=MAX_EXPORT_BYTES,'iPhone PNG export byte limit')
    with Image.open(io.BytesIO(raw)) as im:
        require(im.format=='PNG' and im.width==PAGE_WIDTH and 200<=im.height<=MAX_PNG_HEIGHT,'Wrong actual iPhone note PNG geometry')
        rgb=np.array(im.convert('RGB'))[MARGIN:im.height-MARGIN,MARGIN:PAGE_WIDTH-MARGIN,:]
        meta={'sha256':sha(raw),'size':list(im.size)}
    report=core.measure_art_pixels(rgb,items,BODY,'Actual iPhone PNG')
    report['artifact']=meta;report['pageMargin']=MARGIN
    report['actualFullImageBoardTop']=report['commonRegionTop']+MARGIN
    return report

def pdf_proof(path,items):
    raw=path.read_bytes();require(raw.startswith(b'%PDF-') and 0<len(raw)<=MAX_EXPORT_BYTES,'Expected actual bounded iPhone PDF bytes')
    results=[]
    with tempfile.TemporaryDirectory(prefix='paper-iphone-sticker-pdf-') as d:
        prefix=pathlib.Path(d)/'page'
        subprocess.run(['pdftoppm','-r','72','-png',str(path),str(prefix)],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
        pages=sorted(pathlib.Path(d).glob('page-*.png'),key=lambda p:int(p.stem.split('-')[-1]))
        require(1<=len(pages)<=180,'Invalid actual iPhone PDF page count')
        for index,page in enumerate(pages,1):
            with Image.open(page) as im:
                require(im.size==(PAGE_WIDTH,PAGE_HEIGHT),'Unexpected actual iPhone PDF page dimensions')
                rgb=np.array(im.convert('RGB'))[MARGIN:PAGE_HEIGHT-MARGIN,MARGIN:PAGE_WIDTH-MARGIN,:]
            result=core.measure_art_pixels(rgb,items,BODY,f'Actual iPhone PDF page {index}')
            result['actualPageNumber']=index;result['actualFullPageBoardTop']=result['commonRegionTop']+MARGIN
            results.append(result)
    good=[r for r in results if r['passed']]
    # One complete true board page is expected in this two-art fixture.
    # Splitting independent source evidence over pages, duplicating the full
    # board, or accepting one source on each page is not sufficient.
    best=min(results,key=lambda r:sum(x['meanChannelAbsError'] for x in r['items']))
    return dict(label='Actual iPhone PDF',bodyWidth=BODY,pageMargin=MARGIN,modelBoardHeight=board_height(items),
        matchingPageNumbers=[x['actualPageNumber'] for x in good],
        matchedPage=good[0] if len(good)==1 else None,
        bestPage=best if len(good)!=1 else None,
        pageResults=[dict(page=r['actualPageNumber'],passed=r['passed'],meanChannelErrors=[x['meanChannelAbsError'] for x in r['items']]) for r in results],
        artifact=dict(sha256=sha(raw),pageSize=[PAGE_WIDTH,PAGE_HEIGHT],pageCount=len(results)),
        passed=len(good)==1,failures=[] if len(good)==1 else ['Expected exactly one actual PDF page with both authenticated sources and one common board origin'])

def verify(evidence,png,pdf):
    items=core.load_placements(evidence);height=board_height(items)
    a=png_proof(png,items);b=pdf_proof(pdf,items)
    return dict(scope='Actual iPhone export marker evidence only; actual native run and durable proof attribution independently required',
        sourceMarkerCoreSHA256=BASE_SHA,expectedSourceCount=2,bodyWidth=BODY,modelBoardHeight=height,png=a,pdf=b,passed=a['passed'] and b['passed'])

# Synthetic-only helper: emit lossless, independently constructed test PDF
# pages from test-only rasters. No dependency on an Apple/app renderer and no
# use in actual mode. This specifically exercises real Poppler page rasterization.
def synthetic_pdf(path,images):
    objects={};page_ids=[]
    for index,im in enumerate(images):
        require(im.size==(PAGE_WIDTH,PAGE_HEIGHT),'Synthetic PDF page dimensions')
        rgb=im.convert('RGB');page=3+index*3;content=page+1;image=page+2;page_ids.append(page)
        stream=zlib.compress(rgb.tobytes())
        objects[image]=f'<< /Type /XObject /Subtype /Image /Width {PAGE_WIDTH} /Height {PAGE_HEIGHT} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length {len(stream)} >>\nstream\n'.encode()+stream+b'\nendstream'
        command=f'q {PAGE_WIDTH} 0 0 {PAGE_HEIGHT} 0 0 cm /Img Do Q\n'.encode()
        objects[content]=f'<< /Length {len(command)} >>\nstream\n'.encode()+command+b'endstream'
        objects[page]=f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {PAGE_WIDTH} {PAGE_HEIGHT}] /Resources << /XObject << /Img {image} 0 R >> >> /Contents {content} 0 R >>'.encode()
    objects[1]=b'<< /Type /Catalog /Pages 2 0 R >>'
    kids=' '.join(f'{n} 0 R' for n in page_ids)
    objects[2]=f'<< /Type /Pages /Count {len(page_ids)} /Kids [{kids}] >>'.encode()
    out=io.BytesIO();out.write(b'%PDF-1.4\n%\xe2\xe3\xcf\xd3\n');offset=[0]
    for number in range(1,len(objects)+1):
        offset.append(out.tell());out.write(f'{number} 0 obj\n'.encode()+objects[number]+b'\nendobj\n')
    xref=out.tell();out.write(f'xref\n0 {len(offset)}\n0000000000 65535 f \n'.encode())
    for n in offset[1:]:out.write(f'{n:010d} 00000 n \n'.encode())
    out.write(f'trailer\n<< /Size {len(offset)} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n'.encode());path.write_bytes(out.getvalue())

def self_test(starter):
    arrays=[];ids=list(core.EXPECTED)
    for catalog in ids:
        title,digest,dims,_=core.EXPECTED[catalog];raw=(starter/'art'/(digest+'.png')).read_bytes()
        require(sha(raw)==digest,'Synthetic verifier test exact authorized source unavailable')
        with Image.open(io.BytesIO(raw)) as im:require(im.size==dims and im.mode=='RGBA','Synthetic test source dimensions');arrays.append(np.array(im))
    p=Placement('synthetic-winter',ids[0],core.EXPECTED[ids[0]][0],core.EXPECTED[ids[0]][1],arrays[0],.48,.28,.31,37)
    q=Placement('synthetic-marine',ids[1],core.EXPECTED[ids[1]][0],core.EXPECTED[ids[1]][1],arrays[1],.52,.79,.25,0)
    items=[p,q];height=board_height(items);reports=[]
    def render(shown,page_height,top,bg):
        # Independent affine inverse map for synthetic verifier testing only.
        board=Image.new('RGBA',(PAGE_WIDTH,page_height),bg+(255,))
        for art in shown:
            h0,w0=art.art.shape[:2];scale=art.width*BODY/w0;a=math.radians(art.rotation)
            c=math.cos(a)/scale;s=math.sin(a)/scale;x=MARGIN+art.cx*BODY;y=top+art.cy*BODY
            matrix=(c,s,w0/2-c*x-s*y,-s,c,h0/2+s*x-c*y)
            layer=Image.fromarray(art.art).transform(board.size,Image.Transform.AFFINE,matrix,resample=Image.Resampling.BILINEAR,fillcolor=(0,0,0,0))
            board.alpha_composite(layer)
        return board.convert('RGB')
    bad={'wrong relative origin':[p,replace(q,cy=q.cy+.1)],'wrong source':[p,replace(q,art=arrays[0])],
         'missing marine':[p],'wrong rotation':[replace(p,rotation=0),q],'wrong scale':[replace(p,width=p.width*.65),q],'blank':[]}
    with tempfile.TemporaryDirectory(prefix='paper-iphone-sticker-verifier-selftest-') as d:
        png=pathlib.Path(d)/'synthetic.png';pdf=pathlib.Path(d)/'synthetic.pdf'
        for bg,label in [((254,250,247),'warm'),((18,17,33),'dark')]:
            pngTop=163;pageTop=109
            render(items,920,pngTop,bg).save(png)
            blank=render([],PAGE_HEIGHT,0,bg)
            synthetic_pdf(pdf,[blank,render(items,PAGE_HEIGHT,pageTop,bg)])
            a=png_proof(png,items);b=pdf_proof(pdf,items)
            require(a['passed'] and abs(a['actualFullImageBoardTop']-pngTop)<=2,'Synthetic PNG positive failed')
            require(b['passed'] and b['matchingPageNumbers']==[2] and abs(b['matchedPage']['actualFullPageBoardTop']-pageTop)<=2,'Synthetic PDF positive failed')
            negative=[]
            for title,shown in bad.items():
                render(shown,920,pngTop,bg).save(png);synthetic_pdf(pdf,[blank,render(shown,PAGE_HEIGHT,pageTop,bg)])
                require(not png_proof(png,items)['passed'],'Synthetic PNG false accept '+title)
                require(not pdf_proof(pdf,items)['passed'],'Synthetic PDF false accept '+title)
                negative.append(title)
            synthetic_pdf(pdf,[render([p],PAGE_HEIGHT,pageTop,bg),render([q],PAGE_HEIGHT,pageTop,bg)])
            require(not pdf_proof(pdf,items)['passed'],'Synthetic inter-page split false accept')
            synthetic_pdf(pdf,[render(items,PAGE_HEIGHT,pageTop,bg),render(items,PAGE_HEIGHT,pageTop,bg)])
            require(not pdf_proof(pdf,items)['passed'],'Synthetic duplicate board pages false accept')
            reports.append(dict(theme=label,positivePNG=a,positivePDF=b,negativeBothRejected=negative,additionalPDFNegativesRejected=['split across pages','duplicate entire board']))
    return dict(scope='Synthetic independent verifier tests only, NOT native iPhone output',bodyWidth=BODY,modelBoardHeight=height,tests=reports,passed=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--evidence-dir',type=pathlib.Path);parser.add_argument('--png',type=pathlib.Path);parser.add_argument('--pdf',type=pathlib.Path)
    parser.add_argument('--self-test',type=pathlib.Path,metavar='ACTUAL_STARTER_CATALOG_DIR');parser.add_argument('--output',type=pathlib.Path);args=parser.parse_args()
    if args.self_test:result=self_test(args.self_test)
    else:
        require(args.evidence_dir is not None,'Actual iPhone evidence directory required')
        result=verify(args.evidence_dir,args.png or args.evidence_dir/'diagnostic-export-Sticker-QA.png',args.pdf or args.evidence_dir/'diagnostic-export-Sticker-QA.pdf')
    output=json.dumps(result,indent=2)+'\n'
    if args.output:args.output.write_text(output)
    print(output,end='')
    if not result['passed']:raise SystemExit(1)
