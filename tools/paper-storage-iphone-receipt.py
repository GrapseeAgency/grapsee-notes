#!/usr/bin/env python3
"""Fail closed on actual Xcode 16+ iOS Simulator XCTest result evidence."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import re
import sys

CASES = {
    "testNotebookDuplicateKeysNeverAuthorizeReplacingActualSavedBytes",
    "testExplicitDraftAndMediaDuplicateKeysAreNotRecoverableRecords",
    "testTemplateAndReminderDuplicateKeysNeverAuthorizeMutation",
    "testHistoricValidUnicodeAndEscapedNullStillRoundtripExactly",
    "testMalformedJSONAndNonRegularEntriesLeaveExactBytesUntouched",
    "testLargeLegitimateNotebookPreservesExactUnicodeWithoutAnArbitraryNewLimit",
}
SUITE = "PrivateStorageIntegrityTests"


def case_nodes(value, ancestry=()):
    """Walk the actual xcresulttool test tree, preserving class ownership."""
    if isinstance(value, list):
        for child in value:
            yield from case_nodes(child, ancestry)
    elif isinstance(value, dict):
        name = value.get("name")
        identifier = value.get("nodeIdentifier")
        own = tuple(str(x) for x in (name, identifier) if isinstance(x, str))
        if value.get("nodeType") == "Test Case":
            yield value, ancestry + own
        for child in value.get("children", []):
            yield from case_nodes(child, ancestry + own)
        if "testNodes" in value:
            yield from case_nodes(value["testNodes"], ancestry + own)


def inspect(root: Path, sha: str):
    errors, results = [], {}
    def read(name):
        path = root / name
        if path.is_symlink() or not path.is_file():
            errors.append("Missing actual regular evidence file: " + name)
            return None
        return path.read_bytes()

    def read_json(name):
        raw = read(name)
        if raw is None:
            return {}
        try:
            result = json.loads(raw)
            if not isinstance(result, dict):
                raise ValueError("not an object")
            return result
        except (ValueError, UnicodeError):
            errors.append("Invalid actual JSON: " + name)
            return {}

    provenance = read_json("source-provenance.json")
    files = provenance.get("files")
    required = {"ios/Package.swift", "ios/Sources/NotesCore/StrictPrivateJSON.swift",
                "ios/Tests/NotesCoreTests/PrivateStorageIntegrityTests.swift"}
    if provenance.get("commit") != sha or not isinstance(files, dict) or not required.issubset(files):
        errors.append("Exact package source provenance missing or mismatched")
    elif any(not isinstance(item, dict) or not isinstance(item.get("bytes"), int)
             or item["bytes"] <= 0 or not re.fullmatch(r"[0-9a-f]{64}", str(item.get("sha256", "")))
             for item in files.values()):
        errors.append("Invalid package source manifest")

    bundle = root / "StorageNative.xcresult"
    members = {}
    if bundle.is_symlink() or not bundle.is_dir() or not any(bundle.iterdir()):
        errors.append("Actual native .xcresult bundle missing")
    else:
        for member in sorted(bundle.rglob("*")):
            relative = member.relative_to(bundle).as_posix()
            if member.is_symlink():
                errors.append("Symlink in actual native result bundle: " + relative)
                continue
            if member.is_dir():
                continue
            if not member.is_file():
                errors.append("Nonregular native result bundle member: " + relative)
                continue
            digest=hashlib.sha256()
            count=0
            with member.open("rb") as stream:
                for chunk in iter(lambda:stream.read(1024*1024),b""):
                    count+=len(chunk);digest.update(chunk)
            members[relative]={"bytes":count,"sha256":digest.hexdigest()}
        if not members:
            errors.append("Actual native result bundle has no regular file members")
    status = read("status.txt")
    if status is None or status.strip() != b"0":
        errors.append("Actual xcodebuild test exit status not successful")
    native_text = {}
    for name in ("xcode-version.txt", "iphone-sdk-version.txt", "package-scheme.txt", "simulator.txt", "xcode-destinations.txt"):
        raw = read(name)
        if raw is not None and not raw.strip():
            errors.append("Empty actual native provenance: " + name)
        native_text[name] = (raw or b"").decode(errors="replace")
    native = native_text["simulator.txt"]
    udid = re.search(r"(?m)^udid=([0-9A-Fa-f-]{36})$", native)
    runtime = re.search(r"(?m)^runtime=(com\.apple\.CoreSimulator\.SimRuntime\.iOS-[^\n]+)$", native)
    device = re.search(r"(?m)^device=(com\.apple\.CoreSimulator\.SimDeviceType\.iPhone-[^\n]+)$", native)
    destinations = native_text["xcode-destinations.txt"]
    if not udid or not runtime or not device or not any(
        "iOS Simulator" in line and udid.group(1) in line for line in destinations.splitlines()
    ):
        errors.append("Actual iPhone Simulator destination not proven")
    cleanup=(read("cleanup-status.txt") or b"").decode(errors="replace").strip()
    read("cleanup.log")
    post=read_json("post-cleanup-devices.json").get("devices")
    if not udid or cleanup!="deleted="+udid.group(1) or not isinstance(post,dict) or not all(isinstance(rows,list) for rows in post.values()):
        errors.append("Actual exact disposable Simulator teardown not proven")
    elif any(not isinstance(row,dict) or not isinstance(row.get("udid"),str) or row["udid"].lower()==udid.group(1).lower()
             for rows in post.values() for row in rows):
        errors.append("Created Simulator still listed or actual cleanup device evidence malformed")
    scheme = native_text["package-scheme.txt"].strip()
    schemes = read_json("schemes.json")
    listed = (schemes.get("workspace") or schemes.get("project") or {}).get("schemes", [])
    if scheme not in ("NotesCore-Package", "NotesCore") or scheme not in listed:
        errors.append("Actual selected Xcode test scheme not proven")
    text = (read("test.log") or b"").decode(errors="replace")
    if "** TEST SUCCEEDED **" not in text:
        errors.append("Actual Xcode native test success not observed")
    summary = read_json("result-summary.json")
    for key, expected in (("totalTestCount", 6), ("passedTests", 6), ("failedTests", 0), ("skippedTests", 0)):
        # bool is an int subclass; reject it as a count.
        if type(summary.get(key)) is not int or summary[key] != expected:
            errors.append("Wrong actual XCTest summary " + key)
    if summary.get("result") != "Passed" or summary.get("expectedFailures", 0) != 0 or summary.get("testFailures"):
        errors.append("Actual XCTest summary not a clean pass")
    tree = read_json("result-tests.json")
    for node, ancestry in case_nodes(tree):
        identifier = node.get("nodeIdentifier", "")
        name = node.get("name", "")
        if not isinstance(identifier, str) or not isinstance(name, str):
            errors.append("Unexpected actual XCTest case identity")
            continue
        matches = [case for case in CASES if name.removesuffix("()") == case or
                   identifier.removesuffix("()").split("/")[-1].split(".")[-1] == case]
        if len(matches) != 1 or not any(SUITE in piece for piece in ancestry):
            errors.append("Unexpected actual XCTest case: " + identifier)
            continue
        case = matches[0]
        if case in results:
            errors.append("Duplicate actual XCTest case: " + case)
        results[case] = node.get("result")
        if node.get("result") != "Passed":
            errors.append("Actual XCTest did not pass: " + case)
    if set(results) != CASES or len(results) != 6:
        errors.append("Exact six native XCTest methods not observed")
    metrics = re.findall(r"PRIVATE_STORAGE_LARGE_TEST bytes=(\d+) writeSeconds=([0-9.eE+\-]+) readSeconds=([0-9.eE+\-]+)", text)
    metric = None
    if len(metrics) == 1:
        try:
            count, write, read_time = int(metrics[0][0]), float(metrics[0][1]), float(metrics[0][2])
            if count > 500000 and math.isfinite(write) and math.isfinite(read_time) and write >= 0 and read_time >= 0:
                metric = {"bytes": count, "writeSeconds": write, "readSeconds": read_time}
        except ValueError:
            pass
    if metric is None:
        errors.append("Actual large valid notebook timing/bytes not observed")
    hashes = {}
    for name in ("source-provenance.json", "simulator.txt", "xcode-destinations.txt", "test.log", "result-summary.json", "result-tests.json", "cleanup-status.txt", "post-cleanup-devices.json", "cleanup.log"):
        path = root / name
        if path.is_file() and not path.is_symlink():
            hashes[name] = hashlib.sha256(path.read_bytes()).hexdigest()
    return {"commit": sha, "platform": "iOS Simulator", "canonicalFrames": 0, "passed": not errors,
            "tests": results, "actualLargeNotebook": metric, "evidenceSHA256": hashes, "xcresultMembers": members, "errors": errors}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dir", required=True, type=Path)
    parser.add_argument("--sha", required=True)
    args = parser.parse_args()
    try:
        receipt = inspect(args.dir, args.sha)
    except (OSError, ValueError, TypeError, AttributeError) as exc:
        receipt = {"commit": args.sha, "platform": "iOS Simulator", "canonicalFrames": 0,
                   "passed": False, "errors": ["Actual evidence could not be inspected: "+str(exc)]}
    args.dir.mkdir(parents=True, exist_ok=True)
    (args.dir/"receipt.json").write_text(json.dumps(receipt, indent=2)+"\n")
    print(json.dumps(receipt, indent=2))
    return 0 if receipt["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
