#!/usr/bin/env python3
"""Read-only verification of actual hosted API35 reboot alarm observations.

No alarm, broadcast, app state, permission or clock is changed here. The
workflow captures real adb output before/after boot, outside instrumentation.
Unknown or ambiguous system dump grammar fails closed.
"""
import argparse
import hashlib
import json
import pathlib
import re

APP = "com.grapsee.notes"
ACTION = APP + ".PAPER_REMINDER_ALARM"
TAG = "tag=*walarm*:" + ACTION
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
SECTION = re.compile(r"^  (\d+) pending alarms:\s*$")
ALARM = re.compile(r"^    ([A-Z_]+) #\d+: Alarm\{([0-9a-fA-F]+) type (\d+) origWhen (-?\d+) whenElapsed (-?\d+) ([^}]+)\}$")
INTENT = re.compile(r"^\s+#\d+: PendingIntentRecord\{([0-9a-fA-F]+) ([^\s}]+) ([a-zA-Z]+)\}\s*$")
OPERATION = re.compile(r"^operation=PendingIntent\{[0-9a-fA-F]+: PendingIntentRecord\{([0-9a-fA-F]+) com\.grapsee\.notes broadcastIntent\}\}\s*$")
STATE_FILES = ("package", "user-state", "boot-count")
RAW_FILES = STATE_FILES + ("alarm", "intents")


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def phase_path(folder, phase, kind):
    return pathlib.Path(folder) / f"diagnostic-host-{phase}-{kind}.txt"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_state(folder, phase):
    pkg = phase_path(folder, phase, "package").read_text()
    # Actual API35 dumpsys package User 0 entry, not any other package/profile.
    headers = re.findall(r"^\s*Package \[com\.grapsee\.notes\] \([^)]+\):\s*$", pkg, re.MULTILINE)
    require(len(headers) == 1, "Actual Grapsee package observation missing or ambiguous")
    users = [line for line in pkg.splitlines() if re.match(r"^\s*User 0:\s+", line) and "installed=" in line and "stopped=" in line]
    require(len(users) == 1, "Unknown or ambiguous actual package user-0 state")
    observed = re.findall(r"\b(installed|stopped)=(true|false)\b", users[0])
    require(len(observed) == 2 and len(dict(observed)) == 2, "Ambiguous actual installed/stopped fields")
    fields = dict(observed)
    require(fields.get("installed") == "true" and fields.get("stopped") in ("true", "false"),
            "Actual installed/stopped package state unavailable")
    user = phase_path(folder, phase, "user-state").read_text().strip()
    # Read the real am user state. No assumption from sys.boot_completed.
    require(re.fullmatch(r"(?:RUNNING_UNLOCKED|RUNNING_LOCKED|RUNNING_UNLOCKING|BOOTING|STOPPING|SHUTDOWN)", user) is not None,
            "Unknown actual started-user state")
    count = phase_path(folder, phase, "boot-count").read_text().strip()
    require(re.fullmatch(r"\d+", count) is not None, "Actual device boot count unavailable")
    return {"packageStopped": fields["stopped"] == "true", "userState": user, "bootCount": int(count)}


def identity(path):
    value = json.loads(pathlib.Path(path).read_text())
    for key in ("id", "generation", "noteId"):
        require(isinstance(value.get(key), str) and UUID.fullmatch(value[key]) is not None, "Invalid actual reminder identity")
    for key in ("bootCount", "dueAtMillis", "triggerAtMillis"):
        require(type(value.get(key)) is int and value[key] >= 0, "Invalid actual reminder boot/trigger identity")
    require(value["dueAtMillis"] > 0 and value["triggerAtMillis"] > 0, "Invalid reminder epoch")
    return value


def pending_exact(alarm_dump, intent_dump, uri, epoch):
    # Same fail-closed API35 pending-section/token ownership as the existing
    # native PaperNativeAlarmEvidence parser, now on host observations.
    lines = alarm_dump.splitlines()
    starts = [i for i, line in enumerate(lines) if SECTION.fullmatch(line)]
    require(len(starts) == 1, "Unknown/ambiguous actual AlarmManager pending section")
    start = starts[0]
    count = int(SECTION.fullmatch(lines[start]).group(1))
    end = next((i for i in range(start + 1, len(lines)) if lines[i].strip() and not lines[i].startswith("    ")), len(lines))
    rows = lines[start + 1:end]
    heads = [i for i, line in enumerate(rows) if ALARM.fullmatch(line)]
    require(len(heads) == count, "Actual AlarmManager pending record count mismatch")
    require(not any(line.strip() == TAG for i, line in enumerate(lines) if not start < i < end),
            "Actual reminder tag outside recognized active pending store")
    matching = []
    for index, h in enumerate(heads):
        parsed = ALARM.fullmatch(rows[h])
        body = rows[h:heads[index + 1] if index + 1 < len(heads) else len(rows)]
        if not any(x.strip() == TAG for x in body):
            continue
        require((parsed.group(1), parsed.group(3), parsed.group(6)) == ("RTC_WAKEUP", "0", APP),
                "Actual reminder is not the expected app RTC_WAKEUP")
        require(any(x.strip().startswith("type=RTC_WAKEUP ") for x in body), "Missing actual RTC_WAKEUP type")
        owned = [OPERATION.fullmatch(x.strip()) for x in body if OPERATION.fullmatch(x.strip())]
        require(len(owned) == 1, "Unique actual broadcast PendingIntent missing")
        matching.append((owned[0].group(1), int(parsed.group(4)), "\n".join(body)))
    require(sum(x.strip() == TAG for x in rows) == len(matching), "Unowned active reminder tag")
    require(len(matching) == 1, "Expected exactly one actual pending reminder")
    token, trigger, alarm_block = matching[0]
    require(trigger == epoch, "Actual RTC_WAKEUP trigger epoch differs")
    lines = intent_dump.splitlines()
    starts = [i for i, line in enumerate(lines) if INTENT.fullmatch(line)]
    actual_intents = []
    for index, i in enumerate(starts):
        record = INTENT.fullmatch(lines[i])
        if record.groups() != (token, APP, "broadcastIntent"):
            continue
        next_header = starts[index + 1] if index + 1 < len(starts) else len(lines)
        end = next((j for j in range(i + 1, next_header) if lines[j].lstrip().startswith("* ")), next_header)
        body = lines[i:end]
        if any("canceled=true" in line for line in body):
            continue
        owner = any(line.lstrip().startswith("uid=") and f"packageName={APP}" in line.split() for line in body)
        requests = [line.strip()[len("requestIntent="):] for line in body if line.lstrip().startswith("requestIntent=")]
        if owner and len(requests) == 1 and {f"act={ACTION}", f"dat={uri}", f"cmp={APP}/.PaperReminderReceiver"}.issubset(requests[0].split()):
            actual_intents.append("\n".join(body))
    require(len(actual_intents) == 1, "Unique exact current app broadcast PendingIntent URI missing")
    return {"token": token, "triggerEpochMillis": trigger, "alarmBlock": alarm_block, "intentBlock": actual_intents[0]}


def verify_stage(folder, phase, identity_path):
    require(phase in ("preboot", "postboot"), "Unknown actual reboot proof phase")
    state = read_state(folder, phase)
    record = identity(identity_path)
    require(not state["packageStopped"] and state["userState"] == "RUNNING_UNLOCKED", "Actual target stopped or user not unlocked")
    require(state["bootCount"] == record["bootCount"] if phase == "preboot" else state["bootCount"] > record["bootCount"],
            "Actual boot count does not establish the requested phase")
    uri = f'grapsee-notes://local-reminder/{record["id"]}/{record["generation"]}'
    actual = pending_exact(phase_path(folder, phase, "alarm").read_text(), phase_path(folder, phase, "intents").read_text(), uri, record["triggerAtMillis"])
    return {"phase": phase, **state, "identitySHA256": sha(pathlib.Path(identity_path)), "reminderId": record["id"],
            "generation": record["generation"], "noteId": record["noteId"], "dueAtMillis": record["dueAtMillis"],
            "exactURI": uri, **actual, "rawSHA256": {name: sha(phase_path(folder, phase, name)) for name in RAW_FILES}}


def verify_reboot_receipts(before, after):
    before, after = pathlib.Path(before), pathlib.Path(after)
    identity_path = before / "diagnostic-reminder-reboot-identity.txt"
    initial = read_state(before, "preboot-initial")
    pre = verify_stage(before, "preboot", identity_path)
    post = verify_stage(after, "postboot", identity_path)
    require(initial["bootCount"] == pre["bootCount"], "Initial actual preboot observation came from another boot")
    launch = before / "diagnostic-host-preboot-user-launch.txt"
    if initial["packageStopped"]:
        require(launch.is_file(), "Actually stopped package lacked real preboot user-like launch")
        output = launch.read_text()
        require(re.search(r"^Status: ok\s*$", output, re.MULTILINE) is not None and
                re.search(r"^Activity: com\.grapsee\.notes/(?:\.|com\.grapsee\.notes\.)?NotesActivity\s*$", output, re.MULTILINE) is not None,
                "Actual preboot user-like activity launch not confirmed")
    else:
        require(not launch.exists(), "Unexpected preboot launch without actual stopped package")
    pre_file = before / "diagnostic-host-preboot-verified.json"
    post_file = after / "diagnostic-host-postboot-verified.json"
    require(json.loads(pre_file.read_text()) == pre and json.loads(post_file.read_text()) == post,
            "Actual host reboot proof no longer matches raw system observations")
    require("host pre-instrument SHA256=" + sha(post_file) in (after / "diagnostic-reminder-reboot-proof.txt").read_text(),
            "Actual native postboot/cancel proof does not bind the host pre-instrument observation")
    return {"initialPackageStopped": initial["packageStopped"], "prebootProofSHA256": sha(pre_file),
            "postbootProofSHA256": sha(post_file), "beforeBootCount": pre["bootCount"], "afterBootCount": post["bootCount"],
            "exactURI": post["exactURI"], "triggerEpochMillis": post["triggerEpochMillis"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("stopped", "verify"))
    parser.add_argument("folder", type=pathlib.Path)
    parser.add_argument("phase", choices=("preboot-initial", "preboot", "postboot"))
    parser.add_argument("identity_path", type=pathlib.Path, nargs="?")
    args = parser.parse_args()
    if args.action == "stopped":
        state = read_state(args.folder, args.phase)
        require(state["userState"] == "RUNNING_UNLOCKED", "Actual preboot user is not unlocked")
        print("true" if state["packageStopped"] else "false")
    else:
        require(args.identity_path is not None, "Actual reminder identity required")
        print(json.dumps(verify_stage(args.folder, args.phase, args.identity_path), indent=2, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as error:
        raise SystemExit(str(error))
