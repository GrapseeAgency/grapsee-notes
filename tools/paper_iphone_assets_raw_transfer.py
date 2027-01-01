#!/usr/bin/env python3
"""Transfer only actual disposable macOS UI evidence for an unchanged Linux
Poppler/native receipt. The native artifact is immutable; no synthetic frames,
recipient data, substitute rendering, or claim when any proof is missing."""
import argparse,hashlib,json,os,re,shutil,stat
from pathlib import Path

LABELS=("Light-sticker","Dark-sticker","Light-cover-folder","Dark-cover-folder")
TRANSFER="native-raw-transfer-manifest.json"
RESULTS="native-original-result-transfers.json"


def require(condition,message):
    if not condition:raise ValueError(message)


def exact_identity(revision,run,attempt):
    require(re.fullmatch(r"[0-9a-f]{40}",revision) and re.fullmatch(r"[1-9]\d*",run) and re.fullmatch(r"[1-9]\d*",attempt),"Invalid exact workflow revision/run/attempt")
    return dict(revision=revision,run=run,attempt=attempt,nativeJob="iphone-ui")


def file_row(path):
    require(path.is_file() and not path.is_symlink(),"Unsafe actual raw evidence member")
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW)
    try:
        first=os.fstat(fd);require(stat.S_ISREG(first.st_mode),"Actual raw evidence is not a regular file")
        with os.fdopen(fd,"rb",closefd=False) as f:
            h=hashlib.file_digest(f,"sha256").hexdigest()
        last=os.fstat(fd);require((first.st_dev,first.st_ino,first.st_size,first.st_mtime_ns)==(last.st_dev,last.st_ino,last.st_size,last.st_mtime_ns),"Actual raw evidence changed while hashing")
        return dict(bytes=last.st_size,sha256=h)
    finally:os.close(fd)


def inventory(root,exclude=()):
    require(root.is_dir() and not root.is_symlink(),"Actual raw evidence root unavailable")
    rows={}
    for path in sorted(root.rglob("*")):
        rel=path.relative_to(root).as_posix()
        require(not path.is_symlink() and (path.is_dir() or path.is_file()),"Unsafe actual raw evidence member "+rel)
        if path.is_file() and rel not in exclude:rows[rel]=file_row(path)
    return rows


def read_json(path):
    file_row(path)
    def pairs(values):
        result={}
        for k,v in values:
            require(k not in result,"Duplicate actual transfer JSON key")
            result[k]=v
        return result
    return json.loads(path.read_bytes(),object_pairs_hook=pairs)


def write_new(path,value):
    with path.open("x") as f:json.dump(value,f,indent=2,sort_keys=True);f.write("\n")


def stage_original_results(root,runner_temp):
    """Fixed four exact XCTest result names from existing native case script."""
    require(runner_temp.is_dir() and not runner_temp.is_symlink(),"Actual runner temporary directory unavailable")
    inventory(root)
    result={}
    for label in LABELS:
        original=runner_temp/("paper-authentic-asset-"+label+".xcresult")
        if not original.exists() and not original.is_symlink():
            result[label]=None;continue
        before=inventory(original);require(before,"Actual original XCTest result empty")
        dest=root/"raw"/label/"Native.xcresult"
        require(dest.parent.is_dir() and not dest.parent.is_symlink() and not dest.exists() and not dest.is_symlink(),"Actual native result case directory missing/reused")
        try:
            shutil.copytree(original,dest,symlinks=True)
            require(before==inventory(original)==inventory(dest),"Actual original XCTest result copy differs")
        except Exception:
            if dest.is_symlink():dest.unlink()
            elif dest.is_dir():shutil.rmtree(dest)
            raise
        result[label]=before
    write_new(root/RESULTS,result)
    return result


def create(root,runner_temp,revision,run,attempt):
    ident=exact_identity(revision,run,attempt)
    require(not (root/TRANSFER).exists() and not (root/TRANSFER).is_symlink() and not (root/"receipt.json").exists(),"Actual raw transfer reused or contains premature receipt")
    stage_original_results(root,runner_temp)
    rows=inventory(root)
    require(rows,"Actual native raw evidence empty")
    write_new(root/TRANSFER,dict(format=1,**ident,files=rows))


def validate(root,revision,run,attempt,local_source):
    ident=exact_identity(revision,run,attempt);manifest=read_json(root/TRANSFER)
    require(set(manifest)=={"format","revision","run","attempt","nativeJob","files"} and manifest["format"]==1 and all(manifest[k]==v for k,v in ident.items()),"Actual native raw transfer belongs to a different revision/run/attempt/job")
    actual=inventory(root,exclude=(TRANSFER,))
    require(actual and manifest["files"]==actual and "receipt.json" not in actual,"Actual immutable native raw file inventory/digests differ")
    file_row(local_source);current=local_source.read_bytes()
    for name in ("source-manifest-before.json","source-manifest-after.json","source-manifest-after-cases.json"):
        require((root/name).read_bytes()==current,"Actual same-revision macOS/Ubuntu source manifest differs: "+name)
    source=read_json(local_source);require(source.get("revision")==revision and source.get("platform")=="iphone-assets","Actual independent source revision differs")
    results=read_json(root/RESULTS)
    require(isinstance(results,dict) and set(results)==set(LABELS),"Actual original result inventory scope differs")
    for label in LABELS:
        bundle=root/"raw"/label/"Native.xcresult"
        require(isinstance(results[label],dict) and results[label] and inventory(bundle)==results[label],"Actual full original native XCTest result missing/changed: "+label)
    return manifest


def seal(root,out,revision,run,attempt,native_result,preflight_result,local_source):
    """Only Ubuntu uses this, retaining the exact existing strict verifier."""
    ident=exact_identity(revision,run,attempt)
    require(native_result in ("success","failure","cancelled","skipped"),"Actual native job result missing")
    require(preflight_result in ("success","failure","cancelled","skipped"),"Actual Linux preflight result missing")
    out.mkdir(parents=True,exist_ok=True)
    errors=[];strict=None;transferred=None;raw_verified=False;manifest_digest=None
    try:
        transferred=validate(root,revision,run,attempt,local_source)
        before_manifest=file_row(root/TRANSFER);manifest_digest=before_manifest["sha256"];raw_verified=True
        require(preflight_result=="success","Actual independent Linux verifier preflight did not succeed")
        from paper_iphone_assets_receipt import seal as strict_seal
        raw_verified=False
        strict=strict_seal(root,revision,"ui")
        require(inventory(root,exclude=(TRANSFER,))==transferred["files"] and file_row(root/TRANSFER)==before_manifest,"Actual raw evidence changed during strict verifier")
        raw_verified=True
        require(strict["rawFileSHA256"]=={**{k:v["sha256"] for k,v in transferred["files"].items()},TRANSFER:file_row(root/TRANSFER)["sha256"]},"Actual strict receipt raw inventory differs from immutable original")
        write_new(out/"receipt.json",strict)
        require(strict["gatePassed"] is True,"Actual original native UI/independent Poppler receipt failed")
    except Exception as e:errors.append(str(e))
    if native_result!="success":errors.append("Actual native macOS job did not succeed")
    result=dict(format=1,**ident,nativeJobResult=native_result,linuxPreflightResult=preflight_result,
                immutableRawVerified=raw_verified,
                rawManifestSHA256=manifest_digest,
                strictReceiptSHA256=file_row(out/"receipt.json")["sha256"] if (out/"receipt.json").is_file() else None,
                strictGatePassed=strict is not None and strict["gatePassed"] is True and (out/"receipt.json").is_file(),
                gatePassed=not errors,errors=errors,canonicalFrames=0,physicalDevice=False)
    write_new(out/"transfer-receipt.json",result)
    print(json.dumps(result,sort_keys=True))
    return 0 if result["gatePassed"] else 1


def main():
    p=argparse.ArgumentParser();p.add_argument("mode",choices=("create","seal"));p.add_argument("--evidence",type=Path,required=True)
    p.add_argument("--revision",required=True);p.add_argument("--run",required=True);p.add_argument("--attempt",required=True)
    p.add_argument("--runner-temp",type=Path);p.add_argument("--output",type=Path);p.add_argument("--native-result");p.add_argument("--preflight-result");p.add_argument("--local-source",type=Path)
    a=p.parse_args()
    if a.mode=="create":
        require(a.runner_temp is not None,"Actual native runner temp missing")
        create(a.evidence,a.runner_temp,a.revision,a.run,a.attempt);return 0
    require(a.output is not None and a.local_source is not None and a.native_result is not None and a.preflight_result is not None,"Actual independent receipt inputs missing")
    return seal(a.evidence,a.output,a.revision,a.run,a.attempt,a.native_result,a.preflight_result,a.local_source)


if __name__=="__main__":raise SystemExit(main())
