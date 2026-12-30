#!/usr/bin/env python3
"""Independent disposable Android offline same-state proof; never canonical credit."""
import argparse
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import re
import struct
import uuid
from urllib.parse import urlsplit
import zlib

FIXTURE_PATH = Path(__file__).resolve().parents[1] / "android/app/src/androidTest/assets/paper-drawing-qa-cat.png"
FIXTURE_SHA256 = "1f3916d6c3e00db13aeef1daa9d5cf7697c658d25d1f9a8606e584de30c02a47"
UUID_RE = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
SHA_RE = r"[0-9a-f]{64}"
STATE_FILES = ("airplane", "wifi", "data", "wifi-status", "connectivity", "identity")
REQUIRED_STAGES = (
    "offline actual new note saved",
    "offline actual Activity closed and relaunched",
    "offline actual attachment copy verified",
    "offline actual notebook copy verified",
)
SCREEN_NAMES = ("picker", "saved-reader", "preview", "attachment-copy", "notebook-save")


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def bounded(path, max_bytes):
    path = Path(path)
    require(path.is_file() and not path.is_symlink(), "Required exact ordinary proof file absent: " + path.name)
    size = path.stat().st_size
    require(0 < size <= max_bytes, "Invalid bounded proof size: " + path.name)
    data = path.read_bytes()
    require(len(data) == size, "Proof changed during read: " + path.name)
    return data


def sha(data):
    return hashlib.sha256(data).hexdigest()


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "Duplicate JSON field: " + key)
        result[key] = value
    return result


def strict_json(data):
    return json.loads(data.decode("utf-8"), object_pairs_hook=unique_object)


def kv(data, required):
    rows = {}
    for line in data.decode("utf-8").splitlines():
        key, sep, value = line.partition("=")
        require(sep and key in required and key not in rows and value.strip() == value and value, "Invalid exact device identity")
        rows[key] = value
    require(set(rows) == set(required), "Incomplete exact device identity")
    return rows


def uuid_text(value):
    require(isinstance(value, str) and re.fullmatch(UUID_RE, value) and str(uuid.UUID(value)) == value, "Invalid canonical UUID")
    return value


def exact_hash(value):
    require(isinstance(value, str) and re.fullmatch(SHA_RE, value), "Invalid exact SHA-256")
    return value


def require_no_active_default(data):
    # Official Android ConnectivityService reports exactly one active
    # default network line. "none" is affirmative; absence/ambiguity fails.
    lines = re.findall(r"^[ \t]*Active default network:[ \t]*(\S[^\r\n]*)\r?$", data.decode("utf-8"), re.M)
    require(lines == ["none"], "Actual no-default-network state not proven uniquely")


def verify_offline_state(directory, phase):
    require(phase in ("pre", "post"), "Invalid offline phase")
    directory = Path(directory)
    data = {
        field: bounded(directory / f"diagnostic-offline-{phase}-{field}.txt", 4_000_000 if field == "connectivity" else 64_000)
        for field in STATE_FILES
    }
    require(data["airplane"].decode().strip() == "1", "Airplane mode not enabled")
    require(data["wifi"].decode().strip() == "0", "Wi-Fi setting not disabled")
    require(data["data"].decode().strip() == "0", "Mobile data setting not disabled")
    require(re.findall(r"^[ \t]*Wifi is (enabled|disabled)[ \t]*\r?$", data["wifi-status"].decode(), re.M) == ["disabled"],
            "Actual Wi-Fi radio disabled state not proven")
    require_no_active_default(data["connectivity"])
    ident = kv(data["identity"], {"avd", "serial", "bootId", "uptime"})
    require(ident["avd"] == "paper-d-offline-smoke" and ident["serial"] == "emulator-5558", "Wrong disposable guest")
    uuid_text(ident["bootId"])
    times = ident["uptime"].split()
    require(len(times) == 2 and all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", n) for n in times), "Invalid actual guest uptime")
    uptime = float(times[0])
    require(math.isfinite(uptime) and uptime > 0, "Invalid actual guest uptime")
    return {"avd": ident["avd"], "serial": ident["serial"], "bootId": ident["bootId"], "uptimeSeconds": uptime,
            "airplaneEnabled": True, "wifiDisabled": True, "mobileDataDisabled": True, "activeDefaultNetwork": "none",
            "rawSHA256": {field: sha(value) for field, value in data.items()}}


def png_pixels(data, width, height, require_nonuniform=False):
    """Validate PNG bytes, CRCs and bounded 8-bit RGB(A) rows; no visual score."""
    require(data[:8] == b"\x89PNG\r\n\x1a\n", "Not a real PNG byte stream")
    offset = 8
    idat = []
    ihdr = None
    ended = False
    while offset < len(data):
        require(offset + 12 <= len(data), "Truncated PNG header")
        length = struct.unpack_from(">I", data, offset)[0]
        kind = data[offset + 4:offset + 8]
        end = offset + 12 + length
        require(end <= len(data) and length <= 12_000_000, "Invalid bounded PNG chunk")
        value = data[offset + 8:offset + 8 + length]
        crc = struct.unpack_from(">I", data, offset + 8 + length)[0]
        require(zlib.crc32(kind + value) & 0xffffffff == crc, "Invalid PNG CRC")
        if ihdr is None:
            require(kind == b"IHDR" and length == 13, "Missing genuine PNG IHDR")
            ihdr = struct.unpack(">IIBBBBB", value)
        elif kind == b"IDAT":
            idat.append(value)
        elif kind == b"IEND":
            require(length == 0 and end == len(data), "Invalid PNG end")
            ended = True
            break
        elif kind == b"IHDR":
            raise ValueError("Duplicate PNG IHDR")
        else:
            # Reject unknown critical chunks rather than incorrectly decoding.
            require(kind in (b"PLTE",) or bool(kind[0] & 32), "Unknown critical PNG chunk")
        offset = end
    require(ended and ihdr is not None and idat, "Incomplete PNG")
    w, h, depth, color, compression, filtering, interlace = ihdr
    require((w, h) == (width, height) and depth == 8 and color in (2, 6) and (compression, filtering, interlace) == (0, 0, 0),
            "Unexpected genuine PNG dimensions or encoding")
    channels = 3 if color == 2 else 4
    stride = w * channels
    raw_length = (stride + 1) * h
    decoder = zlib.decompressobj()
    raw = decoder.decompress(b"".join(idat), raw_length + 1)
    require(len(raw) == raw_length and decoder.eof and not decoder.unconsumed_tail and not decoder.unused_data,
            "Invalid or excessive PNG decompression")
    if not require_nonuniform:
        return
    prior = bytearray(stride)
    # Analyze the full decoded app/system content region, not a sparse grid
    # that misses genuine thin text and picker rows on a mostly white surface.
    # Exclude native system bars/edges so a black body with icons cannot pass.
    x0, x1 = w // 20, w - w // 20
    y0, y1 = h * 6 // 100, h * 94 // 100
    area = (x1 - x0) * (y1 - y0)
    histogram = Counter()
    prior_content = None
    edge_count = 0
    def strong(a, b):
        return a != b and (abs(a[0] - b[0]) >= 2 or abs(a[1] - b[1]) >= 2 or abs(a[2] - b[2]) >= 2)
    for y in range(h):
        start = y * (stride + 1)
        filt = raw[start]
        row = bytearray(raw[start + 1:start + 1 + stride])
        require(filt in (0, 1, 2, 3, 4), "Invalid PNG row filter")
        if filt == 1:
            for x in range(channels, stride):
                row[x] = (row[x] + row[x-channels]) & 255
        elif filt == 2:
            for x in range(stride):
                row[x] = (row[x] + prior[x]) & 255
        elif filt == 3:
            for x in range(stride):
                left = row[x-channels] if x >= channels else 0
                row[x] = (row[x] + ((left + prior[x]) // 2)) & 255
        elif filt == 4:
            for x in range(stride):
                left = row[x-channels] if x >= channels else 0
                above = prior[x]
                corner = prior[x-channels] if x >= channels else 0
                p = left + above - corner
                pa, pb, pc = abs(p-left), abs(p-above), abs(p-corner)
                predictor = left if pa <= pb and pa <= pc else above if pb <= pc else corner
                row[x] = (row[x] + predictor) & 255
        if y0 <= y < y1:
            content = []
            left = None
            for i, x in enumerate(range(x0, x1)):
                position = x * channels
                rgb = None
                if channels == 3 or row[position+3] >= 240:
                    rgb = (row[position] >> 3, row[position+1] >> 3, row[position+2] >> 3)
                    histogram[rgb] += 1
                    if left is not None and strong(rgb, left):
                        edge_count += 1
                    if prior_content is not None and prior_content[i] is not None and strong(rgb, prior_content[i]):
                        edge_count += 1
                content.append(rgb)
                left = rgb
            prior_content = content
        prior = row
    opaque = sum(histogram.values())
    require(opaque >= area * 0.99 and histogram, "Actual opaque content region not established")
    dominant, _ = histogram.most_common(1)[0]
    contrast = sum(n for rgb, n in histogram.items() if strong(rgb, dominant))
    substantial_colors = sum(n >= max(3, area // 10000) for n in histogram.values())
    # Five-bit channel bins suppress isolated antialias/noise pixels. Require
    # a substantial multi-color surface, meaningful contrast away from its
    # dominant paint, and real horizontal/vertical content boundaries.
    require(substantial_colors >= 12 and contrast >= area * 0.01 and edge_count >= area * 0.002 and
            any(max(rgb) >= 4 for rgb in histogram), "Actual nonblank native proof surface not established")
    return dict(bodyPixels=area, opaqueBodyPixels=opaque, distinctColorBins=len(histogram),
                substantialColorBins=substantial_colors, contrastingBodyPixels=contrast, meaningfulEdges=edge_count)


def verify_inventory(before, after, notebook_sha):
    require(isinstance(before, dict) and isinstance(after, dict) and before == after and before,
            "Private inventory changed during export")
    for key, value in before.items():
        require(isinstance(key, str) and key and not key.startswith("/") and
                all(part not in ("", ".", "..") for part in key.split("/")), "Unsafe inventory record")
        exact_hash(value)
    require(before.get("files/notes-v1.json") == notebook_sha, "Private notebook inventory hash not bound")
    require("preferences/grapsee.appearance" in before and "preferences/paper-profile" in before,
            "Actual private appearance/profile inventory missing")


def verify_offline_journey(directory, fixture_path=FIXTURE_PATH):
    """Require true paired bytes, same persisted state, no device network."""
    d = Path(directory)
    require(bounded(d/"status.txt", 32).strip() == b"0", "Actual native status not successful")
    require(bounded(d/"diagnostic-instrument-exit.txt", 32).strip() == b"0", "Actual instrument exit not zero")
    log = bounded(d/"test.log", 4_000_000)
    text = log.decode("utf-8", errors="replace")
    require(re.search(r"^OK \(1 test\)", text, re.M) and
            not re.search(r"FAILURES!!!|INSTRUMENTATION_FAILED|shortMsg=|Tests run:.*Failures: [1-9]", text),
            "Actual native instrumentation success not proven")
    stages = bounded(d/"diagnostic-native-stages.txt", 1_000_000)
    stage_text = stages.decode()
    checkpoints = []
    cursor = -1
    previous_uptime = -1
    for stage in REQUIRED_STAGES:
        found = list(re.finditer(r"^(\d+) actual stage=" + re.escape(stage) + r"\r?$", stage_text, re.M))
        require(len(found) == 1 and found[0].start() > cursor and int(found[0][1]) > previous_uptime,
                "Actual native stage absent, duplicate or out of order: " + stage)
        cursor = found[0].end()
        previous_uptime = int(found[0][1])
        checkpoints.append(found[0][0].rstrip("\r"))
    native_logcat = bounded(d/"diagnostic-offline-stage-logcat.txt", 64_000)
    actual_messages = []
    actual_pids = set()
    for line in native_logcat.decode("utf-8").splitlines():
        if not line or line == "--------- beginning of main":
            continue
        found = re.fullmatch(r"I/PaperOfflineSmoke\(\s*([1-9][0-9]*)\): (\d+ actual stage=.+)", line)
        require(found is not None, "Unexpected native offline stage logcat record")
        actual_pids.add(int(found[1]))
        actual_messages.append(found[2])
    require(len(actual_pids) == 1 and actual_messages == checkpoints,
            "Actual native offline stage logcat/ordered file timestamp linkage differs")
    device_bytes = bounded(d/"diagnostic-offline-device.txt", 8192)
    device = kv(device_bytes, {"avd","serial","sdk","boot","fingerprint","size","density","font"})
    require(device["avd"] == "paper-d-offline-smoke" and device["serial"] == "emulator-5558" and
            device["sdk"] == "35" and device["boot"] == "1" and
            ("sdk_gphone" in device["fingerprint"] or "generic" in device["fingerprint"]) and
            device["size"] in ("Override size: 891x1980", "Physical size: 891x1980") and
            device["density"] in ("Override density: 360", "Physical density: 360") and device["font"] == "1.0",
            "Actual exact official AVD identity/viewport not proven")
    before_network, after_network = verify_offline_state(d, "pre"), verify_offline_state(d, "post")
    require(before_network["bootId"] == after_network["bootId"] and before_network["serial"] == after_network["serial"] and
            before_network["uptimeSeconds"] < after_network["uptimeSeconds"], "Not the same real offline guest/time order")
    teardown_raw = bounded(d/"diagnostic-offline-avd-teardown.txt", 8192)
    teardown = kv(teardown_raw, {"avd","serial","bootId","pid","processStopped","avdmanagerDeleteSucceeded","avdFilesAbsent"})
    require(teardown["avd"] == before_network["avd"] and teardown["serial"] == before_network["serial"] and
            teardown["bootId"] == before_network["bootId"] and
            re.fullmatch(r"[1-9][0-9]*", teardown["pid"]) and
            all(teardown[k] == "true" for k in ("processStopped","avdmanagerDeleteSucceeded","avdFilesAbsent")),
            "Exact actual fresh offline guest teardown not proven")
    fixture = bounded(fixture_path, 2_000_000)
    require(sha(fixture) == FIXTURE_SHA256, "Authorized source fixture hash mismatch")
    source = bounded(d/"diagnostic-offline-source.png", 2_000_000)
    copy_bytes = bounded(d/"diagnostic-offline-copy.png", 2_000_000)
    require(source == fixture == copy_bytes, "Actual original and SAF copy byte mismatch")
    png_pixels(source, 319, 231)
    attachment_before = bounded(d/"diagnostic-offline-attachment-notebook-before.json", 16_000_000)
    before = bounded(d/"diagnostic-offline-notebook-before.json", 16_000_000)
    actual = bounded(d/"diagnostic-offline-notebook-actual.json", 16_000_000)
    require(before == actual, "Actual JSON readback differs from the persisted notebook")
    manifest_raw = bounded(d/"diagnostic-offline-integrity.json", 1_000_000)
    m = strict_json(manifest_raw)
    earlier = strict_json(attachment_before)
    original = strict_json(before)
    note_id = uuid_text(m["noteId"])
    attachment_id = uuid_text(m["attachmentId"])
    require(note_id != attachment_id, "Invalid duplicate note/attachment identity")
    source_match = re.fullmatch(r"GrapseePaperOffline-(" + UUID_RE + r")\.png", m["sourceName"])
    require(source_match is not None, "Source is not the uniquely named synthetic attachment")
    token = uuid_text(source_match.group(1))
    require(m["title"] == f"Paper Offline Smoke {token}" and m["body"] == f"Offline attachment roundtrip {token}",
            "Wrong synthetic note identity")
    require(re.fullmatch(r"GrapseePaperC-" + UUID_RE + r"-copy\.png", m["nativeCopyDestination"]) and
            re.fullmatch(r"Grapsee-notebook-qa-" + UUID_RE + r"\.json", m["nativeNotebookDestination"]),
            "Not exact disposable native output destinations")
    uri = urlsplit(m["attachmentUri"])
    require(uri.scheme == "content" and uri.netloc and not uri.username and not uri.password and not uri.fragment,
            "Actual persisted native document URI expected")
    # A published MediaStore Downloads row is distinct from the SAF
    # document URI. Their exact bytes, rather than a guessed ID mapping,
    # bind the selected source to the saved attachment.
    input_uri = urlsplit(m["sourceInputUri"])
    require(input_uri.scheme == "content" and input_uri.netloc == "media" and
            not input_uri.query and not input_uri.fragment and
            re.fullmatch(r"/external(?:_primary)?/downloads/[1-9][0-9]*", input_uri.path),
            "Expected actual unique MediaStore Downloads source row")
    require(m["mime"] == "image/png", "Incorrect original attachment MIME")
    for flag in ("actualUniqueNativeSource", "nativeAttachmentCopy", "actualNotebookExport", "relaunchVerified",
                 "persistedGrant", "privateInventoryUnchanged", "noExternalRecipient", "activityClosedAndRelaunched"):
        require(m[flag] is True, "Actual required native action not proven: " + flag)
    require(type(m["bytes"]) is int and type(m["copyBytes"]) is int and type(m["notebookBytes"]) is int and
            m["bytes"] == m["copyBytes"] == len(source) == len(copy_bytes) and m["notebookBytes"] == len(actual),
            "Exact actual output byte sizes mismatch")
    source_sha, notebook_sha = sha(source), sha(before)
    attachment_notebook_sha = sha(attachment_before)
    require(exact_hash(m["sourceSHA256"]) == exact_hash(m["copySHA256"]) == source_sha and
            exact_hash(m["notebookBeforeSHA256"]) == exact_hash(m["notebookActualSHA256"]) == notebook_sha and
            exact_hash(m["attachmentNotebookSHA256"]) == attachment_notebook_sha,
            "Actual native source/copy/notebook SHA mismatch")
    verify_inventory(m["attachmentPrivateBefore"], m["attachmentPrivateAfter"], attachment_notebook_sha)
    verify_inventory(m["privateBefore"], m["privateAfter"], notebook_sha)
    for snapshot in (earlier, original):
        require(isinstance(snapshot["notes"], list) and len(snapshot["notes"]) == 1,
                "Expected exactly one actual note in the originally empty disposable notebook")
        notes = [n for n in snapshot["notes"] if n["id"] == note_id]
        require(len(notes) == 1 and notes[0]["title"] == m["title"] and notes[0]["body"] == m["body"],
                "Exact reloaded saved note/metadata not found")
        attachments = notes[0]["attachments"]
        require(isinstance(attachments, list) and len(attachments) == 1, "Expected single real attachment in newly saved note")
        attachment = attachments[0]
        require(attachment["id"] == attachment_id and attachment["name"] == m["sourceName"] and
                attachment["mime"] == "image/png" and attachment["sourceKind"] == "IMAGE" and
                type(attachment["size"]) is int and attachment["size"] == len(source) and attachment["uri"] == m["attachmentUri"],
                "Actual stored attachment identity/bytes/URI unproven")
        require(sum(a["id"] == attachment_id for n in snapshot["notes"] for a in n["attachments"]) == 1,
                "Synthetic attachment not uniquely related to saved note")
        require(all(k not in snapshot for k in ("reminders","templates","drafts","preferences")),
                "Local notebook export scope unexpectedly expanded")
    # Navigation between the two explicit export operations may legitimately
    # advance the one note's viewedAt (Notebook.markViewed uses maxOf). Every
    # other persisted notebook field and the complete attachment must match.
    earlier_viewed = earlier["notes"][0]["viewedAt"]
    later_viewed = original["notes"][0]["viewedAt"]
    require(all(value is None or (type(value) is int and value >= 0) for value in (earlier_viewed, later_viewed)) and
            (earlier_viewed is None or (later_viewed is not None and later_viewed >= earlier_viewed)),
            "Unexpected saved-note view metadata regression")
    earlier["notes"][0]["viewedAt"] = later_viewed
    require(earlier == original, "Saved notebook changed outside its actual navigation view timestamp")
    diagnostics = {}
    pixel_evidence = {}
    hierarchy_evidence = {}
    required_text = {"picker": (m["sourceName"],), "saved-reader": (m["title"], m["body"], m["sourceName"]),
                     "preview": (m["sourceName"],), "attachment-copy": (m["sourceName"], "Copy saved."),
                     "notebook-save": ("Notebook copy saved and verified.",)}
    for name in SCREEN_NAMES:
        file = d/f"diagnostic-offline-{name}.png"
        image = bounded(file, 12_000_000)
        pixel_evidence[file.name] = png_pixels(image, 891, 1980, require_nonuniform=True)
        diagnostics[file.name] = sha(image)
        hierarchy = d/f"diagnostic-offline-{name}.txt"
        raw_hierarchy = bounded(hierarchy, 1_000_000)
        lines = raw_hierarchy.decode("utf-8").splitlines()
        owners = ("com.google.android.documentsui","com.android.documentsui") if name == "picker" else ("com.grapsee.notes",)
        require(bool(lines) and lines[0] in ("NONCANONICAL actual native window package="+owner for owner in owners),
                "Actual offline proof native window owner differs: " + name)
        for value in required_text[name]:
            matched = [line for line in lines[1:] if " text="+value+" desc=" in line and " visible=true " in line]
            require(len(matched) == 1, "Actual unique visible offline proof hierarchy row differs: "+name)
        hierarchy_evidence[hierarchy.name] = sha(raw_hierarchy)
    return {"case": "offline-smoke", "theme": "Light", "passed": True, "canonicalReferenceCredit": False,
            "samePinnedSavedState": True, "noteId": note_id, "attachmentId": attachment_id,
            "sourceInputUri": m["sourceInputUri"], "persistedAttachmentUri": m["attachmentUri"],
            "attachmentPrivateInventoryUnchanged": True, "notebookPrivateInventoryUnchanged": True,
            "sourceSHA256": source_sha, "copySHA256": sha(copy_bytes),
            "attachmentBytes": len(source), "attachmentNotebookSHA256": attachment_notebook_sha,
            "notebookSHA256": notebook_sha, "notebookBytes": len(actual),
            "preOffline": before_network, "postOffline": after_network,
            "deviceSHA256": sha(device_bytes), "teardownSHA256":sha(teardown_raw), "testLogSHA256": sha(log),
            "nativeStagesSHA256": sha(stages), "nativeStageLogcatSHA256":sha(native_logcat), "nativeStageLogcatPid":next(iter(actual_pids)),
            "integritySHA256": sha(manifest_raw), "diagnostics": diagnostics, "diagnosticHierarchySHA256":hierarchy_evidence,
            "diagnosticPixelEvidence":pixel_evidence}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("--phase", choices=("pre", "post"), required=True)
    args = parser.parse_args()
    try:
        print(json.dumps(verify_offline_state(args.directory, args.phase), sort_keys=True))
    except (OSError, ValueError, TypeError, UnicodeError) as exc:
        print(f"Offline host proof rejected: {exc}")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
