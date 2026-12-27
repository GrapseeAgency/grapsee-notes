#!/usr/bin/env python3
"""Train the small offline Grapsee illustration denoiser.

All examples are deterministic, original synthetic drawings generated here.
No downloaded model, user files, images, network, or pretrained parameter.
A disjoint set of synthetic seeds is reserved for actual holdout evaluation.
Training uses NumPy/Pillow only in development; the app needs no ML runtime.
The exported 8→12→1 ReLU weights use Q12 integer inference.
"""
import argparse
import json
import math
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

Q=4096
SIZE=64
FEATURES=8
HIDDEN=12

def synthetic(seed:int):
    rng=np.random.default_rng(seed)
    y,x=np.mgrid[:SIZE,:SIZE]
    base=np.clip(rng.integers(25,220)+rng.uniform(-.7,.7)*x+rng.uniform(-.7,.7)*y,0,255)
    image=Image.fromarray(base.astype(np.uint8),mode="L").resize((SIZE*3,SIZE*3),Image.Resampling.BICUBIC)
    draw=ImageDraw.Draw(image)
    for _ in range(int(rng.integers(4,14))):
        x0,y0=rng.integers(0,SIZE*3-8,size=2);x1=min(SIZE*3-1,x0+int(rng.integers(4,100)));y1=min(SIZE*3-1,y0+int(rng.integers(4,100)))
        color=int(rng.integers(8,248));kind=int(rng.integers(0,5))
        if kind==0:draw.rectangle((int(x0),int(y0),x1,y1),fill=color)
        elif kind==1:draw.ellipse((int(x0),int(y0),x1,y1),fill=color)
        elif kind==2:draw.line([(int(x0),int(y0)),(x1,y1)],fill=color,width=int(rng.integers(2,10)))
        elif kind==3:
            points=[(int(a),int(b)) for a,b in rng.integers(0,SIZE*3,size=(3,2))]
            draw.polygon(points,fill=color)
        else:
            for sy in range(int(y0),y1,12):draw.line([(int(x0),sy),(x1,sy)],fill=color,width=2)
    clean=np.asarray(image.resize((SIZE,SIZE),Image.Resampling.LANCZOS),dtype=np.int32)
    return clean

def corrupt(clean,seed,force_noise=False):
    rng=np.random.default_rng(seed)
    sigma=float(rng.uniform(7,25)) if force_noise or rng.random()>.24 else 0
    noise=rng.normal(0,sigma,clean.shape)
    if sigma>0:
        impulses=rng.random(clean.shape)<.012
        noise+=impulses*rng.choice([-1,1],clean.shape)*rng.uniform(35,90,clean.shape)
    return np.rint(np.clip(clean+noise,0,255)).astype(np.int32)

def features(v):
    p=np.pad(v,1,mode="edge")
    c=p[1:-1,1:-1];l=p[1:-1,:-2];r=p[1:-1,2:]
    u=p[:-2,1:-1];d=p[2:,1:-1]
    a=p[:-2,:-2];b=p[:-2,2:];e=p[2:,:-2];f=p[2:,2:]
    all9=np.stack([a,u,b,l,c,r,e,d,f],axis=-1)
    return np.stack([c-128,(l+r+1)//2-c,(u+d+1)//2-c,(a+b+e+f+2)//4-c,
                     np.median(all9,axis=-1).astype(np.int32)-c,np.abs(l-r),np.abs(u-d),
                     np.max(all9,axis=-1)-np.min(all9,axis=-1)],axis=-1).astype(np.int32)

def rounddiv(n,d):
    return np.sign(n)*((np.abs(n)+d//2)//d)

def fixed(f,weights):
    x=f.reshape(-1,FEATURES).astype(np.int64)
    hidden=np.maximum(0,rounddiv(x@weights["w1"]+weights["b1"]*255,255))
    delta=rounddiv((hidden@weights["w2"]+weights["b2"]*Q)*255,Q*Q)
    return np.clip(delta,-64,64).reshape(f.shape[:-1]).astype(np.int32)

def score(a,b):
    mse=float(np.mean((a.astype(float)-b.astype(float))**2))
    return float("inf") if mse==0 else 10*math.log10(255**2/mse)

def train(out):
    rng=np.random.default_rng(712903)
    x0=[];y0=[]
    for seed in range(160):
        clean=synthetic(seed); noisy=corrupt(clean,seed+100_000)
        feat=features(noisy).reshape(-1,FEATURES)
        indices=rng.choice(feat.shape[0],size=640,replace=False)
        x0.append(feat[indices]/255.0);y0.append(((clean-noisy).reshape(-1)[indices]/255.0)[:,None])
    x=np.concatenate(x0);y=np.concatenate(y0)
    # True two-layer residual MLP, learned by supervised backpropagation.
    params=[rng.normal(0,.18,(FEATURES,HIDDEN)),np.zeros(HIDDEN),rng.normal(0,.10,(HIDDEN,1)),np.zeros(1)]
    m=[np.zeros_like(v) for v in params];v=[np.zeros_like(v) for v in params];step=0
    for epoch in range(30):
        ids=rng.permutation(x.shape[0])
        for start in range(0,len(ids),512):
            idx=ids[start:start+512];a=x[idx];target=y[idx]
            z=a@params[0]+params[1];h=np.maximum(z,0);pred=h@params[2]+params[3]
            error=2*(pred-target)/len(idx)
            dh=(error@params[2].T)*(z>0)
            grads=[a.T@dh,dh.sum(axis=0),h.T@error,error.sum(axis=0)]
            step+=1
            lr=.003*(.5 if epoch>=20 else 1)
            for i,g in enumerate(grads):
                m[i]=.9*m[i]+.1*g;v[i]=.999*v[i]+.001*g*g
                params[i]-=lr*(m[i]/(1-.9**step))/(np.sqrt(v[i]/(1-.999**step))+1e-8)
    weights={"w1":np.rint(params[0]*Q).astype(np.int64),"b1":np.rint(params[1]*Q).astype(np.int64),
             "w2":np.rint(params[2].reshape(-1)*Q).astype(np.int64),"b2":int(np.rint(params[3][0]*Q))}
    assert np.max(np.abs(weights["w1"]))<32768 and np.max(np.abs(weights["w2"]))<32768
    before=[];after=[];clean_mae=[];wins=0
    for seed in range(1000,1040):
        clean=synthetic(seed);noisy=corrupt(clean,seed+200_000,force_noise=True)
        enhanced=np.clip(noisy+fixed(features(noisy),weights),0,255)
        a,b=score(clean,noisy),score(clean,enhanced);before.append(a);after.append(b);wins+=b>a
        preserved=np.clip(clean+fixed(features(clean),weights),0,255)
        clean_mae.append(float(np.abs(clean-preserved).mean()))
    report={"training_tiles":160,"training_samples":int(len(x)),"epochs":30,"heldout_tiles":40,
            "heldout_seed_range":[1000,1039],"heldout_before_psnr":float(np.mean(before)),
            "heldout_after_psnr":float(np.mean(after)),"holdout_improved_count":int(wins),
            "mean_clean_absolute_delta":float(np.mean(clean_mae)),
            "max_clean_image_mean_delta":float(np.max(clean_mae)),
            "network":"8 integer neighborhood luminance features, 12 ReLU hidden neurons, 1 residual output, Q12 weights",
            "limitations":"Synthetic drawing noise only; does not restore lost detail, infer subjects, perform semantic editing or improve resolution."}
    # Require genuinely useful held-out results, not just training improvement.
    assert report["heldout_after_psnr"]>report["heldout_before_psnr"]+1.0 and wins>=36
    assert report["mean_clean_absolute_delta"]<4.0
    output={"q":Q,"weights":{k:(a.tolist() if isinstance(a,np.ndarray) else a) for k,a in weights.items()},"metrics":report}
    out.write_text(json.dumps(output,indent=2,ensure_ascii=False)+"\n")
    print(json.dumps(report,indent=2))
if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("--output",type=Path,required=True)
    train(parser.parse_args().output)
