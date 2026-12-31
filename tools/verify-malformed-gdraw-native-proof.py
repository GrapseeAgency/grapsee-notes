#!/usr/bin/env python3
"""Independently check untouched noncanonical native malformed-GDRAW diagnostics.

No native evidence is manufactured. --self-test creates disposable synthetic
inputs to exercise the verifier only; they are not app/native acceptance.
"""
import argparse, copy, hashlib, json, pathlib, re, struct, tempfile, zlib

ERROR = "Drawing file is not valid UTF-8 JSON."
PREFIX = "diagnostic-malformed-gdraw-"
NAMES = {
    "validSource": "valid-source.gdraw", "invalidSource": "invalid-source.gdraw",
    "notebookBefore": "notebook-before.json", "notebookAfter": "notebook-after.json",
    "savedBefore": "saved-before.gdraw", "savedAfter": "saved-after.gdraw",
    "liveBefore": "live-before.gdraw", "liveAfter": "live-after.gdraw",
}
PROOF_KEYS = {"scope", "actualVisibleError", "actualNoReplaceModal", "actualInvalidSourceSHA256",
              "actualValidSourceSHA256", "actualNotebookSHA256", "actualSavedDrawingSHA256",
              "actualUnsavedDrawingSHA256", "actualRawFiles", "actualUndoRedoUndoExact"}
MARKER = b"Project A"
MAX_DRAWING = 8 * 1024 * 1024


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def blob(folder, basename, cap=16 * 1024 * 1024):
    require(pathlib.Path(basename).name == basename, "Unexpected diagnostic basename")
    p = folder / basename
    require(p.is_file() and not p.is_symlink() and 0 < p.stat().st_size <= cap, "Missing/invalid actual diagnostic: " + basename)
    raw = p.read_bytes()
    require(len(raw) == p.stat().st_size, "Diagnostic changed during read: " + basename)
    return raw


def strict_json(raw):
    def unique(items):
        obj = {}
        for key, value in items:
            require(key not in obj, "Duplicate JSON key: " + key)
            obj[key] = value
        return obj
    def reject_constant(value):
        raise ValueError("Invalid JSON constant: " + value)
    parsed = json.loads(raw.decode("utf-8", errors="strict"), object_pairs_hook=unique, parse_constant=reject_constant)
    require(isinstance(parsed, dict), "Expected actual object JSON")
    return parsed


def active_object_lists(doc):
    require(doc.get("schemaVersion") in (1, 2) and isinstance(doc.get("id"), str), "Invalid actual drawing identity")
    frames = doc.get("frames")
    require(isinstance(frames, list) and frames, "No actual editable drawing frames")
    result = {}
    for frame in frames:
        for layer in frame["layers"]:
            key = (frame["id"], layer["id"])
            require(key not in result and isinstance(layer["objects"], list), "Invalid actual layer objects")
            result[key] = layer["objects"]
    active = (doc.get("activeFrameId"), doc.get("activeLayerId"))
    require(active in result, "Missing actual active frame/layer")
    return result, active


def screen_png(raw):
    """Validate actual diagnostic PNG and reject uniform/empty frames, without resizing."""
    require(raw.startswith(b"\x89PNG\r\n\x1a\n"), "Missing genuine native PNG signature")
    offset = 8; header = None; stream = []; ended = False
    while offset < len(raw):
        require(offset + 12 <= len(raw), "Incomplete PNG chunk")
        size = struct.unpack_from(">I", raw, offset)[0]
        end = offset + 12 + size
        require(end <= len(raw), "Truncated PNG chunk")
        kind = raw[offset+4:offset+8]; data = raw[offset+8:offset+8+size]
        expect = struct.unpack_from(">I", raw, offset+8+size)[0]
        require(zlib.crc32(kind + data) & 0xffffffff == expect, "Corrupt PNG chunk CRC")
        if header is None:
            require(kind == b"IHDR" and size == 13, "Invalid native PNG header")
            header = struct.unpack(">IIBBBBB", data)
        if kind == b"IDAT": stream.append(data)
        if kind == b"IEND":
            require(size == 0 and end == len(raw), "Unexpected native PNG trailing data")
            ended = True; break
        offset = end
    require(ended and stream, "Incomplete native PNG")
    w, h, depth, color, compression, filtering, interlace = header
    require((w,h)==(1980,891) and depth==8 and color in (2,6) and (compression,filtering,interlace)==(0,0,0), "Unexpected actual landscape PNG format")
    c = 3 if color == 2 else 4; row = w * c; limit = h * (row + 1)
    dec = zlib.decompressobj(); data = dec.decompress(b"".join(stream), limit + 1)
    require(len(data)==limit and dec.eof and not dec.unused_data and not dec.unconsumed_tail, "Invalid actual PNG pixel stream")
    prev = bytearray(row); sampled = set()
    for y in range(h):
        k = y*(row+1); filt=data[k]; curr=bytearray(data[k+1:k+1+row]); require(filt<=4,"Invalid PNG row filter")
        if filt:
            for i in range(row):
                a = curr[i-c] if i>=c else 0; b=prev[i]; d=prev[i-c] if i>=c else 0
                if filt==1: predictor=a
                elif filt==2: predictor=b
                elif filt==3: predictor=(a+b)//2
                else:
                    p=a+b-d; pa=abs(p-a); pb=abs(p-b); pc=abs(p-d)
                    predictor=a if pa<=pb and pa<=pc else b if pb<=pc else d
                curr[i]=(curr[i]+predictor)&255
        if y % 23 == 11:
            for x in range(17,w,31): sampled.add(tuple(curr[x*c:x*c+3]))
        prev=curr
    require(len(sampled)>=8,"Actual diagnostic PNG is blank/uniform")
    return [w,h],len(sampled)


def verify(folder):
    folder=pathlib.Path(folder)
    require(blob(folder,"status.txt",1024).strip()==b"0", "Actual native instrumentation did not pass")
    log=blob(folder,"test.log",1024*1024).decode("utf-8",errors="replace")
    require(re.search(r"(?m)^OK \(1 test\)",log) and not re.search(r"FAILURES!!!|INSTRUMENTATION_FAILED|shortMsg=|Tests run:.*Failures: [1-9]",log),"Actual native test log is not a clean pass")
    proof_text=blob(folder,"diagnostic-drawing-import-confirmation-owner-proof.txt",8192).decode("utf-8")
    require("actual malformed original UTF-8 GDRAW rejected" in proof_text and "actual Undo/Redo/Undo" in proof_text and "actual editable GDRAW A/B and PDF A/B" in proof_text and "genuine local B OCR" in proof_text, "Missing complete actual import/owner functional proof")
    proofraw=blob(folder,PREFIX+"native-proof.json",65536); proof=strict_json(proofraw)
    require(set(proof)==PROOF_KEYS and proof["scope"]=="NONCANONICAL actual original-byte native rejection", "Unexpected actual malformed GDRAW proof schema")
    require(proof["actualVisibleError"]==ERROR and proof["actualNoReplaceModal"] is True and proof["actualUndoRedoUndoExact"] is True,"Actual error/replacement/history proof failed")
    refs=proof["actualRawFiles"]
    require(isinstance(refs,dict) and set(refs)==set(NAMES),"Missing exact original raw pairs")
    data={}
    for key,suffix in NAMES.items():
        info=refs[key]; name=PREFIX+suffix
        require(set(info)=={"file","bytes","sha256"} and info["file"]==name and type(info["bytes"]) is int,"Wrong actual raw file identity")
        raw=blob(folder,name,MAX_DRAWING if suffix.endswith(".gdraw") else 16*1024*1024)
        require(len(raw)==info["bytes"] and digest(raw)==info["sha256"], "Actual native raw byte mismatch: "+name)
        data[key]=raw
    valid=data["validSource"];invalid=data["invalidSource"]
    source=strict_json(valid);active_object_lists(source)
    require(source.get("title")=="Project A" and valid.count(MARKER)==1,"Wrong actual valid source title/marker")
    offset=valid.index(MARKER)
    require(invalid==valid[:offset]+b"\xc3\x28"+valid[offset+len(MARKER):],"Not the exact original UTF-8 title mutation")
    try: invalid.decode("utf-8",errors="strict")
    except UnicodeDecodeError: pass
    else: raise ValueError("Malformed native source unexpectedly valid UTF-8")
    require(data["notebookBefore"]==data["notebookAfter"] and data["savedBefore"]==data["savedAfter"] and data["liveBefore"]==data["liveAfter"],"Actual durable or live bytes changed on rejection")
    notebook=strict_json(data["notebookBefore"]);saved=strict_json(data["savedBefore"]);live=strict_json(data["liveBefore"])
    require(isinstance(notebook.get("notes"),list) and len(notebook["notes"])==1,"Not the actual disposable note fixture")
    note=notebook["notes"][0]
    require(note.get("title")=="Paper drawing reference fixture" and note.get("body")=="Synthetic editable source", "Wrong actual synthetic note fixture")
    attachments=[a for a in note.get("attachments",[]) if a.get("id")==saved.get("id")]
    require(len(attachments)==1 and attachments[0].get("size")==len(data["savedBefore"]), "Saved original GDRAW does not match its notebook attachment")
    old,active=active_object_lists(saved); now,current=active_object_lists(live)
    require(saved.get("id")==live.get("id") and active==current and set(old)==set(now), "Actual live drawing/layer identity changed")
    for key in old:
        if key==active:
            require(len(now[key])==len(old[key])+1 and now[key][:-1]==old[key],"Missing genuine appended unsaved stroke")
            stroke=now[key][-1]
            require(stroke.get("kind")=="stroke" and isinstance(stroke.get("points"),list) and len(stroke["points"])>=2 and stroke.get("id") not in {o.get("id") for o in old[key]},"Actual unsaved addition is not an editable real stroke")
        else: require(now[key]==old[key],"Unrelated original editable objects changed")
    cross={"actualInvalidSourceSHA256":"invalidSource","actualValidSourceSHA256":"validSource","actualNotebookSHA256":"notebookAfter","actualSavedDrawingSHA256":"savedAfter","actualUnsavedDrawingSHA256":"liveAfter"}
    require(all(proof[k]==digest(data[v]) for k,v in cross.items()),"Actual proof manifest SHA disagrees with raw bytes")
    visual="diagnostic-transfer-malformed-gdraw-actual-rejection"
    hierarchy=blob(folder,visual+".txt",2*1024*1024)
    ht=hierarchy.decode("utf-8")
    require(ht.splitlines()[0].endswith("package=com.grapsee.notes"),"Actual current app window missing")
    require(any(("text="+ERROR) in line and "visible=true" in line for line in ht.splitlines()),"Actual visible native strict error missing from hierarchy")
    require("Replace current editable drawing?" not in ht and "Replace with imported drawing" not in ht,"Actual native Replace modal is present")
    png=blob(folder,visual+".png");dims,colors=screen_png(png)
    return {"actualMalformedGdrawNativeProofSHA256":digest(proofraw),"actualMalformedGdrawOriginals":refs,
            "actualMalformedGdrawHierarchySHA256":digest(hierarchy),"actualMalformedGdrawDiagnosticPNGSHA256":digest(png),
            "actualMalformedGdrawDiagnosticDimensions":dims,"actualMalformedGdrawDiagnosticSampledColors":colors,
            "actualMalformedGdrawRejection":True,"canonicalCredit":False}


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("folder",type=pathlib.Path);args=parser.parse_args()
    print(json.dumps(verify(args.folder),sort_keys=True))
