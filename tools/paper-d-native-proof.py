#!/usr/bin/env python3
"""Independently validate actual disposable Batch D persisted notes and OS receipts.
Never writes app data, schedules notifications, injects proof, or treats a
fixture/typed status as a native scheduling receipt.
"""
import argparse,base64,hashlib,json,pathlib,plistlib,re,shutil,subprocess
DUE_TOLERANCE_SECONDS=1
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def same_receipt_result(actual,sealed):
    """Compare exact JSON structure of independently verified durable proof.
    JSON serialization represents Python tuples (attachment name, SHA256) as
    arrays. Normalize only that representation, never field values/bytes."""
    return json.loads(json.dumps(actual,allow_nan=False))==sealed
def uid(n):return f"00000000-0000-4000-8000-{n:012x}"
def key(s):return s.lower()
def attached_expected():
    return {uid(i):(name,hashlib.sha256(text.encode()).hexdigest()) for i,name,text in [
        (2002,"Current launch.txt","Current launch attachment — v5"),(2102,"Prior launch.txt","Prior launch attachment — v4"),
        (2040,"Ferry ticket.txt","Synthetic ferry booking attachment"),(2060,"Winter itinerary.txt","Synthetic deleted note attachment — restore retains bytes")]}
def by_id(rows):return {key(x["id"]):x for x in rows}
def origin_drawing_bytes(root,platform,all_notes):
    expected={}
    for suffix,folder,title in [("work","work","Disposable D Work drawing"),("root",None,"Disposable D root drawing")]:
        row=[n for n in all_notes if n.get("title")==title]
        assert len(row)==1 and row[0].get("folderId")==folder
        n=row[0];assert not n["body"] and len(n.get("attachments",[]))==1
        a=n["attachments"][0]
        assert key(a["id"])==key(n["id"]) and a["name"]==title+".gdraw"
        assert a.get("sourceKind","").lower()=="drawing"
        if platform=="android":
            assert a.get("mime")=="application/vnd.grapsee.drawing+json"
            p=root/f"diagnostic-d-origin-drawing-{suffix}.json";data=p.read_bytes();assert len(data)==a["size"]
        else:data=base64.b64decode(a["data"],validate=True)
        d=json.loads(data)
        assert key(d["id"])==key(a["id"]) and d["title"]==title and (d["width"],d["height"])==(1200,1600)
        assert d["schemaVersion"] in (1,2) and len(d["frames"])==1 and len(d["frames"][0]["layers"])==1
        objects=d["frames"][0]["layers"][0]["objects"]
        assert len(objects)==1 and objects[0]["kind"]=="stroke" and len(objects[0]["points"])>1
        assert len({(p["x"],p["y"]) for p in objects[0]["points"]})>1
        expected[key(a["id"])]=(a["name"],hashlib.sha256(data).hexdigest())
    return expected

def check_media(root,platform,all_notes,case):
    wanted=attached_expected();actual={}
    if case=="origin":wanted.update(origin_drawing_bytes(root,platform,all_notes))
    if platform=="android" and case=="create":
        scans=[n for n in all_notes if n.get("title")=="Disposable D Work scan"]
        assert len(scans)==1 and scans[0].get("folderId")=="work"
        attachments=scans[0].get("attachments",[]);assert len(attachments)==1
        a=attachments[0];assert a.get("sourceKind")=="SCAN" and a.get("mime")=="application/pdf"
        proof=root/"diagnostic-d-created-scan.pdf";data=proof.read_bytes()
        assert len(data)==a["size"] and data.startswith(b"%PDF-")
        assert key(a["id"]) not in wanted
        wanted[key(a["id"])]=(a["name"],sha(proof))
    if platform=="android":
        manifest=root/"diagnostic-d-attachment-manifest.json"
        entries=json.loads(manifest.read_text())
        for x in entries:
            k=key(x["id"]);assert k not in actual and x["bytes"]>0;actual[k]=(x["name"],x["sha256"])
    else:
        for n in all_notes:
            for x in n.get("attachments",[]):
                k=key(x["id"]);v=(x["name"],hashlib.sha256(base64.b64decode(x["data"],validate=True)).hexdigest())
                assert k not in actual or actual[k]==v;actual[k]=v
    assert actual==wanted,(actual,wanted)
    return actual
def verify_notebook(root,platform,case):
    file=root/"diagnostic-d-notebook.json"
    book=json.loads(file.read_text());notes=by_id(book["notes"]);deleted={key(x["note"]["id"]):x for x in book.get("deletedNotes",[])};revisions=by_id(book.get("revisions",[]))
    assert len(notes)==len(book["notes"]) and len(deleted)==len(book.get("deletedNotes",[])) and not set(notes)&set(deleted)
    assert len(book["collections"])==3
    original_folders={"work","personal","journal","ideas","study","travel"}
    folders=by_id(book["folders"])
    if case=="origin":
        assert len(folders)==8 and original_folders<=set(folders)
        added_folders={folders[i]["name"]:folders[i] for i in set(folders)-original_folders}
        assert set(added_folders)=={"Disposable D Work child","Disposable D root folder"}
        assert added_folders["Disposable D Work child"].get("parentId")=="work"
        assert added_folders["Disposable D root folder"].get("parentId") is None
    else:assert len(folders)==6 and set(folders)==original_folders
    original={uid(i) for i in [2,3,4,5,10,8,6,*range(100,117)]}
    assert original<=set(notes)
    assert len(revisions)==len(book.get("revisions",[]))
    files=check_media(root,platform,list(notes.values())+[x["note"] for x in deleted.values()]+[x["note"] for x in revisions.values()],case)
    # No data guessed from UI counts: actual durable records and attachment
    # bytes are checked with exact fixture identities.
    title_pairs=[(2,"Product Roadmap"),(3,"Meeting Notes"),(4,"Ideas & Experiments"),(5,"Weekend Plans"),(10,"Birds of the wetlands"),(8,"A river in bloom"),(6,"Launch checklist")]
    for i,title in title_pairs:assert notes[uid(i)]["title"]==title
    initial_archive={uid(i) for i in range(40,46)}
    initial_trash={uid(i) for i in range(60,64)}
    old_versions={uid(i) for i in range(500,504)}
    if case=="management":
        assert set(notes)==original|({uid(i) for i in range(40,46)}-{uid(41)})|{uid(60),uid(62),uid(63)}
        assert set(deleted)=={uid(41)} and set(revisions)==old_versions
        assert notes[uid(40)].get("archived",False)==False and notes[uid(40)].get("archivedAt") is None
        assert notes[uid(60)]["title"]=="Winter break" and notes[uid(60)]["folderId"]=="personal" and set(notes[uid(60)].get("tags",[]))=={"design"}
        assert notes[uid(60)].get("paperCoverIndex")==7
        assert deleted[uid(41)]["note"]["title"]=="Bedtime stories" and deleted[uid(41)]["note"].get("archived")
        assert uid(61) not in notes and uid(61) not in deleted
    else:
        assert initial_archive<=set(notes) and set(deleted)==initial_trash
        assert all(notes[i].get("archived") for i in initial_archive)
        assert all(notes[i].get("archivedAt") is not None for i in initial_archive)
        current=notes[uid(2)]
        assert current["folderId"]=="work" and set(current.get("tags",[]))=={"launch","design"} and current.get("pinned") and current.get("paperCoverIndex")==5
        if case=="history":
            assert uid(503) not in revisions and old_versions-{uid(503)}<=set(revisions) and len(revisions)==4
            assert "The launch date is 15 January. The first release should make it easy to capture an idea and find it again." in current["body"]
            assert [key(x["id"]) for x in current["attachments"]]==[uid(2102)]
            assert any((x["note"]["body"].find("Choose the final cover before shipping")>=0 and [key(a["id"]) for a in x["note"]["attachments"]]==[uid(2002)]) for x in revisions.values())
        else:
            assert set(revisions)==old_versions and "Choose the final cover before shipping" in current["body"]
            assert [key(x["id"]) for x in current["attachments"]]==[uid(2002)]
        added=set(notes)-original-initial_archive
        if case=="create":
            # Actual root note remains unfiled, and direct Work creation
            # must durably preserve the same folder and actual note kind.
            titles={"Disposable D new note","Disposable D Work note","Disposable D Work checklist"}
            if platform=="android":titles.add("Disposable D Work scan")
            assert len(added)==len(titles)
            created={notes[i]["title"]:notes[i] for i in added};assert set(created)==titles
            root_note=created["Disposable D new note"]
            assert root_note.get("folderId") is None and root_note["body"]=="Actual saved note from Create" and not root_note.get("attachments")
            work=created["Disposable D Work note"]
            assert work.get("folderId")=="work" and work["body"]=="Actual saved Work note from Create" and not work.get("attachments")
            checklist=created["Disposable D Work checklist"]
            assert checklist.get("folderId")=="work" and (checklist.get("checklist") is True or checklist.get("kind")=="checklist")
            assert checklist["body"].count("D actual Work task")==1 and not checklist.get("attachments")
            if platform=="android":
                scan=created["Disposable D Work scan"]
                assert scan.get("folderId")=="work" and scan["body"]=="Real local scan from Work" and len(scan["attachments"])==1
        elif case=="origin":
            assert len(added)==4
            created={notes[i]["title"]:notes[i] for i in added}
            assert set(created)=={"Disposable D Work drawing","Disposable D root drawing","My week","Team sync"}
            for title,folder,body,headings in [
                ("My week","work","My priorities\n1. \n2. \n3. \nMonday\nTuesday\nWednesday\nThursday\nFriday\nSaturday\nSunday",["My priorities","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"]),
                ("Team sync",None,"Date: \nAttendees: \nAgenda\nTopics: \nDecisions\nNotes: \nActions\nOwner: \nDue date: ",["Agenda","Decisions","Actions"])]:
                n=created[title];assert n.get("folderId")==folder and n["body"]==body and not n.get("attachments")
                runs=n.get("runs",n.get("richRuns",[]));assert len(runs)==len(headings)
                assert [body[r["start"]:r["end"]].rstrip("\n") for r in runs]==headings
                assert all(r["key"]=="heading" and r["value"]=="2" for r in runs)
        elif case=="compact":
            assert len(added)==1
            n=notes[added.pop()]
            assert n["title"]=="D compact real note" and n["body"]=="Compact accessible writing"
        else:assert not added
    return {"notebookSHA256":sha(file),"activeNotes":sum(not x.get("archived",False) for x in notes.values()),"archivedNotes":sum(bool(x.get("archived")) for x in notes.values()),"deletedRecords":len(deleted),"materialVersions":len(revisions),"actualAttachmentBytes":files}
def verify_reminder(root,platform):
    if platform=="android":
        req=["alarm-once","alarm-weekly","alarm-reopen-weekly","alarm-absent-before-confirm","alarm-absent-canceled","permission-explicit-reminder-confirm"]
        f={k:root/f"diagnostic-{k}-proof.txt" for k in req}
        for k in req[:3]:
            txt=f[k].read_text();assert "matched=true" in txt and "PENDING ALARM:" in txt and "grapsee-notes://local-reminder/" in txt
        for k in req[3:5]:assert "No active pending alarm" in f[k].read_text()
        assert "actual action=true" in f[req[5]].read_text()
        # Validate actual saved sidecar cancellation. UI test checks exact
        # due/zone/offset and OS AlarmManager generation for each step.
        side=root/"diagnostic-d-reminders.json";data=json.loads(side.read_text())
        rows=data.get("records",data.get("reminders")) if isinstance(data,dict) else data
        assert rows and all(x["status"].upper()=="CANCELED" for x in rows)
        return {"remindersSHA256":sha(side),"nativeAlarmProofSHA256":{k:sha(v) for k,v in f.items()}}
    proof=root/"diagnostic-d-reminder-proof.json";events=json.loads(proof.read_text())
    assert isinstance(events,list) and len(events)>=4
    once=[];weekly=[]
    for e in events:
        assert e["pendingRequests"] is not None and e["deliveredReceipts"] is not None
        assert sorted(r["id"] for r in e["pendingRequests"])==sorted(e["pending"])
        assert sorted(r["id"] for r in e["deliveredReceipts"])==sorted(e["delivered"])
        assert not e["deliveredReceipts"],"Future fixture unexpectedly delivered; inspect actual timing"
        for r in e["records"]:
            assert r.get("lastDeliveredAt") is None
            if r.get("status")!="scheduled":continue
            assert key(r.get("noteID",""))==uid(6)
            pref="grapsee.paper.reminder.GrapseePaperBatchD."+r["id"]+"."+r["generation"]
            # Prefix comparison tolerant UUID case only, not unrelated requests.
            pending=[q for q in e["pendingRequests"] if q["id"].lower()==pref.lower() or q["id"].lower().startswith(pref.lower()+".")]
            if not pending:continue
            due=r.get("nextDueAt",r["dueAt"]);offset=r.get("alertMinutes",0)*60
            assert all(q.get("nextTriggerAt") is not None for q in pending)
            assert min(abs(q["nextTriggerAt"]-(due-offset)) for q in pending)<=DUE_TOLERANCE_SECONDS
            assert e["authorizationStatus"] in (2,3,4)
            info=(r,e,pending)
            if r.get("repeatMode","once")=="once":
                assert offset==0 and len(pending)==1 and not pending[0]["repeats"];once.append(info)
            elif r.get("repeatMode")=="weekly":
                assert offset==900 and r.get("zoneID") and (any(q["repeats"] for q in pending) or 1<=len(pending)<=8);weekly.append(info)
    assert once and weekly
    o=once[0][0];w=weekly[-1][0]
    assert len([r for r,e,p in once if r["id"]==o["id"] and r["generation"]==o["generation"]])>=2
    assert o["id"]!=w["id"] and o["generation"]!=w["generation"] and o["dueAt"]==w["dueAt"]
    assert any(any(q.get("id")==w["id"] and q.get("status")=="canceled" for q in e["records"]) and not e["pending"] and not e["delivered"] for e in events)
    assert not events[-1]["pending"] and not events[-1]["delivered"]
    assert all(q["status"]=="canceled" for q in events[-1]["records"])
    return {"reminderOSProofSHA256":sha(proof),"actualOSSnapshots":len(events),"actualOnceID":o["id"],"actualWeeklyID":w["id"],"weeklyConfirmedPendingCount":len(weekly[-1][2]),"noActiveAfterCancel":True}
def verify(root,platform,case):
    result=verify_notebook(root,platform,case)
    if case=="settings":
        path=root/"diagnostic-d-settings.json";prefs=json.loads(path.read_text())
        if platform=="android":
            assert prefs=={"name":"Local Review Profile","style":"legacy","mode":"system","textSize":1,"grid":True,"covers":True,"illustrations":True}
        else:
            expected={"grapsee.profile.name":"Local Review Profile","grapsee.appearance.style":"legacy","grapsee.appearance.mode":"system","grapsee.paper.textSize":"system","grapsee.paper.defaultGrid":True,"grapsee.paper.showCovers":True,"grapsee.paper.showIllustrations":True}
            assert all(prefs.get(k)==v for k,v in expected.items())
        result["actualSettingsSHA256"]=sha(path)
    if case=="reminder":result.update(verify_reminder(root,platform))
    return result
def observe(udid,root,case):
    # Explicit new disposable case simulator only; never query a user's devices.
    assert re.fullmatch(r"[A-Fa-f0-9-]{36}",udid)
    path=subprocess.check_output(["xcrun","simctl","get_app_container",udid,"com.grapsee.notes","data"],text=True).strip()
    app=pathlib.Path(path).resolve();assert udid.lower() in str(app).lower()
    d=(app/"Library/Application Support/GrapseePaperBatchD").resolve();assert d.is_relative_to(app)
    for src,dest in [("notes-v1.json","diagnostic-d-notebook.json")]+([("paper-reminder-proof.json","diagnostic-d-reminder-proof.json")] if case=="reminder" else []):
        p=d/src;assert p.is_file() and not p.is_symlink();q=root/dest;assert not q.exists();shutil.copyfile(p,q);assert sha(p)==sha(q)
    # Only selected synthetic local preferences, not a general data export.
    if case=="settings":
        p=app/"Library/Preferences/com.grapsee.notes.plist"
        if p.is_file():
            with p.open("rb") as f:values=plistlib.load(f)
            keys=["grapsee.profile.name","grapsee.appearance.style","grapsee.appearance.mode","grapsee.paper.textSize","grapsee.paper.defaultGrid","grapsee.paper.showCovers","grapsee.paper.showIllustrations"]
            (root/"diagnostic-d-settings.json").write_text(json.dumps({k:values.get(k) for k in keys},indent=2))
    result=verify(root,"iphone",case)
    (root/"diagnostic-d-validation.json").write_text(json.dumps(result,indent=2))
    print("actual disposable persisted native data verified",result)
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("root",type=pathlib.Path);p.add_argument("--platform",choices=["android","iphone"],required=True);p.add_argument("--case",required=True);p.add_argument("--udid")
    a=p.parse_args()
    if a.udid:
        assert a.platform=="iphone";observe(a.udid,a.root,a.case)
    else:print(json.dumps(verify(a.root,a.platform,a.case),indent=2))
