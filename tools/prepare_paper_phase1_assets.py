#!/usr/bin/env python3
"""Reproduce the four-screen Paper raster assets from the approved extracted handover.

Only illustration windows and artwork are used, never a mock-up as runtime UI.
Home-detail crops include opaque paper; independently isolate each theme. Corners
of the supplied book and thumbnail crops are cleared to match their silhouettes.
Use Pillow, NumPy, and SciPy; no network, no source-image modification.
"""
from pathlib import Path
import argparse
import json
import shutil
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

ILLUSTRATIONS = (
    "book0L", "book0D", "book1L", "book1D", "crop0L", "crop0D",
    "crop1L", "crop1D",
    *(f"f{i}" for i in range(9)), "k0", "p2", "p3"
)

def background_estimate(rgb):
    edge = np.concatenate((rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]))
    return np.median(edge, axis=0)

def isolate_home(im, name):
    rgb = np.asarray(im.convert("RGB"), dtype=np.float32)
    bg = background_estimate(rgb)
    difference = np.max(np.abs(rgb - bg), axis=-1)
    # The flat-light/dark reference paper is slightly textured. Remove only
    # low-contrast background noise, while preserving antialiased ink edges.
    alpha = np.clip((difference - 7.0) / 32.0, 0, 1)
    if name == "sleeping-kitten":
        # The light kitten's cream fur and the book pages match the paper in
        # places. Keep enclosed pale artwork; do not erase its interior.
        enclosed = ndimage.binary_fill_holes(ndimage.binary_closing(difference > 15))
        alpha[ndimage.binary_erosion(enclosed)] = 1.0
    # No rectangular backdrop. Unmatte partially covered pixels to prevent a
    # light/dark halo when composited onto the actual native paper.
    recovered = bg + (rgb - bg) / np.maximum(alpha[..., None], 1e-5)
    rgba = np.concatenate((np.clip(recovered,0,255), alpha[..., None]*255), axis=-1)
    rgba[alpha == 0, :3] = 0
    return Image.fromarray(np.round(rgba).astype(np.uint8))

def rounded_art(im, r):
    im = im.convert("RGBA")
    w,h = im.size
    # High-res silhouette; keep the supplied art and its exact geometry.
    mask=Image.new("L",(w*4,h*4),0)
    ImageDraw.Draw(mask).rounded_rectangle((0,0,w*4-1,h*4-1),radius=r*4,fill=255)
    im.putalpha(mask.resize(im.size, Image.Resampling.LANCZOS))
    return im

def save_both(repo, name, im):
    android = repo/"android/app/src/main/res/drawable-nodpi"/(name+".png")
    im.save(android, optimize=True)
    ios = repo/"ios/App/NotesArt.xcassets"/(name+".imageset")
    ios.mkdir(exist_ok=True)
    shutil.copyfile(android, ios/"art.png")
    (ios/"Contents.json").write_text(json.dumps({
        "images":[{"filename":"art.png","idiom":"universal"}],
        "info":{"author":"xcode","version":1},
        "properties":{"template-rendering-intent":"original"}
    }, indent=2)+"\n")

def run(source, repo):
    for n in ILLUSTRATIONS:
        im = Image.open(source/"illustrations"/(n+".png"))
        if n.startswith("book"):
            im=rounded_art(im,26)
        elif n in ("p2","p3"):
            im=rounded_art(im,18)
        save_both(repo,"paper_"+n.lower(),im)
    for theme,suffix in [("Light","l"),("Dark","d")]:
        for path in sorted((source/"home-details"/theme).glob("*.png")):
            # These are small standalone, approved illustration/icon crops
            # with no captions, system controls, or user content.
            name = "paper_home_"+path.stem.replace("-","_")+"_"+suffix
            save_both(repo,name,isolate_home(Image.open(path),path.stem))

if __name__ == "__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("assets",type=Path,help="extracted handover assets/ directory")
    parser.add_argument("--repo",type=Path,default=Path(__file__).resolve().parents[1])
    args=parser.parse_args()
    run(args.assets,args.repo)
