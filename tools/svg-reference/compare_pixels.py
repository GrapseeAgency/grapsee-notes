"""Render two known local test SVGs with librsvg/Cairo, independent of app code.
Usage: python3 compare_pixels.py curves.svg generated.svg
Requires system librsvg-2, libcairo, and libgobject, not a phone or an APK.
"""
import ctypes as c
import ctypes.util
import sys
from pathlib import Path
def library(name): return c.CDLL(ctypes.util.find_library(name))
def bind(lib,name,result,*args):
    fn=getattr(lib,name);fn.restype=result;fn.argtypes=args;return fn
p,i,u=c.c_void_p,c.c_int,c.c_size_t
svg,cairo,g=map(library,('rsvg-2','cairo','gobject-2.0'))
load=bind(svg,'rsvg_handle_new_from_data',p,c.c_char_p,u,p)
draw=bind(svg,'rsvg_handle_render_cairo',i,p,p)
surface=bind(cairo,'cairo_image_surface_create',p,i,i,i);context=bind(cairo,'cairo_create',p,p)
scale=bind(cairo,'cairo_scale',None,p,c.c_double,c.c_double);flush=bind(cairo,'cairo_surface_flush',None,p)
data=bind(cairo,'cairo_image_surface_get_data',p,p);stride=bind(cairo,'cairo_image_surface_get_stride',i,p)
free=bind(g,'g_object_unref',None,p);destroy=bind(cairo,'cairo_destroy',None,p);discard=bind(cairo,'cairo_surface_destroy',None,p)
def render(path):
    raw=Path(path).read_bytes(); assert len(raw)<65536
    h=load(raw,len(raw),None); assert h
    s=surface(0,512,512);ctx=context(s)
    try:
        scale(ctx,4,4);assert draw(h,ctx);flush(s)
        return c.string_at(data(s),stride(s)*512)
    finally: destroy(ctx);discard(s);free(h)
a,b=map(render,sys.argv[1:]);assert len(a)==len(b)==512*512*4
ink=sum(v!=0 for v in a[3::4]);assert 50000<ink<200000,ink
d=[abs(x-y) for x,y in zip(a,b)]
different=sum(max(d[n:n+4])>8 for n in range(0,len(a),4))
mae=sum(d)/len(d)
print(f"512x512 ARGB; ink pixels={ink}, pixels with channel delta>8={different}, channel MAE={mae:.6f}, max delta={max(d)}")
assert different<1000 and mae<0.15, "Substantial SVG rendering drift"
