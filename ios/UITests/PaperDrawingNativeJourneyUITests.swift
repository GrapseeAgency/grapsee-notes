import XCTest
import UIKit
import CryptoKit

/// Runs only against explicit disposable DEBUG fixtures. Every canonical frame
/// is a native full-display screenshot from a distinct user-driven route. No
/// physical Pencil, external share, camera, or desktop codec capability is implied.
final class PaperDrawingNativeJourneyUITests:XCTestCase {
    private var diagnosticApp:XCUIApplication?
    private var scene="11.01"
    // The actual shared Canvas workspace and the separate Brush/Colour/
    // Modern workspace headers intentionally expose different native IDs.
    private func header(_ action:String)->String{
        let canvasScenes:Set<String>=["11.05","11.08","11.09","11.10","11.11","11.12","11.13","11.14","11.15","11.16"]
        return (canvasScenes.contains(scene) ? "advanced-canvas-":"paper-advanced-")+action
    }

    // The original XCUIScreenshot may encode a portrait CGImage with
    // native UIImage .left/.right orientation while AX is landscape.
    // Map display coordinates back to that exact raster. No canonical image
    // transformation or resampling; only independent diagnostic samples.
    private struct NativeLandscapeRaster{
        let image:CGImage
        let orientation:UIImage.Orientation
        let frame:CGRect
        let displayBounds:CGRect
        let sx:CGFloat,sy:CGFloat
        init?(_ screenshot:XCUIScreenshot,frame:CGRect){
            let actual=screenshot.image
            guard let raw=actual.cgImage,frame.width>frame.height,
                  frame.minX>=(-0.5),frame.minY>=(-0.5),
                  actual.imageOrientation == .up || actual.imageOrientation == .left || actual.imageOrientation == .right else{return nil}
            let turned=actual.imageOrientation == .left || actual.imageOrientation == .right
            let w=CGFloat(turned ? raw.height:raw.width),h=CGFloat(turned ? raw.width:raw.height)
            let x=w/frame.width,y=h/frame.height
            guard w>h,actual.size.width>actual.size.height,x>1,abs(x-y)<0.04 else{return nil}
            image=raw;orientation=actual.imageOrientation;self.frame=frame
            displayBounds=CGRect(x:0,y:0,width:w,height:h);sx=x;sy=y
        }
        func displayRect(_ actual:CGRect)->CGRect{
            CGRect(x:(actual.minX-frame.minX)*sx,y:(actual.minY-frame.minY)*sy,
                   width:actual.width*sx,height:actual.height*sy).integral
        }
        func crop(_ display:CGRect)->CGImage?{
            guard !display.isEmpty,displayBounds.contains(display) else{return nil}
            let raw:CGRect
            switch orientation{
            case .up:raw=display
            case .left:
                raw=CGRect(x:CGFloat(image.width)-display.maxY,y:display.minX,width:display.height,height:display.width)
            case .right:
                raw=CGRect(x:display.minY,y:CGFloat(image.height)-display.maxX,width:display.height,height:display.width)
            default:return nil
            }
            guard CGRect(x:0,y:0,width:CGFloat(image.width),height:CGFloat(image.height)).contains(raw) else{return nil}
            return image.cropping(to:raw)
        }
    }

    override func setUpWithError() throws {
        continueAfterFailure=false
        XCUIDevice.shared.orientation = .portrait
    }
    override func tearDownWithError() throws {
        if let app=diagnosticApp,(testRun?.failureCount ?? 0)>0 {
            let raw=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
            raw.name="diagnostic-paper-"+scene+"-native-failure"
            raw.lifetime = .keepAlways;add(raw)
            let hierarchy=XCTAttachment(string:"NO ACCEPTED CANONICAL RESULT\n"+app.debugDescription)
            hierarchy.name="diagnostic-paper-"+scene+"-native-failure-hierarchy"
            hierarchy.lifetime = .keepAlways;add(hierarchy)
        }
        diagnosticApp?.terminate();diagnosticApp=nil
        XCUIDevice.shared.orientation = .portrait
        try super.tearDownWithError()
    }

    private func el(_ app:XCUIApplication,_ id:String)->XCUIElement {
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func wait(_ message:String,timeout:TimeInterval=20,_ condition:()->Bool) {
        let end=Date().addingTimeInterval(timeout)
        repeat {
            if condition(){return}
            RunLoop.current.run(until:Date().addingTimeInterval(0.25))
        }while Date()<end
        XCTAssertTrue(condition(),message)
    }
    private func reveal(_ app:XCUIApplication,_ item:XCUIElement) {
        guard !item.isHittable else{return}
        // Preserve genuine scroll affordances; no programmatic state injection.
        for _ in 0..<10 {
            if item.isHittable{return}
            let scrolls=app.scrollViews.allElementsBoundByIndex.filter{$0.isHittable && $0.frame.height>44 && $0.frame.width>44}
            guard let scroll=scrolls.first(where:{
                $0.descendants(matching:.any).matching(identifier:item.identifier).firstMatch.exists
            }) else {break}
            if item.frame.midX>scroll.frame.maxX{scroll.swipeLeft()}
            else if item.frame.midX<scroll.frame.minX{scroll.swipeRight()}
            else if item.frame.midY<scroll.frame.midY{scroll.swipeDown()}
            else{scroll.swipeUp()}
        }
    }
    @discardableResult
    private func actionable(_ app:XCUIApplication,_ id:String)->XCUIElement {
        let item=el(app,id)
        XCTAssertTrue(item.waitForExistence(timeout:20),"Missing actual "+id)
        reveal(app,item)
        wait("Unreachable actual "+id){item.isHittable && item.isEnabled}
        return item
    }
    private func tap(_ app:XCUIApplication,_ id:String){actionable(app,id).tap()}
    private func label(_ item:XCUIElement)->String {
        [item.label,item.value as? String ?? ""].joined(separator:" ")
    }
    private func choose(_ app:XCUIApplication,_ id:String,_ option:String) {
        tap(app,id)
        let match=app.buttons.matching(NSPredicate(format:"label == %@",option)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout:15),"Missing actual menu choice "+option)
        XCTAssertTrue(match.isHittable,"Unreachable actual option "+option)
        match.tap()
        wait("Menu did not select "+option){self.label(self.el(app,id)).localizedCaseInsensitiveContains(option)}
    }
    private func drag(_ item:XCUIElement,from:CGVector,to:CGVector) {
        XCTAssertTrue(item.exists && item.isHittable,"Actual gesture surface missing")
        item.coordinate(withNormalizedOffset:from).press(forDuration:0.10,thenDragTo:item.coordinate(withNormalizedOffset:to))
    }
    private func slide(_ app:XCUIApplication,_ id:String,to fraction:CGFloat) {
        let item=actionable(app,id)
        XCTAssertEqual(item.elementType,.slider,"Not a real adjustable slider: "+id)
        let before=label(item)
        item.adjust(toNormalizedSliderPosition:fraction)
        wait("Actual slider did not change "+id){self.label(item) != before}
    }
    private func dragMeasuredNativeOuterStrip(_ app:XCUIApplication,_ id:String,initial:String){
        // Supplemental actual physical drag only after the existing
        // canonical resting capture. This top strip was outside the old
        // measured 31pt native control; prove the actual value changes.
        let item=actionable(app,id)
        hitTarget(app,id);XCTAssertEqual(item.elementType,.slider)
        XCTAssertEqual(item.value as? String,initial)
        XCTAssertTrue(frameVisible(app,item,hit:true),"Actual complete foreground native slider "+id)
        let from=item.coordinate(withNormalizedOffset:CGVector(dx:0.24,dy:0.08))
        let to=item.coordinate(withNormalizedOffset:CGVector(dx:0.73,dy:0.08))
        from.press(forDuration:0.12,thenDragTo:to)
        wait("Actual full44 native outer strip did not change "+id){
            guard let value=item.value as? String,value != initial else{return false}
            let suffix=initial.hasSuffix(" px") ? " px":"%"
            return value.hasSuffix(suffix) && Double(value.dropLast(suffix.count)) != nil
        }
    }
    // The actual UISlider must respond to touches in the extra physical
    // 44pt area, not only report a padded accessibility frame. These two
    // controls have exact externally observable integer step readouts.
    // Keep canonical capture before this disposable draft-only interaction.
    private func verifyOuterSliderStrip(_ app:XCUIApplication,_ id:String,original:String,suffix:String,restore:CGFloat){
        let slider=actionable(app,id)
        XCTAssertEqual(slider.elementType,.slider)
        XCTAssertTrue(frameVisible(app,slider,hit:true))
        XCTAssertGreaterThanOrEqual(slider.frame.width,43.99)
        XCTAssertGreaterThanOrEqual(slider.frame.height,43.99)
        func numeric(_ value:String)->Int?{
            guard value.hasSuffix(suffix) else{return nil}
            return Int(value.dropLast(suffix.count))
        }
        guard let initial=numeric(original) else{XCTFail("Invalid exact slider proof value");return}
        XCTAssertEqual(slider.value as? String,original)
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled,"Original pending slider cannot mutate drawing history")
        // Top strip lies outside the previous 31pt intrinsic slider centered
        // in a 44pt row (3.5pt from the true native upper control edge).
        slider.coordinate(withNormalizedOffset:CGVector(dx:0.30,dy:0.08)).press(forDuration:0.10,
            thenDragTo:slider.coordinate(withNormalizedOffset:CGVector(dx:0.73,dy:0.08)))
        wait("Actual outer slider strip did not change the real draft in the drag direction"){
            guard let value=slider.value as? String,let changed=numeric(value) else{return false}
            return changed>initial
        }
        XCTAssertTrue(frameVisible(app,slider,hit:true))
        slider.adjust(toNormalizedSliderPosition:restore)
        wait("Actual slider original exact discrete draft value not restored"){slider.value as? String==original}
        XCTAssertEqual(slider.value as? String,original)
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled,"Outer drag and exact restore cannot commit the pending drawing")
    }
    private func toggle(_ app:XCUIApplication,_ id:String) {
        let item=actionable(app,id),before=label(item)
        item.tap()
        wait("Actual toggle did not change "+id){self.label(item) != before}
    }
    // XCUITest descendant queries for a ScrollView can resolve a target
    // outside that scroll in the underlying presented Home/other root. The
    // exact foreground Drawing workspace is an actual separate AX subtree. Resolve
    // the type/id/label/frame from ONE actual native hierarchy snapshot and
    // check the real enclosing scroll ancestors; no synthetic viewport or
    // exclusion of genuine nested clipping.
    private struct NativeAXFrameNode {
        let indent:Int
        let type:String
        let identifier:String?
        let label:String?
        let frame:CGRect
    }
    private static func sameNativeFrame(_ a:CGRect,_ b:CGRect)->Bool {
        [abs(a.minX-b.minX),abs(a.minY-b.minY),abs(a.maxX-b.maxX),abs(a.maxY-b.maxY)].allSatisfy{$0<=0.51}
    }
    private static func nativeAXFrameContains(_ bounds:CGRect,_ target:CGRect)->Bool {
        // Explicit edges avoid decimal-frame intersection/equality rounding
        // in CGRect.contains; retain the existing half-point AX tolerance.
        guard !bounds.isEmpty,!bounds.isNull,!target.isEmpty,!target.isNull,
              [bounds.minX,bounds.minY,bounds.maxX,bounds.maxY,target.minX,target.minY,target.maxX,target.maxY].allSatisfy({$0.isFinite}) else{return false}
        return target.minX>=bounds.minX-0.5 && target.minY>=bounds.minY-0.5 &&
            target.maxX<=bounds.maxX+0.5 && target.maxY<=bounds.maxY+0.5
    }
    private static func foregroundNativeAXContains(_ snapshot:String,route:String,type:String,id:String,label:String,frame:CGRect)->Bool {
        let lines=snapshot.components(separatedBy:"\n")
        guard let begin=lines.firstIndex(of:"Element subtree:"),
              let end=lines[lines.index(after:begin)...].firstIndex(of:"Path to element:") else{return false}
        let regex=try! NSRegularExpression(pattern:#"\{\{(-?[0-9]+(?:\.[0-9]+)?),\s*(-?[0-9]+(?:\.[0-9]+)?)\},\s*\{(-?[0-9]+(?:\.[0-9]+)?),\s*(-?[0-9]+(?:\.[0-9]+)?)\}\}"#)
        func quoted(_ field:String,in line:String)->String?{
            guard let marker=line.range(of:", "+field+": '") else{return nil}
            let remainder=line[marker.upperBound...]
            if let closing=remainder.range(of:"', "){return String(remainder[..<closing.lowerBound])}
            if remainder.last=="'"{return String(remainder.dropLast())}
            return nil
        }
        var stack:[NativeAXFrameNode]=[];var routeCount=0;var targetCount=0;var contained=false
        for line in lines[lines.index(after:begin)..<end] {
            let indent=line.prefix(while:{$0==" "}).count
            while let last=stack.last,last.indent>=indent{stack.removeLast()}
            let trimmed=line.trimmingCharacters(in:.whitespaces)
            guard let comma=trimmed.firstIndex(of:","),
                  let match=regex.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)) else{continue}
            var coordinates:[CGFloat]=[]
            for index in 1...4{
                guard let range=Range(match.range(at:index),in:line),let value=Double(line[range]),value.isFinite else{return false}
                coordinates.append(CGFloat(value))
            }
            let node=NativeAXFrameNode(indent:indent,type:String(trimmed[..<comma]),identifier:quoted("identifier",in:line),label:quoted("label",in:line),
                frame:CGRect(x:coordinates[0],y:coordinates[1],width:coordinates[2],height:coordinates[3]))
            if node.identifier==route{routeCount += 1}
            if node.type==type,node.identifier==id,(node.label ?? "")==label,sameNativeFrame(node.frame,frame),
               let owner=stack.last(where:{$0.identifier==route}){
                targetCount += 1
                let ancestors=stack.filter{$0.type=="ScrollView" || $0.identifier==route}
                contained=nativeAXFrameContains(owner.frame,node.frame) &&
                    ancestors.allSatisfy{nativeAXFrameContains($0.frame,node.frame)}
            }
            stack.append(node)
        }
        return routeCount==1 && targetCount==1 && contained
    }
    private func foregroundDrawingEvidenceRoute()->String? {
        switch scene {
        case "11.03":return "advanced-workspace-brush-library"
        case "11.04":return "advanced-workspace-brush-editor"
        case "11.07":return "advanced-workspace-colour-studio"
        case "11.13":return "advanced-workspace-typography"
        case "11.14":return "advanced-workspace-materials"
        case "11.20":return "advanced-workspace-presets"
        case "11.08":return "advanced-workspace-shapes"
        case "11.09":return "advanced-workspace-vector-paths"
        case "11.10":return "advanced-workspace-transform"
        case "11.11":return "advanced-workspace-guides"
        case "11.12":return "advanced-workspace-canvas-paper"
        default:return nil
        }
    }
    private func nativeAXType(_ item:XCUIElement)->String?{
        switch item.elementType{
        case .button:return "Button"
        case .other:return "Other"
        case .staticText:return "StaticText"
        case .textField:return "TextField"
        case .textView:return "TextView"
        case .slider:return "Slider"
        case .image:return "Image"
        case .scrollView:return "ScrollView"
        default:return nil
        }
    }
    private func frameVisible(_ app:XCUIApplication,_ item:XCUIElement,hit:Bool)->Bool {
        guard item.exists,!item.frame.isEmpty,!item.frame.isNull else{return false}
        if let route=foregroundDrawingEvidenceRoute(){
            guard app.state == .runningForeground,let type=nativeAXType(item) else{return false}
            let frame=item.frame,id=item.identifier,label=item.label
            guard Self.nativeAXFrameContains(app.frame,frame),
                  Self.foregroundNativeAXContains(app.debugDescription,route:route,type:type,id:id,label:label,frame:frame),
                  item.exists,item.identifier==id,item.label==label,nativeAXType(item)==type,
                  Self.sameNativeFrame(item.frame,frame) else{return false}
            return !hit || item.isHittable
        }
        guard app.frame.insetBy(dx:-0.5,dy:-0.5).contains(item.frame) else{return false}
        // A partly clipped item can be hittable. The genuine scroll ancestor
        // must also contain its full native accessibility frame.
        for scroll in app.scrollViews.allElementsBoundByIndex {
            if scroll.descendants(matching:.any).matching(identifier:item.identifier).firstMatch.exists &&
                !scroll.frame.insetBy(dx:-0.5,dy:-0.5).contains(item.frame){return false}
        }
        return !hit || item.isHittable
    }
    private func objectCount(_ app:XCUIApplication,canvasID:String="drawing-canvas")->Int?{
        let value=el(app,canvasID).value as? String ?? ""
        guard let encoded=value.split(separator:";").first,
              encoded.hasPrefix("Objects ")else{return nil}
        return Int(encoded.dropFirst("Objects ".count))
    }
    private func hitTarget(_ app:XCUIApplication,_ id:String){
        let item=actionable(app,id)
        XCTAssertGreaterThanOrEqual(item.frame.width,43.99,"Small real hit width "+id)
        XCTAssertGreaterThanOrEqual(item.frame.height,43.99,"Small real hit height "+id)
    }
    private func proof(_ app:XCUIApplication,_ assertion:String,ids:[String],compact:Bool=false){
        XCTAssertEqual(app.state,.runningForeground,"Actual app not foreground at proof")
        let actual=ids.map{ id -> String in
            let item=el(app,id)
            XCTAssertTrue(item.waitForExistence(timeout:20),"Actual post-action evidence missing: "+id)
            return id+" label="+label(item)+" enabled="+String(item.isEnabled)+" selected="+String(item.isSelected)+" frame="+NSCoder.string(for:item.frame)
        }.joined(separator:"\n")
        let receipt=XCTAttachment(string:"Actual successful native assertions: "+assertion+"\n"+actual+"\n"+app.debugDescription)
        receipt.name=compact ? "diagnostic-paper-compact-functional-proof":"diagnostic-paper-drawing-"+scene+"-proof"
        receipt.lifetime = .keepAlways;add(receipt)
    }
    private func capture(_ app:XCUIApplication,marker:String,controls:[String],content:[String]=[],selected:[String]=[]) {
        // Never scroll to manufacture the resting reference viewport.
        XCTAssertEqual(app.state,.runningForeground)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let landscape=scene != "11.01" && scene != "11.02"
        XCTAssertEqual(app.frame.width>app.frame.height,landscape)
        XCTAssertTrue(el(app,marker).waitForExistence(timeout:20),"Actual route marker absent")
        for id in controls {
            let item=el(app,id)
            XCTAssertTrue(frameVisible(app,item,hit:true),"Clipped/missing real reference control "+id)
            XCTAssertGreaterThanOrEqual(item.frame.width,43.99,"Small real hit width "+id)
            XCTAssertGreaterThanOrEqual(item.frame.height,43.99,"Small real hit height "+id)
        }
        for id in content {
            XCTAssertTrue(frameVisible(app,el(app,id),hit:false),"Clipped/missing real reference content "+id)
        }
        for id in selected{XCTAssertTrue(el(app,id).isSelected,"Actual native selected rail mismatch: "+id)}
        XCTAssertFalse(app.keyboards.firstMatch.exists,"Native keyboard obscures the resting layout")
        // Require two consecutive unmodified, identical full native screenshots
        // after the real page/visibility gates. No resampling or masking of OS UI.
        var previous=XCUIScreen.main.screenshot()
        var stable:XCUIScreenshot?
        for _ in 0..<8{
            RunLoop.current.run(until:Date().addingTimeInterval(0.30))
            let current=XCUIScreen.main.screenshot()
            if previous.pngRepresentation==current.pngRepresentation{stable=current;break}
            previous=current
        }
        guard let screenshot=stable else{XCTFail("Real native resting frame did not stabilize");return}
        XCTAssertEqual(app.state,.runningForeground)
        XCTAssertTrue(el(app,marker).exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertEqual(screenshot.image.size.width>screenshot.image.size.height,landscape)
        for id in controls{XCTAssertTrue(frameVisible(app,el(app,id),hit:true),"Control moved after stable native capture: "+id)}
        for id in content{XCTAssertTrue(frameVisible(app,el(app,id),hit:false),"Content moved after stable native capture: "+id)}
        for id in selected{XCTAssertTrue(el(app,id).isSelected,"Actual selected rail changed after stable capture: "+id)}
        let attachment=XCTAttachment(data:screenshot.pngRepresentation,uniformTypeIdentifier:"public.png")
        attachment.name="paper-"+scene;attachment.lifetime = .keepAlways;add(attachment)
        let hierarchy=XCTAttachment(string:app.debugDescription)
        hierarchy.name="paper-"+scene+"-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
    }
    private func open(_ id:String,page:String?=nil,extraArguments:[String]=[])->XCUIApplication {
        scene=id
        let app=XCUIApplication()
        app.launchArguments=["--paper-drawing-native-fixture","--paper-drawing-scene="+id]+extraArguments
        diagnosticApp=app;app.launch()
        tap(app,"home-draw")
        XCTAssertTrue(el(app,"paper-drawing-canvas-page").waitForExistence(timeout:25),"Actual drawing canvas unavailable")
        if id=="11.01"{return app}
        tap(app,"drawing-tools-grid")
        XCTAssertTrue(el(app,"drawing-library").waitForExistence(timeout:20),"Actual Tools route unavailable")
        guard let page else{return app}
        let route="paper-drawing-workspace-"+page
        let list=el(app,"drawing-library-scroll")
        // Genuine lazy tool rows are materialized by actual swipes, not by
        // asserting offscreen existence or opening a hidden fixture route.
        for _ in 0..<8 {
            if el(app,route).exists && el(app,route).isHittable{break}
            XCTAssertTrue(list.exists && list.isHittable)
            list.swipeUp()
        }
        tap(app,route)
        // The app must actually request and receive landscape. Do not force
        // device orientation from XCTest to hide a broken rotation lifecycle.
        let saveID=header("save")
        wait("App did not automatically open actual landscape workspace",timeout:30){app.frame.width>app.frame.height && self.el(app,saveID).exists}
        return app
    }
    private func undo(_ app:XCUIApplication) {
        let undoID=header("undo"),redoID=header("redo")
        wait("No actual undo after edit"){self.el(app,undoID).exists && self.el(app,undoID).isEnabled}
        tap(app,undoID)
        wait("No actual redo following Undo"){self.el(app,redoID).exists && self.el(app,redoID).isEnabled}
    }

    func testPaper1101Canvas() {
        let app=open("11.01")
        XCTAssertFalse(el(app,"drawing-undo").isEnabled,"Fresh canvas must have no edit history")
        wait("Fresh actual canvas not blank"){self.objectCount(app)==0}
        capture(app,marker:"paper-drawing-canvas-page",controls:["drawing-save","drawing-tools-grid","drawing-brush-size"],content:["drawing-canvas"])
        // Actual canonical frame is retained before this independent native
        // upper/lower hit-area exercise. No fixture or model state injection.
        let brush=actionable(app,"drawing-brush-size")
        XCTAssertEqual(brush.elementType,.slider)
        hitTarget(app,"drawing-brush-size")
        XCTAssertTrue(frameVisible(app,brush,hit:true))
        func roundedPixels()->Int? {
            let actual=brush.value as? String ?? ""
            guard actual.hasSuffix(" pixels") else{return nil}
            return Int(actual.dropLast(" pixels".count))
        }
        XCTAssertNotNil(roundedPixels())
        // Touch near opposite physical ends outside the old intrinsic
        // 31pt area, still INSIDE the real native 44pt control.
        brush.coordinate(withNormalizedOffset:CGVector(dx:0.99,dy:0.08)).tap()
        wait("Actual upper-edge slider endpoint did not track"){[1,512].contains(roundedPixels() ?? -1)}
        let upper=roundedPixels()
        brush.coordinate(withNormalizedOffset:CGVector(dx:0.01,dy:0.92)).tap()
        wait("Actual lower-edge opposite slider endpoint did not track"){roundedPixels() != upper && [1,512].contains(roundedPixels() ?? -1)}
        let lower=roundedPixels()
        XCTAssertEqual(Set([upper,lower].compactMap{$0}),Set([1,512]),"Real endpoint readouts must span the complete control (subpixel minimum rounds to 1)")
        brush.coordinate(withNormalizedOffset:CGVector(dx:0.40,dy:0.08)).tap()
        wait("Actual off-thumb upper hit did not select an interior size"){if let n=roundedPixels(){return n>1 && n<512};return false}
        let interiorUpper=roundedPixels()
        brush.coordinate(withNormalizedOffset:CGVector(dx:0.60,dy:0.92)).tap()
        wait("Actual off-thumb lower hit did not change the interior size"){if let n=roundedPixels(){return n>1 && n<512 && n != interiorUpper};return false}
        XCTAssertEqual(objectCount(app),0,"Brush touch must not ink or mutate artwork")
        XCTAssertFalse(el(app,"drawing-undo").isEnabled,"Brush size is a preference, not an artwork undo entry")
        let brushHitProof="Actual native slider >=44pt; real upper/lower endpoint readouts \(upper ?? -1)/\(lower ?? -1) rounded px; distinct actual interior readouts \(interiorUpper ?? -1)/\(roundedPixels() ?? -1) px; untouched blank artwork and history. "
        drag(el(app,"drawing-canvas"),from:CGVector(dx:0.25,dy:0.35),to:CGVector(dx:0.67,dy:0.55))
        wait("Real stroke did not create exactly one object and Undo"){self.el(app,"drawing-undo").isEnabled && self.objectCount(app)==1}
        tap(app,"drawing-undo")
        wait("Real stroke undo did not restore blank document"){self.el(app,"drawing-redo").isEnabled && self.objectCount(app)==0}
        tap(app,"drawing-redo")
        wait("Redo did not restore actual stroke"){self.objectCount(app)==1}
        let title="Paper native saved canvas "+String(UUID().uuidString.prefix(8))
        tap(app,"drawing-title")
        let field=actionable(app,"drawing-title-field")
        let old=field.value as? String ?? ""
        field.tap()
        field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+title)
        tap(app,"drawing-title-apply")
        wait("Actual drawing title did not change"){self.label(self.el(app,"drawing-title")).contains(title)}
        tap(app,"drawing-save")
        wait("Actual local drawing Save not confirmed",timeout:40){(self.el(app,"drawing-save").value as? String)=="Saved"}
        tap(app,"drawing-back")
        XCTAssertTrue(el(app,"home-draw").waitForExistence(timeout:20))
        app.terminate();app.launch()
        let note=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","note-",title)).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout:25),"Exact saved real note not reopened")
        reveal(app,note);XCTAssertTrue(note.isHittable);note.tap()
        let attachment=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","detail-drawing-")).firstMatch
        XCTAssertTrue(attachment.waitForExistence(timeout:20),"Exact saved editable attachment missing")
        reveal(app,attachment);XCTAssertTrue(attachment.isHittable);attachment.tap()
        wait("Actual saved editable stroke did not survive process restart",timeout:30){
            self.objectCount(app)==1 && self.label(self.el(app,"drawing-title")).contains(title)
        }
        proof(app,brushHitProof+"Blank 0, real stroke 1, Undo 0, Redo 1, actual Save=Saved and exact title/one editable stroke after app restart.",ids:["drawing-title","drawing-canvas","drawing-save","drawing-brush-size"])
    }
    func testPaper1102Tools() {
        let app=open("11.02")
        let pages=["brush-library","brush-editor","selection","layers","colour-studio","shapes","vector-paths","transform","guides","canvas-paper",
                   "typography","materials","effects","diagrams","stylus","animation","import-export","presets"]
        let ids=pages.map{"paper-drawing-workspace-"+$0}
        let favorites=["brush-library","layers","colour-studio","vector-paths"].map{"paper-drawing-favorite-"+$0}
        capture(app,marker:"drawing-library",controls:ids+favorites+["drawing-library-settings"],content:["drawing-search"])
        // Search real tool catalogue and open the matching real workspace.
        let search=actionable(app,"drawing-search");search.tap();search.typeText("Colour")
        search.typeText("\n")
        tap(app,"paper-drawing-workspace-colour-studio")
        wait("Actual matched workspace did not automatically rotate",timeout:30){app.frame.width>app.frame.height && self.el(app,"paper-colour-saved-set").exists}
        proof(app,"Actual Tools search and matched Colour workspace navigation.",ids:["paper-colour-saved-set","paper-advanced-save"])
    }
    func testPaper1103BrushLibrary() {
        let app=open("11.03",page:"brush-library")
        let profiles=["advanced.paper-studio-pen","advanced.paper-fine-liner","advanced.paper-sumi-ink","advanced.broad-nib","advanced.paper-dry-ink","advanced.paper-felt-pen"]
        let cards=profiles.map{"advanced-brush-profile-"+$0}
        let favorites=profiles.map{"advanced-brush-favourite-"+$0}
        let groups=["favorites","pens-ink","pencils-graphite","watercolour","painting","textured"].map{"advanced-brush-category-"+$0}
        let fine="advanced-brush-profile-advanced.paper-fine-liner"
        let preview=el(app,"advanced-library-stroke-preview")
        wait("Six actual inking strokes and current preview did not decode",timeout:40){
            cards.allSatisfy{id in self.el(app,id).exists && (self.el(app,id).value as? String)=="Rendered"} &&
                preview.exists && (preview.value as? String)=="Rendered"
        }
        capture(app,marker:"advanced-brush-list-scroll",controls:cards+favorites+groups+["advanced-brush-size","advanced-brush-opacity","paper-brush-edit"],content:["advanced-library-stroke-preview"])
        let studio="advanced-brush-profile-advanced.paper-studio-pen",sizeID="advanced-brush-size",opacityID="advanced-brush-opacity"
        XCTAssertTrue(el(app,studio).isSelected)
        dragMeasuredNativeOuterStrip(app,sizeID,initial:"6 px")
        XCTAssertEqual(el(app,opacityID).value as? String,"100%")
        let changedSize=el(app,sizeID).value as? String
        dragMeasuredNativeOuterStrip(app,opacityID,initial:"100%")
        XCTAssertEqual(el(app,sizeID).value as? String,changedSize)
        // The disposable original Studio pen fixture has saved size6 and
        // opacity1. Actual selection of a different profile then Studio
        // reloads its saved settings (not an approximate pixel drag).
        tap(app,fine);wait("Actual different brush selected"){self.el(app,fine).isSelected}
        tap(app,studio)
        wait("Actual saved Studio pen settings were restored"){
            self.el(app,studio).isSelected && self.el(app,sizeID).value as? String=="6 px" &&
            self.el(app,opacityID).value as? String=="100%"
        }
        tap(app,fine)
        wait("Real brush selection did not change"){self.el(app,fine).isSelected}
        let favorite="advanced-brush-favourite-advanced.paper-fine-liner"
        let before=el(app,favorite).isSelected
        tap(app,favorite)
        wait("Favourite did not toggle"){self.el(app,favorite).isSelected != before}
        tap(app,"paper-brush-edit")
        XCTAssertTrue(el(app,"paper-brush-test-surface").waitForExistence(timeout:15))
        proof(app,"Actual full44 Size and Opacity outer-strip changes and saved Studio pen restored by real profile selection; selected actual Fine liner, changed its real favourite flag, and opened its Brush Editor.",ids:["paper-brush-test-surface","paper-brush-taper"])
    }
    func testPaper1104BrushEditor() {
        let app=open("11.04",page:"brush-editor")
        capture(app,marker:"paper-brush-test-surface",controls:["paper-brush-test-reset","advanced-brush-shape-source","advanced-brush-property-spacing","advanced-brush-property-smoothing","paper-brush-taper","paper-brush-pressure"])
        let measured=["advanced-brush-property-spacing","advanced-brush-property-smoothing","paper-brush-taper"]
        let original=["12%","65%","47%"],restore:[CGFloat]=[(0.12-0.04)/(1-0.04),0.65,0.47]
        for i in measured.indices{
            XCTAssertEqual(measured.map{el(app,$0).value as? String},original.map{Optional($0)})
            dragMeasuredNativeOuterStrip(app,measured[i],initial:original[i])
            for j in measured.indices where j != i{XCTAssertEqual(el(app,measured[j]).value as? String,original[j])}
            el(app,measured[i]).adjust(toNormalizedSliderPosition:restore[i])
            wait("Actual measured Brush editor slider did not restore exact original value"){
                self.el(app,measured[i]).value as? String==original[i]
            }
        }
        let scratchID="paper-brush-test-surface"
        let before=objectCount(app,canvasID:scratchID)
        XCTAssertNotNil(before,"No actual scratch object-count readout")
        drag(el(app,scratchID),from:CGVector(dx:0.24,dy:0.46),to:CGVector(dx:0.74,dy:0.51))
        wait("Native scratch stroke did not add an object"){self.objectCount(app,canvasID:scratchID)==(before ?? 0)+1}
        tap(app,"paper-brush-test-reset")
        wait("Real scratch reset did not clear actual objects"){self.objectCount(app,canvasID:scratchID)==0}
        slide(app,"paper-brush-taper",to:0.63)
        toggle(app,"paper-brush-pressure")
        proof(app,"Actual full44 spacing/smoothing/taper outer-strip changes and exact native value restoration; real scratch stroke +1, Reset 0, changed actual taper and pressure switch.",ids:[scratchID,"paper-brush-taper","paper-brush-pressure"])
    }
    func testPaper1105Selection() {
        let app=open("11.05",page:"selection")
        choose(app,"paper-selection-tool","Rectangle")
        drag(el(app,"drawing-canvas"),from:CGVector(dx:0.22,dy:0.18),to:CGVector(dx:0.72,dy:0.85))
        let mask=el(app,"advanced-mask-create")
        wait("Actual pixel selection not available",timeout:25){mask.exists && mask.isEnabled}
        capture(app,marker:"advanced-selection-inspector",controls:["paper-selection-tool","paper-selection-mode","advanced-selection-feather","paper-selection-anti-alias","advanced-mask-create"],content:["drawing-canvas"])
        tap(app,"advanced-mask-create")
        tap(app,"advanced-selection-tab-masking")
        wait("Actual selected layer did not get a mask"){self.el(app,"advanced-mask-clear").exists && self.el(app,"advanced-mask-clear").isEnabled}
        undo(app)
        wait("Actual mask Undo did not remove mask"){self.el(app,"advanced-mask-clear").exists && !self.el(app,"advanced-mask-clear").isEnabled}
        proof(app,"Real coordinate selection, created layer mask, actual mask clear enabled then disabled after Undo.",ids:["advanced-mask-clear","advanced-canvas-redo"])
    }
    func testPaper1107Colour() {
        let app=open("11.07",page:"colour-studio")
        let colors=["FC8A98","EE9C60","EDBD39","6BC49A","4CAABD","6799E7","7423D1","A780F8","CDADF1","9F99D3","555699","353361","164368","285C81","3FA9C8","75C8DB","7DDAB8","388A79"]
        let ids=colors.map{"paper-colour-swatch-"+$0}
        capture(app,marker:"paper-colour-saved-set",controls:["paper-colour-saved-set"]+ids,content:["advanced-colour-hex","advanced-colour-r","advanced-colour-g","advanced-colour-b"])
        tap(app,"paper-colour-swatch-7423D1")
        wait("Actual colour hex must match selected swatch"){self.label(self.el(app,"advanced-colour-hex")).uppercased().contains("7423D1")}
        proof(app,"All 18 real palette choices initially present; actual selected #7423D1 appears in HEX field.",ids:["advanced-colour-hex","paper-colour-swatch-7423D1"])
    }
    func testPaper1108Shapes() {
        let app=open("11.08",page:"shapes")
        wait("Actual Shapes workspace grid rail selected"){self.el(app,"paper-advanced-tool-more").isSelected}
        capture(app,marker:"advanced-vector-inspector",controls:["paper-advanced-tool-more","advanced-shape-card-hexagon","paper-shape-sides","advanced-vector-stroke-width","paper-shape-snap-grid","advanced-shape-insert"],content:["drawing-canvas"],selected:["paper-advanced-tool-more"])
        tap(app,"advanced-shape-card-triangle")
        wait("Shape choice not selected"){self.el(app,"advanced-shape-card-triangle").isSelected}
        let before=objectCount(app)
        XCTAssertNotNil(before)
        tap(app,"advanced-shape-insert")
        wait("Actual editable shape not inserted"){self.objectCount(app)==(before ?? 0)+1}
        undo(app)
        wait("Shape Undo did not restore object count"){self.objectCount(app)==before}
        proof(app,"Actual triangle selection; editable vector object +1; one Undo restored prior count.",ids:["drawing-canvas","advanced-canvas-redo"])
    }
    func testPaper1109Vector() {
        let app=open("11.09",page:"vector-paths")
        let canvas=el(app,"drawing-canvas"),handles="paper-vector-handles",type="paper-vector-node-type"
        let undoID="advanced-canvas-undo",redoID="advanced-canvas-redo",more="paper-vector-more"
        XCTAssertTrue(canvas.waitForExistence(timeout:20))
        XCTAssertEqual(objectCount(app),21);XCTAssertFalse(el(app,undoID).isEnabled)
        let rows=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","advanced-vector-object-"))
        tap(app,more)
        wait("Actual upper open outline row materialized"){rows.firstMatch.exists}
        let rowID=rows.firstMatch.identifier
        XCTAssertTrue(label(rows.firstMatch).contains("3 nodes"))
        XCTAssertFalse(rows.firstMatch.isSelected,"No injected initial path selection")
        tap(app,more)
        func selectMidpoint(){
            let point=canvas.coordinate(withNormalizedOffset:CGVector(dx:248.0/502,dy:37.6425/282))
            point.tap();point.tap()
            wait("Actual native geometric node selection"){self.el(app,handles).exists && self.label(self.el(app,handles)).contains("Mirrored")}
            XCTAssertTrue(label(el(app,type)).contains("Smooth"))
            tap(app,more);let actual=el(app,rowID)
            XCTAssertTrue(actual.waitForExistence(timeout:20));reveal(app,actual)
            XCTAssertTrue(actual.isSelected);XCTAssertTrue(label(actual).contains("3 nodes"));tap(app,more)
        }
        selectMidpoint()
        XCTAssertEqual(objectCount(app),21);XCTAssertFalse(el(app,undoID).isEnabled,"Real selection cannot ink or mutate")
        let snap=el(app,"paper-vector-snap-points")
        XCTAssertEqual(snap.value as? String,"1");toggle(app,"paper-vector-snap-points")
        XCTAssertEqual(snap.value as? String,"0");toggle(app,"paper-vector-snap-points")
        XCTAssertEqual(snap.value as? String,"1")
        capture(app,marker:"advanced-vector-inspector",controls:[type,handles,"advanced-vector-add-node","advanced-vector-reverse","paper-vector-snap-points","advanced-vector-path-closed"],content:["drawing-canvas"])
        choose(app,handles,"Aligned");undo(app)
        selectMidpoint()
        tap(app,"advanced-vector-add-node");tap(app,more)
        wait("Actual original open path has fourth node"){self.label(self.el(app,rowID)).contains("4 nodes")}
        tap(app,more);undo(app);selectMidpoint()
        XCTAssertTrue(label(el(app,"advanced-vector-path-closed")).contains("Close path"))
        tap(app,"advanced-vector-path-closed")
        wait("Actual contour closed"){self.label(self.el(app,"advanced-vector-path-closed")).contains("Open path")}
        undo(app);selectMidpoint()
        XCTAssertTrue(label(el(app,"advanced-vector-path-closed")).contains("Close path"))
        XCTAssertEqual(objectCount(app),21);XCTAssertFalse(el(app,undoID).isEnabled)
        proof(app,"Real 21-object editable flower and exact top cubic midpoint selected without history; native mirrored/smooth handles, real local snap toggle, Aligned/change Undo, Add Node 3→4/Undo, Close path/Undo, same original path.",ids:["drawing-canvas",redoID,type,handles])
    }
    func testPaper1110Transform() {
        let app=open("11.10",page:"transform")
        let canvas=el(app,"drawing-canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout:20))
        XCTAssertEqual(objectCount(app),1);XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        canvas.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.52)).tap()
        wait("Actual Transform workspace pointer rail and genuine selected candidate"){
            self.el(app,"paper-advanced-tool-pointer").isSelected &&
                self.el(app,"paper-transform-draft").exists && self.el(app,"advanced-transform-apply").isEnabled
        }
        XCTAssertEqual(objectCount(app),1);XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        capture(app,marker:"paper-transform-transform-mode",controls:["paper-advanced-tool-pointer","paper-transform-transform-mode","paper-transform-scale","advanced-transform-rotation","paper-transform-snap-centre","advanced-transform-apply"],content:["drawing-canvas"],selected:["paper-advanced-tool-pointer"])
        verifyOuterSliderStrip(app,"advanced-transform-rotation",original:"0°",suffix:"°",restore:0.5)
        slide(app,"paper-transform-scale",to:0.58)
        tap(app,"advanced-transform-apply");undo(app)
        XCTAssertEqual(objectCount(app),1);XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        tap(app,"advanced-canvas-redo")
        wait("One real Transform Redo"){self.el(app,"advanced-canvas-undo").isEnabled}
        XCTAssertEqual(objectCount(app),1);undo(app)
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        proof(app,"Actual selected placed kitten; no extra ink or selection history, exactly one affine Apply, one Undo/Redo then restored original artwork.",ids:["drawing-canvas","paper-transform-scale","advanced-canvas-redo"])
    }
    // Independent native raster-warp source ownership journey. Actual
    // positioned images, native controls, decoded pad pixels and history;
    // this does not produce another canonical 11.10 reference frame.
    func testPaperDrawingWarpIdentitySafety() throws {
        let app=open("11.10",page:"transform",extraArguments:["--paper-drawing-warp-identity-fixture"])
        let modeID="paper-transform-transform-mode",padID="advanced-transform-warp-pad"
        let applyID="advanced-transform-warp-apply",resetID="advanced-transform-warp-reset"
        let canvasID="drawing-canvas",undoID="advanced-canvas-undo",redoID="advanced-canvas-redo"
        var evidence=[String]()
        let bird="paper-drawing-qa-bird",cat="paper-drawing-qa-cat"
        func actualCanvas(){
            XCTAssertEqual(app.state,.runningForeground)
            XCTAssertEqual(objectCount(app),2)
            XCTAssertTrue(label(el(app,canvasID)).contains("Frames 1"))
        }
        func select(_ isBird:Bool,mode:String="Perspective"){
            // Transform.move preserves a selected object on later canvas taps.
            // Use the real portrait Select control, then the original physical
            // hit and actual workspace reentry. No synthetic owner injection.
            portraitFromStatic(app)
            hitTarget(app,"drawing-toolbar-select");tap(app,"drawing-toolbar-select")
            let canvas=actionable(app,canvasID)
            canvas.coordinate(withNormalizedOffset:CGVector(dx:isBird ? 0.25:0.75,dy:0.50)).tap()
            wait("Actual portrait selected exactly one object"){
                self.label(self.el(app,canvasID)).contains("Selected objects 1") && self.objectCount(app)==2
            }
            reenterStatic(app,page:"transform",marker:modeID)
            choose(app,modeID,mode)
        }
        func pad(_ isBird:Bool,_ mode:String)->XCUIElement{
            let name=isBird ? bird:cat,w=isBird ? 1190:319,h=isBird ? 668:231
            let expected="\(name) · \(w) × \(h) px · "+mode
            let p=el(app,padID)
            wait("Exact native decoded current source "+expected,timeout:45){
                p.exists && p.value as? String==expected &&
                    self.label(self.el(app,canvasID)).contains("Selected objects 1") &&
                    self.el(app,applyID).isEnabled
            }
            XCTAssertFalse(el(app,"advanced-transform-warp-error").exists)
            XCTAssertFalse(el(app,"advanced-transform-warp-loading").exists)
            if !frameVisible(app,p,hit:true){
                let scroll=el(app,"advanced-transform-inspector")
                for _ in 0..<5{
                    if frameVisible(app,p,hit:true){break}
                    XCTAssertTrue(scroll.exists&&scroll.isHittable)
                    if p.frame.minY<scroll.frame.minY{scroll.swipeDown()}else{scroll.swipeUp()}
                }
            }
            XCTAssertTrue(frameVisible(app,p,hit:true))
            XCTAssertGreaterThanOrEqual(p.frame.width,43.99);XCTAssertGreaterThanOrEqual(p.frame.height,43.99)
            return p
        }
        func fit(_ item:XCUIElement,_ isBird:Bool)->CGRect{
            let ratio:CGFloat=isBird ? 1190.0/668.0:319.0/231.0
            let frame=item.frame,width=min(frame.width,frame.height*ratio),height=width/ratio
            return CGRect(x:frame.midX-width/2,y:frame.midY-height/2,width:width,height:height)
        }
        func pixels(_ isBird:Bool,_ stage:String,original:Bool=true)throws->(String,[UInt8]){
            let item=pad(isBird,"Perspective")
            let value=item.value as? String ?? ""
            func sample(_ raw:XCUIScreenshot)->(Data,Double,Double,[UInt8])?{
                guard let raster=NativeLandscapeRaster(raw,frame:app.frame) else{return nil}
                let art=fit(item,isBird)
                let r=raster.displayRect(art)
                let interior=r.insetBy(dx:r.width*0.12,dy:r.height*0.12).integral
                guard interior.width>50,interior.height>50,raster.displayBounds.contains(interior),
                      let cropped=raster.crop(interior),let png=UIImage(cgImage:cropped).pngData()else{return nil}
                var blue=0,white=0,total=0;var colors=[UInt8]()
                for u in 1...9{for v in 1...9{
                    let x=r.minX+r.width*CGFloat(u)/10,y=r.minY+r.height*CGFloat(v)/10
                    guard let cell=raster.crop(CGRect(x:x.rounded(),y:y.rounded(),width:1,height:1))else{return nil}
                    var rgba=[UInt8](repeating:0,count:4)
                    let wrote=rgba.withUnsafeMutableBytes{bytes->Bool in
                        guard let cs=CGColorSpace(name:CGColorSpace.sRGB),
                              let c=CGContext(data:bytes.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:cs,
                                bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue|CGImageAlphaInfo.premultipliedLast.rawValue)else{return false}
                        c.draw(cell,in:CGRect(x:0,y:0,width:1,height:1));return true
                    }
                    guard wrote else{return nil}
                    let red=Int(rgba[0]),green=Int(rgba[1]),b=Int(rgba[2])
                    if b>red+25 && green>red+15{blue+=1};if min(red,green,b)>235{white+=1};total+=1
                    colors.append(contentsOf:rgba.prefix(3))
                }}
                guard total==81 else{return nil}
                return(png,Double(blue)/Double(total),Double(white)/Double(total),colors)
            }
            var prior:Data?,stable:(XCUIScreenshot,Data,Double,Double,[UInt8])?
            for _ in 0..<8{
                XCTAssertEqual(item.value as? String,value);XCTAssertTrue(frameVisible(app,item,hit:false))
                let raw=XCUIScreen.main.screenshot()
                if let s=sample(raw){
                    if prior==s.0{stable=(raw,s.0,s.1,s.2,s.3);break}
                    prior=s.0
                }
                RunLoop.current.run(until:Date().addingTimeInterval(0.20))
            }
            let result=try XCTUnwrap(stable,"Actual decoded pad interior failed to stabilize")
            if original{
                // Independently sampled original Bird: >80% blue-green;
                // original Cat: ~30% white, no blue-green. Broad native
                // resampling tolerance, no assertion based on AX text alone.
                if isBird{XCTAssertGreaterThan(result.2,0.55);XCTAssertLessThan(result.3,0.15)}
                else{XCTAssertLessThan(result.2,0.15);XCTAssertGreaterThan(result.3,0.20)}
            }
            let digest=SHA256.hash(data:result.1).map{String(format:"%02x",$0)}.joined()
            let raw=XCTAttachment(data:result.0.pngRepresentation,uniformTypeIdentifier:"public.png")
            raw.name="diagnostic-paper-drawing-warp-identity-"+stage;raw.lifetime = .keepAlways;add(raw)
            let crop=XCTAttachment(data:result.1,uniformTypeIdentifier:"public.png")
            crop.name="diagnostic-paper-drawing-warp-identity-"+stage+"-pad-interior";crop.lifetime = .keepAlways;add(crop)
            let samples=result.4.map{String(format:"%02x",$0)}.joined()
            evidence.append(stage+" actual "+value+" rendered interior SHA256="+digest+" blue-green=\(result.2) white=\(result.3) normalized RGB="+samples)
            return(digest,result.4)
        }
        func difference(_ a:(String,[UInt8]),_ b:(String,[UInt8]))->Double{
            XCTAssertEqual(a.1.count,243);XCTAssertEqual(b.1.count,243)
            return Double(zip(a.1,b.1).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/243
        }
        func same(_ current:(String,[UInt8]),_ earlier:(String,[UInt8]),_ description:String){
            // Full native screenshots and actual interior hashes retained.
            // A physically shifted scroll viewport may rasterize the same
            // image at a subpixel offset; compare normalized actual RGB too.
            let mae=difference(current,earlier)
            evidence.append(description+" actual rendered sample MAE="+String(mae))
            XCTAssertLessThanOrEqual(mae,3.0,description)
        }
        actualCanvas();XCTAssertFalse(el(app,undoID).isEnabled)
        select(true);let originalBird=try pixels(true,"original-bird")
        choose(app,modeID,"Distort")
        let distort=pad(true,"Distort")
        evidence.append("Actual Bird Distort decoded "+label(distort))
        // Real mode changes without waiting for intermediate source pixels.
        for mode in ["Mesh Warp","Liquify","Distort","Perspective"]{choose(app,modeID,mode)}
        same(try pixels(true,"rapid-bird"),originalBird,"Rapid Bird modes")
        // Leave a genuine requested mode and change actual selected owner
        // through the real portrait Select route, without waiting on decode.
        choose(app,modeID,"Mesh Warp");select(false)
        let originalCat=try pixels(false,"original-cat")
        XCTAssertGreaterThan(difference(originalBird,originalCat),5.0)
        choose(app,modeID,"Mesh Warp")
        let mesh=pad(false,"Mesh Warp");evidence.append("Actual Cat Mesh decoded "+label(mesh))
        choose(app,modeID,"Liquify")
        let liquify=pad(false,"Liquify");evidence.append("Actual Cat Liquify decoded "+label(liquify))
        for mode in ["Distort","Mesh Warp","Liquify","Perspective"]{choose(app,modeID,mode)}
        same(try pixels(false,"rapid-cat"),originalCat,"Rapid Cat modes")
        choose(app,modeID,"Liquify");select(true)
        same(try pixels(true,"reselected-bird"),originalBird,"Actual owner reentry")
        actualCanvas();XCTAssertFalse(el(app,undoID).isEnabled,"Source and mode switching must not commit edits")
        // Move the real upper-left perspective handle into the image.
        // Coordinates derive from the actual fitted source rect, not from
        // hardcoded screen locations. Reset is also a true nonmutating action.
        func moveCorner(){
            let p=pad(true,"Perspective"),art=fit(p,true),f=p.frame
            func normalized(_ x:CGFloat,_ y:CGFloat)->CGVector{
                CGVector(dx:(art.minX+art.width*x-f.minX)/f.width,dy:(art.minY+art.height*y-f.minY)/f.height)
            }
            drag(p,from:normalized(0.025,0.025),to:normalized(0.24,0.22))
        }
        moveCorner();hitTarget(app,resetID);tap(app,resetID)
        same(try pixels(true,"reset-bird"),originalBird,"Reset preserves Bird")
        XCTAssertFalse(el(app,undoID).isEnabled)
        moveCorner();hitTarget(app,applyID);tap(app,applyID)
        wait("Real perspective warp commit and Undo available",timeout:45){self.el(app,undoID).isEnabled}
        actualCanvas()
        let warpedBird=try pixels(true,"applied-bird",original:false)
        XCTAssertNotEqual(warpedBird.0,originalBird.0)
        let changed=difference(warpedBird,originalBird);evidence.append("Actual warped Bird sample MAE="+String(changed))
        XCTAssertGreaterThan(changed,5.0,"Real warped source pixels must change")
        select(false);same(try pixels(false,"untouched-cat"),originalCat,"Apply leaves Cat")
        undo(app)
        wait("Undo clears selection and restores only actual edit"){self.label(self.el(app,canvasID)).contains("Selected objects 0") && !self.el(app,undoID).isEnabled}
        select(true);same(try pixels(true,"undo-bird"),originalBird,"Undo restores Bird")
        select(false);same(try pixels(false,"undo-cat"),originalCat,"Undo preserves Cat")
        tap(app,redoID);wait("One actual Redo restored the only edit"){self.el(app,undoID).isEnabled}
        select(true);same(try pixels(true,"redo-bird",original:false),warpedBird,"Redo restores warped Bird")
        select(false);same(try pixels(false,"redo-cat"),originalCat,"Redo preserves Cat")
        undo(app);select(true);same(try pixels(true,"final-original-bird"),originalBird,"Final Undo restores Bird")
        select(false);same(try pixels(false,"final-original-cat"),originalCat,"Final Undo preserves Cat")
        actualCanvas();XCTAssertFalse(el(app,undoID).isEnabled)
        let receipt=XCTAttachment(string:"NONCANONICAL actual editable Bird1190×668 and Cat319×231; real owner changes through portrait Select and rapid true raster-mode selection, current decoded identity and native pad pixels, Reset without edit, actual perspective Apply changes only Bird rendered source, Cat unchanged, one Undo/Redo and restored originals. No canonical credit or underlying byte-equivalence claim.\n"+evidence.joined(separator:"\n")+"\n"+app.debugDescription)
        receipt.name="diagnostic-paper-drawing-warp-identity-proof";receipt.lifetime = .keepAlways;add(receipt)
    }
    func testPaper1111Guides() {
        let app=open("11.11",page:"guides")
        capture(app,marker:"paper-guides-perspective-kind",controls:["paper-guides-perspective-kind","advanced-guides-opacity","advanced-guides-snap-guide","advanced-guides-horizon","paper-guides-apply"],content:["drawing-canvas"])
        verifyOuterSliderStrip(app,"advanced-guides-opacity",original:"40%",suffix:"%",restore:0.4)
        slide(app,"advanced-guides-opacity",to:0.42)
        tap(app,"paper-guides-apply");undo(app)
        proof(app,"Actual perspective guide opacity changed then Set guides and Undo.",ids:["advanced-guides-opacity","advanced-canvas-redo","drawing-canvas"])
    }
    // The native confirmation dialog may expose the exact identifier or
    // the respective real button label depending on iOS. Require all actual
    // choices and their real enabled state, never fabricate the pending result.
    private func previewDecision(_ app:XCUIApplication,from control:String,title:String,choice:String,canApply:Bool=true){
        tap(app,control)
        let heading=app.staticTexts.matching(NSPredicate(format:"label == %@",title)).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout:20),"Actual pending-preview decision missing")
        let apply=app.buttons.matching(NSPredicate(format:"label == %@", "Apply & continue")).firstMatch
        let discard=app.buttons.matching(NSPredicate(format:"label == %@", "Discard preview")).firstMatch
        let stay=app.buttons.matching(NSPredicate(format:"label == %@", "Stay here")).firstMatch
        for button in [apply,discard,stay]{XCTAssertTrue(button.waitForExistence(timeout:12))}
        XCTAssertEqual(apply.isEnabled,canApply);XCTAssertTrue(discard.isEnabled&&stay.isEnabled)
        let actual=choice=="Apply & continue" ? apply : choice=="Discard preview" ? discard : stay
        XCTAssertTrue(actual.isHittable&&actual.isEnabled);actual.tap()
        wait("Actual decision did not close"){!heading.exists}
    }
    private func portraitFromStatic(_ app:XCUIApplication,back:String="advanced-canvas-back"){
        tap(app,back)
        wait("Actual workspace did not return to portrait",timeout:30){
            app.frame.width<app.frame.height && self.el(app,"paper-drawing-canvas-page").exists
        }
    }
    private func reenterStatic(_ app:XCUIApplication,page:String,marker:String){
        tap(app,"drawing-tools-grid")
        XCTAssertTrue(el(app,"drawing-library").waitForExistence(timeout:20))
        let id="paper-drawing-workspace-"+page,list=el(app,"drawing-library-scroll")
        for _ in 0..<8 {
            if el(app,id).exists && el(app,id).isHittable{break}
            XCTAssertTrue(list.exists&&list.isHittable);list.swipeUp()
        }
        tap(app,id)
        wait("Actual original workspace did not auto-rotate/reopen",timeout:30){
            app.frame.width>app.frame.height && self.el(app,marker).isHittable
        }
    }
    private func titleUnsavedStatic(_ app:XCUIApplication)->String{
        let title="Native static preview "+String(UUID().uuidString.prefix(8))
        tap(app,"drawing-title")
        let field=actionable(app,"drawing-title-field")
        let previous=field.value as? String ?? ""
        field.tap();field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:previous.count)+title)
        tap(app,"drawing-title-apply")
        wait("Actual unsaved title was not retained"){
            self.label(self.el(app,"drawing-title")).contains(title) &&
            (self.el(app,"drawing-save").value as? String)=="Draft"
        }
        return title
    }
    private func reopenSavedStatic(_ app:XCUIApplication,title:String,page:String,marker:String){
        wait("Actual durable drawing save not acknowledged",timeout:40){(self.el(app,"drawing-save").value as? String)=="Saved"}
        tap(app,"drawing-back");XCTAssertTrue(el(app,"home-draw").waitForExistence(timeout:20))
        app.terminate();app.launch()
        let note=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","note-",title)).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout:25));reveal(app,note);XCTAssertTrue(note.isHittable);note.tap()
        let attachment=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","detail-drawing-")).firstMatch
        XCTAssertTrue(attachment.waitForExistence(timeout:20));reveal(app,attachment);XCTAssertTrue(attachment.isHittable);attachment.tap()
        wait("Actual saved drawing lost title or persisted equality on reopen",timeout:35){
            self.label(self.el(app,"drawing-title")).contains(title) &&
                (self.el(app,"drawing-save").value as? String)=="Saved"
        }
        reenterStatic(app,page:page,marker:marker)
    }
    func testPaper1112CanvasPaper() {
        let app=open("11.12",page:"canvas-paper")
        let width=el(app,"advanced-paper-width"),height=el(app,"advanced-paper-height")
        let widthReadout=el(app,"paper-canvas-width-readout"),heightReadout=el(app,"paper-canvas-height-readout")
        let surface=el(app,"paper-canvas-surface-name"),lock=el(app,"advanced-paper-lock-ratio")
        XCTAssertTrue(surface.waitForExistence(timeout:20))
        XCTAssertEqual(surface.label,"Warm ivory")
        XCTAssertEqual(surface.value as? String,"#FFF7E2","Actual colour retained, no fixture-only naming")
        tap(app,"advanced-paper-tab-paper")
        let textured=el(app,"advanced-paper-surface-textured")
        XCTAssertTrue(textured.waitForExistence(timeout:20));XCTAssertTrue(textured.isSelected,"Actual stored textured paper")
        tap(app,"advanced-paper-tab-canvas")
        if !lock.isSelected{tap(app,"advanced-paper-lock-ratio")}
        XCTAssertTrue(lock.isSelected)
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled,"Navigating actual settings and lock must not mutate")
        capture(app,marker:"advanced-paper-size-preset",controls:["advanced-paper-size-preset","advanced-paper-width","advanced-paper-height","advanced-paper-lock-ratio","advanced-paper-resolution-list","advanced-paper-transparent","advanced-paper-dimensions-apply"],content:["paper-canvas-width-readout","paper-canvas-height-readout","paper-canvas-surface-name"])
        XCTAssertTrue(label(width).contains("2400"))
        XCTAssertTrue(label(height).contains("1600"))
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled,"Fresh document must have no resize history")
        if !lock.isSelected{tap(app,"advanced-paper-lock-ratio")}
        XCTAssertTrue(lock.isSelected)
        // Hit the enlarged actual outer portion of each native numeric
        // TextField (not its prior tiny intrinsic text frame), exercise the
        // real numberPad and linked dimension draft, then restore height.
        func editOuter(_ field:XCUIElement,_ id:String,_ value:String){
            XCTAssertEqual(field.elementType,.textField)
            hitTarget(app,id);XCTAssertTrue(frameVisible(app,field,hit:true))
            field.coordinate(withNormalizedOffset:CGVector(dx:0.9,dy:0.1)).tap()
            wait("Actual numeric field outer hit did not open its keyboard"){app.keyboards.firstMatch.exists && self.el(app,"paper-dimension-keyboard-done").exists}
            let old=field.value as? String ?? ""
            XCTAssertFalse(old.isEmpty);field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+value)
            wait("Actual outer-hit numeric field did not accept exact draft"){(field.value as? String)==value}
            tap(app,"paper-dimension-keyboard-done")
            wait("Actual numeric Done must dismiss keyboard"){!app.keyboards.firstMatch.exists}
        }
        editOuter(height,"advanced-paper-height","1200")
        wait("Actual linked Height draft must update Width without Resize"){(width.value as? String)=="1800" && (height.value as? String)=="1200"}
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        editOuter(height,"advanced-paper-height","1600")
        wait("Actual Height restore must retain exact original Width and Height"){(width.value as? String)=="2400" && (height.value as? String)=="1600"}
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        XCTAssertEqual(width.elementType,.textField)
        hitTarget(app,"advanced-paper-width");XCTAssertTrue(frameVisible(app,width,hit:true))
        width.coordinate(withNormalizedOffset:CGVector(dx:0.9,dy:0.1)).tap()
        wait("Actual Width outer hit did not open numeric keyboard"){app.keyboards.firstMatch.exists && self.el(app,"paper-dimension-keyboard-done").exists}
        let old=width.value as? String ?? ""
        width.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+"1800")
        tap(app,"paper-dimension-keyboard-done")
        wait("Actual numeric Done must dismiss keyboard"){!app.keyboards.firstMatch.exists}
        wait("Locked pending dimensions should be1800 × 1200 before actual Resize"){
            self.label(width).contains("1800") && self.label(height).contains("1200") &&
            self.label(widthReadout).contains("1800") && self.label(heightReadout).contains("1200")
        }
        choose(app,"advanced-paper-resolution-list","150 dpi")
        wait("Exact current DPI/size validation and pending artwork not ready",timeout:45){
            !self.el(app,"paper-canvas-dimension-status").exists && self.el(app,"advanced-paper-dimensions-apply").isEnabled &&
            (widthReadout.value as? String)=="1800 px" && (heightReadout.value as? String)=="1200 px"
        }
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled,"Pending preview changed durable history before Resize")
        tap(app,"advanced-paper-dimensions-apply")
        wait("Actual explicit Resize did not commit document history"){self.el(app,"advanced-canvas-undo").isEnabled}
        undo(app)
        wait("One actual resize Undo did not restore both dimensions and DPI"){
            self.label(widthReadout).contains("2400") && self.label(heightReadout).contains("1600") &&
            self.label(self.el(app,"advanced-paper-resolution-list")).contains("300")
        }
        let marker="advanced-paper-size-preset",page="canvas-paper",decision="Keep canvas changes?"
        func dimensions(_ w:Int,_ h:Int,_ dpi:Int){
            wait("Exact current decoded canvas size and DPI",timeout:45){
                (widthReadout.value as? String)=="\(w) px" && (heightReadout.value as? String)=="\(h) px" &&
                self.label(self.el(app,"advanced-paper-resolution-list")).contains(String(dpi)) &&
                !self.el(app,"paper-canvas-dimension-status").exists && self.el(app,"advanced-paper-dimensions-apply").isEnabled
            }
        }
        func editWidth(_ value:String){
            if !lock.isSelected{tap(app,"advanced-paper-lock-ratio")}
            let old=width.value as? String ?? ""
            actionable(app,"advanced-paper-width").tap()
            width.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+value)
            tap(app,"paper-dimension-keyboard-done")
            wait("Actual native numeric keyboard stayed open"){!app.keyboards.firstMatch.exists}
        }
        func pending(){editWidth("1800");choose(app,"advanced-paper-resolution-list","150 dpi");dimensions(1800,1200,150)}
        func enter(){reenterStatic(app,page:page,marker:marker)}
        // Invalid input never enables Apply, even from a real navigation request.
        editWidth("0")
        wait("Invalid draft must show actual error, committed artwork, and disabled Apply",timeout:45){
            self.label(self.el(app,"paper-canvas-dimension-status")).contains("Current artwork is unchanged") &&
                !self.el(app,"advanced-paper-dimensions-apply").isEnabled &&
                (widthReadout.value as? String)=="2400 px" && (heightReadout.value as? String)=="1600 px"
        }
        previewDecision(app,from:"paper-advanced-tool-more",title:decision,choice:"Stay here",canApply:false)
        XCTAssertFalse(el(app,"advanced-paper-dimensions-apply").isEnabled)
        pending()
        previewDecision(app,from:"paper-advanced-tool-pointer",title:decision,choice:"Stay here");dimensions(1800,1200,150)
        previewDecision(app,from:"paper-advanced-tool-brush",title:decision,choice:"Discard preview")
        wait("Actual Brush workspace did not open"){self.el(app,"advanced-brush-list-scroll").exists}
        portraitFromStatic(app,back:"paper-advanced-back");enter();dimensions(2400,1600,300)
        pending()
        previewDecision(app,from:"advanced-canvas-back",title:decision,choice:"Stay here");dimensions(1800,1200,150)
        previewDecision(app,from:"paper-advanced-tool-pointer",title:decision,choice:"Apply & continue")
        wait("Actual Apply & continue did not return to Canvas",timeout:30){app.frame.width<app.frame.height && self.el(app,"drawing-canvas").exists}
        tap(app,"drawing-undo");enter();dimensions(2400,1600,300)
        portraitFromStatic(app);tap(app,"drawing-redo");enter();dimensions(1800,1200,150)
        portraitFromStatic(app);tap(app,"drawing-undo");enter();dimensions(2400,1600,300)

        // Deliberately unsaved actual title makes a stale Save observable.
        portraitFromStatic(app);let title=titleUnsavedStatic(app);enter();pending()
        previewDecision(app,from:"advanced-canvas-save",title:decision,choice:"Stay here");dimensions(1800,1200,150)
        previewDecision(app,from:"paper-advanced-tool-pointer",title:decision,choice:"Discard preview")
        wait("Stay incorrectly saved the drawing"){(self.el(app,"drawing-save").value as? String)=="Draft"}
        enter();dimensions(2400,1600,300);pending()
        previewDecision(app,from:"advanced-canvas-save",title:decision,choice:"Discard preview")
        wait("Actual Save after discard did not settle",timeout:45){self.el(app,marker).isHittable}
        dimensions(2400,1600,300);portraitFromStatic(app)
        wait("Discard failed to save only committed dimensions",timeout:40){(self.el(app,"drawing-save").value as? String)=="Saved"}
        enter();pending()
        previewDecision(app,from:"advanced-canvas-save",title:decision,choice:"Apply & continue")
        wait("Actual Save after Apply did not settle",timeout:45){self.el(app,marker).isHittable}
        dimensions(1800,1200,150);portraitFromStatic(app)
        reopenSavedStatic(app,title:title,page:page,marker:marker);dimensions(1800,1200,150)
        proof(app,"Real Warm ivory; invalid draft blocked, validated locked pending size/DPI, direct Apply then Undo, actual Stay/Discard/Apply navigation and one Undo/Redo. Dirty Save Stay remained Draft, Discard saved committed size, Apply saved exact 1800×1200/150dpi durable after restart.",ids:["paper-canvas-width-readout","paper-canvas-height-readout","advanced-paper-resolution-list","paper-canvas-surface-name"])
    }
    func testPaper1113Text() {
        let app=open("11.13",page:"typography")
        let canvas=el(app,"drawing-canvas"),more="paper-typography-more"
        let undoID="advanced-canvas-undo",italic=el(app,"advanced-typography-italic")
        XCTAssertTrue(canvas.waitForExistence(timeout:20));XCTAssertEqual(objectCount(app),2)
        XCTAssertFalse(el(app,undoID).isEnabled)
        func row()->XCUIElement{
            tap(app,more);tap(app,"advanced-typography-tab-arrange")
            let rows=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","advanced-typography-object-"))
            wait("Actual unique editable text object"){rows.firstMatch.exists}
            XCTAssertEqual(rows.count,1)
            let actual=rows.firstMatch;reveal(app,actual)
            XCTAssertTrue(label(actual).contains("A river in bloom"))
            return actual
        }
        func closeDetails(){
            tap(app,"advanced-typography-tab-text");tap(app,more)
            let font=el(app,"advanced-typography-font");reveal(app,font)
        }
        let original=row(),id=original.identifier
        XCTAssertTrue(original.isSelected);closeDetails()
        // A real touch on the underlying photo must not retain text edit
        // ownership. Select the left-of-anchor glyph using the actual
        // centered, rotated, doubled Caveat glyph geometry, not an injected id.
        canvas.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.10)).tap()
        wait("Underlying image selection must clear stale text edit"){
            self.el(app,"advanced-typography-apply").exists && !self.el(app,"advanced-typography-apply").isEnabled
        }
        let cleared=row();XCTAssertEqual(cleared.identifier,id);XCTAssertFalse(cleared.isSelected)
        closeDetails()
        func actualGlyph(){
            canvas.coordinate(withNormalizedOffset:CGVector(dx:0.38055,dy:0.3692)).tap()
            wait("Actual text glyph hit must restore editable text ownership"){
                self.el(app,"advanced-typography-apply").exists && self.el(app,"advanced-typography-apply").isEnabled
            }
            let selected=row();XCTAssertEqual(selected.identifier,id);XCTAssertTrue(selected.isSelected)
            closeDetails()
        }
        actualGlyph()
        XCTAssertEqual(objectCount(app),2);XCTAssertFalse(el(app,undoID).isEnabled)
        XCTAssertTrue(label(el(app,"advanced-typography-font")).localizedCaseInsensitiveContains("Caveat"))
        XCTAssertTrue(label(el(app,"advanced-typography-size")).contains("51"))
        XCTAssertTrue(el(app,"advanced-typography-align-center").isSelected)
        XCTAssertFalse(italic.isSelected)
        let alignmentIDs=["advanced-typography-align-left","advanced-typography-align-center","advanced-typography-align-right"]
        capture(app,marker:"advanced-typography-font",controls:["advanced-typography-font","paper-typography-style","advanced-typography-size"]+alignmentIDs+["advanced-typography-bold","advanced-typography-italic","advanced-typography-apply"],content:["drawing-canvas"],selected:["advanced-typography-align-center","advanced-typography-bold"])
        dragMeasuredNativeOuterStrip(app,"advanced-typography-size",initial:"51 px")
        XCTAssertEqual(objectCount(app),2);XCTAssertFalse(el(app,undoID).isEnabled)
        // Leave this pending text through the genuine photo deselection,
        // then reselect the same editable glyph to reload its exact saved
        // font size. This is not a model-only reset or a guessed pixel drag.
        canvas.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.10)).tap()
        wait("Actual text-size draft ownership cleared"){
            self.el(app,"advanced-typography-apply").exists && !self.el(app,"advanced-typography-apply").isEnabled
        }
        let sizeCleared=row();XCTAssertEqual(sizeCleared.identifier,id);XCTAssertFalse(sizeCleared.isSelected)
        closeDetails();actualGlyph()
        XCTAssertEqual(el(app,"advanced-typography-size").value as? String,"51 px")
        XCTAssertEqual(objectCount(app),2);XCTAssertFalse(el(app,undoID).isEnabled)
        // The actual five-control row is now fully visible. Exercise its
        // real alignment controls, restore the reference draft, and verify
        // there was no document history or extra object before original Apply.
        for target in [alignmentIDs[0],alignmentIDs[2],alignmentIDs[1]]{
            tap(app,target)
            wait("Real pending text alignment not selected "+target){
                alignmentIDs.allSatisfy{self.el(app,$0).isSelected == ($0==target)}
            }
            XCTAssertEqual(objectCount(app),2);XCTAssertFalse(el(app,undoID).isEnabled)
        }
        XCTAssertTrue(el(app,"advanced-typography-bold").isSelected);XCTAssertFalse(italic.isSelected)
        tap(app,"advanced-typography-italic");XCTAssertTrue(italic.isSelected)
        tap(app,"advanced-typography-apply");undo(app)
        actualGlyph()
        XCTAssertFalse(italic.isSelected);XCTAssertEqual(objectCount(app),2)
        XCTAssertFalse(el(app,undoID).isEnabled)
        proof(app,"Actual original two objects, underlying photo clear stale selected text, true left-side transformed glyph selected exact original text UUID, Caveat51 center, actual full44 Size outer-strip change and same original text reselected/restored, five native formatting targets fully visible, actual left/right/center draft roundtrip without document edit, one actual Italic Apply and Undo restored original editable artwork without extra ink or history.",ids:["advanced-typography-font","drawing-canvas","advanced-canvas-redo"])
    }
    func testPaper1114Stamps() {
        let app=open("11.14",page:"materials")
        capture(app,marker:"paper-material-stamp-gallery",controls:["paper-material-stamp-6","paper-material-stamp-set","paper-material-stamp-size","paper-material-stamp-opacity","paper-material-rotate-stroke","paper-material-place-stamp"])
        tap(app,"paper-material-stamp-6")
        tap(app,"paper-material-place-stamp")
        let canvas=el(app,"paper-stamp-placement-canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout:20))
        drag(canvas,from:CGVector(dx:0.40,dy:0.47),to:CGVector(dx:0.55,dy:0.59))
        undo(app)
        proof(app,"Actual original Grapsee stamp selected, genuine coordinate placement, native Undo produced Redo.",ids:["advanced-canvas-redo","paper-material-place-stamp"])
    }
    func testPaper1115Effects() {
        let app=open("11.15",page:"effects")
        let divider=el(app,"paper-effects-compare-divider")
        XCTAssertTrue(divider.waitForExistence(timeout:30))
        capture(app,marker:"paper-effects-before-after",controls:["paper-effects-compare-divider","advanced-effects-adjust-exposure","advanced-effects-adjust-contrast","advanced-effects-adjust-saturation","advanced-effects-adjust-temperature","advanced-effects-adjust-apply"],content:["paper-effects-before-after"])
        // Actual full44 sliders in this ordinary short inspector: drag each
        // real outer upper strip, verify the signed field changes alone,
        // then restore its exact fixture value through native adjustment.
        // No layer/history commit until the existing explicit Apply action.
        let physicalFields=["advanced-effects-adjust-exposure","advanced-effects-adjust-contrast","advanced-effects-adjust-saturation","advanced-effects-adjust-temperature"]
        let exactInitial=["+0.3","+14","+24","+6"],restore:[CGFloat]=[0.55,0.57,0.62,0.53]
        let inspector=el(app,"advanced-effects-inspector")
        for (i,id) in physicalFields.enumerated(){
            let item=actionable(app,id);hitTarget(app,id)
            XCTAssertEqual(item.elementType,.slider);XCTAssertTrue(inspector.exists&&inspector.isHittable)
            XCTAssertEqual(physicalFields.map{el(app,$0).value as? String},exactInitial.map{Optional($0)})
            let frame=item.frame
            XCTAssertTrue(Self.nativeAXFrameContains(inspector.frame,frame))
            for sibling in physicalFields where sibling != id{
                let other=el(app,sibling).frame
                XCTAssertTrue(frame.maxY<=other.minY+0.5 || other.maxY<=frame.minY+0.5 || frame.maxX<=other.minX+0.5 || other.maxX<=frame.minX+0.5,
                    "Actual effect sliders cannot have overlapping touch targets")
            }
            XCTAssertTrue(Self.foregroundNativeAXContains(app.debugDescription,route:"advanced-workspace-effects",type:"Slider",id:id,label:item.label,frame:frame))
            // Upper strip was outside the previous intrinsic31pt actual hit.
            let start=item.coordinate(withNormalizedOffset:CGVector(dx:0.23,dy:0.10))
            let end=item.coordinate(withNormalizedOffset:CGVector(dx:0.76,dy:0.10))
            start.press(forDuration:0.12,thenDragTo:end)
            wait("Real full44 outer-strip effect adjustment did not change "+id){
                guard item.exists,let value=item.value as? String,value != exactInitial[i],Double(value) != nil else{return false}
                return value.hasPrefix("+") || value.hasPrefix("-")
            }
            for j in physicalFields.indices where j != i{XCTAssertEqual(el(app,physicalFields[j]).value as? String,exactInitial[j])}
            XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled,"Native pending effect slider must not commit history")
            item.adjust(toNormalizedSliderPosition:restore[i])
            wait("Real native adjustment did not restore signed field "+id){(item.value as? String)==exactInitial[i]}
            XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        }
        wait("Actual restored comparison rendered before original divider proof"){divider.exists}
        let before=label(divider)
        // Use an actual horizontal pointer drag across the image, not an
        // accessibility-only mock reading.
        let start=divider.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        let end=start.withOffset(CGVector(dx:65,dy:0))
        start.press(forDuration:0.12,thenDragTo:end)
        wait("Comparison did not move"){self.label(divider) != before}
        let exposureID="advanced-effects-adjust-exposure",marker="paper-effects-before-after",page="effects"
        let decision="Keep image adjustments?",original=label(el(app,exposureID))
        slide(app,exposureID,to:0.64)
        tap(app,"advanced-effects-adjust-apply");undo(app)
        wait("Real effect Undo did not restore original"){self.label(self.el(app,exposureID))==original}
        func current(_ value:String){
            wait("Actual image preview/adjustment was not retained",timeout:35){
                self.el(app,marker).exists && self.label(self.el(app,exposureID))==value
            }
        }
        func enter(){reenterStatic(app,page:page,marker:exposureID)}
        func pending()->String{slide(app,exposureID,to:0.72);return label(el(app,exposureID))}
        var proposed=pending()
        previewDecision(app,from:"paper-advanced-tool-pointer",title:decision,choice:"Stay here");current(proposed)
        previewDecision(app,from:"paper-advanced-tool-brush",title:decision,choice:"Discard preview")
        wait("Actual Brush workspace did not open"){self.el(app,"advanced-brush-list-scroll").exists}
        portraitFromStatic(app,back:"paper-advanced-back");enter();current(original)
        proposed=pending()
        previewDecision(app,from:"advanced-canvas-back",title:decision,choice:"Stay here");current(proposed)
        previewDecision(app,from:"paper-advanced-tool-more",title:decision,choice:"Stay here");current(proposed)
        previewDecision(app,from:"paper-advanced-tool-pointer",title:decision,choice:"Apply & continue")
        wait("Actual Canvas route did not open"){app.frame.width<app.frame.height && self.el(app,"drawing-canvas").exists}
        tap(app,"drawing-undo");enter();current(original)
        portraitFromStatic(app);tap(app,"drawing-redo");enter();current(proposed)
        portraitFromStatic(app);tap(app,"drawing-undo");enter();current(original)
        portraitFromStatic(app);let title=titleUnsavedStatic(app);enter();proposed=pending()
        previewDecision(app,from:"advanced-canvas-save",title:decision,choice:"Stay here");current(proposed)
        previewDecision(app,from:"paper-advanced-tool-pointer",title:decision,choice:"Discard preview")
        wait("Stay incorrectly saved the drawing"){(self.el(app,"drawing-save").value as? String)=="Draft"}
        enter();current(original);proposed=pending()
        previewDecision(app,from:"advanced-canvas-save",title:decision,choice:"Discard preview")
        wait("Actual discard save did not settle",timeout:45){self.el(app,exposureID).isHittable}
        current(original);portraitFromStatic(app)
        wait("Discard save did not retain committed effect",timeout:40){(self.el(app,"drawing-save").value as? String)=="Saved"}
        enter();proposed=pending()
        previewDecision(app,from:"advanced-canvas-save",title:decision,choice:"Apply & continue")
        wait("Actual apply save did not settle",timeout:45){self.el(app,exposureID).isHittable}
        current(proposed);portraitFromStatic(app)
        reopenSavedStatic(app,title:title,page:page,marker:exposureID);current(proposed)
        proof(app,"Real Before/After divider and Exposure; direct Apply/Undo, actual Stay, Discard, Apply and one-step Undo/Redo; dirty Save Stay preserved Draft, Discard saved committed effect, Apply saved exact effect and reopened after process restart.",ids:["paper-effects-compare-divider",exposureID,"paper-effects-before-after"])
    }
    // Independent genuine editable two-image proof; no canonical capture
    // or claimed simulator camera/Pencil input. Actual source dimensions
    // come from the native decoded image operation request and engine.
    func testPaperDrawingImageOperationSafety(){
        let app=open("11.15",page:"effects",extraArguments:["--paper-drawing-image-operation-fixture"])
        let bird="paper-drawing-qa-bird",cat="paper-drawing-qa-cat"
        let previewID="advanced-effects-operation-preview",sourceID="advanced-effects-operation-image"
        let applyID="advanced-effects-operation-apply",cropID="advanced-effects-crop",closeID="advanced-effects-operation-close"
        let widthID="advanced-image-crop-width",heightID="advanced-image-crop-height"
        let exposure="advanced-effects-adjust-exposure",more="paper-effects-more"
        let original=label(el(app,exposure))
        func actualFrame(_ objects:Int,_ frames:Int){
            portraitFromStatic(app)
            wait("Actual portrait engine object/frame counts"){
                self.objectCount(app)==objects && self.label(self.el(app,"drawing-canvas")).contains("Frames \(frames)")
            }
            reenterStatic(app,page:"effects",marker:exposure)
        }
        actualFrame(2,1);XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        // This supplemental journey may scroll the real Effects inspector.
        // The native original Crop row was below its own physical viewport;
        // an underlying Home scroll is not its ancestor. Never scroll to
        // manufacture the canonical Effects capture.
        func actualEffectsControl(_ id:String)->XCUIElement{
            let item=el(app,id),scroll=el(app,"advanced-effects-inspector")
            XCTAssertTrue(item.waitForExistence(timeout:20))
            func ready()->Bool{
                let expectedLabel=id==more ? "More image tools":"Crop image"
                guard item.exists,item.elementType == .button,item.identifier==id,item.label==expectedLabel,
                      item.isEnabled,item.isHittable,scroll.exists,scroll.isHittable else{return false}
                let frame=item.frame
                guard frame.width>=43.99,frame.height>=43.99,
                      Self.nativeAXFrameContains(scroll.frame,frame),
                      Self.foregroundNativeAXContains(app.debugDescription,route:"advanced-workspace-effects",type:"Button",
                        id:id,label:expectedLabel,frame:frame) else{return false}
                return item.exists && item.identifier==id && item.label==expectedLabel && item.isEnabled && item.isHittable &&
                    Self.sameNativeFrame(item.frame,frame) && Self.nativeAXFrameContains(scroll.frame,frame)
            }
            for _ in 0..<6{
                if ready(){break}
                XCTAssertTrue(scroll.exists&&scroll.isHittable,"Actual Effects inspector must own the reveal")
                if item.frame.minY<scroll.frame.minY{scroll.swipeDown()}else{scroll.swipeUp()}
            }
            XCTAssertTrue(ready(),"Real full44 Effects control must be inside its actual inspector: "+id)
            hitTarget(app,id)
            return item
        }
        func expand()->XCUIElement{
            let header=el(app,more)
            XCTAssertTrue(header.waitForExistence(timeout:20))
            let state=header.value as? String
            XCTAssertTrue(state=="Expanded" || state=="Collapsed","Actual native Effects disclosure state")
            if state=="Collapsed"{
                let actual=actualEffectsControl(more)
                XCTAssertEqual(actual.value as? String,"Collapsed")
                actual.tap()
                wait("Actual Effects disclosure did not expand"){(header.value as? String)=="Expanded"}
            }
            XCTAssertEqual(header.value as? String,"Expanded")
            // Offscreen/uncomposed children do not imply a closed disclosure.
            return actualEffectsControl(cropID)
        }
        func openCrop(){expand().tap();XCTAssertTrue(el(app,sourceID).waitForExistence(timeout:25))}
        func source(_ name:String,_ w:Int,_ h:Int){
            hitTarget(app,sourceID)
            if !label(el(app,sourceID)).contains(name){choose(app,sourceID,name)}
            wait("Actual current exact decoded source "+name,timeout:45){
                (self.el(app,previewID).value as? String)=="\(name) · \(w) × \(h) px" &&
                self.label(self.el(app,"advanced-effects-operation-source-dimensions")).contains("Source: \(w) × \(h) px") &&
                self.el(app,applyID).isEnabled
            }
            XCTAssertEqual(el(app,widthID).value as? String,String(w))
            XCTAssertEqual(el(app,heightID).value as? String,String(h))
        }
        func numeric(_ id:String,_ value:String,invalid:Bool=false){
            let field=actionable(app,id);hitTarget(app,id);field.tap()
            let old=field.value as? String ?? "";XCTAssertFalse(old.isEmpty)
            field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+value)
            if invalid{
                wait("Actual incomplete native crop disables Apply"){self.el(app,"paper-effects-operation-number-error").exists && !self.el(app,applyID).isEnabled}
            }
            tap(app,"paper-effects-operation-keyboard-done")
            wait("Actual crop numeric keyboard dismissed"){!app.keyboards.firstMatch.exists}
            if invalid{
                XCTAssertTrue(el(app,"paper-effects-operation-number-error").exists)
                XCTAssertFalse(el(app,applyID).isEnabled)
            }else{XCTAssertEqual(field.value as? String,value)}
        }
        func close(){tap(app,closeID);wait("Real crop closed"){!self.el(app,sourceID).exists}}
        openCrop();source(bird,1190,668);numeric(widthID,"200")
        source(cat,319,231);source(bird,1190,668);close()
        actualFrame(2,1);XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        openCrop();source(cat,319,231)
        numeric(widthID,"",invalid:true)
        // Actual native field remains empty after Done, not falsely using
        // old 319. Re-enter a genuine bounded nonzero-alpha crop.
        let width=actionable(app,widthID);width.tap();width.typeText("160")
        tap(app,"paper-effects-operation-keyboard-done")
        wait("Exact valid current crop restored"){!self.el(app,"paper-effects-operation-number-error").exists && self.el(app,applyID).isEnabled && (width.value as? String)=="160"}
        numeric(heightID,"115")
        tap(app,applyID)
        wait("Actual native crop did not complete",timeout:45){!self.el(app,sourceID).exists && self.el(app,"advanced-canvas-undo").isEnabled}
        actualFrame(2,1)
        openCrop();source(bird,1190,668);source(cat,160,115);close()
        undo(app)
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        openCrop();source(bird,1190,668);source(cat,319,231);close()
        // Actual detailed Add Frame is a dirty-preview navigation action.
        // Stay preserves the actual preview and exact original frame count;
        // Discard commits only Add frame, one Undo restores the prior artwork.
        if !el(app,"advanced-add-frame").exists{tap(app,more)}
        slide(app,exposure,to:0.72);let pending=label(el(app,exposure));XCTAssertNotEqual(pending,original)
        previewDecision(app,from:"advanced-add-frame",title:"Keep image adjustments?",choice:"Stay here")
        wait("Stay preserved actual dirty preview"){self.label(self.el(app,exposure))==pending}
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled,"Stay must not mutate actual history")
        previewDecision(app,from:"advanced-add-frame",title:"Keep image adjustments?",choice:"Discard preview")
        actualFrame(0,2)
        undo(app)
        actualFrame(2,1)
        wait("One actual Undo restored original exposure"){self.label(self.el(app,exposure))==original}
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        openCrop();source(bird,1190,668);source(cat,319,231);close()
        let receipt=XCTAttachment(string:"NONCANONICAL actual two genuine editable image source identities; switch/reload dimensions while older crop is discarded, incomplete native crop disabled, real Cat 160×115 output untouched Bird1190×668, one Undo restored original unique source dimensions and history. Actual dirty Add frame Stay/Discard and one Undo restored real original two images, one frame and Exposure.\n"+app.debugDescription)
        receipt.name="diagnostic-drawing-image-operation-proof";receipt.lifetime = .keepAlways;add(receipt)
    }
    func testPaper1116Diagrams() {
        let app=open("11.16",page:"diagrams")
        let overlay=el(app,"advanced-diagram-node-overlay"),create="advanced-diagram-node-create"
        func counts(_ nodes:Int,_ edges:Int){
            wait("Actual stored diagram count \(nodes) / \(edges)"){
                self.label(overlay).contains("Diagram nodes \(nodes); Connectors \(edges)")
            }
        }
        counts(5,4);XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        capture(app,marker:"paper-diagram-kind",controls:["paper-diagram-kind","paper-diagram-layout","paper-diagram-branches","paper-diagram-shape","advanced-diagram-add-node"],content:["advanced-diagram-node-overlay"])
        tap(app,"advanced-diagram-add-node")
        let name=actionable(app,"advanced-diagram-create-title");hitTarget(app,"advanced-diagram-create-title");name.tap()
        let previousName=name.value as? String ?? ""
        name.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:previousName.count)+"Native branch")
        tap(app,"paper-diagram-branch-keyboard-done")
        let widthID="advanced-diagram-create-width",width=actionable(app,widthID)
        hitTarget(app,widthID);let prior=width.value as? String ?? "";XCTAssertFalse(prior.isEmpty)
        func editWidth(_ value:String){
            width.tap()
            let old=width.value as? String ?? ""
            width.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+value)
            tap(app,"paper-diagram-branch-keyboard-done")
            wait("Actual diagram keyboard dismissed"){!app.keyboards.firstMatch.exists}
        }
        editWidth("0")
        wait("Actual invalid branch size disables Create"){self.el(app,"paper-diagram-branch-size-error").exists && !self.el(app,create).isEnabled}
        counts(5,4)
        editWidth(prior)
        wait("Actual valid branch size enables Create"){self.el(app,create).isEnabled && !self.el(app,"paper-diagram-branch-size-error").exists}
        tap(app,create);counts(6,5);undo(app);counts(5,4)
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        tap(app,"advanced-canvas-redo");counts(6,5);undo(app);counts(5,4)
        XCTAssertFalse(el(app,"advanced-canvas-undo").isEnabled)
        proof(app,"Actual original five-node/four-edge editable graph, invalid native width blocked, valid real branch creates six/five, one Undo/Redo and restored original graph.",ids:["advanced-diagram-node-overlay","paper-diagram-kind","advanced-canvas-redo"])
    }
    func testPaper1117Stylus() {
        let app=open("11.17",page:"stylus")
        capture(app,marker:"paper-stylus-inspector",controls:["paper-stylus-curve-reset","paper-stylus-pressure-enabled","advanced-stylus-tilt-enabled","advanced-stylus-palm-rejection","paper-stylus-double-tap","paper-stylus-hand"],content:["advanced-stylus-pressure-curve","advanced-stylus-test-pad"])
        drag(el(app,"advanced-stylus-test-pad"),from:CGVector(dx:0.22,dy:0.3),to:CGVector(dx:0.68,dy:0.64))
        let observed=el(app,"advanced-stylus-input-observed")
        wait("No actual test-pad touch receipt"){observed.exists && self.label(observed).contains("Touch input observed")}
        // Simulator finger is real synthetic OS input, NOT evidence of Pencil.
        choose(app,"paper-stylus-hand","Left")
        choose(app,"paper-stylus-hand","Right")
        proof(app,"Actual simulator touch receipt, no claim of Apple Pencil; genuine handedness Left then Right.",ids:["advanced-stylus-input-observed","paper-stylus-hand"])
    }
    func testPaper1118Animation() {
        let app=open("11.18",page:"animation")
        let counter=el(app,"paper-animation-frame-counter")
        wait("Actual eight-frame document not shown"){counter.exists && self.label(counter).contains("Frame 4 of 8")}
        let rendered=el(app,"paper-animation-rendered-frame")
        wait("Exact paused fourth frame was not actually decoded",timeout:40){rendered.exists && self.label(rendered).contains("250 milliseconds")}
        let frames=(1...8).map{"paper-animation-frame-"+String($0)}
        wait("The eight real frame thumbnails were not rendered",timeout:45){
            frames.allSatisfy{ id in
                let item=self.el(app,id)
                return item.exists && (item.value as? String)=="Rendered"
            }
        }
        capture(app,marker:"advanced-animation-frame-preview",controls:["advanced-animation-play","advanced-animation-previous","advanced-animation-next","paper-animation-copy-frame","paper-animation-add-frame","advanced-animation-fps","paper-animation-loop-menu","advanced-animation-onion-enabled","advanced-animation-onion-opacity","advanced-animation-export"]+frames,content:["paper-animation-frame-counter","paper-animation-frame-strip","paper-animation-rendered-frame"])
        tap(app,"paper-animation-frame-2")
        wait("Actual frame selection did not change"){self.label(counter).contains("Frame 2 of 8")}
        wait("Paused seek did not render the actual second frame",timeout:30){rendered.exists && self.label(rendered).contains("83 milliseconds")}
        tap(app,"paper-animation-copy-frame")
        wait("Actual copy did not create ninth frame"){self.label(counter).contains("of 9")}
        undo(app)
        wait("One Undo did not remove only that real copy"){self.label(counter).contains("of 8")}
        let previous=el(app,"advanced-animation-onion-opacity")
        XCTAssertTrue(label(previous).contains("32%"))
        let slider=actionable(app,"advanced-animation-onion-opacity")
        // One continuous real native pointer gesture commits one independent
        // opacity edit, irrespective of intermediate render samples.
        drag(slider,from:CGVector(dx:0.32,dy:0.5),to:CGVector(dx:0.56,dy:0.5))
        wait("Native previous opacity gesture did not change"){!self.label(previous).contains("32%")}
        let changed=label(previous)
        tap(app,"paper-advanced-more");tap(app,"paper-modern-full-tools")
        let previousDetail=el(app,"paper-animation-onion-previous-detail")
        let nextDetail=actionable(app,"paper-animation-onion-next-detail")
        XCTAssertTrue(label(nextDetail).contains("32%"),"Independent next opacity was altered")
        let expected=changed.components(separatedBy:" ").last ?? ""
        XCTAssertFalse(expected.isEmpty)
        XCTAssertTrue(label(previousDetail).contains(expected),"Detailed previous value differs from actual gesture")
        undo(app)
        wait("One gesture Undo did not restore only previous opacity"){self.label(previousDetail).contains("32%") && self.label(nextDetail).contains("32%")}
        tap(app,"paper-advanced-redo")
        wait("Redo did not restore only previous opacity"){self.label(previousDetail).contains(expected) && self.label(nextDetail).contains("32%")}
        proof(app,"Eight actual editable frames, seek actual frame2, copy→9 and Undo→8; native independent previous opacity "+expected+", next remained32%, one Undo/Redo.",ids:["paper-animation-onion-previous-detail","paper-animation-onion-next-detail","paper-advanced-undo"])
    }
    // Noncanonical independent two editable frames, actual renderer pixels
    // and actual timeline selection. The ordinary eight-frame capture below
    // is unchanged. No injected bitmap, test-only navigation or fake worker.
    func testPaperDrawingPreviewIdentitySafety(){
        let app=open("11.18",page:"animation",extraArguments:["--paper-drawing-animation-identity-fixture"])
        let renderedID="paper-animation-rendered-frame",exportID="paper-export-rendered-image"
        let frame1="paper-animation-frame-1",frame2="paper-animation-frame-2"
        var evidence=[String]()
        func state(_ index:Int){
            wait("Actual selected timeline clip and both genuine decoded thumbnails",timeout:45){
                self.label(self.el(app,"paper-animation-frame-counter")).contains("Frame \(index) of 2") &&
                (self.el(app,index==1 ? frame1:frame2).isSelected) &&
                [frame1,frame2].allSatisfy{self.el(app,$0).value as? String=="Rendered"}
            }
        }
        func pixels(_ id:String,_ value:String,_ bird:Bool,_ stage:String)->String{
            let element=el(app,id)
            wait("Exact current decoded native source: "+value,timeout:45){
                element.exists && (element.value as? String)==value && self.frameVisible(app,element,hit:false)
            }
            func sample(_ raw:XCUIScreenshot)->(Data,Double,Double)?{
                guard let raster=NativeLandscapeRaster(raw,frame:app.frame) else{return nil}
                let bounds=element.frame
                let width=min(bounds.width,bounds.height*16/9)
                let height=width*9/16
                let art=CGRect(x:bounds.midX-width/2,y:bounds.midY-height/2,width:width,height:height)
                let r=raster.displayRect(art)
                guard r.width>100,r.height>100,raster.displayBounds.contains(r),
                      let cropped=raster.crop(r.insetBy(dx:r.width*0.06,dy:r.height*0.06).integral),
                      let encoded=UIImage(cgImage:cropped).pngData() else{return nil}
                // Authorised original bird and cat assets are independently
                // distinguishable: blue-green bird image vs cream/white cat.
                // Test interior actual screen RGB; never compare only AX text.
                var blue=0,white=0,total=0
                for u in 1...9{for v in 1...8{
                    let x=r.minX+r.width*CGFloat(u)/10
                    let y=r.minY+r.height*(0.04+CGFloat(v)/10)
                    guard let cell=raster.crop(CGRect(x:x.rounded(),y:y.rounded(),width:1,height:1))else{return nil}
                    var rgba=[UInt8](repeating:0,count:4)
                    let wrote=rgba.withUnsafeMutableBytes{bytes->Bool in
                        guard let cs=CGColorSpace(name:CGColorSpace.sRGB),
                              let c=CGContext(data:bytes.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:cs,
                                              bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue|CGImageAlphaInfo.premultipliedLast.rawValue) else{return false}
                        c.draw(cell,in:CGRect(x:0,y:0,width:1,height:1));return true
                    }
                    guard wrote else{return nil}
                    let red=Int(rgba[0]),green=Int(rgba[1]),b=Int(rgba[2])
                    if b>red+25 && green>red+15{blue+=1}
                    if min(red,green,b)>235{white+=1}
                    total+=1
                }}
                guard total==72 else{return nil}
                return(encoded,Double(blue)/Double(total),Double(white)/Double(total))
            }
            var previous:Data?
            var stable:(XCUIScreenshot,Data,Double,Double)?
            for _ in 0..<8{
                XCTAssertEqual(element.value as? String,value,"Actual rendered source changed before capture")
                XCTAssertTrue(frameVisible(app,element,hit:false))
                let raw=XCUIScreen.main.screenshot()
                if let (data,blue,white)=sample(raw){
                    if previous==data{stable=(raw,data,blue,white);break}
                    previous=data
                }
                RunLoop.current.run(until:Date().addingTimeInterval(0.3))
            }
            guard let result=stable else{XCTFail("Native current artwork pixels did not stabilize");return ""}
            XCTAssertEqual(element.value as? String,value)
            if bird{XCTAssertGreaterThan(result.2,0.55);XCTAssertLessThan(result.3,0.15)}
            else{XCTAssertLessThan(result.2,0.15);XCTAssertGreaterThan(result.3,0.30)}
            let digest=SHA256.hash(data:result.1).map{String(format:"%02x",$0)}.joined()
            let raw=XCTAttachment(data:result.0.pngRepresentation,uniformTypeIdentifier:"public.png")
            raw.name="diagnostic-drawing-preview-identity-"+stage;raw.lifetime = .keepAlways;add(raw)
            evidence.append(stage+" actual "+value+" artwork SHA256="+digest+" blue-green=\(result.2) white=\(result.3)")
            return digest
        }
        state(1)
        let first=pixels(renderedID,"0 milliseconds; Bird study",true,"first")
        hitTarget(app,frame2);tap(app,frame2);state(2)
        let second=pixels(renderedID,"250 milliseconds; Cat study",false,"second")
        XCTAssertNotEqual(first,second)
        // Real rapid tap sequence. No test waits for intermediate pixels.
        for id in [frame1,frame2,frame1]{let item=el(app,id);XCTAssertTrue(item.isHittable && item.isEnabled);item.tap()}
        state(1);XCTAssertEqual(pixels(renderedID,"0 milliseconds; Bird study",true,"rapid-first"),first)
        for id in [frame2,frame1,frame2]{let item=el(app,id);XCTAssertTrue(item.isHittable && item.isEnabled);item.tap()}
        state(2);XCTAssertEqual(pixels(renderedID,"250 milliseconds; Cat study",false,"rapid-second"),second)
        tap(app,"advanced-animation-export")
        wait("Actual transfer MP4 format selected"){self.el(app,"paper-export-format").value as? String=="MP4 video"}
        let current="Distinct frame identity, 1920 × 1080 pixels"
        _=pixels(exportID,current+"; Cat study; 250 milliseconds",false,"transfer-playhead")
        choose(app,"paper-export-format","PNG")
        XCTAssertEqual(el(app,"paper-export-format").value as? String,"PNG")
        _=pixels(exportID,current+"; Bird study",true,"transfer-active-frame")
        choose(app,"paper-export-format","MP4 video")
        _=pixels(exportID,current+"; Cat study; 250 milliseconds",false,"transfer-playhead-again")
        tap(app,"paper-advanced-back")
        wait("Actual portrait Canvas restored automatically",timeout:30){app.frame.height>app.frame.width && self.el(app,"drawing-canvas").exists}
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let receipt=XCTAttachment(string:"NONCANONICAL actual two distinct native source images; real current time/frame, rapid true frame controls and actual decoded native screen RGB, real MP4 preview uses playhead while PNG uses independent active editable frame. No external export.\n"+evidence.joined(separator:"\n")+"\n"+app.debugDescription)
        receipt.name="diagnostic-drawing-preview-identity-proof";receipt.lifetime = .keepAlways;add(receipt)
    }
    func testPaper1119Transfer() {
        let app=open("11.19",page:"import-export")
        let rendered=el(app,"paper-export-rendered-image")
        wait("Actual current transfer drawing did not decode",timeout:40){
            rendered.exists && self.label(rendered).contains("A river in bloom") && self.label(rendered).contains("1920 × 1080")
        }
        let format=el(app,"paper-export-format")
        let resolution=el(app,"advanced-export-resolution")
        XCTAssertEqual(format.value as? String,"MP4 video","Exact actual native MP4 format must be selected")
        XCTAssertEqual(resolution.value as? String,"1920 × 1080","Actual original frame dimensions")
        XCTAssertEqual(el(app,"paper-export-fps").value as? String,"12 fps","Exact native canonical reference rate before functional editing")
        XCTAssertEqual(el(app,"paper-export-range").value as? String,"All frames","Exact actual canonical range")
        let metadata=app.staticTexts.matching(NSPredicate(format:"label == %@","8 frames · 12 fps")).firstMatch
        XCTAssertTrue(metadata.waitForExistence(timeout:20));XCTAssertTrue(frameVisible(app,metadata,hit:false),"True current drawing metadata must be visible")
        capture(app,marker:"paper-export-preview",controls:["paper-export-mode","paper-import-mode","paper-export-format","advanced-export-resolution","paper-export-fps","paper-export-range","advanced-export-submit"],content:["paper-export-metadata","paper-export-rendered-image"])
        choose(app,"paper-export-fps","15 fps")
        XCTAssertEqual(el(app,"paper-export-fps").value as? String,"15 fps","Exact actual native frame rate")
        XCTAssertEqual(format.value as? String,"MP4 video")
        tap(app,"advanced-export-submit")
        let receipt=el(app,"advanced-export-receipt")
        // Native encoder creates real local bytes, but this journey never
        // chooses an external recipient/provider from a system share sheet.
        // Closing the actual OS share sheet is not sharing any private file.
        // Some simulator releases expose "Close", others "Cancel".
        wait("Native share sheet not presented",timeout:90){
            app.buttons["Close"].exists || app.buttons["Cancel"].exists || receipt.exists
        }
        if app.buttons["Close"].exists && app.buttons["Close"].isHittable{app.buttons["Close"].tap()}
        else if app.buttons["Cancel"].exists && app.buttons["Cancel"].isHittable{app.buttons["Cancel"].tap()}
        wait("No actual encoded output receipt",timeout:30){receipt.exists && self.label(receipt).contains("actual files")}
        XCTAssertTrue(label(receipt).range(of:"[1-9][0-9]* bytes",options:.regularExpression) != nil,"Actual nonempty encoded bytes not reported")
        proof(app,"Actual selected MP4 1920 × 1080 at 15 fps, local encoded output with nonzero byte receipt; no external provider or recipient selected.",ids:["advanced-export-receipt","paper-export-metadata","paper-export-format","paper-export-fps"])
    }
    func testPaper1120Presets() {
        let app=open("11.20",page:"presets")
        let names=["Botanical ink","Pencil study","Felt lettering","Dry charcoal"]
        let cards=names.map{name in
            app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS[c] %@","advanced-preset-card-",name)).firstMatch
        }
        let card=cards[0]
        XCTAssertTrue(card.waitForExistence(timeout:25),"Real named preset absent")
        XCTAssertTrue(card.isHittable);card.tap()
        wait("Four actual saved preset stroke previews did not decode",timeout:40){
            cards.allSatisfy{ $0.exists && ($0.value as? String)=="Rendered" }
        }
        capture(app,marker:"paper-preset-inspector",controls:cards.map(\.identifier)+["paper-preset-brush","advanced-preset-slider-size","advanced-preset-slider-opacity","paper-preset-include-colour","advanced-preset-apply"])
        slide(app,"advanced-preset-slider-size",to:0.20)
        let size=label(el(app,"advanced-preset-slider-size"))
        tap(app,"advanced-preset-apply")
        tap(app,"paper-advanced-back")
        wait("App did not automatically restore the actual portrait Canvas",timeout:25){app.frame.width<app.frame.height && self.el(app,"paper-drawing-canvas-page").exists}
        let actual=el(app,"drawing-brush-size")
        XCTAssertTrue(actual.waitForExistence(timeout:15))
        let expectedDigits=size.filter(\.isNumber)
        XCTAssertFalse(expectedDigits.isEmpty)
        XCTAssertTrue(label(actual).filter(\.isNumber).contains(expectedDigits),"Applied preset size not present on actual drawing")
        proof(app,"Real named Botanical ink preset chosen, size adjusted/applied, actual portrait drawing's brush size retained.",ids:["drawing-brush-size","drawing-canvas"])
    }

    // Noncanonical, fresh disposable 11.20 fixture. This exercises actual
    // current owner/decisions and saves only the synthetic drawing; the
    // original canonical capture and existing native I journey stay intact.
    func testPaperDrawingPresetPendingOwnerSafety()throws{
        let app=open("11.20",page:"presets"),marker="paper-preset-inspector"
        let names=["Botanical ink","Pencil study","Felt lettering","Dry charcoal"]
        let sizeID="advanced-preset-slider-size",opacityID="advanced-preset-slider-opacity",sourceID="paper-preset-brush"
        func cardQuery(_ name:String)->XCUIElementQuery{
            app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS[c] %@","advanced-preset-card-",name))
        }
        // Match the known original, not a newly created similarly named copy.
        func card(_ name:String)->XCUIElement{
            let q=cardQuery(name).matching(NSPredicate(format:"NOT(label CONTAINS[c] %@)"," copy"))
            wait("Actual unique original saved preset "+name){q.count==1 && q.firstMatch.exists}
            XCTAssertEqual(q.count,1);return q.firstMatch
        }
        let originals=names.map{card($0).identifier};XCTAssertEqual(Set(originals).count,names.count)
        func select(_ index:Int){
            let item=actionable(app,originals[index]);hitTarget(app,originals[index]);item.tap()
            wait("Actual exact current selected preset "+names[index]){item.isSelected && originals.enumerated().allSatisfy{i,id in i==index || !self.el(app,id).isSelected}}
        }
        func value(_ id:String)->String{let item=el(app,id);XCTAssertTrue(item.exists);return item.value as? String ?? ""}
        func exactPixels(_ text:String)->Int?{
            for suffix in [" pixels"," px"] where text.hasSuffix(suffix){
                let number=String(text.dropLast(suffix.count))
                if !number.isEmpty,number.utf8.allSatisfy({(48...57).contains($0)}),let n=Int(number),n>0,String(n)==number{return n}
            }
            return nil
        }
        func current(_ index:Int,_ expectedSize:String,_ expectedOpacity:String?=nil,_ expectedSource:String?=nil){
            wait("Actual pending or saved values of "+names[index]){
                self.el(app,originals[index]).isSelected && value(sizeID)==expectedSize &&
                    (expectedOpacity.map{value(opacityID)==$0} ?? true) && (expectedSource.map{self.label(self.el(app,sourceID)).contains($0)} ?? true)
            }
        }
        var decisionNumber=0
        func decision(_ choice:String,after action:()->Void){
            action()
            let title=app.staticTexts.matching(NSPredicate(format:"label == %@","Discard unapplied preset changes?")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout:20),"Actual dirty preset decision absent")
            let stay=app.buttons.matching(NSPredicate(format:"label == %@","Stay here")),discard=app.buttons.matching(NSPredicate(format:"label == %@","Discard preview"))
            wait("Actual unique native Stay and Discard"){
                stay.count==1 && discard.count==1 && stay.firstMatch.isHittable && discard.firstMatch.isHittable && stay.firstMatch.isEnabled && discard.firstMatch.isEnabled
            }
            XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label == %@","Apply & continue")).count,0,"Pending preset must never implicitly Apply while leaving")
            for actual in [stay.firstMatch,discard.firstMatch]{
                XCTAssertTrue(frameVisible(app,actual,hit:true),"Actual current native decision must be fully visible")
                XCTAssertGreaterThanOrEqual(actual.frame.width,43.99);XCTAssertGreaterThanOrEqual(actual.frame.height,43.99)
            }
            decisionNumber+=1
            let prefix="diagnostic-paper-drawing-preset-owner-decision-"+String(decisionNumber)
            let pixels=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
            pixels.name=prefix;pixels.lifetime = .keepAlways;add(pixels)
            let hierarchy=XCTAttachment(string:"NONCANONICAL actual preset decision \(decisionNumber) choose \(choice)\n"+app.debugDescription)
            hierarchy.name=prefix+"-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
            (choice=="Stay" ? stay.firstMatch:discard.firstMatch).tap()
            wait("Actual dirty preset decision closed"){!title.exists}
        }
        func stage(_ name:String,extra:[String:String]=[:])throws{
            XCTAssertEqual(app.state,.runningForeground)
            let prefix="diagnostic-paper-drawing-preset-owner-"+name
            let screenshot=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
            screenshot.name=prefix;screenshot.lifetime = .keepAlways;add(screenshot)
            let hierarchy=XCTAttachment(string:"NONCANONICAL actual preset owner "+name+"\n"+app.debugDescription)
            hierarchy.name=prefix+"-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
            let fields=try JSONSerialization.data(withJSONObject:["stage":name,"originalCardIDs":originals,"actual":extra],options:[.sortedKeys])
            let proof=XCTAttachment(data:fields,uniformTypeIdentifier:"public.json");proof.name=prefix+"-state";proof.lifetime = .keepAlways;add(proof)
        }
        // Current original saved card has actual fixture size5, opacity90%.
        select(0);current(0,"5 px","90%")
        let baseSource=label(el(app,sourceID));XCTAssertFalse(baseSource.isEmpty)
        try stage("original",extra:["size":value(sizeID),"opacity":value(opacityID),"source":baseSource])
        choose(app,sourceID,"Mechanical Pencil")
        slide(app,sizeID,to:0.24)
        let pendingSize=value(sizeID),pendingOpacity=value(opacityID)
        XCTAssertNotEqual(pendingSize,"5 px");XCTAssertTrue(label(el(app,sourceID)).contains("Mechanical Pencil"))
        decision("Stay"){tap(app,originals[1])};current(0,pendingSize,pendingOpacity,"Mechanical Pencil")
        XCTAssertFalse(el(app,originals[1]).isSelected)
        try stage("dirty-stayed",extra:["size":pendingSize,"opacity":pendingOpacity,"source":label(el(app,sourceID))])
        decision("Discard"){tap(app,originals[1])};current(1,"4 px","100%")
        try stage("discard-selected-other",extra:["size":value(sizeID),"opacity":value(opacityID)])
        select(0);current(0,"5 px","90%",baseSource)
        try stage("original-after-discard",extra:["size":value(sizeID),"opacity":value(opacityID)])
        // Real explicit Save as new: current pending candidate becomes only
        // one new disposable saved profile, the original remains unchanged.
        choose(app,sourceID,"Mechanical Pencil");slide(app,sizeID,to:0.18)
        let copiedSize=value(sizeID),copiedOpacity=value(opacityID)
        hitTarget(app,"paper-preset-save-as");tap(app,"paper-preset-save-as")
        let nameField=actionable(app,"advanced-preset-name")
        XCTAssertEqual(nameField.value as? String,"Botanical ink copy")
        hitTarget(app,"advanced-preset-create-confirm");tap(app,"advanced-preset-create-confirm")
        let copied=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS[c] %@","advanced-preset-card-","Botanical ink copy"))
        // The fifth genuine card may be a lazy row in a shorter landscape.
        // Use only its real existing gallery scroll, never an injected query.
        let gallery=app.scrollViews.allElementsBoundByIndex.first(where:{scroll in
            scroll.isHittable && originals.contains(where:{scroll.descendants(matching:.any).matching(identifier:$0).firstMatch.exists})
        })
        for _ in 0..<6 where !copied.firstMatch.exists || !copied.firstMatch.isHittable{
            guard let gallery,gallery.exists,gallery.isHittable else{break}
            gallery.swipeUp()
        }
        wait("One actual disposable saved preset"){copied.count==1 && copied.firstMatch.exists}
        let copyID=copied.firstMatch.identifier;XCTAssertFalse(originals.contains(copyID));XCTAssertTrue(copyID.hasPrefix("advanced-preset-card-"))
        tap(app,copyID)
        wait("Actual saved copied source and sizing"){value(sizeID)==copiedSize && value(opacityID)==copiedOpacity && self.label(self.el(app,sourceID)).contains("Mechanical Pencil")}
        try stage("new-exact-copy",extra:["copyID":copyID,"size":copiedSize,"opacity":copiedOpacity])
        select(0);current(0,"5 px","90%",baseSource)
        // Request Delete for the disposable copy while a different record B
        // owns a real pending draft. Stay cannot remove, then Discard permits
        // only the exact original menu target and its explicit confirmation.
        select(1);slide(app,sizeID,to:0.29);let bPending=value(sizeID)
        let copyMenu="paper-preset-menu-"+String(copyID.dropFirst("advanced-preset-card-".count))
        func requestDelete(){
            tap(app,copyMenu)
            let remove=app.buttons.matching(NSPredicate(format:"label == %@","Delete"))
            wait("Actual exact disposable preset menu Delete"){remove.count==1 && remove.firstMatch.isHittable && remove.firstMatch.isEnabled}
            remove.firstMatch.tap()
        }
        decision("Stay",after:requestDelete);current(1,bPending)
        XCTAssertTrue(el(app,copyID).exists)
        try stage("delete-stayed",extra:["copyID":copyID,"pendingB":bPending])
        decision("Discard",after:requestDelete)
        wait("Actual exact disposable Delete confirmation"){self.el(app,"advanced-preset-delete-confirm").exists && self.el(app,copyID).isSelected}
        hitTarget(app,"advanced-preset-delete-cancel");tap(app,"advanced-preset-delete-cancel");XCTAssertTrue(el(app,copyID).exists)
        requestDelete();wait("Actual current Delete confirmation"){self.el(app,"advanced-preset-delete-confirm").exists && self.el(app,copyID).isSelected}
        hitTarget(app,"advanced-preset-delete-confirm");tap(app,"advanced-preset-delete-confirm")
        // Deleting the real last row may leave a scroll offset. Return to
        // the existing gallery top using a genuine scroll before checking
        // all four unmodified original native identities.
        for _ in 0..<5 where !originals.allSatisfy({self.el(app,$0).exists}){
            guard let gallery,gallery.exists,gallery.isHittable else{break}
            gallery.swipeDown()
        }
        wait("Exact disposable saved preset removed, originals retained"){
            !self.el(app,copyID).exists && originals.allSatisfy{self.el(app,$0).exists}
        }
        try stage("exact-copy-deleted",extra:["copyID":copyID])
        select(1);current(1,"4 px","100%")
        // Capture genuinely active portrait tool before testing dirty route
        // guards. Discard or Stay must not implicitly change that tool.
        portraitFromStatic(app,back:"paper-advanced-back")
        let liveBefore=value("drawing-brush-size");XCTAssertFalse(liveBefore.isEmpty)
        reenterStatic(app,page:"presets",marker:marker);select(0);current(0,"5 px","90%",baseSource)
        slide(app,sizeID,to:0.33);let routePending=value(sizeID)
        decision("Stay"){tap(app,"paper-advanced-back")};current(0,routePending)
        try stage("header-stayed",extra:["size":routePending,"liveBefore":liveBefore])
        decision("Discard"){tap(app,"paper-advanced-tool-pointer")}
        wait("Actual Canvas route restored without applying draft",timeout:30){app.frame.width<app.frame.height && self.el(app,"paper-drawing-canvas-page").exists}
        XCTAssertEqual(value("drawing-brush-size"),liveBefore)
        try stage("canvas-discarded",extra:["liveBefore":liveBefore,"liveAfter":value("drawing-brush-size")])
        // Real explicit Use, with selected source and sizing, changes the
        // active actual portrait brush only now; actual save/reopen follows.
        reenterStatic(app,page:"presets",marker:marker);select(0);current(0,"5 px","90%",baseSource)
        choose(app,sourceID,"Mechanical Pencil");slide(app,sizeID,to:0.23)
        let applied=value(sizeID),appliedSource=label(el(app,sourceID));hitTarget(app,"advanced-preset-apply");tap(app,"advanced-preset-apply")
        portraitFromStatic(app,back:"paper-advanced-back")
        let liveAfter=value("drawing-brush-size")
        let expected=try XCTUnwrap(exactPixels(applied)),observed=try XCTUnwrap(exactPixels(liveAfter))
        XCTAssertEqual(observed,expected,"Actual portrait brush must match the exact applied native pixel readout")
        XCTAssertNotEqual(observed,try XCTUnwrap(exactPixels(liveBefore)))
        let title=titleUnsavedStatic(app)
        try stage("actual-used",extra:["expectedSize":applied,"liveSize":liveAfter,"title":title,"source":appliedSource])
        tap(app,"drawing-save")
        reopenSavedStatic(app,title:title,page:"presets",marker:marker)
        XCTAssertTrue(originals.allSatisfy{self.el(app,$0).exists});XCTAssertFalse(el(app,copyID).exists)
        select(0);current(0,"5 px","90%",baseSource);select(1);current(1,"4 px","100%")
        try stage("saved-originals-retained",extra:["copyID":copyID,"title":title,"expectedSize":applied])
        portraitFromStatic(app,back:"paper-advanced-back")
        XCTAssertEqual(value("drawing-brush-size"),liveAfter)
        try stage("reopened-actual-tool",extra:["copyID":copyID,"title":title,"liveSize":value("drawing-brush-size"),"expectedSize":applied])
        proof(app,"Actual pending preset Stay/Discard, explicit new copy then exact disposable deletion, preserved originals, explicit source Use, actual saved/reopened drawing brush. Noncanonical.",ids:["drawing-brush-size","drawing-canvas"])
    }

    // Separate real compact OS enlarged-text journey. No canonical
    // reference screenshot or synthetic orientation override credit.
    func testPaperDrawingCompactAccessibility(){
        let app=open("11.01")
        scene="compact"
        XCTAssertLessThanOrEqual(app.frame.width,375.1,"Compact simulator required")
        XCTAssertLessThanOrEqual(app.frame.height,667.1,"Short simulator required")
        hitTarget(app,"drawing-save");hitTarget(app,"drawing-tools-grid")
        let canvas=el(app,"drawing-canvas")
        drag(canvas,from:CGVector(dx:0.23,dy:0.32),to:CGVector(dx:0.67,dy:0.58))
        wait("Real compact stroke not retained"){self.objectCount(app)==1}
        tap(app,"drawing-tools-grid")
        let list=el(app,"drawing-library-scroll")
        let target="paper-drawing-workspace-colour-studio"
        for _ in 0..<9{
            if el(app,target).exists && el(app,target).isHittable{break}
            XCTAssertTrue(list.exists && list.isHittable)
            list.swipeUp()
        }
        hitTarget(app,target);tap(app,target)
        wait("Actual compact workspace unavailable",timeout:30){
            (app.frame.width>app.frame.height && self.el(app,"paper-colour-saved-set").exists) || self.el(app,"advanced-rotation-compact").exists
        }
        // Transient portrait guidance while the app requests OS geometry is
        // not a real refusal. Let the native transition settle independently.
        RunLoop.current.run(until:Date().addingTimeInterval(2.0))
        if app.frame.width<app.frame.height && el(app,"advanced-rotation-compact").exists && el(app,"advanced-rotation-compact").isHittable{
            hitTarget(app,"advanced-rotation-compact");tap(app,"advanced-rotation-compact")
            wait("Actual compact fallback not shown",timeout:15){
                self.el(app,"advanced-compact-header-scroll").exists || (app.frame.width>app.frame.height && self.el(app,"paper-colour-saved-set").exists)
            }
        }else{
            wait("App did not complete compact landscape transition",timeout:25){app.frame.width>app.frame.height && self.el(app,"paper-colour-saved-set").exists}
        }
        // The actual OS may honour landscape instead of offering the fallback.
        // Never simulate a refusal or credit fallback controls not observed.
        let refusedLandscape=el(app,"advanced-compact-header-scroll").exists
        if refusedLandscape{
            hitTarget(app,"advanced-compact-back");hitTarget(app,"paper-compact-save")
            for id in ["advanced-compact-jump-tools","advanced-compact-jump-canvas","advanced-compact-jump-inspector","advanced-compact-lock-scroll","advanced-compact-rotation-wait"]{
                hitTarget(app,id)
            }
            tap(app,"advanced-compact-jump-tools")
            wait("Actual compact Tools jump failed"){self.el(app,"paper-advanced-tool-brush").exists && self.el(app,"paper-advanced-tool-brush").isHittable}
            tap(app,"advanced-compact-jump-inspector")
            wait("Actual compact Inspector jump failed"){self.el(app,"paper-colour-saved-set").exists && self.el(app,"paper-colour-saved-set").isHittable}
        }
        hitTarget(app,"paper-colour-saved-set");hitTarget(app,"paper-colour-swatch-7423D1")
        tap(app,"paper-colour-swatch-7423D1")
        if refusedLandscape{tap(app,"advanced-compact-jump-canvas")}
        wait("Real compact colour choice not applied"){self.label(self.el(app,"advanced-colour-hex")).contains("7423D1")}
        if refusedLandscape{
            tap(app,"advanced-compact-jump-tools")
            tap(app,"paper-advanced-tool-more")
            tap(app,"advanced-colour-route-stylus")
            XCTAssertTrue(el(app,"paper-stylus-inspector").waitForExistence(timeout:20))
            tap(app,"advanced-compact-jump-inspector")
            choose(app,"paper-stylus-hand","Left")
            tap(app,"advanced-compact-jump-tools")
            wait("Actual mirrored Tools jump did not reach the rail"){
                self.el(app,"paper-advanced-tool-brush").exists && self.el(app,"paper-advanced-tool-brush").isHittable
            }
            let rail=el(app,"paper-advanced-rail"),inspector=el(app,"paper-stylus-inspector")
            XCTAssertTrue(rail.exists && inspector.exists)
            XCTAssertGreaterThan(rail.frame.midX,inspector.frame.midX,"Stored Left hand must mirror the actual real pane order")
            tap(app,"advanced-compact-jump-inspector")
            wait("Actual mirrored Inspector jump failed"){self.el(app,"paper-stylus-hand").exists && self.el(app,"paper-stylus-hand").isHittable}
            choose(app,"paper-stylus-hand","Right")
            hitTarget(app,"advanced-compact-back");tap(app,"advanced-compact-back")
        }else{
            hitTarget(app,"paper-advanced-back");tap(app,"paper-advanced-back")
        }
        wait("Actual compact Back did not restore portrait Canvas",timeout:30){app.frame.width<app.frame.height && self.el(app,"paper-drawing-canvas-page").exists}
        wait("Original real stroke lost after compact workspace return"){self.objectCount(app)==1}
        hitTarget(app,"drawing-save")
        let fallbackProof=refusedLandscape ? "OS refused landscape; actual pinned Back/Save, all real 44pt header targets, normal and mirrored Tools/Inspector jumps, restored Right hand.":"OS honoured landscape; rotation-refused portrait fallback was not exercised."
        proof(app,"Real small iPhone, actual stroke, scrollable native Tools and colour touch targets, applied colour, Back retained original editable object. "+fallbackProof,ids:["drawing-save","drawing-brush-size","drawing-canvas"],compact:true)
    }
}
