"""Read original native PNG metadata. Never transform or recapture evidence."""
import math
import re
import struct
import zlib

PNG=b"\x89PNG\r\n\x1a\n"
TIFF_WIDTHS={1:1,2:1,3:2,4:4,5:8,6:1,7:1,8:2,9:4,10:8,11:4,12:8}

def _orientation(exif):
    if not 8<=len(exif)<=1024*1024 or exif[:2] not in (b"II",b"MM"):
        raise ValueError("Invalid native PNG eXIf TIFF header")
    endian="<" if exif[:2]==b"II" else ">"
    u16=lambda offset:struct.unpack_from(endian+"H",exif,offset)[0]
    u32=lambda offset:struct.unpack_from(endian+"I",exif,offset)[0]
    if u16(2)!=42:raise ValueError("Invalid native eXIf TIFF signature")
    start=u32(4)
    if start<8 or start+2>len(exif):raise ValueError("Invalid native eXIf primary IFD")
    count=u16(start);end=start+2+12*count
    if count==0 or end+4>len(exif):raise ValueError("Truncated native eXIf primary IFD")
    values=[]
    for offset in range(start+2,end,12):
        tag=u16(offset);kind=u16(offset+2);number=u32(offset+4)
        if kind not in TIFF_WIDTHS or number==0:raise ValueError("Invalid native eXIf field")
        size=TIFF_WIDTHS[kind]*number
        if size>4:
            content=u32(offset+8)
            if content<8 or content+size>len(exif):raise ValueError("Out-of-bounds native eXIf field")
        if tag==274:
            if kind!=3 or number!=1:raise ValueError("Malformed native eXIf orientation tag")
            values.append(u16(offset+8))
    next_ifd=u32(end)
    if next_ifd and not 8<=next_ifd<=len(exif)-2:raise ValueError("Out-of-bounds native eXIf next IFD")
    if len(values)!=1 or values[0] not in (1,6,8):raise ValueError("Missing, duplicate or unsupported native eXIf orientation")
    return values[0]

def inspect_png(path):
    data=path.read_bytes()
    if not 33<=len(data)<=128*1024*1024 or data[:8]!=PNG:raise ValueError("Invalid native PNG signature/size")
    pos=8;dims=None;orient=None;ended=False;has_idat=False
    while pos<len(data):
        if pos+12>len(data):raise ValueError("Truncated native PNG chunk")
        length=struct.unpack_from(">I",data,pos)[0];kind=data[pos+4:pos+8]
        body=pos+8;stop=body+length
        if stop+4>len(data):raise ValueError("Out-of-bounds native PNG chunk")
        payload=data[body:stop]
        if zlib.crc32(kind+payload)&0xffffffff!=struct.unpack_from(">I",data,stop)[0]:
            raise ValueError("Invalid native PNG chunk CRC")
        if dims is None:
            if kind!=b"IHDR" or length!=13:raise ValueError("Missing native PNG IHDR")
            dims=struct.unpack_from(">II",payload)
            if not all(0<x<=4096 for x in dims):raise ValueError("Invalid native PNG dimensions")
        elif kind==b"IHDR":raise ValueError("Duplicate native PNG IHDR")
        if kind==b"eXIf":
            if orient is not None:raise ValueError("Duplicate native PNG eXIf")
            orient=_orientation(payload)
        if kind==b"IDAT":has_idat=True
        if kind==b"IEND":
            if length or not has_idat or stop+4!=len(data):raise ValueError("Invalid native PNG IEND")
            ended=True;break
        pos=stop+4
    if not ended or dims is None:raise ValueError("Incomplete native PNG")
    return dims,orient,dims[::-1] if orient in (6,8) else dims

_NUMBER=r"[-+]?(?:[0-9]+(?:[.][0-9]+)?|[.][0-9]+)"
_MAIN=re.compile(r"^\s*Window \(Main\),[^\n]*?\{\{("+_NUMBER+r"),\s*("+_NUMBER+r")\},\s*\{("+_NUMBER+r"),\s*("+_NUMBER+r")\}\}\s*$",re.M)

def main_window(text):
    if not re.search(r"^Attributes:\s*Application,.*label: 'Grapsee Notes'\s*$",text,re.M):
        raise ValueError("Actual Grapsee Notes native hierarchy missing")
    windows=_MAIN.findall(text)
    if len(windows)!=1:raise ValueError("Missing or ambiguous actual main native Window")
    x,y,w,h=map(float,windows[0])
    if not all(math.isfinite(v) for v in (x,y,w,h)) or abs(x)>1 or abs(y)>1 or not 0<h<w<=4096:
        raise ValueError("Actual main native Window not landscape")
    return w,h

def native_landscape_dimensions(png,hierarchy):
    text=hierarchy.read_text(encoding="utf-8")
    if text.lstrip().startswith(("NO CANONICAL CAPTURE","NO ACCEPTED CANONICAL RESULT")):
        raise ValueError("Diagnostic hierarchy cannot satisfy canonical capture")
    encoded,orient,display=inspect_png(png)
    w,h=display;window_w,window_h=main_window(text)
    if not w>h:raise ValueError("Actual PNG display is not landscape")
    scale=(w/window_w+h/window_h)/2
    if not 1.5<=scale<=4 or abs(w-window_w*scale)>2 or abs(h-window_h*scale)>2:
        raise ValueError("Actual PNG display and main Window scale mismatch")
    return w,h,dict(encodedWidth=encoded[0],encodedHeight=encoded[1],
        nativeExifOrientation=orient,displayWidth=w,displayHeight=h,
        nativeWindowWidth=window_w,nativeWindowHeight=window_h,nativeDisplayScale=scale)
