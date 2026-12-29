#!/usr/bin/env python3
"""Seal actual iPhone permission/UNUserNotificationCenter scheduling evidence."""
import argparse,hashlib,json,pathlib,sys,uuid

PREFIX="grapsee.paper.reminder.GrapseePaperPhase1."
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def key(row):return PREFIX+str(uuid.UUID(row["id"])).lower()+"."+str(uuid.UUID(row["generation"])).lower()
def validate(data):
    if not isinstance(data,list) or not (1<=len(data)<=150):raise ValueError("Missing bounded genuine OS query snapshots")
    for item in data:
        if set(item)!={"observedAt","event","authorizationStatus","records","pending","delivered"}:raise ValueError("Unexpected snapshot schema")
        if item["authorizationStatus"] not in (0,1,2,3,4):raise ValueError("Unexpected native authorization")
        for row in item["records"]:
            if not set(row).issubset({"id","draftID","noteID","generation","dueAt","status","acknowledged","failure"}):raise ValueError("Unexpected private record fields")
            key(row)
        for oskey in item["pending"]+item["delivered"]:
            if not oskey.startswith(PREFIX):raise ValueError("Unrelated notification in fixture proof")
    return data

def rows(history,status=None):
    return [(i,r) for i in history for r in i["records"] if status is None or r["status"]==status]
def pending(history):
    return [(i,r) for i,r in rows(history,"scheduled") if i["authorizationStatus"]==2 and key(r) in i["pending"] and r.get("noteID")]
def staged(history):
    return [(i,r) for i,r in rows(history,"staged") if r.get("draftID") and not r.get("noteID") and key(r) not in i["pending"] and key(r) not in i["delivered"]]
def cancelled_clean(history,id):
    return any(r["id"]==id and r["status"]=="canceled" and not any(id.lower() in x.lower() for x in i["pending"]+i["delivered"])
               for i,r in rows(history,"canceled"))
def actual(root,case):
    d=root/"raw"/case
    log=d/"test.log";status=d/"status.txt";proof=d/"os-proof.json"
    if not(status.is_file() and status.read_text().strip()=="0" and log.is_file() and "** TEST SUCCEEDED **" in log.read_text(errors="replace") and proof.is_file()):
        raise ValueError(case+": genuine native job or actual OS query proof missing")
    return validate(json.loads(proof.read_text())),dict(case=case,passed=False,logSHA256=sha(log),osProofSHA256=sha(proof))

def evaluate(root):
    result=[]
    def add(name,fn):
        try:
            item=fn();item["passed"]=True
        except (OSError,ValueError,KeyError,TypeError,AssertionError) as err:item=dict(case=name,passed=False,reason=str(err))
        result.append(item)
    def deny():
        hist,item=actual(root,"denied")
        assert hist[0]["authorizationStatus"]==0,"Initial authorization must be genuinely not determined"
        assert any(i["authorizationStatus"]==1 for i in hist),"Actual denied OS authorization missing"
        intents={r["id"] for _,r in staged(hist)}
        assert len(intents)==1,"Repeated same-due Confirm must retain exact draft reminder ID"
        ident=intents.pop()
        failures=[r for i,r in rows(hist,"failed") if r["id"]==ident and r.get("noteID") and i["authorizationStatus"]==1 and key(r) not in i["pending"]]
        assert len({r["generation"] for r in failures})>=2,"Explicit denied retry must preserve identity with a new generation"
        assert failures[0]["dueAt"]==failures[-1]["dueAt"],"Denied retry changed chosen time"
        assert all(not i["pending"] and not i["delivered"] for i in hist),"Unexpected native pending or delivered notification while denied"
        assert cancelled_clean(hist,ident),"Actual cancel of denied record missing"
        item["reminderID"]=ident;return item
    add("denied",deny)
    def grant():
        hist,item=actual(root,"grant")
        assert hist[0]["authorizationStatus"]==0
        accepted=pending(hist)
        ids={r["id"] for _,r in accepted}
        assert len(ids)==2,"Two distinct genuine OS accepted saved reminder IDs expected"
        noteids={r["noteID"] for _,r in accepted}
        assert len(noteids)==1,"Actual direct reschedule changed saved note identity"
        staged_ids={r["id"] for _,r in staged(hist)}
        assert len(staged_ids)>=2 and ids & staged_ids and staged_ids-ids,"Separate unpublished staged draft proof missing"
        draft_only=staged_ids-ids
        assert all(not any(r["id"] in draft_only for r in i["records"]) for i in hist[-1:]),"Discarded draft reminder still durable"
        assert all(cancelled_clean(hist,id) for id in ids),"Actual cancel and deletion must clear both OS pending requests"
        item["reminderIDs"]=sorted(ids);return item
    add("grant",grant)
    def reboot():
        before,bi=actual(root,"before-reboot")
        after,ai=actual(root,"after-reboot")
        assert after[:len(before)]==before and len(after)>len(before),"Same-device durable proof history not retained across actual reboot"
        prior=pending(before)
        assert len({r["id"] for _,r in prior})==1
        old=prior[-1][1]
        later=[r for _,r in pending(after[len(before):]) if r["id"]==old["id"]]
        assert later and all(r["generation"]==old["generation"] and r["dueAt"]==old["dueAt"] and r["noteID"]==old["noteID"] for r in later),"Native pending OS identity not observed after reboot"
        assert cancelled_clean(after[len(before):],old["id"]),"Cancel after reboot not observed"
        device=(root/"reboot-device.txt").read_text().splitlines()[0].removeprefix("UDID=")
        uuid.UUID(device)
        for name,state in (("reboot-shutdown.json","Shutdown"),("reboot-booted.json","Booted")):
            snap=json.loads((root/name).read_text())
            assert any(x["udid"]==device and x["state"]==state for entries in snap["devices"].values() for x in entries),"Real same-device simulator reboot state missing"
        return dict(case="reboot",reminderID=old["id"],beforeLogSHA256=bi["logSHA256"],afterLogSHA256=ai["logSHA256"],
                    beforeOSProofSHA256=bi["osProofSHA256"],afterOSProofSHA256=ai["osProofSHA256"],
                    observation="Actual native pending ID after reboot and app launch; not prelaunch persistence proof")
    add("reboot",reboot)
    return result

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=pathlib.Path);p.add_argument("--commit",required=True);p.add_argument("--run",required=True)
    a=p.parse_args();root=a.root;root.mkdir(parents=True,exist_ok=True)
    build=root/"build-proof.txt";build_ok=build.is_file() and ("sha="+a.commit) in build.read_text()
    cases=evaluate(root)
    ok=build_ok and all(x["passed"] for x in cases)
    receipt=dict(schema=1,task="paper-local-reminders",platform="iphone",commit=a.commit,run=a.run,kind="native-simulator",
                 disposableOnly=True,buildProofSHA256=sha(build) if build.is_file() else None,cases=cases,
                 scheduledCancelRebootGate=ok,observedDeliveryGate=False,nativeReminderComplete=False,
                 scope="Actual scheduling, denied permission, cancellation, deletion and reboot. Actual notification delivery not tested by this suite.")
    with (root/"receipt.json").open("x") as f:json.dump(receipt,f,indent=2)
    print(json.dumps(receipt,indent=2))
    return 0 if ok else 1
if __name__=="__main__":sys.exit(main())
