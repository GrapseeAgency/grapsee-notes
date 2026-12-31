#!/usr/bin/env python3
"""Strict noncanonical native integrity seal. No screenshot or layout credit."""
from __future__ import annotations
import argparse
import hashlib
import json
import re
from pathlib import Path
from xml.etree import ElementTree as ET

OWNER = "com.grapsee.notes.PaperDraftExitOwnerNativeTest"
STORAGE = "com.grapsee.notes.NotebookPrivateStorageNativeTest"
CASES = {
    **{f"{theme}-editor-owner": (theme, OWNER + "#testRealDraftExitOwnerAcrossRecreationAndNoteSwitch")
       for theme in ("Light", "Dark")},
    **{f"{theme}-home-owner": (theme, OWNER + "#testRealHomeDeleteOwnerAcrossCancelAndNavigation")
       for theme in ("Light", "Dark")},
    "storage": ("Light", STORAGE + "#testActualPrivateStoreNoFollowRoundtripAndCorruptionRollback"),
}
EDITOR_REJECT = "captured old actual UI callback rejected; exact current editor/request and notebook unchanged"
EDITOR_PROOF = [
    "actual recreation retained exact active modal and unsaved draft",
    EDITOR_REJECT,
    "fresh real confirmation discarded only its own unsaved draft",
    *([EDITOR_REJECT] * 4),
    "fresh actual recreated Delete moved only B to durable Bin; C and both original bodies exact",
]
HOME_REJECT = "captured old actual Home action rejected with exact current modal/route and notebook bytes"
HOME_OPENER = "captured old actual Home opener rejected while fresh real modal retains its request and bytes"
HOME_PROOF = [
    HOME_REJECT, HOME_REJECT, HOME_OPENER, HOME_REJECT, HOME_REJECT, HOME_OPENER,
    *([HOME_REJECT] * 5),
    "fresh actual Home Delete moved only A to real durable Bin",
    "actual native Bin Restore durably preserved both exact note records",
]
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
FOCUS = re.compile(r"\s*mCurrentFocus=Window\{[^}]*\scom\.google\.android\.apps\.nexuslauncher/[^}]+\}")
LOG = re.compile(r"^I/(PaperDraftExitOwner|PaperStorageIntegrity)\(\s*(\d+)\): (.+)$")
STAGE = re.compile(r"^(\d+) actual (.+)$")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def raw(path: Path) -> str:
    require(path.is_file() and not path.is_symlink(), f"missing safe raw file {path.name}")
    return path.read_text(encoding="utf-8")


def fields(path: Path):
    pairs = {}
    for line in raw(path).splitlines():
        if not line:
            continue
        key, sep, value = line.partition("=")
        require(sep and key and key not in pairs, f"invalid duplicate field {path.name}: {key}")
        pairs[key] = value
    return pairs


def stage_proof(directory: Path, label: str, native_lines: list[tuple[str, str, str]]):
    stages = raw(directory / "native-stages.txt").splitlines()
    require(stages and all(STAGE.fullmatch(x) for x in stages), "invalid actual stage file")
    parsed = [STAGE.fullmatch(x) for x in stages]
    times = [int(x.group(1)) for x in parsed]
    require(times[0] > 0 and times == sorted(times), "invalid actual monotonic stage time order")
    require(native_lines and all(t == "PaperDraftExitOwner" for t, _, _ in native_lines),
            "wrong actual native stage tag")
    require(len({pid for _, pid, _ in native_lines}) == 1, "native stage log came from multiple processes")
    require([m for _, _, m in native_lines] == stages, "native actual file/logcat stage lines differ")
    wanted = EDITOR_PROOF if label.endswith("-editor-owner") else HOME_PROOF
    actual = [x.group(2) for x in parsed if x.group(2) in set(wanted)]
    require(actual == wanted, "actual proof milestones missing, duplicate or out of order")
    proof_times = [int(x.group(1)) for x in parsed if x.group(2) in set(wanted)]
    require(all(a < b for a, b in zip(proof_times, proof_times[1:])), "actual proof times not strictly ordered")
    proof = {"process": native_lines[0][1], "stageCount": len(stages), "proofStages": actual, "proofUptimeMillis": proof_times}
    if label.endswith("-home-owner"):
        geometry = re.compile(r"actual Bin modal (paper-bin-restore-(?:confirm|cancel)) widthDp=([0-9.]+) heightDp=([0-9.]+) visibleBounds=([0-9.]+)x([0-9.]+) semanticSize=(\d+)x(\d+)")
        touch = "one actual confirmed Bin Restore touch after both genuine full48 actions"
        measured = []
        for i, match in enumerate(parsed):
            if entry := geometry.fullmatch(match.group(2)):
                tag, wd, hd, wp, hp, sw, sh = entry.groups()
                values = list(map(float, (wd, hd, wp, hp, sw, sh)))
                require(values[0] >= 47.98 and values[1] >= 47.98 and values[2] >= values[4]-1 and values[3] >= values[5]-1,
                        "actual real Bin dialog target not full48/visible")
                require(abs(values[0]*2.25-values[2]) <= .25 and abs(values[1]*2.25-values[3]) <= .25,
                        "actual Bin modal dp/pixel geometry inconsistent")
                measured.append((i, tag, wd, hd, wp, hp))
        require([x[1] for x in measured] == ["paper-bin-restore-confirm", "paper-bin-restore-cancel"],
                "actual unique Bin Restore/Cancel geometry missing")
        touches = [i for i,x in enumerate(parsed) if x.group(2) == touch]
        moved = [i for i,x in enumerate(parsed) if x.group(2) == HOME_PROOF[-2]]
        restored = [i for i,x in enumerate(parsed) if x.group(2) == HOME_PROOF[-1]]
        require(len(touches)==len(moved)==len(restored)==1 and moved[0]<measured[0][0]<measured[1][0]<touches[0]<restored[0],
                "actual measured single Restore touch sequence missing")
        proof["actualBinRestoreTargets"] = [{"tag":tag,"widthDp":float(wd),"heightDp":float(hd),"widthPx":float(wp),"heightPx":float(hp)} for _,tag,wd,hd,wp,hp in measured]
    return proof


def verify_case(directory: Path, label: str, *, cases=CASES, avd_prefix="paper-android-integrity", stage_verifier=stage_proof):
    theme, method = cases[label]
    request = fields(directory / "instrument-request.txt")
    require(request == {"method": method, "theme": theme}, "wrong actual native invocation")
    pre = fields(directory / "preflight.txt")
    post = fields(directory / "postflight.txt")
    require(pre == post, "actual guest changed during the test")
    require(set(pre) == {"avd", "serial", "pid", "bootId", "sdk", "boot", "size", "density", "font", "fingerprint", "night"},
            "incomplete actual guest fields")
    require(pre["avd"] == f"{avd_prefix}-{label}" and pre["serial"] == "emulator-5556"
            and pre["pid"].isdigit() and int(pre["pid"]) > 0 and UUID.fullmatch(pre["bootId"])
            and pre["sdk"] == "35" and pre["boot"] == "1", "wrong actual guest identity")
    require(pre["size"] in {"Override size: 891x1980", "Physical size: 891x1980"}
            and pre["density"] in {"Override density: 360", "Physical density: 360"}
            and pre["font"] == "1.0" and ("sdk_gphone" in pre["fingerprint"] or "generic" in pre["fingerprint"])
            and pre["night"] == ("Night mode: yes" if theme == "Dark" else "Night mode: no"),
            "wrong actual guest viewport/theme/fingerprint")
    for filename in ("adb-devices-before.txt", "adb-devices-after-teardown.txt"):
        devices = raw(directory / filename).splitlines()
        require(devices and devices[0] == "List of devices attached"
                and not any(re.match(r"^emulator-5556\s", x) for x in devices), "actual serial already active or not torn down")
    require(not raw(directory / "preinstall-packages.txt").strip(), "fresh guest already had a Grapsee APK")
    for name, pkg in (("app", "com.grapsee.notes"), ("test", "com.grapsee.notes.test")):
        install = raw(directory / f"install-{name}.txt").splitlines()
        require(install.count("Success") == 1 and not any("Failure" in x for x in install), f"actual {name} install not successful")
        installed = raw(directory / f"{name}-path.txt").splitlines()
        require(len(installed) == 1 and re.fullmatch(r"package:/data/app/[^\n]*" + re.escape(pkg) + r"-[^\n]+/base\.apk", installed[0]),
                f"actual {name} package installation path invalid")
    focus = raw(directory / "launcher-focus.txt").splitlines()
    for phase in ("before-viewport", "after-install"):
        sample = [line.removeprefix(phase + " ") for line in focus if line.startswith(phase + " ")]
        require(len(sample) >= 3 and all(FOCUS.fullmatch(x) for x in sample[-3:]), f"actual launcher did not stabilize {phase}")
    teardown = fields(directory / "teardown.txt")
    require(teardown == {"avd": pre["avd"], "pid": pre["pid"], "bootId": pre["bootId"],
                         "processExited": "true", "serialAbsent": "true", "avdDeleteSucceeded": "true",
                         "avdDirectoryAbsent": "true", "avdIniAbsent": "true"}, "actual exact guest/AVD teardown missing")
    raw(directory / "avd-delete.txt") # Actual avdmanager invocation output, which may be empty.
    require(raw(directory / "instrument-status.txt").strip() == "0", "real instrumentation did not exit 0")
    test_log = raw(directory / "test.log")
    require(len(re.findall(r"(?m)^OK \(1 test\)\s*$", test_log)) == 1
            and not re.search(r"FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED|Tests run:", test_log)
            and re.search(r"(?m)^" + re.escape(method.split("#")[0]) + r":\.\s*$", test_log)
            and re.search(r"(?m)^Time: [0-9]+(?:\.[0-9]+)?\s*$", test_log),
            "actual exact single native test did not pass")
    native_lines = [match.groups() for line in raw(directory / "native-logcat.txt").splitlines()
                    if (match := LOG.fullmatch(line))]
    if label == "storage":
        require(len(native_lines) == 1 and native_lines[0][0] == "PaperStorageIntegrity", "actual unique private-storage proof missing")
        line = native_lines[0][2]
        match = re.fullmatch(r"actual-sdk=35 notebook-bytes=(\d+) write-ms=(\d+) read-ms=(\d+) exact-roundtrip\+export\+corruption-rollback\+draft\+symlink=PASS", line)
        require(match and int(match.group(1)) > 500_000, "actual private-storage proof incomplete")
        proof = {"process": native_lines[0][1], "notebookBytes": int(match.group(1)),
                 "writeMillis": int(match.group(2)), "readMillis": int(match.group(3)), "nativeProof": line}
    else:
        proof = stage_verifier(directory, label, native_lines)
    return {"passed": True, "method": method, "theme": theme, "guest": pre, "proof": proof}


def verify_build(root: Path, revision: str):
    require(re.fullmatch(r"[0-9a-f]{40}", revision), "invalid exact source SHA")
    build = raw(root / "build-proof.txt").splitlines()
    apk_paths = ["android/app/build/outputs/apk/debug/app-debug.apk",
                 "android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"]
    require(len(build) == 3 and build[-1] == f"sha={revision}", "wrong source in actual build proof")
    for line, path in zip(build[:2], apk_paths):
        require(re.fullmatch(r"[0-9a-f]{64}  " + re.escape(path), line), "actual build APK digest missing")
    require("BUILD SUCCESSFUL" in raw(root / "build.log"), "actual Gradle build not successful")
    host = json.loads(raw(root / "host-test-proof.json"))
    require(isinstance(host, dict) and set(host) == {"tests", "failures", "errors", "skipped", "suites"}
            and all(type(v) is int for v in host.values()) and host["tests"] > 0 and host["suites"] > 0
            and host["failures"] == host["errors"] == host["skipped"] == 0, "actual host test results not complete")
    xml_paths = sorted((root / "host-results").glob("TEST-*.xml"))
    counts = dict(tests=0, failures=0, errors=0, skipped=0, suites=len(xml_paths))
    require(xml_paths, "actual raw host suite XML missing")
    for path in xml_paths:
        suite = ET.fromstring(raw(path))
        require(suite.tag == "testsuite", "invalid actual raw host suite XML")
        for key in ("tests", "failures", "errors", "skipped"):
            value = int(suite.attrib[key]);require(value >= 0, "negative actual host suite count");counts[key] += value
    require(counts == host, "actual raw host XML and summary counts differ")
    image = fields(root / "image-source.properties")
    require(image.get("AndroidVersion.ApiLevel") == "35" and image.get("SystemImage.Abi") == "x86_64"
            and image.get("SystemImage.TagId") == "google_apis", "wrong official Android image")
    require("KVM" in raw(root / "emulator-acceleration.txt") and "usable" in raw(root / "emulator-acceleration.txt")
            and "Android emulator version" in raw(root / "emulator-version.txt"), "actual emulator acceleration not proved")
    return host


def seal(root: Path, revision: str, *, cases_expected=CASES, case_verifier=verify_case):
    errors = []
    try:
        host = verify_build(root, revision)
    except Exception as exc:
        host = None
        errors.append(f"build: {exc}")
    cases = {}
    for label in cases_expected:
        try:
            cases[label] = case_verifier(root / "raw" / label, label)
        except Exception as exc:
            cases[label] = {"passed": False, "error": str(exc)}
            errors.append(f"{label}: {exc}")
    boots = [x["guest"]["bootId"] for x in cases.values() if x["passed"]]
    if len(boots) != len(set(boots)):
        errors.append("actual fresh guest boot identities were reused")
    files = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():
            errors.append(f"unsafe evidence symlink: {path.relative_to(root)}")
        elif path.is_file() and path.name != "receipt.json":
            with path.open("rb") as stream:
                files[str(path.relative_to(root))] = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"format": 1, "revision": revision, "gatePassed": not errors, "noncanonical": True,
            "hostTests": host, "cases": cases, "errors": errors, "rawFileSHA256": files}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--evidence", type=Path, required=True)
    parser.add_argument("--revision", required=True)
    args = parser.parse_args()
    report = seal(args.evidence, args.revision)
    (args.evidence / "receipt.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"revision": report["revision"], "gatePassed": report["gatePassed"], "errors": report["errors"]}, indent=2))
    return 0 if report["gatePassed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
