#!/usr/bin/env python3
"""Verify and stage the exact complete first-party Grapsee artwork inside the
iPhone app bundle before signing. No network and no user/manual app import.
This is a developer-side build input, not an app-side download mechanism.
"""
from __future__ import annotations
import argparse, hashlib, json, os, pathlib, re, shutil, stat, tempfile

PLAN_SHA="942813f45e77a7038e222426464179927782588cee59ab22367af9bafdfc30e5"
PLAN="integrated-default-artwork-manifest-v1.json"
KINDS={"compatibility":(".gpaperpack",b"GRAPSEE-PAPER-PACK\n"),"original cover":(".gpaperhq",b"GRAPSEE-PAPER-HQ\n"),"stationery":(".gpaperstyles",b"GRAPSEE-PAPER-STYLES\n")}
def unique_pairs(items):
    result={}
    for k,v in items:
        if k in result:raise ValueError("duplicate manifest key")
        result[k]=v
    return result
def regular(path:pathlib.Path, directory=False):
    st=path.lstat()
    if not (stat.S_ISDIR(st.st_mode) if directory else stat.S_ISREG(st.st_mode)):
        raise ValueError("Non-regular or symlink artwork input: "+path.name)
    return st
def safe(name):return isinstance(name,str) and re.fullmatch(r"[a-z0-9][a-z0-9_.-]{0,127}",name) and ".." not in name
def checked_plan(root):
    regular(root,True);p=root/PLAN;size=regular(p).st_size
    if not 0<size<=65536:raise ValueError("Plan size")
    raw=p.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=PLAN_SHA:raise ValueError("Wrong artwork plan digest")
    obj=json.loads(raw,object_pairs_hook=unique_pairs)
    if (obj["format"],obj["version"],obj["assetWireCount"],obj["uniqueAssetIDs"],obj["totalArtWireBytes"]) != ("grapsee-integrated-default-artwork-plan",1,132,20851,2987576036):
        raise ValueError("Wrong complete artwork plan")
    allrows=[];groups=set();names=set()
    for g in obj["assetGroups"]:
        name=g["id"]
        if not safe(name) or name in groups:raise ValueError("Group identity")
        regular(root/name,True);groups.add(name)
        if sum(row["bytes"] for row in g["files"])!=g["bytes"]:raise ValueError("Group byte accounting")
        for row in g["files"]:
            fname=row["filename"];kind=row["kind"]
            if kind not in KINDS or not safe(fname) or not fname.endswith(KINDS[kind][0]) or fname in names:
                raise ValueError("Wire identity")
            if regular(root/name/fname).st_size!=row["bytes"]:raise ValueError("Wire size: "+fname)
            names.add(fname);allrows.append((name,row))
    if len(allrows)!=132 or len(groups)!=4 or sum(r["bytes"] for _,r in allrows)!=2987576036:raise ValueError("Complete wire count")
    if [sum(x["kind"]==k for _,x in allrows) for k in KINDS] != [55,60,17]:raise ValueError("Complete role families")
    return raw,allrows
def exact_read(stream,n):
    data=stream.read(n)
    if len(data)!=n:raise ValueError("Truncated artwork wire")
    return data
def verify_wire(source,group,row,destination=None):
    file=source/group/row["filename"]
    # O_NOFOLLOW + fstat, not a path re-open following a symlink.
    fd=os.open(file,os.O_RDONLY|os.O_NOFOLLOW)
    with os.fdopen(fd,"rb") as inp:
        st=os.fstat(inp.fileno())
        if not stat.S_ISREG(st.st_mode) or st.st_size!=row["bytes"]:raise ValueError("Wrong wire bytes")
        whole=hashlib.sha256();magic=KINDS[row["kind"]][1]
        head=exact_read(inp,len(magic));length=exact_read(inp,4)
        if head!=magic:raise ValueError("Wrong artwork wire kind")
        count=int.from_bytes(length,"big")
        if not 1<=count<=2097152:raise ValueError("Unbounded manifest")
        header=exact_read(inp,count);whole.update(head+length+header)
        if hashlib.sha256(header).hexdigest()!=row["manifestSHA256"]:raise ValueError("Wrong wire manifest")
        manifest=json.loads(header,object_pairs_hook=unique_pairs)
        want="packId" if row["kind"]=="compatibility" else "id"
        if manifest[want]!=pathlib.Path(row["filename"]).stem or len(manifest["entries"])!=row["entries"]:raise ValueError("Wrong manifest owner")
        entries=manifest["entries"]
        if row["kind"]=="compatibility":sizekey,hashkey,sourcekey,rolekey="byteCount","sha256","sourceSHA256","roles"
        elif row["kind"]=="original cover":sizekey,hashkey,sourcekey,rolekey="bytes","sha","sha",None
        else:sizekey,hashkey,sourcekey,rolekey="bytes","sha","sha","role"
        final=destination/group/row["filename"] if destination is not None else None
        with (open(final,"xb") if final else open(os.devnull,"wb")) as out:
            out.write(head+length+header)
            identities={}
            for item in entries:
                ident=item["id"];n=item[sizekey];digest=item[hashkey];src=item[sourcekey]
                if not isinstance(ident,str) or not ident or ident in identities or not isinstance(n,int) or not 0<n<=10485760:raise ValueError("Invalid artwork leaf")
                if not re.fullmatch(r"[0-9a-f]{64}",digest) or not re.fullmatch(r"[0-9a-f]{64}",src):raise ValueError("Invalid artwork identity")
                roles=set(item[rolekey]) if row["kind"]=="compatibility" else ({"cover"} if row["kind"]=="original cover" else {item[rolekey]})
                if not roles or not roles<={"sticker","folder","cover","widget","surface"}:raise ValueError("Invalid artwork roles")
                identities[ident]=(src,roles)
                leaf=hashlib.sha256();remaining=n
                while remaining:
                    block=exact_read(inp,min(remaining,1024*1024));remaining-=len(block)
                    whole.update(block);leaf.update(block);out.write(block)
                if leaf.hexdigest()!=digest:raise ValueError("Leaf digest mismatch: "+ident)
            if inp.read(1):raise ValueError("Trailing artwork wire bytes")
        if whole.hexdigest()!=row["wireSHA256"]:raise ValueError("Wrong whole wire SHA: "+row["filename"])
        return identities
def verify_or_stage(source,bundle=None):
    raw,wires=checked_plan(source)
    destination=bundle/"PaperAssets"/"CompleteCatalog" if bundle else None
    temp=None
    try:
        if destination:
            regular(bundle,True);regular(destination.parent,True)
            metadata=destination.parent/"paper-asset-search-metadata-v1.json"
            if regular(metadata).st_size!=5028267 or hashlib.sha256(metadata.read_bytes()).hexdigest()!="624c53ee902e0209d7bcab91d40458dbb714af3645fa5431861b323744d265a5":
                raise ValueError("Complete signed app requires the exact 20,851-item descriptive artwork metadata")
            temp=pathlib.Path(tempfile.mkdtemp(prefix=".complete-artwork-",dir=destination.parent))
            for group in sorted({g for g,_ in wires}):(temp/group).mkdir()
            (temp/PLAN).write_bytes(raw)
        catalog={}
        for group,row in wires:
            for uid,(source_sha,roles) in verify_wire(source,group,row,temp).items():
                if uid in catalog:
                    old_sha,old_roles=catalog[uid]
                    if old_sha!=source_sha:raise ValueError("Conflicting source ID: "+uid)
                    old_roles.update(roles)
                else:catalog[uid]=(source_sha,set(roles))
        counts={role:sum(role in roles for _,roles in catalog.values()) for role in ("sticker","folder","cover","widget","surface")}
        if len(catalog)!=20851 or counts!={"sticker":12688,"folder":2947,"cover":2044,"widget":3565,"surface":50}:raise ValueError("Incomplete visible role inventory: "+str(counts))
        if destination:
            # Conservative uncompressed byte count of actual bundle files;
            # allow headroom for signing packaging, and fail before publication.
            current=sum(x.stat().st_size for x in bundle.rglob("*") if x.is_file() and not x.is_symlink() and temp not in x.parents and destination not in x.parents)
            new_size=current+2987576036+len(raw)
            if new_size>3_950_000_000:raise ValueError("Actual pre-signing app bundle exceeds conservative 4GB uncompressed limit")
            if destination.exists() or destination.is_symlink():
                regular(destination,True)
                # The directory name is reserved exclusively for this
                # generated app build artifact; no user/private data is here.
                shutil.rmtree(destination)
            temp.rename(destination);temp=None
            print(f"Actual pre-signing app bundle regular file bytes: {new_size}")
        print(json.dumps({"verifiedWires":132,"wireBytes":2987576036,"uniqueArtworkIDs":len(catalog),"roleCounts":counts,"manifestSHA":PLAN_SHA,"stagedIntoBundle":bundle is not None},sort_keys=True))
    finally:
        if temp is not None:shutil.rmtree(temp)
def main():
    p=argparse.ArgumentParser();p.add_argument("--source",type=pathlib.Path,required=True);p.add_argument("--bundle",type=pathlib.Path);args=p.parse_args()
    verify_or_stage(args.source,args.bundle)
if __name__=="__main__":main()
