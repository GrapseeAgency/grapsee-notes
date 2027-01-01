import SwiftUI
import UniformTypeIdentifiers

struct PaperDeskFormRoute:Identifiable{let id=UUID(),widgetID:String,snapshot:DeskRecordSnapshot,context:DeskRecordContext}
struct PaperDeskRecordDocument:FileDocument{
    static var readableContentTypes:[UTType]{[.json]}
    var bytes:Data
    init(_ bytes:Data){self.bytes=bytes}
    init(configuration:ReadConfiguration)throws{guard let b=configuration.file.regularFileContents,b.count<=64*1024*1024 else{throw PaperDeskRecordError.invalidInput};bytes=b}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:bytes)}
}
/// Actual local widget actions. The form always carries the revision shown by
/// its originating face, and accepted updates reopen the real engine values.
struct PaperDeskRecordForm:View{
    let engine:PaperDeskRecords,route:PaperDeskFormRoute,notebook:FileNotesStore,p:GrapseePaperPalette
    let chooseNote:(UUID)->Void,openNote:(Note)->Void,newNote:()->Void,close:()->Void,changed:()->Void
    @State private var rev:Int64 = -1,owner="",text="",detail="",zoneID=TimeZone.current.identifier,n=0,total=0,flag=false
    @State private var date=Date(),rows:[DeskRow]=[],secondary:[DeskRow]=[],notes:[Note]=[]
    @State private var selected:DeskRow?,revealed="",editing=false,busy=false,problem="",offset=0
    @State private var mode="list",deleteRequest:DeskCommand?
    @State private var confirmDelete=false
    private var action:String{route.snapshot.face.action}
    private var current:DeskRecordContext{DeskRecordContext.make(note:route.context.note.flatMap(UUID.init(uuidString:)),allow:route.context.allow)}
    private func str(_ r:DeskRow?,_ k:String)->String{r?[k]?.string ?? ""}
    private func num(_ r:DeskRow?,_ k:String)->Int{Int(r?[k]?.integer ?? 0)}
    private func value(_ t:String)->DeskValue{.text(t)}
    private func integer(_ n:Int)->DeskValue{.int(Int64(n))}
    private func cmd(_ name:String,_ args:DeskRow=[:])->DeskCommand{.init(name:name,args:args)}
    private func uuid()->String{UUID().uuidString.lowercased()}
    private func civil(_ date:Date)->String{DeskRecordContext.make(now:date).day}
    private func bounded(_ n:Int,_ max:Int)->Bool{n>=0 && n<=max}
    private func select(_ row:DeskRow){selected=row;owner=str(row,"id");revealed="";text=str(row,"title").isEmpty ? (str(row,"front").isEmpty ? str(row,"label"):str(row,"front")):str(row,"title");detail=str(row,"place");n=num(row,"page");total=num(row,"total")
        if action=="reading-log"{n=num(row,"minutes");owner=str(row,"id");text=str(row,"title");detail=str(row,"book")}
        if action=="edit-event",let at=row["at"]?.integer{date=Date(timeIntervalSince1970:Double(at)/1000);zoneID=str(row,"zone")}
        if action=="study-card"{detail="";flag=num(row,"known")==1}
    }
    private func remove(_ command:DeskCommand){deleteRequest=command;confirmDelete=true}
    private func apply(_ commands:[DeskCommand]){
        guard !busy,rev>=0 else{return};let expected=rev;busy=true;problem=""
        Task{do{
            // Local desk owner is never supplied by a stale sheet after another
            // selection or notebook revision. Engine's own CAS is final.
            try await engine.reconcile(notebook)
            _=try await engine.mutate(commands,expected:expected)
            busy=false;changed();await load(initial:false)
        }catch{busy=false;problem="The record changed or the values are invalid. Nothing was saved.";await load(initial:false)}}
    }
    private func load(initial:Bool)async{
        do{
            let c=current
            try await engine.reconcile(notebook)
            let actual=try await engine.revision()
            if initial,actual != route.snapshot.revision{problem="The widget changed. Review the latest values before saving."}
            rev=actual
            let snapshot=try await Task.detached{try notebook.snapshot()}.value
            notes=snapshot.notes.filter{!$0.archived}
            func read(_ name:String,_ extra:DeskRow=[:])async throws->[DeskRow]{try await engine.read(name,context:c,extra:extra)}
            let page=["offset":integer(offset)]
            switch action{
            case "edit-gratitude","edit-mood","edit-water":
                let r=try await read("day-inputs").first;text=str(r,action=="edit-mood" ? "mood":"thanks");n=num(r,"water")
            case "check-habit":rows=try await read("manage-habits",page);selected=try await read("selected-habit").first;owner=str(selected,"id");if !owner.isEmpty{flag=num(try await read("day-habit",["id":value(owner)]).first,"completed")==1}else{flag=false}
            case "edit-book":rows=try await read("manage-books",page);if let r=try await read("book").first{select(r)}
            case "reading-log":rows=try await read("manage-sessions",page);secondary=try await read("manage-books",["offset":integer(0)]);if let r=try await read("book").first{detail=str(r,"id")};if n<=0{n=1}
            case "edit-event":rows=try await read("manage-events",page);if let r=rows.first(where:{str($0,"id")==route.snapshot.face.owner}),initial{select(r)}
            case "study-card":rows=try await read("manage-cards",page);if let r=rows.first,initial{select(r)}
            case "edit-focus","edit-stopwatch":
                let r=try await read(action=="edit-focus" ? "focus-config":"watch-config").first
                flag=num(r,"running")==1;n=max(1,num(r,"duration")/60_000);total=num(r,"ms")/1000
                if r==nil{flag=false;total=0;n=25}
            case "edit-rows","edit-writing-goal":
                let r=try await read("cfg").first;text=str(r,"rowLabel");n=num(r,action=="edit-rows" ? "rowNow":"goal");total=num(r,"rowGoal");flag=num(r,"trackWriting")==1
            case "task-list","edit-task":rows=try await read("manage-tasks",page)
            case "show-hashtag":rows=try await read("manage-tags",page)
            case "choose-idea":rows=try await read("manage-ideas",page)
            default:break
            }
        }catch{problem="Could not read the private notebook or desk. No data was changed."}
    }
    private func rowName(_ r:DeskRow)->String{
        for key in ["title","front","label","tag"]{if let s=r[key]?.string,!s.isEmpty{return s}}
        return str(r,"id")
    }
    @ViewBuilder private func rowsList(_ data:[DeskRow],_ tap:@escaping(DeskRow)->Void)->some View{
        if data.isEmpty{Text("No records yet.")}
        ForEach(Array(data.enumerated()),id:\.offset){_,r in Button(rowName(r)){tap(r)}.frame(minHeight:44)}
        HStack{Button("Previous"){offset=max(0,offset-100);Task{await load(initial:false)}}.disabled(offset==0)
            Spacer();Button("Next"){offset+=100;Task{await load(initial:false)}}.disabled(data.count<100)}
    }
    @ViewBuilder private var controls:some View{
        switch action{
        case "edit-gratitude","edit-mood":
            Text("Private entry for "+current.day);TextEditor(text:$text).frame(minHeight:110)
            Button("Save entry"){apply([cmd(action=="edit-mood" ? "daily.mood":"daily.gratitude",["day":value(current.day),"value":value(text)])])}
        case "edit-water":
            Stepper("Glasses today: "+String(n),value:$n,in:0...32)
            Button("Save water count"){apply([cmd("daily.water",["day":value(current.day),"value":integer(n)])])}
        case "check-habit":
            Section("Choose your habit"){rowsList(rows){r in owner=str(r,"id");apply([cmd("habit.choose",["id":value(owner)])])}}
            TextField("New habit",text:$text);Button("Create habit"){let id=uuid();apply([cmd("settings.habit",["id":value(id),"value":value(text)]),cmd("habit.choose",["id":value(id)])])}.disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            if !owner.isEmpty{Toggle("Completed today",isOn:$flag);Button("Save today's check"){apply([cmd("daily.check",["id":value(owner),"day":value(current.day),"value":integer(flag ? 1:0)])])};Button("Remove habit",role:.destructive){remove(cmd("habit.remove",["id":value(owner)]))}}
        case "edit-book":
            rowsList(rows){r in select(r)}
            Button("New book"){owner="";selected=nil;text="";n=0;total=1}
            TextField("Book title",text:$text);TextField("Current page",value:$n,format:.number).keyboardType(.numberPad);TextField("Total pages",value:$total,format:.number).keyboardType(.numberPad)
            Button("Save and choose book"){let id=owner.isEmpty ? uuid():owner;apply([cmd("book.put",["id":value(id),"title":value(text),"page":integer(n),"total":integer(total)]),cmd("book.choose",["id":value(id)])])}.disabled(text.isEmpty || total<1 || !bounded(n,total) || total>100000)
            if let selected,!owner.isEmpty{
                Button("Next page"){apply([cmd("book.page",["id":value(owner),"prior":integer(num(selected,"page")),"page":integer(num(selected,"page")+1)])])}.disabled(num(selected,"page")>=num(selected,"total"))
                Button("Previous page"){apply([cmd("book.page",["id":value(owner),"prior":integer(num(selected,"page")),"page":integer(num(selected,"page")-1)])])}.disabled(num(selected,"page")<=0)
                Button("Remove book",role:.destructive){remove(cmd("book.remove",["id":value(owner)]))}
            }
        case "reading-log":
            Section("Recorded reading sessions"){rowsList(rows){r in select(r);if let iso=r["day"]?.string{let f=DateFormatter();f.dateFormat="yyyy-MM-dd";if let d=f.date(from:iso){date=d}}}}
            Button("New session"){owner="";selected=nil;n=1;date=Date()}
            Picker("Book",selection:$detail){Text("Choose a book").tag("");ForEach(Array(secondary.enumerated()),id:\.offset){_,r in Text(str(r,"title")).tag(str(r,"id"))}}.disabled(!owner.isEmpty)
            DatePicker("Reading day",selection:$date,displayedComponents:.date);Stepper("Minutes: "+String(n),value:$n,in:1...1440)
            Button("Save session"){if owner.isEmpty{apply([cmd("session.add",["id":value(uuid()),"book":value(detail),"day":value(civil(date)),"minutes":integer(n)])])}else{apply([cmd("session.edit",["id":value(owner),"book":value(detail),"day":value(civil(date)),"minutes":integer(n)])])}}.disabled(detail.isEmpty)
            if !owner.isEmpty{Button("Remove session",role:.destructive){remove(cmd("session.remove",["id":value(owner),"book":value(detail)]))}}
        case "edit-event":
            rowsList(rows){select($0)}
            Button("New event"){owner="";text="";detail="";date=Date();zoneID=TimeZone.current.identifier}
            TextField("Event",text:$text);TextField("Place",text:$detail);TextField("IANA time zone (e.g. Asia/Dhaka)",text:$zoneID)
            DatePicker("Date and time",selection:$date).environment(\.timeZone,TimeZone(identifier:zoneID) ?? .current)
            Button("Save event"){apply([cmd("event.put",["id":value(owner.isEmpty ? uuid():owner),"title":value(text),"place":value(detail),"at":.int(Int64(date.timeIntervalSince1970*1000)),"zone":value(zoneID)])])}.disabled(text.isEmpty || TimeZone(identifier:zoneID)==nil)
            if !owner.isEmpty{Button("Remove event",role:.destructive){remove(cmd("event.remove",["id":value(owner)]))}}
        case "edit-focus","edit-stopwatch":
            let timer=action=="edit-focus" ? "focus":"watch"
            Text(String(format:"%d:%02d",total/60,total%60)).font(.title)
            if timer=="focus"{Stepper("Duration: \(n) minutes",value:$n,in:1...180).disabled(flag);Button("Set duration"){apply([cmd("timer.configure",["duration":integer(n*60000)])])}.disabled(flag)}
            Button(flag ? "Pause":"Start"){let c=current;apply([cmd(flag ? "timer.pause":"timer.start",["id":value(timer),"at":.int(c.at),"mono":.int(c.mono),"boot":value(c.boot)])])}
            Button("Reset timer"){apply([cmd("timer.reset",["id":value(timer)])])}
            Text("In-app timer only. No background alarm.").font(.footnote)
        case "study-card":
            rowsList(rows){select($0)}
            Button("New flashcard"){owner="";text="";detail="";revealed="";selected=nil}
            TextField("Question",text:$text);TextEditor(text:$detail).frame(minHeight:90)
            Button("Save question and answer"){apply([cmd("card.put",["id":value(owner.isEmpty ? uuid():owner),"front":value(text),"back":value(detail)])])}.disabled(text.isEmpty || detail.isEmpty)
            if !owner.isEmpty{
                Button("Reveal answer"){let id=owner;Task{if let r=try? await engine.read("reveal-card",context:current,extra:["id":value(id)]).first,id==owner{revealed=str(r,"back");detail=revealed}}}
                if !revealed.isEmpty{Text(revealed)}
                Button(flag ? "Mark not learned":"Mark learned"){apply([cmd("card.review",["id":value(owner),"known":integer(flag ? 0:1)])])}
                Button("Remove flashcard",role:.destructive){remove(cmd("card.remove",["id":value(owner)]))}
            }
        case "edit-rows":
            TextField("Counter name",text:$text);TextField("Goal",value:$total,format:.number).keyboardType(.numberPad);TextField("Current rows",value:$n,format:.number).keyboardType(.numberPad)
            Button("Save counter"){apply([cmd("settings.rows",["label":value(text),"goal":integer(total),"current":integer(n)])])}.disabled(!bounded(n,total))
            HStack{Button("Decrease"){apply([cmd("rows.step",["delta":.int(-1)])])}.disabled(n<=0);Spacer();Button("Increase"){apply([cmd("rows.step",["delta":.int(1)])])}.disabled(n>=total)}
        case "edit-writing-goal":
            Toggle("Count words from future genuine saves",isOn:$flag);TextField("Daily word goal",value:$n,format:.number).keyboardType(.numberPad);Button("Save writing goal"){apply([cmd("settings.writing",["enabled":integer(flag ? 1:0),"goal":integer(n)])])}
        case "select-note","choose-idea","classify-note","all-active-notes","show-hashtag","task-list","edit-task":
            if action=="show-hashtag"{
                rowsList(rows){r in let tag=str(r,"tag");Task{if let result=try? await engine.read("tag-notes",context:current,extra:["tag":value(tag),"offset":.int(0)]){let ids=Set(result.compactMap{$0["id"]?.string});notes=notes.filter{ids.contains($0.id.uuidString.lowercased())};mode="tag"}}}
            }
            if ["task-list","edit-task"].contains(action){
                Text("Only stable source-linked checklist tasks are shown. Legacy rows must first gain an explicit stable owner in the checklist editor.").font(.footnote)
                ForEach(notes.filter{$0.kind == .checklist && $0.checklistRows==nil && $0.templatePresentation?.layoutAttached != true}){note in
                    Button("Link checklist: "+note.displayTitle){
                        let expected=rev;busy=true;Task{do{try await engine.bindOrdinaryChecklist(notebook,note:note,expected:expected);busy=false;changed();await load(initial:false)}
                            catch{busy=false;problem="This checklist changed or cannot be linked safely."}}
                    }
                }
                rowsList(rows){r in selected=r;text=str(r,"stage");owner=str(r,"id");flag=str(r,"stage")=="done"
                    if let day=r["due"]?.string{let formatter=DateFormatter();formatter.dateFormat="yyyy-MM-dd";date=formatter.date(from:day) ?? Date()}else{date=Date()}}
                if let r=selected,!owner.isEmpty{
                    Text(str(r,"label")).font(.headline)
                    if let noteID=r["note"]?.string,noteID != "",let noteRevision=r["rev"]?.string{
                        Button(flag ? "Reopen checklist task":"Complete checklist task"){
                            let expected=rev;busy=true;Task{do{try await engine.toggleStructuredTask(notebook,taskID:owner,noteID:noteID,noteRevision:noteRevision,expected:expected);busy=false;changed();selected=nil;await load(initial:false)}catch{busy=false;problem="This task or its owning note changed. Nothing was replaced."}}
                        }
                        if !flag{
                            Picker("Workflow stage",selection:$text){ForEach(["unknown","queued","active","waiting"],id:\.self){Text($0.capitalized).tag($0)}}
                            DatePicker("Due date",selection:$date,displayedComponents:.date)
                            Button("Save stage and due date"){
                                var args:DeskRow=["id":value(owner),"note":value(noteID),"rev":value(noteRevision),"label":r["label"] ?? .text(""),"stage":value(text),"due":value(civil(date)),"created":r["created"] ?? .null,"doneDay":.null,"doneAt":.null]
                                if !["unknown","queued","active","waiting"].contains(text){args["stage"] = .text("unknown")}
                                apply([cmd("task.put",args)])
                            }
                            Button("Clear due date"){apply([cmd("task.put",["id":value(owner),"note":value(noteID),"rev":value(noteRevision),"label":r["label"] ?? .text(""),"stage":value(text),"due":.null,"created":r["created"] ?? .null,"doneDay":.null,"doneAt":.null])])}
                        }
                        if let id=UUID(uuidString:noteID),let note=notes.first(where:{$0.id==id}){Button("Open owning checklist"){openNote(note);close()}}
                    }
                }
            }else if action != "show-hashtag" || mode=="tag"{
                if notes.isEmpty{Text("No matching saved notes.")}
                ForEach(notes){note in
                    if action=="classify-note"{
                        Menu(note.displayTitle){ForEach(["Diary","Idea","Study","Travel"],id:\.self){kind in Button(kind){let f=DeskNoteFact(note);apply([cmd("note.kind",["id":value(f.id),"rev":value(f.rev),"kind":value(kind)])])}}
                            Button("Unclassified"){let f=DeskNoteFact(note);apply([cmd("note.kind",["id":value(f.id),"rev":value(f.rev),"kind":.null])])}}
                    }else{Button(note.displayTitle){if action=="select-note"{chooseNote(note.id)}else if action=="choose-idea"{let f=DeskNoteFact(note);apply([cmd("note.kind",["id":value(f.id),"rev":value(f.rev),"kind":value("Idea")])])}else{openNote(note);close()}}}
                }
            }
            if action=="choose-idea"{
                if let id=route.snapshot.face.owner.flatMap(UUID.init(uuidString:)),let current=notes.first(where:{$0.id==id}){
                    Button("Open current idea"){close();openNote(current)}
                }
                Button("Next saved idea"){apply([cmd("idea.next")])}
            }
        case "new-note":Button("Create note"){newNote();close()}
        default:Text("This widget currently has no usable action.")
        }
    }
    var body:some View{
        NavigationStack{Form{if !problem.isEmpty{Text(problem).foregroundStyle(p.destructive)}
            if busy{ProgressView("Saving…")}
            controls.disabled(busy || rev<0)
        }.navigationTitle(route.snapshot.face.heading).toolbar{ToolbarItem(placement:.cancellationAction){Button("Close",action:close)}}}
        .confirmationDialog("Remove this private record?",isPresented:$confirmDelete,titleVisibility:.visible){
            if let deleteRequest{Button("Remove",role:.destructive){self.deleteRequest=nil;apply([deleteRequest])}}
            Button("Cancel",role:.cancel){deleteRequest=nil}
        }
        .task{await load(initial:true)}
    }
}
/// Native author coordinate mapping. Every graph uses actual series emitted by
/// the approved SQL face, never pixels from the demonstration artwork.
struct PaperDeskRecordFaceOverlay:View{
    let geometry:DeskRecordGeometry,face:DeskRecordFace
    private func ink(_ s:String)->Color{
        guard let rgb=UInt32(s.dropFirst(),radix:16),s.count==7,s.hasPrefix("#") else{return .primary}
        return Color(.sRGB,red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)
    }
    private var actionLabel:String{
        switch face.action{
        case "edit-gratitude","edit-mood":return "Write"
        case "edit-water":return "Update"
        case "edit-book","reading-log":return "Reading"
        case "edit-focus","edit-stopwatch":return "Timer"
        case "edit-event":return "Events"
        case "check-habit":return "Check"
        case "study-card":return "Study"
        case "edit-rows":return "Counter"
        case "edit-writing-goal":return "Writing goal"
        case "select-note":return "Select note"
        case "choose-idea":return "Ideas"
        case "classify-note":return "Classify"
        case "show-hashtag":return "Tags"
        case "task-list","edit-task":return "Tasks"
        case "new-note":return "New note"
        default:return "Open notes"
        }
    }
    var body:some View{
        GeometryReader{g in
            let scale=g.size.width/CGFloat(geometry.frame[0])
            ZStack(alignment:.topLeading){
                if let graphic=geometry.graphic,!face.series.isEmpty{
                    let color=ink(graphic.colour),values=face.series.map{max(0,min(1,$0))}
                    switch graphic.type{
                    case "bar":
                        let width=CGFloat(graphic.w ?? 1)*scale,height=CGFloat(graphic.h ?? 1)*scale
                        Capsule().fill(color.opacity(0.17)).frame(width:width,height:height).position(x:(CGFloat(graphic.x)*scale+width/2),y:CGFloat(graphic.y)*scale+height/2)
                        Capsule().fill(color).frame(width:width*CGFloat(values.first ?? 0),height:height).position(x:CGFloat(graphic.x)*scale+width*CGFloat(values.first ?? 0)/2,y:CGFloat(graphic.y)*scale+height/2)
                    case "arc":
                        Circle().trim(from:0,to:CGFloat(values.first ?? 0)).stroke(color,style:StrokeStyle(lineWidth:3*scale,lineCap:.round)).rotationEffect(.degrees(-90))
                           .frame(width:CGFloat(graphic.r ?? 0)*2*scale,height:CGFloat(graphic.r ?? 0)*2*scale).position(x:CGFloat(graphic.x)*scale,y:CGFloat(graphic.y)*scale)
                    case "bars","dots":
                        let width=CGFloat(graphic.w ?? 1)*scale,height=CGFloat(graphic.h ?? 1)*scale
                        let maxValue=max(1,face.series.max() ?? 1)
                        HStack(alignment:.bottom,spacing:2*scale){ForEach(Array(face.series.enumerated()),id:\.offset){_,v in
                            if graphic.type=="dots"{Circle().fill(v>0 ? color:color.opacity(0.15)).frame(width:height,height:height)}
                            else{RoundedRectangle(cornerRadius:2*scale).fill(color).frame(height:height*CGFloat(max(0,v)/maxValue))}
                        }}.frame(width:width,height:height,alignment:.bottom).position(x:CGFloat(graphic.x)*scale+width/2,y:CGFloat(graphic.y)*scale+height/2)
                    default:EmptyView()
                    }
                }
                ForEach(Array(geometry.slots.enumerated()),id:\.offset){_,slot in
                    let text=slot.role=="heading" ? face.heading:slot.role=="metric" ? face.metric:slot.role=="action" ? actionLabel:face.detail
                    let center=slot.align=="left" ? slot.x+slot.width/2:slot.align=="right" ? slot.x-slot.width/2:slot.x
                    let alignment:Alignment=slot.align=="left" ? .leading:slot.align=="right" ? .trailing:.center
                    Text(text).font(GrapseePaperTypography.font(CGFloat(slot.font)*scale,bold:slot.role=="metric"))
                        .foregroundStyle(ink(slot.ink)).lineLimit(1).minimumScaleFactor(0.65).frame(width:CGFloat(slot.width)*scale,alignment:alignment).position(x:CGFloat(center)*scale,y:CGFloat(slot.y+(slot.anchorY=="top" ? slot.font/2:0))*scale)
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
