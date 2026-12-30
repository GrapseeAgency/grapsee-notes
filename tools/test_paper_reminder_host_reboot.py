#!/usr/bin/env python3
"""Synthetic parser tests only. Hosted proof still requires actual adb output."""
import json
import pathlib
import tempfile
import unittest
from paper_reminder_host_reboot import ACTION, APP, RAW_FILES, pending_exact, read_state, sha, verify_reboot_receipts, verify_stage

ID = "11111111-1111-4111-8111-111111111111"
GEN = "22222222-2222-4222-8222-222222222222"
NOTE = "33333333-3333-4333-8333-333333333333"
URI = f"grapsee-notes://local-reminder/{ID}/{GEN}"
EPOCH = 1798560240000
ALARM = f"""Current Alarm Manager state:
  2 pending alarms:
    RTC_WAKEUP #0: Alarm{{abcd123 type 0 origWhen 1798560000000 whenElapsed 3407500 com.android.settings}}
      tag=*walarm*:com.android.settings.battery.action.PERIODIC_JOB_UPDATE
      type=RTC_WAKEUP origWhen=2026-12-29 16:00:00.000 window=0
      operation=PendingIntent{{aaaa111: PendingIntentRecord{{111aaaa com.android.settings broadcastIntent}}}}
    RTC_WAKEUP #1: Alarm{{bcda321 type 0 origWhen {EPOCH} whenElapsed 3647499 {APP}}}
      tag=*walarm*:{ACTION}
      type=RTC_WAKEUP origWhen=2026-12-29 16:04:00.000 window=+44m12s831ms
      operation=PendingIntent{{bbbb222: PendingIntentRecord{{222bbbb {APP} broadcastIntent}}}}
  Alarm Stats:
    *walarm*:{ACTION}"""
INTENTS = f"""  * com.android.settings: 1 items
    #0: PendingIntentRecord{{111aaaa com.android.settings broadcastIntent}}
      uid=1000 packageName=com.android.settings featureId=null type=broadcastIntent flags=0x4000000
      requestIntent=act=com.android.settings.battery.action.PERIODIC_JOB_UPDATE
  * {APP}: 1 items
    #0: PendingIntentRecord{{222bbbb {APP} broadcastIntent}}
      uid=10209 packageName={APP} featureId=null type=broadcastIntent flags=0x4000000
      requestIntent=act={ACTION} dat={URI} cmp={APP}/.PaperReminderReceiver"""


class HostRebootProofTests(unittest.TestCase):
    def test_exact_actual_alarm_and_reject_wrong_or_unknown(self):
        self.assertEqual(pending_exact(ALARM, INTENTS, URI, EPOCH)["token"], "222bbbb")
        failures = [(ALARM, INTENTS, URI, EPOCH-1), (ALARM, INTENTS, URI+"-stale", EPOCH),
                    (ALARM.replace("2 pending alarms", "3 pending alarms"), INTENTS, URI, EPOCH),
                    (ALARM.replace("222bbbb", "111aaaa"), INTENTS, URI, EPOCH),
                    (ALARM, INTENTS.replace("PaperReminderReceiver", "WrongReceiver"), URI, EPOCH),
                    (ALARM, INTENTS+"\n      canceled=true", URI, EPOCH),
                    (ALARM, INTENTS+"\n"+INTENTS.split(f"  * {APP}: 1 items\n")[1], URI, EPOCH)]
        for case in failures:
            with self.subTest(case=case):
                with self.assertRaises(ValueError): pending_exact(*case)

    def snapshots(self, path, stage, boot, stopped=False, unlocked=True):
        raw = {"package": f"Packages:\n  Package [com.grapsee.notes] (abcd):\n    User 0: installed=true stopped={str(stopped).lower()} notLaunched=false\n",
               "user-state": "RUNNING_UNLOCKED\n" if unlocked else "RUNNING_LOCKED\n", "boot-count": f"{boot}\n",
               "alarm": ALARM, "intents": INTENTS}
        for name in RAW_FILES:
            (path / f"diagnostic-host-{stage}-{name}.txt").write_text(raw[name])

    def test_true_boot_and_bound_exact_raw_receipts(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp); before = root/"before"; after = root/"after"; before.mkdir(); after.mkdir()
            identity = before/"diagnostic-reminder-reboot-identity.txt"
            identity.write_text(json.dumps({"id": ID,"generation": GEN,"noteId": NOTE,"bootCount":1,"dueAtMillis":EPOCH,"triggerAtMillis":EPOCH}))
            self.snapshots(before,"preboot-initial",1,stopped=True)
            self.assertTrue(read_state(before,"preboot-initial")["packageStopped"])
            self.snapshots(before,"preboot",1); self.snapshots(after,"postboot",2)
            for path, stage in ((before,"preboot"),(after,"postboot")):
                (path/f"diagnostic-host-{stage}-verified.json").write_text(json.dumps(verify_stage(path,stage,identity)))
            post=after/"diagnostic-host-postboot-verified.json"
            (after/"diagnostic-reminder-reboot-proof.txt").write_text("host pre-instrument SHA256="+sha(post))
            with self.assertRaises(ValueError): verify_reboot_receipts(before,after)
            (before/"diagnostic-host-preboot-user-launch.txt").write_text(f"Status: ok\nActivity: {APP}/.NotesActivity\n")
            self.assertEqual(verify_reboot_receipts(before,after)["afterBootCount"],2)
            self.snapshots(after,"postboot",1)
            with self.assertRaises(ValueError): verify_reboot_receipts(before,after)
            self.snapshots(after,"postboot",2,unlocked=False)
            with self.assertRaises(ValueError): verify_reboot_receipts(before,after)
            self.snapshots(after,"postboot",2,stopped=True)
            with self.assertRaises(ValueError): verify_reboot_receipts(before,after)
            self.snapshots(after,"postboot",2)
            (after/"diagnostic-host-postboot-alarm.txt").write_text(ALARM+"\n")
            with self.assertRaises(ValueError): verify_reboot_receipts(before,after)


if __name__ == "__main__":
    unittest.main()
