import XCTest
import UIKit

/// Synthetic NotesBook and an actual editable DrawingDocument, through the
/// normal app entry points. Full-screen XCUIScreen captures include OS UI.
final class PaperPhase1JourneyUITests:XCTestCase {
    override func setUpWithError() throws { continueAfterFailure=false }
    private var diagnosticApp:XCUIApplication?
    private var diagnosticScreen="01"
    private func attachDiagnostic(_ app:XCUIApplication,_ screen:String,_ reason:String,_ stage:String){
        // Full native display and hierarchy, explicitly diagnostic only.
        // These names can never satisfy the canonical receipt matrix.
        let image=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
        image.name="diagnostic-paper-"+screen+"-route_"+stage;image.lifetime = .keepAlways;add(image)
        let hierarchy=XCTAttachment(string:"NO CANONICAL CAPTURE\n"+reason+"\n"+app.debugDescription)
        hierarchy.name="diagnostic-paper-"+screen+"-route-hierarchy_"+stage;hierarchy.lifetime = .keepAlways;add(hierarchy)
    }
    override func tearDownWithError() throws{
        // Preserve a real failure frame even when an assertion happens
        // before capture() (as in the Light Folders transition).
        if (testRun?.failureCount ?? 0)>0,let app=diagnosticApp{
            attachDiagnostic(app,diagnosticScreen,"Native journey assertion failed","teardown")
        }
        diagnosticApp=nil
        try super.tearDownWithError()
    }
    private func uuid(_ number:Int)->String{
        String(format:"00000000-0000-4000-8000-%012x",number)
    }
    private func el(_ app:XCUIApplication,_ id:String)->XCUIElement{
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func reveal(_ app:XCUIApplication,_ item:XCUIElement){
        for _ in 0..<8 where !item.isHittable{
            guard let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
                $0.isHittable && $0.frame.height>44 && $0.descendants(matching:.any).matching(identifier:item.identifier).firstMatch.exists
            }) else {break}
            if item.frame.midY<scroll.frame.midY{scroll.swipeDown()}else{scroll.swipeUp()}
        }
    }
    private func tap(_ app:XCUIApplication,_ id:String){
        let item=el(app,id)
        XCTAssertTrue(item.waitForExistence(timeout:15),"Missing \(id)")
        reveal(app,item)
        XCTAssertTrue(item.isHittable,"Unreachable \(id)")
        item.tap()
    }
    /// E replaces the Paper Tools catalogue with actual individually routed
    /// native workspaces. Preserve all existing Layer engine assertions but
    /// enter through the live Paper 11.02 Layers button, including lazy scroll.
    private func openPaperLayers(_ app:XCUIApplication){
        tap(app,"drawing-tools-grid")
        let list=el(app,"drawing-library-scroll")
        let destination=el(app,"paper-drawing-workspace-layers")
        XCTAssertTrue(list.waitForExistence(timeout:20),"Actual Paper Tools library missing")
        for _ in 0..<8{
            if destination.exists && destination.isHittable{break}
            XCTAssertTrue(list.isHittable,"Actual Paper Tools scroll unavailable")
            list.swipeUp()
        }
        target(app,"paper-drawing-workspace-layers")
        tap(app,"paper-drawing-workspace-layers")
    }
    private func target(_ app:XCUIApplication,_ id:String,min:CGFloat=44){
        let item=el(app,id)
        XCTAssertTrue(item.waitForExistence(timeout:12))
        reveal(app,item);XCTAssertTrue(item.isHittable,"Unreachable "+id)
        XCTAssertGreaterThanOrEqual(item.frame.width,min-0.01,"Small width for "+id)
        XCTAssertGreaterThanOrEqual(item.frame.height,min-0.01,"Small height for "+id)
    }
    /// A present accessibility item can be outside its real viewport. Require
    /// the entire measured native frame, not just exists/isHittable (a partly
    /// clipped item may be hittable). No scroll to manufacture reference state.
    private func frameFullyVisible(_ item:XCUIElement,in viewport:CGRect,requireHit:Bool=true)->Bool{
        guard item.exists else{return false}
        let rect=item.frame
        guard !rect.isNull,!rect.isEmpty,!viewport.isNull,!viewport.isEmpty,
              viewport.insetBy(dx:-0.5,dy:-0.5).contains(rect) else{return false}
        return !requireHit || item.isHittable
    }
    private func primaryScrollViewport(_ app:XCUIApplication,marker:String)->CGRect?{
        let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
            $0.frame.width>=app.frame.width*0.8 &&
            $0.descendants(matching:.any).matching(identifier:marker).firstMatch.exists
        })
        return scroll.map{$0.frame.intersection(app.frame)}
    }
    private func homeReferenceVisible(_ app:XCUIApplication)->String?{
        guard let primary=primaryScrollViewport(app,marker:"new-note") else{return "Missing actual Home scroll viewport"}
        var recent=primary
        let strip=el(app,"home-recent-strip")
        if strip.exists{recent=recent.intersection(strip.frame)}
        for n in [2,3,4,5]{
            if !frameFullyVisible(el(app,"note-"+uuid(n)),in:n<4 ? primary:recent){
                return "Note clipped or unreachable at initial viewport: "+uuid(n)
            }
        }
        // Paper shortcut band is a real pinned band above the navigation
        // on reference-size phones, or in scroll on compact layouts.
        // Require each actual button wholly above the actual tab controls.
        let nav=["notes-tab","folders-tab","paper-tab-create","tags-tab","more-tab"].map{el(app,$0)}
        guard nav.allSatisfy({$0.exists}),let navTop=nav.map({$0.frame.minY}).min() else{
            return "Actual navigation bar unavailable"
        }
        let appFrame=app.frame
        let aboveNav=CGRect(x:appFrame.minX,y:appFrame.minY,width:appFrame.width,height:navTop-appFrame.minY)
        for id in ["quick-folders","quick-tags","quick-collections","quick-archive"]{
            if !frameFullyVisible(el(app,id),in:aboveNav){return "Reference shortcut clipped or unavailable: "+id}
        }
        return nil
    }
    private func foldersReferenceVisible(_ app:XCUIApplication)->String?{
        guard let visible=primaryScrollViewport(app,marker:"folder-page-title") else{return "Missing actual Folders scroll viewport"}
        let folders=[("work","Work","6 notes"),("personal","Personal","5 notes"),("journal","Journal","3 notes"),
            ("ideas","Ideas","4 notes"),("study","Study","4 notes"),("travel","Travel","2 notes")]
        for (id,name,count) in folders{
            if !frameFullyVisible(el(app,"paper-folder-"+id),in:visible){return "Folder cover clipped: "+name}
            // The real title/count button may expose a combined label or an
            // actual child text in its genuine accessibility hierarchy.
            let label=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",name)).firstMatch
            if !frameFullyVisible(label,in:visible){return "Folder title/count clipped: "+name}
            if !label.label.contains(count){
                let child=label.staticTexts[count]
                if !frameFullyVisible(child,in:visible,requireHit:false){return "Folder count text clipped: "+name}
            }
        }
        return nil
    }
    private func layersReferenceVisible(_ app:XCUIApplication)->String?{
        let tree=el(app,"advanced-layer-tree")
        let rail=el(app,"advanced-workspace-tool-rail")
        guard tree.exists,rail.exists else{return "Actual Layers inspector or tool rail missing"}
        let treeViewport=tree.frame.intersection(app.frame),railViewport=rail.frame.intersection(app.frame)
        for number in [201,202,203,204]{
            let id="advanced-layer-select-"+uuid(number)
            if !frameFullyVisible(el(app,id),in:treeViewport){return "Actual layer row clipped: "+id}
        }
        let selected=el(app,"advanced-tool-more")
        if !selected.exists || !selected.isSelected || !frameFullyVisible(selected,in:railViewport){
            return "Selected Layers rail control clipped or not selected"
        }
        let opacity=el(app,"advanced-layer-opacity")
        if !frameFullyVisible(opacity,in:app.frame) || opacity.frame.width<43.99 || opacity.frame.height<43.99{
            return "Real opacity slider below 44pt or clipped"
        }
        if selected.frame.width<43.99 || selected.frame.height<43.99{return "Real selected Layers control below 44pt"}
        return nil
    }
    private struct ActualAXNode {
        let element:any XCUIElementSnapshot
        let path:[Int]
    }
    private func actualAXNodes(_ root:any XCUIElementSnapshot,path:[Int]=[])->[ActualAXNode]{
        [ActualAXNode(element:root,path:path)]+root.children.enumerated().flatMap{index,child in
            actualAXNodes(child,path:path+[index])
        }
    }
    private func isUnder(_ node:ActualAXNode,_ owner:ActualAXNode)->Bool{
        node.path.count>owner.path.count && Array(node.path.prefix(owner.path.count))==owner.path
    }
    // SwiftUI Menu can expose the actual labeled 44pt outer accessibility
    // Button with one anonymous native Button at the identical frame. The
    // outer wrapper may be nonhittable even though its real child is the
    // touch target. Require exact ownership/geometry and the live child;
    // never substitute an unrelated button, coordinate or hidden alias.
    private func actualEditorFolderTarget(_ app:XCUIApplication,label:String,
                                          snapshot:(any XCUIElementSnapshot)?=nil)->XCUIElement?{
        let wrappers=app.buttons.matching(identifier:"editor-folder")
        guard wrappers.count==1 else{return nil}
        let owner=wrappers.firstMatch
        guard owner.exists,owner.isEnabled,owner.label==label,
              owner.frame.width>=43.99,owner.frame.height>=43.99,
              frameFullyVisible(owner,in:app.frame,requireHit:false) else{return nil}
        let node: any XCUIElementSnapshot
        if let snapshot{node=snapshot}
        else{guard let live=try? owner.snapshot() else{return nil};node=live}
        func sameFrame(_ a:CGRect,_ b:CGRect)->Bool{
            abs(a.minX-b.minX)<=0.5 && abs(a.minY-b.minY)<=0.5 &&
                abs(a.width-b.width)<=0.5 && abs(a.height-b.height)<=0.5
        }
        guard node.identifier=="editor-folder",node.elementType == .button,node.label==label,
              sameFrame(node.frame,owner.frame) else{return nil}
        if owner.isHittable{return owner}
        let nativeChildren=node.children.filter{$0.elementType == .button}
        guard nativeChildren.count==1,let snapshotChild=nativeChildren.first,
              snapshotChild.identifier.isEmpty,sameFrame(snapshotChild.frame,node.frame) else{return nil}
        let children=owner.children(matching:.button)
        guard children.count==1 else{return nil}
        let child=children.firstMatch
        guard child.exists,child.identifier.isEmpty,child.elementType == .button,
              sameFrame(child.frame,owner.frame),child.frame.width>=43.99,child.frame.height>=43.99,
              child.isEnabled,child.isHittable,frameFullyVisible(child,in:app.frame) else{return nil}
        return child
    }
    // The genuine iOS blank editor is a later sibling native sheet, while
    // the scaled underlying Home can retain inaccessible AX markers.
    private func activeBlankEditorOwner(_ app:XCUIApplication)->Bool{
        guard let root=try? app.snapshot() else{return false}
        let nodes=actualAXNodes(root)
        let buttons=["editor-save","editor-cancel","editor-folder","editor-direct-artwork","editor-tags",
                     "editor-commands","editor-checklist","editor-attach","editor-image","editor-scan","editor-voice"]
        let fields=["note-title","note-body"]
        var required=[ActualAXNode]()
        for id in buttons+fields{
            let matches=nodes.filter{$0.element.identifier==id}
            guard matches.count==1,let item=matches.first else{return false}
            let expected:XCUIElement.ElementType=id=="note-title" ? .textField:id=="note-body" ? .textView:.button
            guard item.element.elementType==expected,item.element.frame.width>=43.99,item.element.frame.height>=43.99 else{return false}
            required.append(item)
        }
        let appFrame=app.frame
        let owners=nodes.filter{candidate in
            let f=candidate.element.frame
            return candidate.element.elementType == .other && f.width>=appFrame.width-1 &&
                abs(f.minX-appFrame.minX)<=1 && abs(f.maxY-appFrame.maxY)<=1 &&
                f.minY>=appFrame.minY && f.height>=appFrame.height*0.65 &&
                required.allSatisfy{isUnder($0,candidate)&&f.insetBy(dx:-0.5,dy:-0.5).contains($0.element.frame)}
        }.sorted{$0.path.count>$1.path.count}
        guard let owner=owners.first else{return false}
        let home=nodes.filter{$0.element.identifier=="new-note"}
        guard home.count<=1 else{return false}
        if let old=home.first{
            // Establish genuine earlier sibling ordering and complete physical
            // coverage, not merely a hidden-looking screenshot.
            let common=zip(old.path,owner.path).prefix{$0.0==$0.1}.count
            guard common<old.path.count,common<owner.path.count,old.path[common]<owner.path[common],
                  owner.element.frame.insetBy(dx:-0.5,dy:-0.5).contains(old.element.frame),
                  !el(app,"new-note").isHittable else{return false}
        }
        // Independently assert real current sheet native hit actions; keep
        // all original blank/editor full frame/keyboard predicates below.
        guard ["editor-save","editor-cancel","note-title","editor-commands","editor-voice"].allSatisfy({
            let item=el(app,$0)
            return item.exists && item.isHittable && item.isEnabled
        }),let folder=required.first(where:{$0.element.identifier=="editor-folder"}) else{return false}
        return actualEditorFolderTarget(app,label:"Folder, All notes",snapshot:folder.element) != nil
    }
    /// Check the exact live native route and fixture immediately around the
    /// screenshot, not only an earlier successful navigation assertion.
    /// This prevents crediting a stale previous route or loading screen.
    private func captureState(_ app:XCUIApplication,_ screen:String)->String?{
        guard app.state == .runningForeground else{return "App not foreground"}
        guard !app.alerts.firstMatch.exists else{return "Unexpected app alert"}
        guard (app.frame.width>app.frame.height)==(screen=="11.06") else{return "App orientation mismatch"}
        let all=["new-note","folder-page-title","editor-save","advanced-canvas-save"]
        let expected:String
        switch screen {
        case "01":expected=all[0]
        case "02":expected=all[1]
        case "09":expected=all[2]
        case "11.06":expected=all[3]
        default:return "Unknown screen"
        }
        guard el(app,expected).exists else{return "Missing unique route "+expected}
        // Only the proven blank editor's actual modal may cover Home's
        // own still-existing marker. All other routes retain strict absence.
        if screen=="09" && !activeBlankEditorOwner(app){return "Actual foreground blank editor owner or occluded background not proved"}
        for other in all where other != expected {
            if screen=="09" && other=="new-note"{continue}
            if el(app,other).exists{return "Other route marker still visible: "+other}
        }
        switch screen {
        case "01":
            guard app.staticTexts["Hello, Arafat"].exists,el(app,"notes-tab").isSelected,
                  el(app,"new-note").isHittable else{return "Home greeting/tab/action not ready"}
            for name in ["Product Roadmap","Meeting Notes","Ideas & Experiments","Weekend Plans"] {
                if !title(app,name).exists{return "Missing fixture note "+name}
            }
            guard !app.staticTexts["Opening notebook…"].exists else{return "Notebook still opening"}
            if let issue=homeReferenceVisible(app){return issue}
        case "02":
            guard app.staticTexts["6 folders · 24 notes"].exists,el(app,"folders-tab").isSelected,
                  el(app,"paper-folder-create").isHittable else{return "Folder count/tab/action not ready"}
            for folder in ["work","personal","journal","ideas","study","travel"] {
                if !el(app,"paper-folder-"+folder).exists{return "Missing fixture folder "+folder}
            }
            if let issue=foldersReferenceVisible(app){return issue}
        case "09":
            let heading=el(app,"note-title"),body=el(app,"note-body")
            guard heading.exists,body.exists,el(app,"editor-save").isHittable,
                  !el(app,"editor-selected-cover").exists else{return "Blank editor not ready"}
            let headingValue=heading.value as? String ?? ""
            let bodyValue=body.value as? String ?? ""
            // UIKit reports the empty single-line placeholder as its value
            // on some versions. The text body itself must remain empty.
            guard headingValue.isEmpty || headingValue=="Title" else{return "Editor title is not blank"}
            guard bodyValue.isEmpty else{return "Editor body is not blank"}
            guard !app.keyboards.firstMatch.exists else{return "Native keyboard still visible in blank reference editor"}
            for id in ["editor-save","editor-cancel","editor-folder","editor-direct-artwork","note-title","editor-tags",
                       "editor-commands","editor-checklist","editor-attach","editor-image","editor-scan","editor-voice"]{
                if !frameFullyVisible(el(app,id),in:app.frame,requireHit:false){return "Blank editor control clipped: "+id}
            }
        case "11.06":
            guard el(app,"advanced-layer-select-"+uuid(204)).isSelected,
                  el(app,"advanced-canvas-save").isHittable,
                  app.staticTexts["91%"].exists,
                  el(app,"advanced-canvas-undo").isEnabled,
                  !el(app,"advanced-canvas-redo").isEnabled,
                  el(app,"advanced-layer-visible-"+uuid(204)).label.contains("Hide") else{return "Selected fixture layer or real prior history not ready"}
            for id in [201,202,203,204] {
                if !el(app,"advanced-layer-select-"+uuid(id)).exists{return "Missing fixture layer "+uuid(id)}
            }
            if let issue=layersReferenceVisible(app){return issue}
        default:return "Unknown screen"
        }
        return nil
    }
    private func nativeImage(_ png:Data)->CGImage? {UIImage(data:png)?.cgImage}
    private func sameNativeSamples(_ a:Data,_ b:Data)->Bool{
        guard let left=nativeImage(a),let right=nativeImage(b),
              left.width==right.width,left.height==right.height,
              left.bytesPerRow==right.bytesPerRow,left.bitsPerPixel==right.bitsPerPixel,
              let leftData=left.dataProvider?.data,let rightData=right.dataProvider?.data else{return false}
        // Inspect full decoded samples only. Neither image is transformed,
        // registered, masked, or re-encoded for the saved evidence.
        return (leftData as Data)==(rightData as Data)
    }
    private func capture(_ app:XCUIApplication,_ screen:String){
        // Real Intel simulator accessibility snapshots can take tens of
        // seconds. Keep a bounded settle window, with every state and actual
        // full-frame condition unchanged.
        let deadline=Date().addingTimeInterval(90)
        var diagnostics=[String]()
        while Date()<deadline {
            if let issue=captureState(app,screen){diagnostics.append(issue);RunLoop.current.run(until:Date().addingTimeInterval(0.25));continue}
            // A live XCTest hierarchy may be ready before the actual screen
            // compositor presents it. Let the real Simulator display settle.
            RunLoop.current.run(until:Date().addingTimeInterval(0.4))
            if let issue=captureState(app,screen){diagnostics.append(issue);continue}
            var png=XCUIScreen.main.screenshot().pngRepresentation
            if screen=="01" || screen=="02" {
                RunLoop.current.run(until:Date().addingTimeInterval(0.25))
                let next=XCUIScreen.main.screenshot().pngRepresentation
                guard sameNativeSamples(png,next) else{diagnostics.append("Static full-display frames still changing");continue}
                png=next
                diagnostics.append("Two full native static-route frames matched")
            }
            guard let decodedNativeImage=UIImage(data:png),let raw=decodedNativeImage.cgImage else{
                diagnostics.append("Actual PNG decode failed");continue
            }
            let turned=decodedNativeImage.imageOrientation == .left || decodedNativeImage.imageOrientation == .right
            guard decodedNativeImage.imageOrientation == .up || turned else{
                diagnostics.append("Unsupported native PNG mirrored orientation");continue
            }
            let displayedWidth=turned ? raw.height:raw.width
            let displayedHeight=turned ? raw.width:raw.height
            guard (displayedWidth>displayedHeight)==(screen=="11.06"),
                  (decodedNativeImage.size.width>decodedNativeImage.size.height)==(screen=="11.06") else{
                diagnostics.append("Actual displayed PNG rotation mismatch");continue
            }
            diagnostics.append("Native PNG encoded \(raw.width)x\(raw.height), UIImage orientation \(decodedNativeImage.imageOrientation.rawValue), displayed \(displayedWidth)x\(displayedHeight)")
            if let issue=captureState(app,screen){diagnostics.append(issue);continue}
            // The exact XCUIScreen PNG bytes, not an app-element crop.
            let image=XCTAttachment(data:png,uniformTypeIdentifier:"public.png")
            image.name="paper-"+screen;image.lifetime = .keepAlways;add(image)
            let hierarchy=XCTAttachment(string:"screen="+screen+"\nroute/fixture/foreground confirmed before and after\n"+diagnostics.joined(separator:"\n")+"\n"+app.debugDescription)
            hierarchy.name="paper-"+screen+"-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
            return
        }
        // Diagnostic names deliberately cannot match canonical receipt IDs.
        let failed=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
        failed.name="diagnostic-paper-"+screen+"-route";failed.lifetime = .keepAlways;add(failed)
        let hierarchy=XCTAttachment(string:"NO CANONICAL CAPTURE\n"+diagnostics.joined(separator:"\n")+"\n"+app.debugDescription)
        hierarchy.name="diagnostic-paper-"+screen+"-route-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
        XCTFail("Native screenshot route, fixture, foreground, and displayed state never settled: "+screen)
    }
    private func orientation(_ app:XCUIApplication,landscape:Bool){
        let deadline=Date().addingTimeInterval(30)
        while Date()<deadline{
            if (app.frame.width>app.frame.height)==landscape{return}
            RunLoop.current.run(until:Date().addingTimeInterval(0.2))
        }
        XCTFail("Real app did not rotate to requested orientation")
    }
    private func title(_ app:XCUIApplication,_ title:String)->XCUIElement{
        app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch
    }
    private func waitNativeValue(_ element:XCUIElement,_ value:String,timeout:TimeInterval=20){
        let expectation=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",value),object:element)
        XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:timeout),.completed)
    }
    private func waitNativeLabel(_ element:XCUIElement,_ text:String){
        let expectation=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@",text),object:element)
        XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:20),.completed)
    }
    private func nativeOpacity(_ app:XCUIApplication)->Int?{
        let slider=app.sliders["advanced-layer-opacity"]
        guard slider.exists,let text=slider.value as? String else{return nil}
        let numeric=text.trimmingCharacters(in:.whitespacesAndNewlines)
        if numeric.hasSuffix("%"),let number=Double(numeric.dropLast().trimmingCharacters(in:.whitespacesAndNewlines)){
            return Int(number.rounded())
        }
        if let number=Double(numeric),(0...1).contains(number){return Int((number*100).rounded())}
        return nil
    }
    private func waitNativeOpacity(_ app:XCUIApplication,_ percent:Int){
        let deadline=Date().addingTimeInterval(20)
        while Date()<deadline{
            if nativeOpacity(app)==percent && app.staticTexts["\(percent)%"].exists{return}
            RunLoop.current.run(until:Date().addingTimeInterval(0.2))
        }
        XCTFail("Actual slider / visible opacity disagreement: \(String(describing:nativeOpacity(app))) / \(percent)%")
    }
    private func actualMenuItem(_ app:XCUIApplication,_ name:String){
        let choice=app.buttons[name]
        XCTAssertTrue(choice.waitForExistence(timeout:15),"Missing actual menu item "+name)
        XCTAssertTrue(choice.isHittable);choice.tap()
    }
    private func actualEditorFolderSelection(_ app:XCUIApplication){
        guard let live=actualEditorFolderTarget(app,label:"Folder, All notes") else{
            attachDiagnostic(app,"09","No actual enabled/hittable unique full44 folder native Menu target","folder-menu-target")
            XCTFail("Blank editor actual Folder native Menu Button not hittable")
            return
        }
        live.tap()
        let work=app.buttons.matching(identifier:"editor-folder-work")
        let opened=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            work.count==1 && work.firstMatch.exists && work.firstMatch.isEnabled &&
                work.firstMatch.isHittable && self.frameFullyVisible(work.firstMatch,in:app.frame)
        }),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[opened],timeout:30),.completed,"Actual native folder Menu must open its unique genuine Work choice")
        let choice=work.firstMatch
        XCTAssertEqual(choice.label,"Work")
        attachDiagnostic(app,"09","Actual unique native Work choice after genuine Folder Button tap","folder-menu-open")
        choice.tap()
        waitNativeLabel(el(app,"editor-folder"),"Folder, Work")
        XCTAssertEqual(el(app,"editor-folder").label,"Folder, Work")
        XCTAssertTrue(el(app,"editor-undo").isEnabled,"Actual folder metadata change must enter the real editor history")
        attachDiagnostic(app,"09","Actual draft folder changed to Work","folder-menu-work")
        // Restore the original blank draft through a real Undo. The
        // canonical blank capture happened before this extra interaction.
        tap(app,"editor-undo")
        waitNativeLabel(el(app,"editor-folder"),"Folder, All notes")
        XCTAssertEqual(el(app,"editor-folder").label,"Folder, All notes")
        XCTAssertFalse(el(app,"editor-undo").isEnabled)
        XCTAssertTrue(el(app,"editor-redo").isEnabled)
        XCTAssertTrue(el(app,"note-title").value as? String == "Title" || (el(app,"note-title").value as? String ?? "").isEmpty)
        XCTAssertTrue((el(app,"note-body").value as? String ?? "").isEmpty)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        attachDiagnostic(app,"09","Actual native Folder change and one Undo preserved blank unfiled draft","folder-menu-undo")
    }
    private func actualEditorInputRegression(_ app:XCUIApplication,body:XCUIElement,title:String,text:String){
        // Native typing, not a model injection. This proves editor focus,
        // history, structural commands and literal text preservation; it
        // does not pretend ASCII input is an IME marked-text composition.
        waitNativeValue(body,text)
        let nativeKeyboard=app.keyboards.firstMatch.exists
        let undo=el(app,"editor-undo")
        XCTAssertTrue(undo.isEnabled)
        tap(app,"editor-undo")
        let changed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value != %@",text),object:body)
        XCTAssertEqual(XCTWaiter.wait(for:[changed],timeout:20),.completed)
        XCTAssertEqual(el(app,"note-title").value as? String,title)
        XCTAssertTrue(el(app,"editor-redo").isEnabled)
        tap(app,"editor-redo");waitNativeValue(body,text)
        body.tap()
        tap(app,"editor-commands")
        let search=el(app,"editor-command-search")
        XCTAssertTrue(search.waitForExistence(timeout:15))
        XCTAssertTrue(search.isHittable)
        if el(app,"editor-command-close").isHittable{tap(app,"editor-command-close")}
        else{tap(app,"editor-commands")}
        waitNativeValue(body,text)
        // Convert the genuine current paragraph through the direct Paper
        // checklist control. Undo via the existing actual editor commands,
        // so both the draft kind and its source text must round-trip.
        body.tap()
        tap(app,"editor-checklist")
        XCTAssertTrue(el(app,"checklist-task-input").waitForExistence(timeout:20))
        let fields=app.textViews.allElementsBoundByIndex
        XCTAssertTrue(fields.contains{field in
            (field.identifier.hasPrefix("checklist-task-") && field.identifier != "checklist-task-input" ||
             field.identifier=="checklist-intro" || field.identifier.hasPrefix("checklist-prose-")) &&
                field.value as? String==text
        },"Actual checklist must preserve previously typed paragraph")
        tap(app,"editor-commands")
        XCTAssertTrue(el(app,"editor-command-search").waitForExistence(timeout:15))
        let query=el(app,"editor-command-search");query.tap();query.typeText("Undo")
        tap(app,"editor-undo")
        XCTAssertTrue(body.waitForExistence(timeout:20))
        waitNativeValue(body,text)
        XCTAssertEqual(el(app,"note-title").value as? String,title)
        let report=XCTAttachment(string:"Native text/history/Format open-close/direct Checklist→Undo: passed; native keyboard visible after typing=\(nativeKeyboard). No marked-text IME composition claimed.")
        report.name="diagnostic-paper-09-route-hierarchy_editor-input-proof";report.lifetime = .keepAlways;add(report)
    }
    func testNativePaperReferenceJourney()throws{
        let app=XCUIApplication()
        diagnosticApp=app;diagnosticScreen="01"
        app.launchArguments.append("--paper-phase1-fixture")
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(el(app,"new-note").waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts["Hello, Arafat"].exists)
        XCTAssertTrue(title(app,"Product Roadmap").exists)
        XCTAssertTrue(title(app,"Meeting Notes").exists)
        XCTAssertTrue(title(app,"Ideas & Experiments").exists)
        XCTAssertTrue(title(app,"Weekend Plans").exists)
        XCTAssertEqual(app.descendants(matching:.any).matching(identifier:"paper-tab-create").count,1)
        capture(app,"01")
        target(app,"new-note");target(app,"home-draw")
        target(app,"paper-tab-create");target(app,"folders-tab")
        diagnosticScreen="02"
        tap(app,"folders-tab")
        // One real tap must reach the exact selected route and real count.
        // Intel simulator took 14s just synthesizing the Light tap; allow
        // bounded settling without a second tap masking a navigation defect.
        guard app.staticTexts["6 folders · 24 notes"].waitForExistence(timeout:30),
              el(app,"folder-page-title").exists,el(app,"folders-tab").isSelected,
              !el(app,"new-note").exists else{
            attachDiagnostic(app,"02","One genuine Folders tap did not reach the exact route/count","transition")
            XCTFail("Folders did not settle after one real tap with exact 6 folders · 24 notes")
            return
        }
        capture(app,"02")
        target(app,"paper-folder-create")
        // Foreground restoration must not redirect Folders back to Home.
        XCUIDevice.shared.press(.home);app.activate()
        XCTAssertTrue(app.staticTexts["My folders"].waitForExistence(timeout:10))
        tap(app,"paper-folder-work")
        XCTAssertTrue(title(app,"Product Roadmap").waitForExistence(timeout:10))
        let folderBack=el(app,"paper-folder-back")
        XCTAssertTrue(folderBack.waitForExistence(timeout:10));folderBack.tap()
        XCTAssertTrue(app.staticTexts["My folders"].waitForExistence(timeout:10))
        tap(app,"notes-tab")
        diagnosticScreen="09"
        tap(app,"new-note")
        XCTAssertTrue(el(app,"note-title").waitForExistence(timeout:15))
        XCTAssertTrue(el(app,"editor-save").isHittable)
        capture(app,"09")
        target(app,"editor-save")
        actualEditorFolderSelection(app)
        // Native editor interaction followed by a real process restart.
        let titleField=el(app,"note-title")
        titleField.tap();titleField.typeText("Paper Phase 1 persistence")
        let body=el(app,"note-body")
        XCTAssertTrue(body.waitForExistence(timeout:10))
        body.tap();body.typeText("Synthetic note")
        actualEditorInputRegression(app,body:body,title:"Paper Phase 1 persistence",text:"Synthetic note")
        tap(app,"editor-save")
        // Wait for actual editor dismissal, not an animation or a toast.
        let absent=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:el(app,"note-title"))
        XCTAssertEqual(XCTWaiter.wait(for:[absent],timeout:20),.completed)
        app.terminate();app.launch()
        XCTAssertTrue(el(app,"new-note").waitForExistence(timeout:15))
        let persisted=title(app,"Paper Phase 1 persistence")
        XCTAssertTrue(persisted.waitForExistence(timeout:15));reveal(app,persisted)
        XCTAssertTrue(persisted.isHittable);persisted.tap()
        tap(app,"detail-edit")
        XCTAssertEqual(el(app,"note-title").value as? String,"Paper Phase 1 persistence")
        XCTAssertEqual(el(app,"note-body").value as? String,"Synthetic note")
        tap(app,"editor-cancel")
        let returned=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            let reader=self.el(app,"expanded-detail"),home=self.el(app,"home-draw")
            let paperBack=self.el(app,"paper-page-back"),legacyBack=self.el(app,"expanded-back")
            return reader.exists && ((paperBack.exists && paperBack.isHittable) || (legacyBack.exists && legacyBack.isHittable)) || (!reader.exists && home.exists && home.isHittable)
        }),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[returned],timeout:20),.completed,"Actual editor Cancel must restore its note or Notes Home")
        if el(app,"expanded-detail").exists{
            if el(app,"paper-page-back").exists{
                let readerTitle=el(app,"detail-title-resting")
                XCTAssertTrue(readerTitle.waitForExistence(timeout:15));XCTAssertEqual(readerTitle.label,"Paper Phase 1 persistence")
                target(app,"paper-page-back");tap(app,"paper-page-back")
            }else{
                // Retain the exact existing Legacy reader control if that
                // appearance is genuinely active; never inject an alias.
                XCTAssertTrue(app.staticTexts["Paper Phase 1 persistence"].firstMatch.exists)
                target(app,"expanded-back");tap(app,"expanded-back")
            }
        }
        XCTAssertTrue(el(app,"home-draw").waitForExistence(timeout:20))
        XCTAssertTrue(el(app,"notes-tab").isSelected)
        XCTAssertFalse(el(app,"expanded-detail").exists)
        diagnosticScreen="11.06"
        tap(app,"home-draw")
        XCTAssertTrue(el(app,"drawing-canvas").waitForExistence(timeout:20))
        openPaperLayers(app)
        // Never force landscape externally. Application owns its rotation.
        orientation(app,landscape:true)
        let top=el(app,"advanced-layer-select-"+uuid(204))
        XCTAssertTrue(top.waitForExistence(timeout:20))
        XCTAssertTrue(top.isSelected)
        for id in [201,202,203,204] {
            XCTAssertTrue(el(app,"advanced-layer-select-"+uuid(id)).exists)
        }
        waitNativeOpacity(app,91)
        target(app,"advanced-layer-visible-"+uuid(204))
        let eyeID="advanced-layer-visible-"+uuid(204)
        let eye=el(app,eyeID)
        XCTAssertTrue(eye.label.contains("Hide"))
        // Restore the exact reference pixels through genuine actions, with
        // real prior history just like the approved enabled Undo control.
        tap(app,eyeID);waitNativeLabel(eye,"Show")
        tap(app,eyeID);waitNativeLabel(eye,"Hide")
        XCTAssertTrue(el(app,"advanced-canvas-undo").isEnabled)
        XCTAssertFalse(el(app,"advanced-canvas-redo").isEnabled)
        RunLoop.current.run(until:Date().addingTimeInterval(0.7))
        capture(app,"11.06")
        target(app,"advanced-canvas-save")
        target(app,"advanced-layer-opacity")
        // One genuine coordinate drag of the native SwiftUI Slider, not
        // repeated accessibility increments, followed by two real Undos.
        let slider=app.sliders["advanced-layer-opacity"]
        XCTAssertTrue(slider.isHittable)
        let from=slider.coordinate(withNormalizedOffset:CGVector(dx:0.89,dy:0.5))
        let to=slider.coordinate(withNormalizedOffset:CGVector(dx:0.36,dy:0.5))
        from.press(forDuration:0.20,thenDragTo:to)
        var dragged:Int?
        let deadline=Date().addingTimeInterval(20)
        while Date()<deadline{
            if let value=nativeOpacity(app),(20...58).contains(value),app.staticTexts["\(value)%"].exists{dragged=value;break}
            RunLoop.current.run(until:Date().addingTimeInterval(0.2))
        }
        let actualDragged=try XCTUnwrap(dragged,"Physical-coordinate Slider drag did not change the actual model display")
        tap(app,"advanced-canvas-undo");waitNativeOpacity(app,91);waitNativeLabel(eye,"Hide")
        tap(app,"advanced-canvas-undo");waitNativeOpacity(app,91);waitNativeLabel(eye,"Show")
        tap(app,"advanced-canvas-redo");waitNativeOpacity(app,91);waitNativeLabel(eye,"Hide")
        tap(app,"advanced-canvas-redo");waitNativeOpacity(app,actualDragged)
        XCTAssertFalse(el(app,"advanced-canvas-redo").isEnabled)
        // Use the genuine themed Menu; selected value is the actual model,
        // not a static icon. Save/reopen will verify this resulting state.
        let blend=el(app,"advanced-layer-blend")
        waitNativeValue(blend,"Normal")
        tap(app,"advanced-layer-blend")
        attachDiagnostic(app,"11.06","Native Blend menu, active appearance; diagnostic only","blend-menu")
        actualMenuItem(app,"Multiply");waitNativeValue(blend,"Multiply")
        tap(app,"advanced-canvas-undo");waitNativeValue(blend,"Normal")
        tap(app,"advanced-canvas-redo");waitNativeValue(blend,"Multiply")
        // Genuine lock/unlock menu, plus real editable layer creation.
        let layerMenu="advanced-layer-menu-"+uuid(204)
        tap(app,layerMenu);actualMenuItem(app,"Lock")
        tap(app,layerMenu);actualMenuItem(app,"Unlock")
        tap(app,layerMenu);actualMenuItem(app,"Rename")
        target(app,"advanced-layer-modal-close")
        attachDiagnostic(app,"11.06","Actual Paper Layers Rename modal with current appearance; diagnostic only","rename-overlay")
        tap(app,"advanced-layer-modal-close")
        tap(app,"advanced-layer-action-add")
        let added=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                  "advanced-layer-select-","Layer 5")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout:20));XCTAssertTrue(added.isSelected)
        let addedID=added.identifier
        tap(app,"advanced-layer-select-"+uuid(204))
        waitNativeOpacity(app,actualDragged);waitNativeValue(blend,"Multiply")
        tap(app,eyeID);waitNativeLabel(eye,"Show")
        tap(app,"advanced-canvas-save")
        // Close the workspace and verify actual saved note and editable state
        // after an app process restart. Do not re-enter debug sample creation.
        tap(app,"advanced-canvas-back")
        orientation(app,landscape:false)
        let status=el(app,"drawing-save")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Saved"),object:status)],timeout:20),.completed,
                       "Actual Paper Save control did not confirm durable Saved state")
        tap(app,"drawing-back")
        XCTAssertTrue(el(app,"home-draw").waitForExistence(timeout:15))
        app.terminate();app.launch()
        let drawingNote=title(app,"Paper Phase 1 riverboat")
        XCTAssertTrue(drawingNote.waitForExistence(timeout:15));reveal(app,drawingNote)
        XCTAssertTrue(drawingNote.isHittable);drawingNote.tap()
        tap(app,"detail-drawing-"+uuid(200))
        openPaperLayers(app)
        orientation(app,landscape:true)
        XCTAssertTrue(el(app,"advanced-layer-visible-"+uuid(204)).waitForExistence(timeout:15))
        XCTAssertTrue(el(app,"advanced-layer-visible-"+uuid(204)).label.contains("Show"),"Hidden layer state did not survive native Save/reopen")
        XCTAssertTrue(el(app,addedID).waitForExistence(timeout:20),"Real added layer ID did not survive Save/reopen")
        tap(app,"advanced-layer-select-"+uuid(204))
        waitNativeOpacity(app,actualDragged)
        waitNativeValue(el(app,"advanced-layer-blend"),"Multiply")
        let nativeProof=XCTAttachment(string:"Genuine coordinate Slider drag \(actualDragged)%, one Undo 91%, second Undo previous visibility, both Redos; actual Multiply Undo/Redo, Lock/Unlock, Rename modal dismissal, new layer \(addedID), all saved and reopened.")
        nativeProof.name="diagnostic-paper-11.06-route-hierarchy_layer-gesture-proof";nativeProof.lifetime = .keepAlways;add(nativeProof)
    }

    /// Additional real compact simulator + OS enlarged-text test.
    /// No fake settings or additional reference screenshots.
    func testNativePaperCompactAccessibility()throws{
        let app=XCUIApplication()
        diagnosticApp=app;diagnosticScreen="01"
        app.launchArguments.append("--paper-phase1-fixture")
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(el(app,"new-note").waitForExistence(timeout:15))
        XCTAssertLessThanOrEqual(app.frame.width,375.1,"Compact simulator required")
        XCTAssertLessThanOrEqual(app.frame.height,667.1,"Short simulator required")
        target(app,"new-note");target(app,"folders-tab")
        diagnosticScreen="02"
        tap(app,"folders-tab")
        XCTAssertTrue(app.staticTexts["My folders"].waitForExistence(timeout:10))
        let travel=el(app,"paper-folder-travel")
        // Actual bf96 compact result exposed a one-column lazy grid. The
        // sixth item is not materialized yet; waiting for it before the
        // first scroll guarantees a false test failure. Use the real
        // Folders scroll identified by visible, verified first card.
        guard let library=app.scrollViews.allElementsBoundByIndex.first(where:{
            $0.isHittable && $0.frame.width>=app.frame.width*0.8 &&
            $0.descendants(matching:.any).matching(identifier:"paper-folder-work").firstMatch.exists
        })else{
            XCTFail("Actual compact Folders scroll not found");return
        }
        let viewport=library.frame.intersection(app.frame)
        for _ in 0..<12{
            if frameFullyVisible(travel,in:viewport){break}
            XCTAssertTrue(library.exists&&library.isHittable,"Actual Folders scroll must remain live")
            XCTAssertTrue(el(app,"folders-tab").isSelected,"Scroll must remain on Folders")
            if travel.exists && travel.frame.midY<viewport.midY{library.swipeDown()}else{library.swipeUp()}
        }
        XCTAssertTrue(travel.waitForExistence(timeout:10),"Exact final real Travel card must materialize")
        XCTAssertTrue(frameFullyVisible(travel,in:viewport),"Exact final Travel card must be fully reachable")
        target(app,"paper-folder-travel");travel.tap()
        XCTAssertTrue(el(app,"paper-folder-list").waitForExistence(timeout:15),"Actual Travel detail must open")
        XCTAssertEqual(el(app,"folder-page-title").label,"Travel")
        tap(app,"paper-folder-back")
        XCTAssertTrue(app.staticTexts["My folders"].waitForExistence(timeout:15))
        tap(app,"notes-tab");diagnosticScreen="09";tap(app,"new-note")
        target(app,"editor-save")
        let titleField=el(app,"note-title")
        titleField.tap();titleField.typeText("Long responsive title for a genuinely small phone")
        let body=el(app,"note-body")
        reveal(app,body);XCTAssertTrue(body.isHittable)
        body.tap();body.typeText("Keyboard, enlarged text, and a saved note.")
        target(app,"editor-save");tap(app,"editor-save")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:el(app,"note-title"))],timeout:20),.completed)
        app.terminate();app.launch()
        XCTAssertTrue(title(app,"Long responsive title for a genuinely small phone").waitForExistence(timeout:15))
    }

    /// Separate test-only simulator fixture for native custom folder migration
    /// and creation. Uses actual UserDefaults launch overrides (the existing
    /// appearance preference), never changes canonical reference captures.
    func testNativePaperCustomFolderAppearance()throws{
        let app=XCUIApplication()
        diagnosticApp=app;diagnosticScreen="02"
        XCUIDevice.shared.orientation = .portrait
        func launch(_ style:String){
            app.launchArguments=["--paper-phase1-fixture","-grapsee.appearance.style",style]
            app.launch()
            XCTAssertTrue(el(app,"new-note").waitForExistence(timeout:25))
            if style=="paper"{XCTAssertTrue(el(app,"paper-tab-create").exists)}
            else{XCTAssertFalse(el(app,"paper-tab-create").exists,"Expected actual older appearance")}
            tap(app,"folders-tab")
        }
        func waitPaperCount(_ count:Int){
            XCTAssertTrue(app.staticTexts["\(count) folders · 24 notes"].waitForExistence(timeout:25))
            XCTAssertTrue(el(app,"folder-page-title").exists)
            XCTAssertTrue(el(app,"folders-tab").isSelected)
        }
        func createFolder(_ name:String,_ cover:Int,_ description:String,paper:Bool)throws{
            if paper{target(app,"paper-folder-create");tap(app,"paper-folder-create")}
            else{let control=app.buttons["Create folder"];XCTAssertTrue(control.waitForExistence(timeout:15));control.tap()}
            let nameField=el(app,"create-folder-name")
            XCTAssertTrue(nameField.waitForExistence(timeout:20));reveal(app,nameField)
            nameField.tap();nameField.typeText(name)
            if paper{
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:10))
                nameField.typeText("\n")
                XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)],timeout:15),.completed)
                waitNativeValue(nameField,name)
                target(app,"paper-folder-covers-all");tap(app,"paper-folder-covers-all")
                XCTAssertTrue(el(app,"expanded-folder-covers").waitForExistence(timeout:15))
                target(app,"paper-cover-segment-1");tap(app,"paper-cover-segment-1")
                XCTAssertTrue(el(app,"paper-cover-segment-1").isSelected)
            }
            for id in ["folder-color-3","folder-icon-2"]{
                if paper{target(app,id)}
                tap(app,id);XCTAssertTrue(el(app,id).isSelected)
            }
            let desc=el(app,paper ? "paper-folder-description":"create-folder-description");reveal(app,desc)
            XCTAssertTrue(desc.isHittable);desc.tap();desc.typeText(description)
            let done=el(app,"create-folder-keyboard-done")
            if paper{XCTAssertTrue(done.waitForExistence(timeout:10),"Actual focused Paper description keyboard Done")}
            if done.exists{reveal(app,done);XCTAssertTrue(done.isHittable);done.tap()}
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(
                predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)],timeout:15),.completed)
            if !paper{waitNativeValue(nameField,name)}
            else{XCTAssertTrue(app.staticTexts[name].firstMatch.exists)}
            waitNativeValue(desc,description)
            XCTAssertTrue(el(app,"folder-color-3").isSelected);XCTAssertTrue(el(app,"folder-icon-2").isSelected)
            let coverID="folder-cover-"+String(cover)
            let choice=el(app,coverID),save=el(app,"save-folder")
            XCTAssertTrue(choice.waitForExistence(timeout:15));reveal(app,choice)
            let header=el(app,"paper-folder-cover-apply")
            if paper{XCTAssertTrue(header.waitForExistence(timeout:15))}
            else{XCTAssertTrue(save.waitForExistence(timeout:15))}
            func aboveFooter()->Bool{
                let rect=app.frame
                let visible=paper ? CGRect(x:rect.minX,y:header.frame.maxY,width:rect.width,height:rect.maxY-header.frame.maxY)
                    : CGRect(x:rect.minX,y:rect.minY,width:rect.width,height:save.frame.minY-rect.minY)
                return frameFullyVisible(choice,in:visible)
            }
            for _ in 0..<4{
                if aboveFooter(){break}
                guard let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
                    $0.isHittable && $0.descendants(matching:.any).matching(identifier:coverID).firstMatch.exists
                })else{break}
                scroll.swipeUp()
            }
            XCTAssertTrue(aboveFooter(),"Real cover must be unobstructed by actual fixed header/footer with keyboard dismissed")
            if paper{target(app,coverID)}
            choice.tap();XCTAssertTrue(choice.isSelected)
            if paper{
                target(app,"paper-folder-cover-apply");tap(app,"paper-folder-cover-apply")
                waitNativeValue(nameField,name)
                // Reopen the real browser: all applied metadata must remain
                // the actual selection captured in its view model.
                target(app,"paper-folder-covers-all");tap(app,"paper-folder-covers-all")
                XCTAssertTrue(el(app,"expanded-folder-covers").waitForExistence(timeout:15))
                target(app,"paper-cover-segment-1");tap(app,"paper-cover-segment-1")
                XCTAssertTrue(el(app,"folder-color-3").isSelected)
                XCTAssertTrue(el(app,"folder-icon-2").isSelected)
                XCTAssertTrue(el(app,coverID).isSelected)
                waitNativeValue(el(app,"paper-folder-description"),description)
                target(app,"paper-folder-cover-apply");tap(app,"paper-folder-cover-apply")
                waitNativeValue(nameField,name)
            }
            target(app,"save-folder");tap(app,"save-folder")
            let savedLabel="Folder "+name+", 0 notes"
            // The earlier failure was repeated serial AX absence checks
            // although the actual saved row was already on Folders. Observe
            // one exact foreground snapshot with the actual old form absent.
            func returnedFolderOwner()->Bool{
                guard app.state == .runningForeground,let root=try? app.snapshot() else{return false}
                let nodes=actualAXNodes(root)
                let titles=nodes.filter{$0.element.identifier=="folder-page-title" && $0.element.label=="Folders"}
                let tabs=nodes.filter{$0.element.elementType == .button && $0.element.isSelected &&
                    (paper ? $0.element.identifier=="folders-tab":$0.element.label=="Folders")}
                guard titles.count==1,tabs.count==1,
                      nodes.allSatisfy({!["create-folder-name","save-folder","expanded-folder-covers"].contains($0.element.identifier)}) else{return false}
                let rows=nodes.filter{$0.element.elementType == .button && $0.element.label==savedLabel}
                // Paper can lazily materialize a new bottom card only after
                // actual scroll; the same exact card is then mandatory below.
                if paper{return rows.count<=1}
                guard rows.count==1,let row=rows.first else{return false}
                return nodes.contains{candidate in candidate.element.elementType == .scrollView &&
                    isUnder(row,candidate) && candidate.element.frame.insetBy(dx:-0.5,dy:-0.5).contains(row.element.frame)}
            }
            let settled=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in returnedFolderOwner()}),object:nil)
            XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:35),.completed,"Actual saved Folders route and no old form")
            let matches=app.buttons.matching(NSPredicate(format:"label == %@",savedLabel))
            let card=matches.firstMatch
            if paper{_ = try revealPaperFolder(card)}
            else{XCTAssertTrue(card.waitForExistence(timeout:15));reveal(app,card)}
            XCTAssertEqual(matches.count,1)
            XCTAssertTrue(frameFullyVisible(card,in:app.frame) && card.isEnabled)
            XCTAssertGreaterThanOrEqual(card.frame.width,43.99)
            XCTAssertGreaterThanOrEqual(card.frame.height,43.99)
            XCTAssertTrue(returnedFolderOwner())
        }
        struct ArtSamples{
            let width:Int,height:Int,rgba:[UInt8]
            func nearTerracotta(_ i:Int)->Bool{
                abs(Int(rgba[i])-201)<=8 && abs(Int(rgba[i+1])-151)<=8 && abs(Int(rgba[i+2])-123)<=8
            }
            func rgb(_ x:Double,_ y:Double)->(Int,Int,Int){
                let row=min(height-1,max(0,Int(Double(height)*y)))
                let col=min(width-1,max(0,Int(Double(width)*x)))
                let i=(row*width+col)*4
                return (Int(rgba[i]),Int(rgba[i+1]),Int(rgba[i+2]))
            }
        }
        func artSamples(_ card:XCUIElement)throws->ArtSamples{
            // Real XCUI artwork Button pixel data, not a supplied reference
            // image or synthetic screenshot. Explicit RGBA conversion is
            // ONLY for the independent noncanonical component color test.
            let png=card.screenshot().pngRepresentation
            let image=try XCTUnwrap(UIImage(data:png)?.cgImage)
            let w=image.width,h=image.height
            XCTAssertTrue(w>40 && h>40)
            var data=[UInt8](repeating:0,count:w*h*4)
            let rendered=data.withUnsafeMutableBytes{storage -> Bool in
                guard let context=CGContext(data:storage.baseAddress,width:w,height:h,bitsPerComponent:8,
                    bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
                context.draw(image,in:CGRect(x:0,y:0,width:w,height:h));return true
            }
            XCTAssertTrue(rendered);return ArtSamples(width:w,height:h,rgba:data)
        }
        var reports=[String]()
        func revealPaperFolder(_ card:XCUIElement)throws->CGRect{
            // Real library scrolling also handles lazily materialized row 4;
            // an offscreen newly created folder is not a failed persistence.
            let primary=try XCTUnwrap(app.scrollViews.allElementsBoundByIndex.first(where:{
                $0.frame.width>=app.frame.width*0.8 &&
                $0.descendants(matching:.any).matching(identifier:"folder-page-title").firstMatch.exists
            }))
            let viewport=primary.frame.intersection(app.frame)
            for _ in 0..<8{
                if frameFullyVisible(card,in:viewport){return viewport}
                if card.exists && card.frame.minY<viewport.minY{primary.swipeDown()}
                else{primary.swipeUp()}
            }
            XCTAssertTrue(frameFullyVisible(card,in:viewport),"Actual custom folder must be fully reachable by real native scrolling")
            return viewport
        }
        func actualCard(_ name:String,cover:Bool)throws->(String,ArtSamples){
            let label="Folder "+name+", 0 notes"
            let card=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label == %@","paper-folder-",label)).firstMatch
            let viewport=try revealPaperFolder(card)
            XCTAssertTrue(frameFullyVisible(card,in:viewport),"Real custom artwork clipped")
            let expected="Folder color 4, terracotta; icon leaf; "+(cover ? "Cover 2":"No cover")
            waitNativeValue(card,expected)
            let pixels=try artSamples(card)
            let matches=stride(from:0,to:pixels.rgba.count,by:4).filter{pixels.nearTerracotta($0)}.count
            XCTAssertGreaterThanOrEqual(Double(matches)/Double(pixels.width*pixels.height),0.05,
                                        "Actual saved terracotta pigment must be visible")
            reports.append(name+": "+expected+"; actual terracotta pixel count "+String(matches)+"/"+String(pixels.width*pixels.height))
            return (card.identifier,pixels)
        }
        func separateArt(_ plain:ArtSamples,_ covered:ArtSamples){
            // Compare independently captured genuine component samples with
            // matching color and icon. The explicitly chosen cover must
            // visibly change the artwork rather than just a model label.
            var differences=0
            for row in 0..<17{for col in 0..<17{
                let x=0.15+Double(col)*0.04375,y=0.15+Double(row)*0.04375
                let a=plain.rgb(x,y),b=covered.rgb(x,y)
                if max(abs(a.0-b.0),max(abs(a.1-b.1),abs(a.2-b.2)))>20{differences+=1}
            }}
            XCTAssertGreaterThan(differences,30,"Real custom cover should change the actual artwork pixels")
            reports.append("Actual matched-swatch/icon cover vs no-cover: \(differences)/289 independent interior samples differ")
        }
        launch("legacy")
        try createFolder("Copper research",-1,"Legacy selection without cover",paper:false)
        XCTAssertTrue(app.buttons["Folder Copper research, 0 notes"].waitForExistence(timeout:20))
        app.terminate()
        launch("paper");waitPaperCount(7)
        let migrated=try actualCard("Copper research",cover:false)
        // Normal unchanged built-in must remain genuine supplied stationery.
        let defaultWork=el(app,"paper-folder-work");_ = try revealPaperFolder(defaultWork);waitNativeValue(defaultWork,"Illustrated stationery")
        try createFolder("Copper design",1,"Paper selection with cover",paper:true)
        waitPaperCount(8)
        let covered=try actualCard("Copper design",cover:true)
        XCTAssertNotEqual(migrated.0,covered.0)
        separateArt(migrated.1,covered.1)
        tap(app,covered.0)
        XCTAssertTrue(app.staticTexts["Copper design"].waitForExistence(timeout:20))
        XCTAssertTrue(el(app,"paper-folder-list").waitForExistence(timeout:15),"Must actually open real Paper folder detail, not remain in library")
        XCTAssertEqual(el(app,"folder-page-title").label,"Copper design")
        let back=el(app,"paper-folder-back");XCTAssertTrue(back.waitForExistence(timeout:15));back.tap()
        waitPaperCount(8)
        app.terminate();launch("paper");waitPaperCount(8)
        let reloadedPlain=try actualCard("Copper research",cover:false)
        let reloadedCover=try actualCard("Copper design",cover:true)
        XCTAssertEqual(migrated.0,reloadedPlain.0)
        XCTAssertEqual(covered.0,reloadedCover.0)
        separateArt(reloadedPlain.1,reloadedCover.1)
        attachDiagnostic(app,"02","Actual custom folders after native relaunch; noncanonical evidence","custom-folder-reopen")
        let report=XCTAttachment(string:"Native Legacy→Paper custom migration and real Paper create/save, actual chosen pigment and visible cover, same stable folder IDs after process relaunch:\n"+reports.joined(separator:"\n"))
        report.name="diagnostic-paper-02-route-hierarchy_custom-folder-proof";report.lifetime = .keepAlways;add(report)
    }

}
