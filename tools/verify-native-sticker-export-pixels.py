#!/usr/bin/env python3
"""Independent real Android ordinary-note sticker export pixel verifier.

Reads only the actual sealed native receipt's saved placement JSON, exact
embedded original-source PNGs and actual exported PDF/PNG. Native receipt/run
attribution must be verified separately. No expected raster or native image is
generated. For each genuine source, select opaque stable interior markers,
derive their expected positions under persisted body-width translation, uniform
scale and clockwise rotation, then measure actual pixels; a common unknown
vertical origin accommodates real text wrapping/pagination. This is a geometry
and source-identity gate, NOT exact full image or reference parity.

--self-test exercises this verifier with explicitly synthetic, temporary
positive/negative rasters only; it is never native evidence.
"""
from __future__ import annotations
import argparse, base64, hashlib, io, json, math, pathlib, subprocess, tempfile
from dataclasses import dataclass
from typing import Any
import numpy as np
from PIL import Image

EXPECTED = {
    "sheet:a2a698409759f5014234ed2f2cb39a2193c9f8c300b8f02f735e7265c6f51f12:r01c01": (
        "Snowboarding kitten",
        "0809f7927318c12c1357b2d8224291ef38ed5e5eb3bbbbdab3a19fd541b51355",
        (220,216), "diagnostic-sticker-winter-source.png"
    ),
    "sheet:4f46ffd77aff7d6e7139d3e991f4f76bdd6748b721e190a1fad425663b60527b:r01c01": (
        "Clownfish and anemone",
        "6bb4d50b54dbb0543d0900aea55b86b82ac741009d4e1070fa52f6b9d6d43172",
        (227,208), "diagnostic-sticker-marine-source.png"
    ),
}

# These are marker thresholds, not visual-accuracy percentages. Opaque flat
# interiors avoid interpolation seams, and the actual native render can have
# small PDF color-conversion differences. Negative tests must reject a wrong
# source, missing art, wrong rotation/scale and lost relative placement.
MIN_MARKERS = 30
MAX_MEAN = 14.0
MAX_MEDIAN = 9.0
GOOD_MARKER_ERROR = 22.0
MIN_GOOD_FRACTION = .80
MAX_INDIVIDUAL_ORIGIN_DISTANCE = 2
MAX_SAVED_ITEMS = 64

class VerificationError(Exception):
    pass

def require(value, message):
    if not value:
        raise VerificationError(message)

def sha(data):
    return hashlib.sha256(data).hexdigest()

@dataclass
class Placement:
    id: str
    catalog: str
    title: str
    digest: str
    art: np.ndarray
    cx: float
    cy: float
    width: float
    rotation: float
    @property
    def height(self):
        return self.width * self.art.shape[0]/self.art.shape[1]
    @property
    def bottom(self):
        a=math.radians(self.rotation)
        return self.cy+(self.width*abs(math.sin(a))+self.height*abs(math.cos(a)))/2
    def extent(self):
        a=math.radians(self.rotation)
        return ((self.width*abs(math.cos(a))+self.height*abs(math.sin(a)))/2,
                (self.width*abs(math.sin(a))+self.height*abs(math.cos(a)))/2)

def load_placements(evidence: pathlib.Path) -> list[Placement]:
    data=json.loads((evidence/"diagnostic-sticker-placement-final.json").read_text(encoding="utf-8"))
    require(isinstance(data,list) and len(data)==2,"Expected exactly two actual saved native sticker placements")
    result=[]
    for item in data:
        art=item["art"]; catalog=art["catalogId"]
        require(catalog in EXPECTED,"Unexpected original catalog identity")
        title,digest,dims,srcfile=EXPECTED[catalog]
        require(art["title"]==title and art["sha256"]==digest,"Source identity/title/digest changed")
        try:
            embedded=base64.b64decode(art["data"],validate=True)
        except Exception as e:
            raise VerificationError("Invalid saved embedded PNG") from e
        require(sha(embedded)==digest,"Saved artwork content hash differs from approved actual starter art")
        source=(evidence/srcfile).read_bytes()
        require(source==embedded and sha(source)==digest,"Native proof source PNG is not the exact embedded approved source")
        with Image.open(io.BytesIO(source)) as image:
            require(image.mode=="RGBA" and image.size==dims and tuple([art["pixelWidth"],art["pixelHeight"]])==dims,
                    "Actual native source dimensions/alpha differ from approved asset")
            pixels=np.array(image)
        v=[item[k] for k in ("centerX","centerY","width","rotationDegrees")]
        require(all(type(x) in (int,float) and math.isfinite(x) for x in v),"Nonfinite actual geometry")
        p=Placement(item["id"],catalog,title,digest,pixels,*v)
        hx,hy=p.extent()
        require(.05<=p.width<=1 and -180<=p.rotation<180 and p.cx-hx>=-1e-8 and p.cx+hx<=1+1e-8 and
                p.cy-hy>=-1e-8 and p.bottom<=16+1e-8,"Saved placement outside actual normalized drawing bounds")
        result.append(p)
    require(len({p.id for p in result})==2 and len({p.catalog for p in result})==2,
            "Duplicate placement or original art identity")
    return result

def covered_by_later(px,py,items,body_width):
    """Exclude actual opaque/near-opaque later art that would obscure markers."""
    for p in items:
        a=math.radians(p.rotation)
        dx=px/body_width-p.cx;dy=py/body_width-p.cy
        x=math.cos(a)*dx+math.sin(a)*dy
        y=-math.sin(a)*dx+math.cos(a)*dy
        u=np.floor((x/p.width+.5)*p.art.shape[1]).astype(int)
        v=np.floor((y/p.height+.5)*p.art.shape[0]).astype(int)
        inside=(u>=0)&(u<p.art.shape[1])&(v>=0)&(v<p.art.shape[0])
        overlap=np.zeros_like(inside)
        overlap[inside]=p.art[v[inside],u[inside],3]>16
        yield overlap

def marker_set(p, later, body_width):
    art=p.art.astype(np.int16);rgb=art[:,:,:3];alpha=art[:,:,3]
    h,w=alpha.shape
    # Stable 5x5 or 7x7 original interior at source resolution. Require true
    # opaque art and avoid near-white paper/background. Use spatial cells to
    # avoid scoring the same solid patch many times.
    valid=(alpha>=250)
    spread=np.zeros((h,w),np.int16)
    padded=np.pad(art,((3,3),(3,3),(0,0)),mode="constant")
    for dy in (-3,-2,-1,0,1,2,3):
        for dx in (-3,-2,-1,0,1,2,3):
            q=padded[3+dy:3+dy+h,3+dx:3+dx+w]
            valid &= q[:,:,3]>=250
            spread=np.maximum(spread,np.max(np.abs(q[:,:,:3]-rgb),axis=2))
    chroma=rgb.max(2)-rgb.min(2)
    white_distance=np.sum(255-rgb,axis=2)
    valid &= (spread<=28)&(chroma>=18)&(white_distance>=105)
    ys,xs=np.where(valid)
    require(len(xs)>MIN_MARKERS,"Insufficient distinctive opaque source marker pixels")
    a=math.radians(p.rotation);scale=p.width*body_width/w
    dx=(xs+.5-w/2)*scale;dy=(ys+.5-h/2)*scale
    target_x=p.cx*body_width+math.cos(a)*dx-math.sin(a)*dy
    target_y=p.cy*body_width+math.sin(a)*dx+math.cos(a)*dy
    keep=np.ones(len(xs),bool)
    for mask in covered_by_later(target_x,target_y,later,body_width):keep &= ~mask
    ix=np.floor(target_x).astype(int);iy=np.floor(target_y).astype(int)
    keep &=(ix>=0)&(ix<body_width)&(iy>=0)
    ys,xs,ix,iy=ys[keep],xs[keep],ix[keep],iy[keep]
    require(len(xs)>=MIN_MARKERS,"Actual later stickers occlude too many source markers")
    # Choose one robust colored pixel in each source spatial cell, preserving
    # multiple distinct silhouettes/colors. A second pixel per cell is
    # accepted only far enough from the first. Deduplicate destination pixels.
    grid=12;selected=[];seen=set()
    bycell=collections_bycell=np.floor(ys*grid/h).astype(int)*grid+np.floor(xs*grid/w).astype(int)
    for cell in sorted(set(int(x) for x in bycell)):
        ids=np.flatnonzero(bycell==cell)
        # Select highest chroma/white-distance and most stable actual source.
        score=(chroma[ys[ids],xs[ids]].astype(float)*1.2
               +white_distance[ys[ids],xs[ids]].astype(float)*.12
               -spread[ys[ids],xs[ids]].astype(float)*2.0)
        order=ids[np.argsort(-score,kind="stable")]
        for k in order:
            key=(int(ix[k]),int(iy[k]))
            if key in seen:continue
            selected.append(int(k));seen.add(key);break
    require(len(selected)>=MIN_MARKERS,"Insufficient spatially distinct actual source markers")
    ids=np.asarray(selected,int)
    return ix[ids],iy[ids],rgb[ys[ids],xs[ids]].astype(np.int16)

def measure_art_pixels(actual_rgb, items, body_width, label):
    require(isinstance(actual_rgb,np.ndarray) and actual_rgb.ndim==3 and actual_rgb.shape[2]==3,
            "Actual export raster must have RGB pixels")
    actual=actual_rgb.astype(np.int16)
    require(actual.shape[1]==body_width,"Actual export writing width changed")
    board_height=math.ceil(min(16,max(p.bottom for p in items)+.025)*body_width)
    require(board_height>0 and board_height<=actual.shape[0],"Saved board cannot fit actual exported raster")
    candidates=np.arange(actual.shape[0]-board_height+1,dtype=int)
    sets=[]
    for i,p in enumerate(items):
        xs,ys,expected=marker_set(p,items[i+1:],body_width)
        require(ys.max()<board_height,"Source marker outside model region")
        # Actual pixel sample at the model-calculated transformed coordinate;
        # only board vertical origin is unknown. No synthesized expected image.
        samples=actual[candidates[:,None]+ys[None,:],xs[None,:],:]
        errors=np.mean(np.abs(samples-expected[None,:,:]),axis=2)
        sets.append((p,errors))
    combined=np.mean(np.stack([errs.mean(axis=1) for _,errs in sets]),axis=0)
    best=int(np.argmin(combined));board_top=int(candidates[best])
    reports=[]
    failures=[]
    for p,errs in sets:
        e=errs[best];indiv=int(candidates[np.argmin(errs.mean(1))])
        avg=float(np.mean(e));median=float(np.median(e));fraction=float(np.mean(e<=GOOD_MARKER_ERROR))
        r=dict(placementId=p.id,sourceId=p.catalog,sourceSHA256=p.digest,actualMarkerCount=len(e),
               meanChannelAbsError=round(avg,3),medianChannelAbsError=round(median,3),
               withinMarkerTolerance=round(fraction,4),independentBestOrigin=indiv,
               actualCommonOrigin=board_top)
        reports.append(r)
        if avg>MAX_MEAN or median>MAX_MEDIAN or fraction<MIN_GOOD_FRACTION:
            failures.append(f"{p.title}: actual source/geometry marker error")
        if abs(indiv-board_top)>MAX_INDIVIDUAL_ORIGIN_DISTANCE:
            failures.append(f"{p.title}: no consistent shared note region")
    return dict(label=label,bodyWidth=body_width,modelBoardHeight=board_height,actualRows=actual.shape[0],
                commonRegionTop=board_top,items=reports,passed=not failures,failures=failures)

def png_raster(path):
    with Image.open(path) as im:
        require(im.format=="PNG" and im.width==1000 and 1<=im.height<=4096,"Wrong actual Android note PNG export dimensions")
        return np.array(im.convert("RGB"))[:,58:942,:],dict(sha256=sha(path.read_bytes()),size=list(im.size))

def pdf_raster(path):
    data=path.read_bytes();require(data.startswith(b"%PDF-"),"Expected actual PDF export bytes")
    with tempfile.TemporaryDirectory(prefix="paper-sticker-pdf-") as d:
        pre=pathlib.Path(d)/"page"
        subprocess.run(["pdftoppm","-r","72","-png",str(path),str(pre)],
                       check=True,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
        paths=sorted(pathlib.Path(d).glob("page-*.png"),key=lambda x:int(x.stem.split("-")[-1]))
        require(paths and len(paths)<=500,"Invalid actual PDF page set")
        pages=[]
        for p in paths:
            with Image.open(p) as im:
                require(im.size==(595,842),"Unexpected actual Android PDF page dimensions")
                pages.append(np.array(im.convert("RGB"))[38:804,38:557,:])
        # Actual Android sticker drawing clips each consecutive portion into
        # the native PDF inner-page height; concatenate those inner strips.
        return np.concatenate(pages,axis=0),dict(sha256=sha(data),pageSize=[595,842],pageCount=len(pages))

def verify(evidence,png,pdf):
    items=load_placements(evidence)
    p,pmeta=png_raster(png);q,qmeta=pdf_raster(pdf)
    a=measure_art_pixels(p,items,884,"Actual Android PNG")
    b=measure_art_pixels(q,items,519,"Actual Android PDF raster")
    a["artifact"]=pmeta;b["artifact"]=qmeta
    return dict(scope="Actual export marker evidence; native run/proof provenance must be independently verified",
                expectedSourceCount=2,png=a,pdf=b,passed=a["passed"] and b["passed"])

def self_test(starter):
    # This produces ONLY in-memory synthetic verifier unit fixtures, NOT
    # native evidence. Positive composed source and actual corrupted cases.
    assets=[]
    for catalog,(title,digest,dims,name) in EXPECTED.items():
        path=starter/"art"/(digest+".png");raw=path.read_bytes()
        require(sha(raw)==digest,"Self-test exact original starter art missing")
        assets.append(np.array(Image.open(io.BytesIO(raw)).convert("RGBA")))
    ids=list(EXPECTED)
    p=Placement("synthetic-one",ids[0],EXPECTED[ids[0]][0],EXPECTED[ids[0]][1],assets[0],.48,.28,.31,37)
    q=Placement("synthetic-two",ids[1],EXPECTED[ids[1]][0],EXPECTED[ids[1]][1],assets[1],.52,.79,.25,0)
    from dataclasses import replace
    def synthetic(items,w,top):
        # Independent PIL affine inverse map for synthetic verifier tests.
        canvas=Image.new("RGBA",(w,top+math.ceil(w*max(x.bottom for x in [p,q]))+w//2),(255,255,255,255))
        for item in items:
            h0,w0=item.art.shape[:2];scale=item.width*w/w0;a=math.radians(item.rotation)
            c=math.cos(a)/scale;s=math.sin(a)/scale;x=item.cx*w;y=top+item.cy*w
            matrix=(c,s,w0/2-c*x-s*y,-s,c,h0/2+s*x-c*y)
            layer=Image.fromarray(item.art).transform(canvas.size,Image.Transform.AFFINE,matrix,
                           resample=Image.Resampling.BILINEAR,fillcolor=(0,0,0,0))
            canvas.alpha_composite(layer)
        return np.array(canvas.convert("RGB"))
    reports=[]
    for w in (884,519):
        top=151;items=[p,q]
        good=measure_art_pixels(synthetic(items,w,top),items,w,"Synthetic positive")
        require(good["passed"] and abs(good["commonRegionTop"]-top)<=2, f"Synthetic positive failed: {good}")
        badsets={
            "wrong relative origin":[p,replace(q,cy=q.cy+.1)],
            "wrong source":[p,replace(q,art=assets[0])],
            "missing marine":[p],
            "wrong rotation":[replace(p,rotation=0),q],
            "wrong scale":[replace(p,width=p.width*.65),q],
        }
        for name,actual in badsets.items():
            result=measure_art_pixels(synthetic(actual,w,top),items,w,"Synthetic negative "+name)
            require(not result["passed"], f"Verifier accepted synthetic {name}: {result}")
        reports.append(dict(bodyWidth=w,positive=good,negativesRejected=list(badsets)))
    return dict(scope="Synthetic verifier unit tests only, NOT native output",passed=True,tests=reports)

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--evidence-dir",type=pathlib.Path)
    parser.add_argument("--png",type=pathlib.Path)
    parser.add_argument("--pdf",type=pathlib.Path)
    parser.add_argument("--self-test",type=pathlib.Path,metavar="ACTUAL_STARTER_CATALOG_DIR")
    parser.add_argument("--output",type=pathlib.Path)
    args=parser.parse_args()
    if args.self_test:
        result=self_test(args.self_test)
    else:
        require(args.evidence_dir is not None,"Actual evidence directory required")
        result=verify(args.evidence_dir,args.png or args.evidence_dir/"diagnostic-export-Sticker-QA.png",
                      args.pdf or args.evidence_dir/"diagnostic-export-Sticker-QA.pdf")
    output=json.dumps(result,indent=2)+"\n"
    if args.output:args.output.write_text(output)
    print(output,end="")
    if not result["passed"]:raise SystemExit(1)
