import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Decorative material only. The native controls below own every action and hit target.
private struct EditorChrome: View {
    enum Tile { case format, tools, actions, draft, save, circle
        var rect:CGRect {
            switch self {
            case .format:return CGRect(x:0,y:0,width:880,height:94)
            case .tools:return CGRect(x:0,y:110,width:892,height:130)
            case .actions:return CGRect(x:0,y:256,width:872,height:122)
            case .draft:return CGRect(x:0,y:394,width:280,height:90)
            case .save:return CGRect(x:300,y:394,width:265,height:94)
            case .circle:return CGRect(x:580,y:394,width:84,height:84)
            }
        }
    }
    let prefix:String
    let tile:Tile
    var body:some View {
        Canvas {context,size in
            let rect=tile.rect
            guard size.width>0,size.height>0 else{return}
            let art=context.resolve(Image(prefix+"editor_chrome"))
            let sy=size.height/rect.height
            let edge=min(rect.width/2,rect.height/2)
            let destEdge=min(size.width/2,size.height/2)
            let src:[CGFloat]=[rect.minX,rect.minX+edge,rect.maxX-edge,rect.maxX]
            let dst:[CGFloat]=[0,destEdge,size.width-destEdge,size.width]
            for i in 0..<3 {
                let sw=src[i+1]-src[i], dw=dst[i+1]-dst[i]
                guard sw>0,dw>0 else{continue}
                let sx=dw/sw
                var layer=context
                layer.clip(to:Path(CGRect(x:dst[i],y:0,width:dw,height:size.height)))
                layer.draw(art,in:CGRect(x:dst[i]-src[i]*sx,y:-rect.minY*sy,width:930*sx,height:540*sy))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

// Native attributed text displays persisted style runs without changing characters.
private extension NSAttributedString.Key {
    static let notesList = NSAttributedString.Key("GrapseeNotesList")
    static let notesQuote = NSAttributedString.Key("GrapseeNotesQuote")
}
final class NotesWritingLayout:NSLayoutManager {
    override func drawGlyphs(forGlyphRange glyphs:NSRange,at origin:CGPoint){
        super.drawGlyphs(forGlyphRange:glyphs,at:origin)
        guard let storage=textStorage,let ctx=UIGraphicsGetCurrentContext(),glyphs.length>0 else{return}
        let chars=characterRange(forGlyphRange:glyphs,actualGlyphRange:nil),full=storage.string as NSString
        guard chars.location<full.length else{return}
        var i=full.paragraphRange(for:NSRange(location:chars.location,length:0)).location
        while i<min(full.length,NSMaxRange(chars)){
            let p=full.paragraphRange(for:NSRange(location:i,length:0))
            guard p.length>0 else{break}
            let glyph=glyphIndexForCharacter(at:i)
            let line=lineFragmentUsedRect(forGlyphAt:glyph,effectiveRange:nil)
            let x=origin.x+line.minX,y=origin.y+line.minY
            let ink=storage.attribute(.foregroundColor,at:i,effectiveRange:nil) as? UIColor ?? .label
            if let list=storage.attribute(.notesList,at:i,effectiveRange:nil) as? String {
                var number=1,previous=i
                while list=="numbered",previous>0 {
                    let prior=full.paragraphRange(for:NSRange(location:previous-1,length:0))
                    guard prior.location<previous,(storage.attribute(.notesList,at:prior.location,effectiveRange:nil) as? String)=="numbered" else{break}
                    number+=1;previous=prior.location
                }
                let mark=list=="numbered" ? String(number)+".":"•"
                let font=storage.attribute(.font,at:i,effectiveRange:nil) as? UIFont ?? .preferredFont(forTextStyle:.body)
                (mark as NSString).draw(at:CGPoint(x:x-27,y:y),withAttributes:[.font:font,.foregroundColor:ink])
            }
            if storage.attribute(.notesQuote,at:i,effectiveRange:nil) as? Bool == true {
                ctx.saveGState();ctx.setFillColor(ink.withAlphaComponent(0.45).cgColor);ctx.fill(CGRect(x:x-12,y:y,width:2,height:line.height));ctx.restoreGState()
            }
            i=NSMaxRange(p)
        }
    }
}
final class NotesWritingView:UITextView {
    private let writingCaret=UIView()
    private let animationKey="grapsee.caret.expand"
    private var shown=false
    private var scheduledIdle:DispatchWorkItem?
    private var observing=false
    private var idleGeneration=0
    var writingInk:UIColor = .label
    override func didMoveToWindow(){
        super.didMoveToWindow()
        if window != nil && !observing {
            observing=true
            let center=NotificationCenter.default
            center.addObserver(self,selector:#selector(caretEnvironmentChanged(_:)),name:UIAccessibility.reduceMotionStatusDidChangeNotification,object:nil)
            center.addObserver(self,selector:#selector(caretEnvironmentChanged(_:)),name:UIApplication.didBecomeActiveNotification,object:nil)
            center.addObserver(self,selector:#selector(caretWillResign(_:)),name:UIApplication.willResignActiveNotification,object:nil)
        }
        if window==nil {stopIdle();writingCaret.isHidden=true;shown=false;if tintColor != writingInk{tintColor=writingInk}}
        else {refreshCaret(activity:true)}
    }
    deinit {scheduledIdle?.cancel();NotificationCenter.default.removeObserver(self)}
    private var canShow:Bool {
        window != nil && UIApplication.shared.applicationState == .active &&
        (window?.windowScene == nil || window?.windowScene?.activationState == .foregroundActive) &&
        isFirstResponder && selectedRange.length==0 && markedTextRange==nil && selectedTextRange != nil
    }
    override func layoutSubviews(){super.layoutSubviews();refreshCaret()}
    @objc private func caretEnvironmentChanged(_ notification:Notification){refreshCaret(activity:true)}
    @objc private func caretWillResign(_ notification:Notification){
        stopIdle();writingCaret.isHidden=true;shown=false
        if tintColor != writingInk{tintColor=writingInk}
    }
    private func stopIdle(){
        idleGeneration &+= 1;scheduledIdle?.cancel();scheduledIdle=nil
        writingCaret.layer.removeAnimation(forKey:animationKey)
        writingCaret.transform = .identity
    }
    private func resumeIdleAfterTyping(){
        stopIdle()
        guard canShow,!UIAccessibility.isReduceMotionEnabled else{return}
        let generation=idleGeneration
        let work=DispatchWorkItem{[weak self] in
            guard let self=self,self.idleGeneration==generation,self.canShow,!UIAccessibility.isReduceMotionEnabled else{return}
            self.scheduledIdle=nil
            // Center-pivoted VS Code expand-style blink. The opacity stays at 1;
            // the caret is full height while typing and pulses vertically only when idle.
            let pulse=CAKeyframeAnimation(keyPath:"transform.scale.y")
            pulse.values=[1.0,1.0,0.08,0.08,1.0]
            pulse.keyTimes=[0,0.30,0.48,0.70,1]
            pulse.timingFunctions=[CAMediaTimingFunction(name:.linear),CAMediaTimingFunction(name:.easeInEaseOut),CAMediaTimingFunction(name:.linear),CAMediaTimingFunction(name:.easeInEaseOut)]
            pulse.duration=1.1;pulse.repeatCount = .infinity
            self.writingCaret.layer.add(pulse,forKey:self.animationKey)
        }
        scheduledIdle=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45,execute:work)
    }
    func refreshCaret(activity:Bool=false){
        if canShow,let selection=selectedTextRange {
            if writingCaret.superview==nil {
                writingCaret.isUserInteractionEnabled=false
                writingCaret.accessibilityElementsHidden=true
                addSubview(writingCaret)
            }
            let base=super.caretRect(for:selection.start)
            let h=max(base.height,(typingAttributes[.font] as? UIFont)?.lineHeight ?? 22)
            writingCaret.bounds=CGRect(x:0,y:0,width:2,height:h)
            writingCaret.center=CGPoint(x:base.minX+1,y:base.midY)
            writingCaret.backgroundColor=writingInk
            writingCaret.isHidden=false
            if tintColor != .clear {tintColor = .clear}
            if !shown || activity {resumeIdleAfterTyping()}
            else if UIAccessibility.isReduceMotionEnabled {stopIdle()}
            shown=true
        } else {
            // Real selection handles and IME caret stay native. Never allow a
            // pending idle animation to compete with UIKit composition.
            stopIdle();writingCaret.isHidden=true;shown=false
            if tintColor != writingInk {tintColor=writingInk}
        }
    }
}
enum NotesRichDisplay {
    static func color(_ hex:String)->UIColor?{
        guard hex.count==7,hex.first=="#",let n=UInt32(hex.dropFirst(),radix:16) else{return nil}
        return UIColor(red:CGFloat((n>>16)&255)/255,green:CGFloat((n>>8)&255)/255,blue:CGFloat(n&255)/255,alpha:1)
    }
    static func attributed(_ text:String,runs:[RichRun],font:UIFont,ink:UIColor,struck:Bool=false)->NSAttributedString{
        let len=text.utf16.count,result=NSMutableAttributedString(string:text,attributes:[.font:font,.foregroundColor:ink])
        guard len>0 else{return result}
        var cuts=Set([0,len]),starts:[Int:[RichRun]]=[:],ends:[Int:[RichRun]]=[:]
        for run in runs where run.start>=0 && run.end<=len && run.start<run.end {
            cuts.insert(run.start);cuts.insert(run.end);starts[run.start,default:[]].append(run);ends[run.end,default:[]].append(run)
        }
        let sorted=cuts.sorted()
        var v:[String:String]=[:]
        for (start,end) in zip(sorted,sorted.dropFirst()){
            for run in ends[start] ?? [] {v.removeValue(forKey:run.key)}
            for run in starts[start] ?? [] {v[run.key]=run.value}
            let size:CGFloat
            if let explicit=Int(v["size"] ?? ""),(12...40).contains(explicit) {
                // Persist the nominal point size; accessibility scales only
                // rendering and explicit size overrides the heading default.
                size=UIFontMetrics(forTextStyle:.body).scaledValue(for:CGFloat(explicit))
            } else if let h=Int(v["heading"] ?? ""),(1...6).contains(h) {
                size=font.pointSize*CGFloat(1.75-Double(h)*0.1)
            } else {size=font.pointSize}
            var base:UIFont
            switch v["font"] {case "sans":base = .systemFont(ofSize:size);case "serif":base = UIFont(name:"TimesNewRomanPSMT",size:size) ?? UIFont(descriptor:font.fontDescriptor,size:size);case "mono":base = .monospacedSystemFont(ofSize:size,weight:.regular);case "cursive":base = UIFont(name:"SnellRoundhand",size:size) ?? .italicSystemFont(ofSize:size);default:base = v["code"]=="true" ? .monospacedSystemFont(ofSize:size,weight:.regular):UIFont(descriptor:font.fontDescriptor,size:size)}
            if v["code"]=="true"{base = .monospacedSystemFont(ofSize:size,weight:.regular)}
            var traits=base.fontDescriptor.symbolicTraits
            if v["bold"]=="true" || v["heading"] != nil {traits.insert(.traitBold)};if v["italic"]=="true"{traits.insert(.traitItalic)}
            if let d=base.fontDescriptor.withSymbolicTraits(traits){base=UIFont(descriptor:d,size:size)}
            var a:[NSAttributedString.Key:Any]=[.font:base,.foregroundColor:v["color"].flatMap(color) ?? ink]
            if v["underline"]=="true"{a[.underlineStyle]=NSUnderlineStyle.single.rawValue}
            if struck || v["strike"]=="true"{a[.strikethroughStyle]=NSUnderlineStyle.single.rawValue}
            if let c=v["highlight"].flatMap(color){a[.backgroundColor]=c}
            if let link=v["link"],let url=URL(string:link){a[.link]=url;a[.underlineStyle]=NSUnderlineStyle.single.rawValue}
            if v["code"]=="true" && a[.backgroundColor]==nil{a[.backgroundColor]=UIColor.secondarySystemFill}
            let p=NSMutableParagraphStyle();p.lineSpacing=3
            switch v["align"]{case "center":p.alignment = .center;case "right":p.alignment = .right;case "justify":p.alignment = .justified;default:p.alignment = .left}
            if let list=v["list"]{p.firstLineHeadIndent=28;p.headIndent=28;a[.notesList]=list}
            if v["quote"]=="true"{p.firstLineHeadIndent=max(16,p.firstLineHeadIndent);p.headIndent=p.firstLineHeadIndent;a[.notesQuote]=true}
            a[.paragraphStyle]=p;result.addAttributes(a,range:NSRange(location:start,length:end-start))
        }
        return result
    }
    static func project(_ runs:[RichRun],onto range:NSRange)->[RichRun]{
        runs.compactMap{r in let start=max(range.location,r.start),end=min(NSMaxRange(range),r.end);return start<end ? RichRun(start:start-range.location,end:end-range.location,key:r.key,value:r.value):nil}
    }
}
private struct WritingReveal:AnimatableModifier{
    var progress:CGFloat;let height:CGFloat
    var animatableData:CGFloat{get{progress}set{progress=newValue}}
    func body(content:Content)->some View{content.frame(height:height,alignment:.top).frame(height:height*progress,alignment:.top).clipped()}
}
private struct WritingCommand:Identifiable{
    let id:String;let title:String;let group:String;let icon:String
    var key:String?=nil;var value:String?=nil;var sample:UIColor?=nil
    var search:String{[title,group,key ?? "",value ?? ""].joined(separator:" ").lowercased()}
}
private enum WritingCommands{
    static let all:[WritingCommand]={
        let glyphs=["bold":"bold","italic":"italic","underline":"underline","strike":"strikethrough","code":"chevron.left.forwardslash.chevron.right","font":"textformat","size":"textformat.size","heading":"textformat.size","align":"text.alignleft","list":"list.bullet","quote":"quote.closing","clear":"eraser","color":"paintpalette","highlight":"highlighter"]
        var commands=richCommands.map{cmd in
            WritingCommand(id:cmd.id,title:cmd.label,group:cmd.category,icon:glyphs[cmd.key] ?? "textformat",key:cmd.key,value:cmd.value,sample:["color","highlight"].contains(cmd.key) ? NotesRichDisplay.color(cmd.value):nil)
        }
        for (id,title,group,glyph) in [("editor-checklist","Convert to checklist","Insert","checklist"),("checklist-toolbar-add","Add checklist task","Insert","plus"),("editor-attach","Attach file","Media","paperclip"),("editor-image","Insert image","Media","photo"),("editor-scan","Scan document","Media","viewfinder"),("editor-voice","Record or stop voice","Media","mic"),("editor-undo","Undo","History","arrow.uturn.backward"),("editor-redo","Redo","History","arrow.uturn.forward"),("format-link","Insert link","Text style","link")]{commands.append(.init(id:id,title:title,group:group,icon:glyph))}
        return commands
    }()
}

// UIKit exposes real UTF-16 selection ranges to the durable editor session.
// Programmatic formatting updates the same text and selection without resetting
// the insertion point. No on-screen preview substitutes for the editable text.
private struct EditorTextSurface:UIViewRepresentable {
    @Binding var text:String
    @Binding var selection:NSRange
    let font:UIFont
    let ink:UIColor
    let identifier:String
    var scrollable:Bool=true
    var struck:Bool=false
    var richRuns:[RichRun]=[]
    var onSlash:((NSRange?,String)->Void)?=nil
    var focusRequest:Int=0
    var onBegin:()->Void={}
    var onEnd:()->Void={}
    final class Coordinator:NSObject,UITextViewDelegate {
        var owner:EditorTextSurface
        var applying=false
        var lastFocus=0
        private var lastSlash:NSRange?
        init(_ owner:EditorTextSurface){self.owner=owner}
        private func clearSlash(){
            guard lastSlash != nil else{return}
            lastSlash=nil;owner.onSlash?(nil,"")
        }
        func textViewDidChange(_ view:UITextView) {
            (view as? NotesWritingView)?.refreshCaret(activity:true)
            guard !applying else{return}
            guard view.markedTextRange==nil else{clearSlash();return}
            owner.text=view.text ?? ""
            owner.selection=view.selectedRange
            guard let callback=owner.onSlash else{return}
            let ns=(view.text ?? "") as NSString,cursor=view.selectedRange.location
            guard view.selectedRange.length==0,cursor<=ns.length else{clearSlash();return}
            let before=ns.substring(to:cursor) as NSString,range=before.range(of:"/",options:.backwards)
            if range.location != NSNotFound,cursor-range.location<=45,
               range.location==0 || (UnicodeScalar(before.character(at:range.location-1)).map{CharacterSet.whitespacesAndNewlines.contains($0)} ?? false){
                let query=ns.substring(with:NSRange(location:range.location+1,length:cursor-range.location-1))
                let valid = !query.hasPrefix(" ") && query.unicodeScalars.allSatisfy{CharacterSet.alphanumerics.contains($0) || $0=="-" || $0==" "}
                if valid {
                    let token=NSRange(location:range.location,length:cursor-range.location)
                    lastSlash=token;callback(token,query);return
                }
            }
            clearSlash()
        }
        func textViewDidChangeSelection(_ view:UITextView) {
            (view as? NotesWritingView)?.refreshCaret(activity:true)
            guard !applying,view.isFirstResponder else{return}
            guard view.markedTextRange==nil else{clearSlash();return}
            guard view.text==owner.text else{return}
            owner.selection=view.selectedRange
            if let token=lastSlash,view.selectedRange.length != 0 || view.selectedRange.location != NSMaxRange(token){clearSlash()}
        }
        func textViewDidBeginEditing(_ view:UITextView){owner.onBegin();if !applying{owner.selection=view.selectedRange};(view as? NotesWritingView)?.refreshCaret(activity:true)}
        func textViewDidEndEditing(_ view:UITextView){if owner.text != view.text && view.markedTextRange==nil{owner.text=view.text ?? ""};owner.selection=view.selectedRange;owner.onEnd();(view as? NotesWritingView)?.refreshCaret()}
    }
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIView(context:Context)->UITextView {
        let storage=NSTextStorage(),layout=NotesWritingLayout(),container=NSTextContainer(size:.zero)
        storage.addLayoutManager(layout);layout.addTextContainer(container);container.widthTracksTextView=true
        let view=NotesWritingView(frame:.zero,textContainer:container)
        view.writingInk=ink
        view.delegate=context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding=0
        view.adjustsFontForContentSizeCategory=true
        view.keyboardDismissMode = .interactive
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        view.accessibilityLabel=identifier=="note-body" ? "Note body" : identifier=="checklist-intro" ? "Checklist introduction":"Checklist task"
        view.accessibilityIdentifier=identifier
        view.isScrollEnabled=scrollable
        view.font=font;view.textColor=ink;view.tintColor=ink
        return view
    }
    func updateUIView(_ view:UITextView,context:Context) {
        let c=context.coordinator,cursor=selection
        c.owner=self
        guard view.markedTextRange==nil else{return}
        c.applying=true;defer{c.applying=false}
        view.isScrollEnabled=scrollable
        (view as? NotesWritingView)?.writingInk=ink
        let styled=NotesRichDisplay.attributed(text,runs:richRuns,font:font,ink:ink,struck:struck)
        if view.attributedText?.isEqual(to:styled) != true{view.attributedText=styled}
        let count=(text as NSString).length
        let loc=min(max(0,cursor.location),count)
        let range=NSRange(location:loc,length:min(max(0,cursor.length),count-loc))
        if view.selectedRange != range {view.selectedRange=range}
        if focusRequest != 0,c.lastFocus != focusRequest {
            c.lastFocus=focusRequest
            DispatchQueue.main.async {if view.window != nil{c.applying=true;view.becomeFirstResponder();view.selectedRange=range;c.applying=false}}
        }
        (view as? NotesWritingView)?.refreshCaret()
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView: UITextView,context:Context)->CGSize? {
        guard !scrollable,let width=proposal.width,width>0 else{return nil}
        let fit=uiView.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude))
        return CGSize(width:width,height:max(font.lineHeight,fit.height))
    }
}

struct ReferenceNoteEditor: View {
    @Binding var draft:EditorDraft
    let folders:[NoteFolder]
    let tags:[NoteTag]
    let onSave:()->Void
    let onSaveDraft:()->Void
    let onCancel:()->Void
    let onDelete:()->Void
    let onAttach:()->Void
    let onImage:()->Void
    let onScan:()->Void
    let onVoice:()->Void
    let recording:Bool
    let onRemoveAttachment:(String)->Void
    let onViewAttachment:(NoteAttachment)->Void
    let onUndo:()->Void
    let onRedo:()->Void
    let canUndo:Bool
    let canRedo:Bool
    let onFormat:(EditorFormat)->Void
    let onApplyStyle:(String,String,NSRange?)->Bool
    let onAddTask:(String)->Void
    let onToggleTask:(Int)->Void
    let onEditTask:(Int,String)->Void
    let onDeleteTask:(Int)->Void
    let onMoveTask:(Int,Int)->Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo:.body) private var typeScale:CGFloat=1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet:Sheet?
    @State private var commandOpen=false
    @State private var commandQuery=""
    @State private var writingFocusRequest=0
    @State private var lastWritingField="note-body"
    @State private var slashRange:NSRange?
    @State private var slashSource:String?
    @State private var linkSlashRange:NSRange?
    @State private var linkSlashSource:String?
    @State private var suppressedSlashStart:Int?
    @State private var showLink=false
    @State private var linkText=""
    @FocusState private var commandFocused:Bool
    @State private var draftTask=""
    @State private var pendingAttachment:String?
    @State private var pendingTask:Int?
    @State private var confirmDeleteAttachment=false
    @State private var confirmDeleteTask=false
    @State private var focusedBody=false
    @State private var introLocalSelection=NSRange(location:0,length:0)
    @State private var unsupportedSelection=false
    @FocusState private var titleFocused:Bool
    @FocusState private var taskFocused:Bool
    private enum Sheet:String,Identifiable {case tags,artwork
        var id:String{rawValue}
    }
    private var checklist:Bool{draft.kind == .checklist}
    private var dark:Bool{scheme == .dark}
    private var prefix:String{dark ? "dark_":"light_"}
    private func rgb(_ v:Int)->Color{Color(red:Double((v>>16)&255)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255)}
    private var ink:Color {dark ? rgb(0xf6e7cd):rgb(0x2b1d11)}
    private var tertiary:Color {dark ? rgb(0xb3a68e):rgb(0x71644e)}
    private var gold:Color {dark ? rgb(0xe4c47c):rgb(0x96732e)}
    private var surface:Color {dark ? rgb(0x25231f):rgb(0xfdf1dd)}
    private var backdrop:Color {checklist ? (dark ? rgb(0x111111):rgb(0xfbf5ed)) : (dark ? rgb(0x121b17):rgb(0xf9eed9))}
    private var validURL:Bool{guard let url=URL(string:linkText),let scheme=url.scheme?.lowercased(),["https","http"].contains(scheme),url.host != nil else{return false};return true}
    private var valid:Bool {draft.validContent && !recording}
    private var folderName:String{folders.first{$0.id==draft.folderId}?.name ?? "Inbox"}
    private var date:String{draft.updatedAt.formatted(date:.abbreviated,time:.shortened)}
    private var scaleText:CGFloat{min(2.3,max(0.85,typeScale))}
    private func f(_ value:CGFloat,_ u:CGFloat,bold:Bool=false)->Font {
        .custom(bold ? "Georgia-Bold":"Georgia",fixedSize:max(12,value*u)*scaleText)
    }
    private func nativeFont(_ value:CGFloat,_ u:CGFloat)->UIFont {
        UIFont(name:"Georgia",size:max(14,value*u)*scaleText) ?? .systemFont(ofSize:max(14,value*u)*scaleText)
    }
    private func txt(_ text:String,_ size:CGFloat,_ u:CGFloat,bold:Bool=false)->Text {
        Text(text).font(f(size,u,bold:bold))
    }
    private func icon(_ name:String,_ u:CGFloat,_ size:CGFloat=37)->some View{
        Image(systemName:name).font(.system(size:max(15,size*u),weight:.regular))
    }
    private func plate(_ tile:EditorChrome.Tile,_ selected:Bool=false)->some View{
        Group {
            if checklist {
                Capsule().fill(selected ? rgb(dark ? 0x51492a:0x747a39):surface.opacity(dark ? 0.57 : 0.65))
                    .overlay(Capsule().stroke(gold.opacity(selected ? 0.85:0.3),lineWidth:0.8))
            } else {
                EditorChrome(prefix:prefix,tile:tile)
            }
        }
    }
    private func circle(_ name:String,_ u:CGFloat,_ label:String,id:String,action:@escaping()->Void)->some View{
        Button(action:action){
            icon(name,u,34).frame(width:78*u,height:78*u)
                .background(plate(.circle))
                .frame(minWidth:34,minHeight:34).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    var body:some View {
        GeometryReader {g in
            let u=min(g.size.width,560)/934
            ZStack {
                backdrop.ignoresSafeArea()
                if !checklist {editorScene}
                VStack(spacing:0) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:21*u) {
                            if checklist {checklistHeader(u)} else {noteHeader(u)}
                            titleField(u)
                            if checklist {checklistMetadata(u);writingControls(u);checklistContent(u)}
                            else {
                                noteMetadata(u)
                                divider(u)
                                writingControls(u)
                                noteWriting(u,max(220,g.size.height-390*u))
                            }
                            attachmentList(u)
                        }.padding(.horizontal,checklist ? 53*u:61*u).padding(.top,10*u)
                            .padding(.bottom,22*u)
                            .frame(maxWidth:560)
                    }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
                    if commandOpen{commandPalette(u,height:min(252,max(126,g.size.height*0.46))).padding(.horizontal,20).padding(.bottom,6)}
                    if !checklist {
                        HStack(spacing:16*u){
                            Spacer()
                            Button{endEditing();onSaveDraft()}label:{txt("Save Draft",26,u,bold:true).padding(.horizontal,18*u).frame(minHeight:44)}.buttonStyle(.plain).disabled(recording).accessibilityIdentifier("editor-save-draft")
                            saveButton(u,compact:true).frame(width:max(90,210*u))
                        }.padding(.horizontal,33*u).padding(.bottom,12*u)
                    }
                }.foregroundStyle(ink)
            }
        }
        .sheet(item:$sheet) {item in if item == .tags {tagSheet} else {artworkSheet}}
        .overlay {
            if showLink{
                ZStack{
                    Color.black.opacity(0.43).ignoresSafeArea().onTapGesture{showLink=false}
                    VStack(alignment:.leading,spacing:16){
                        Text("Link").font(.title2).foregroundStyle(ink)
                        TextField("https://",text:$linkText).textInputAutocapitalization(.never).keyboardType(.URL).textFieldStyle(.roundedBorder).accessibilityIdentifier("editor-link-url")
                        HStack{Button("Cancel"){showLink=false;linkSlashRange=nil;linkSlashSource=nil};Spacer();Button("Apply"){if validToken(linkSlashRange,source:linkSlashSource),onApplyStyle("link",linkText,linkSlashRange){showLink=false;linkSlashRange=nil;linkSlashSource=nil;writingFocusRequest+=1}}.disabled(!validURL)}
                    }.padding(22).background(surface,in:RoundedRectangle(cornerRadius:24)).padding(24)
                }
            }else if confirmDeleteAttachment {
                NotesDecisionCard(title:"Remove attachment?",message:"Only the copy attached to this draft is removed.",confirm:"Remove",cancel:"Cancel",destructive:true,action:{
                    if let id=pendingAttachment{onRemoveAttachment(id)};pendingAttachment=nil;confirmDeleteAttachment=false
                },dismiss:{pendingAttachment=nil;confirmDeleteAttachment=false})
            } else if confirmDeleteTask {
                NotesDecisionCard(title:"Delete task?",message:"This removes the task from this draft.",confirm:"Delete",cancel:"Cancel",destructive:true,action:{
                    if let id=pendingTask{onDeleteTask(id)};pendingTask=nil;confirmDeleteTask=false
                },dismiss:{pendingTask=nil;confirmDeleteTask=false})
            }
        }
        .toolbar {
            ToolbarItemGroup(placement:.keyboard) {
                Spacer()
                Button("Done"){endEditing()}.accessibilityIdentifier("editor-keyboard-done")
            }
        }
    }
    private var editorScene:some View {
        Canvas {context,size in
            guard size.width>0,size.height>0 else{return}
            let art=context.resolve(Image(prefix+"editor_scene"))
            let fit=min(size.width/934,size.height/1684)
            let deskStart:CGFloat=dark ? 1028:1090
            let src:[CGFloat]=[0,350,deskStart,1345,1684]
            // Keep leaves and desk contiguous at any mobile ratio. Only the
            // uninterrupted blank writing surface receives surplus height.
            let dst:[CGFloat]=[0,350*fit,max(350*fit,size.height-(1684-deskStart)*fit),size.height-339*fit,size.height]
            for i in 0..<4 {
                let h=dst[i+1]-dst[i]
                guard h>0 else{continue}
                var layer=context
                layer.clip(to:Path(CGRect(x:0,y:dst[i],width:size.width,height:h)),style:FillStyle(antialiased:false))
                let sy=h/(src[i+1]-src[i])
                layer.draw(art,in:CGRect(x:0,y:dst[i]-src[i]*sy,width:size.width,height:1684*sy))
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
    private func endEditing() {
        titleFocused=false;taskFocused=false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }
    private func noteHeader(_ u:CGFloat)->some View {
        HStack(spacing:14*u) {
            circle("arrow.left",u,"Back",id:"editor-cancel"){endEditing();onCancel()}
            Image(prefix+"leaf").resizable().scaledToFit().frame(width:60*u,height:75*u).accessibilityHidden(true)
            txt("Grapsee Notes",32,u,bold:true).lineLimit(1).minimumScaleFactor(0.62)
            Spacer(minLength:0)
            circle("tag",u,"Manage tags",id:"editor-tags"){endEditing();sheet = .tags}
            circle(draft.favorite ? "star.fill":"star",u,draft.favorite ? "Remove favorite":"Favorite",id:"editor-favorite"){draft.favorite.toggle()}
                .foregroundColor(draft.favorite ? gold:ink).accessibilityAddTraits(draft.favorite ? .isSelected:[])
            moreMenu(u)
        }.padding(.horizontal,-16*u)
    }
    private func checklistHeader(_ u:CGFloat)->some View {
        HStack(spacing:17*u) {
            circle("arrow.left",u,"Back",id:"editor-cancel"){endEditing();onCancel()}
            if dark {Rectangle().fill(gold).frame(width:1,height:42*u)}
            else {icon("checkmark.square",u,47).foregroundColor(gold)}
            txt("Checklist",36,u,bold:true).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength:0)
            if dark {saveButton(u,compact:true);moreMenu(u)}
            else {moreMenu(u);saveButton(u,compact:true)}
        }.padding(.horizontal,-20*u)
    }
    private func moreMenu(_ u:CGFloat)->some View {
        Menu {
            Button {endEditing();onSaveDraft()} label:{Label("Save Draft",systemImage:"doc")}.disabled(recording)
            Button {draft.pinned.toggle()} label:{Label(draft.pinned ? "Unpin":"Pin",systemImage:draft.pinned ? "pin.slash":"pin")}
            if checklist {Button {draft.favorite.toggle()} label:{Label(draft.favorite ? "Remove favorite":"Favorite",systemImage:"star")}}
            Button {endEditing();sheet = .tags} label:{Label("Tags",systemImage:"tag")}
            Menu("Folder") {folderChoices}
            Button {endEditing();sheet = .artwork} label:{Label("Note artwork",systemImage:"photo")}
            if !checklist {Button {endEditing();onFormat(.checklist)} label:{Label("Edit as checklist",systemImage:"checklist")}}
            if draft.original != nil {
                Button(role:.destructive){endEditing();onDelete()}label:{Label("Delete note",systemImage:"trash")}
            }
        } label:{icon("ellipsis",u,35).frame(width:78*u,height:78*u).background(plate(.circle)).contentShape(Rectangle())}
        .buttonStyle(.plain).accessibilityLabel("More options").accessibilityIdentifier("editor-more")
    }
    private func titleField(_ u:CGFloat)->some View {
        TextField(checklist ? "Untitled Checklist":"Untitled Note",text:$draft.title)
            .font(f(checklist ? 55:60,u,bold:true)).foregroundStyle(ink)
            .lineLimit(1).minimumScaleFactor(0.55).focused($titleFocused)
            .accessibilityLabel("Note title").accessibilityIdentifier("note-title")
            .padding(.top,29*u).padding(.horizontal,checklist ? 0:20*u)
    }
    private var folderChoices:some View {
        Group {
            Button {draft.folderId=nil} label:{Label("Inbox",systemImage:draft.folderId==nil ? "checkmark":"tray")}
            ForEach(folders){folder in
                Button {draft.folderId=folder.id} label:{Label(folder.name,systemImage:draft.folderId==folder.id ? "checkmark":"folder")}
                    .accessibilityIdentifier("editor-folder-"+folder.id)
            }
        }
    }
    private func folderMenu(_ u:CGFloat,compact:Bool=false)->some View {
        Menu {folderChoices} label:{
            HStack(spacing:9*u){icon("folder",u,31);txt(folderName,25,u).lineLimit(1);icon("chevron.down",u,20)}
                .padding(.horizontal,compact ? 14*u:0).padding(.vertical,compact ? 9*u:0)
                .background {if compact{Capsule().fill(surface.opacity(0.6)).overlay(Capsule().stroke(gold.opacity(0.2),lineWidth:0.8))}}
        }.buttonStyle(.plain).accessibilityLabel("Folder, "+folderName).accessibilityIdentifier("editor-folder")
    }
    private func dateBadge(_ u:CGFloat,compact:Bool=false)->some View {
        HStack(spacing:13*u){icon("calendar",u,32);txt(date,24,u).lineLimit(1).minimumScaleFactor(0.7)}
            .padding(.horizontal,compact ? 14*u:0).padding(.vertical,compact ? 9*u:0)
            .background {if compact{Capsule().fill(surface.opacity(0.6)).overlay(Capsule().stroke(gold.opacity(0.2),lineWidth:0.8))}}
            .accessibilityLabel("Updated "+date)
    }
    private func noteMetadata(_ u:CGFloat)->some View {
        HStack(spacing:37*u) {
            dateBadge(u)
            Rectangle().fill(gold.opacity(0.8)).frame(width:1,height:34*u)
            folderMenu(u)
            Spacer(minLength:0)
        }.padding(.horizontal,20*u)
    }
    private func checklistMetadata(_ u:CGFloat)->some View {
        let assigned=tags.filter{draft.tags.contains($0.id)}
        return ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:23*u) {
                if !dark || draft.folderId != nil {folderMenu(u,compact:true)}
                dateBadge(u,compact:!dark || draft.folderId != nil || !assigned.isEmpty)
                ForEach(assigned){tag in
                    Button {sheet = .tags} label:{HStack(spacing:8*u){icon("tag",u,27);txt(tag.name,24,u)}.padding(.horizontal,14*u).padding(.vertical,9*u).background(Capsule().fill(surface.opacity(0.6)).overlay(Capsule().stroke(gold.opacity(0.2),lineWidth:0.8)))}
                        .buttonStyle(.plain).accessibilityIdentifier("editor-tag-"+tag.id)
                }
            }
        }
    }
    private func divider(_ u:CGFloat)->some View {
        HStack(spacing:16*u){
            Rectangle().fill(gold).frame(height:max(0.6,2*u))
            Image(prefix+"editor_leaf_divider").resizable().scaledToFit().frame(width:40*u,height:34*u).accessibilityHidden(true)
            Rectangle().fill(LinearGradient(colors:[gold,gold.opacity(0.2)],startPoint:.leading,endPoint:.trailing)).frame(height:max(0.6,2*u))
        }.padding(.vertical,6*u)
    }
    private func animate(_ action:()->Void){withAnimation(reduceMotion ? nil:.easeInOut(duration:0.24),action)}
    private func writingControls(_ u:CGFloat)->some View{
        HStack {
            Button{
                if commandOpen{closeCommands()}else{slashRange=nil;commandQuery="";animate{commandOpen=true}}
            }label:{icon(commandOpen ? "xmark":"plus",u,32).frame(width:44,height:44).background(Circle().stroke(gold.opacity(0.35),lineWidth:0.8))}
            .buttonStyle(.plain).accessibilityLabel(commandOpen ? "Close commands":"Insert or format").accessibilityIdentifier("editor-commands")
            if recording{Button{endEditing();onVoice()}label:{Label("Stop recording",systemImage:"stop.circle.fill").font(.subheadline)}.accessibilityIdentifier("editor-stop-recording")}
            Spacer()
        }.foregroundStyle(gold)
    }
    private var results:[WritingCommand]{
        let q=commandQuery.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return WritingCommands.all.filter{cmd in
            if cmd.id=="checklist-toolbar-add" && !checklist{return false}
            if cmd.id=="editor-checklist" && checklist{return false}
            if cmd.id=="editor-undo" && (!canUndo || slashRange != nil){return false}
            if cmd.id=="editor-redo" && (!canRedo || slashRange != nil){return false}
            if q.isEmpty{return true}
            return q.split(separator:" ").allSatisfy{cmd.search.contains($0)}
        }
    }
    private func active(_ command:WritingCommand)->Bool{
        guard let key=command.key,let value=command.value,!value.isEmpty else{return false}
        let selection=draft.selection
        if selection.length==0{return (draft.typingStyles[key] ?? RichTextCore.styles(at:selection.location,body:draft.body,runs:draft.richRuns)[key])==value}
        let range=RichTextCore.paragraphKeys.contains(key) ? RichTextCore.paragraphRange(selection,in:draft.body):selection
        return RichTextCore.covers(draft.richRuns,key:key,value:value,range:range)
    }
    private func commandPalette(_ u:CGFloat,height h:CGFloat)->some View{
        return VStack(alignment:.leading,spacing:4){
            HStack{
                Image(systemName:"magnifyingglass")
                TextField("Search commands",text:$commandQuery).font(.body).focused($commandFocused).accessibilityIdentifier("editor-command-search")
                Button{closeCommands()}label:{Image(systemName:"xmark").frame(width:44,height:44)}.buttonStyle(.plain).accessibilityLabel("Close commands")
            }.padding(.horizontal,12)
            if results.isEmpty{Text("No matching commands").font(.footnote).foregroundStyle(tertiary).padding(12)}
            else{ScrollView{LazyVStack(alignment:.leading,spacing:0){
                ForEach(results){cmd in
                    Button{execute(cmd)}label:{
                        HStack(spacing:12){
                            if let swatch=cmd.sample{Circle().fill(Color(uiColor:swatch)).overlay(Circle().stroke(gold.opacity(0.3),lineWidth:0.6)).frame(width:24,height:24)}
                            else{Image(systemName:cmd.icon).frame(width:24)}
                            VStack(alignment:.leading,spacing:2){Text(cmd.title).font(.body);Text(cmd.group+(cmd.sample != nil ? " · "+(cmd.value ?? ""):"")).font(.caption2).foregroundStyle(tertiary)}
                            Spacer()
                            if active(cmd){Image(systemName:"checkmark").foregroundStyle(gold)}
                        }.frame(minHeight:44).padding(.horizontal,12).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(checklist && unsupportedSelection && cmd.key != nil).accessibilityIdentifier(cmd.id).accessibilityAddTraits(active(cmd) ? .isSelected:[])
                }
            }}.scrollDismissesKeyboard(.never)}
        }.padding(8).background(surface,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).stroke(gold.opacity(0.5),lineWidth:0.7))
        .transition(.modifier(active:WritingReveal(progress:0,height:h),identity:WritingReveal(progress:1,height:h)))
        .frame(height:h).shadow(color:.black.opacity(dark ? 0.3:0.12),radius:8,y:4)
    }
    private func closeCommands(restore:Bool=true){
        commandFocused=false
        if restore {suppressedSlashStart=slashRange?.location}
        slashRange=nil;slashSource=nil;animate{commandOpen=false}
        if restore{writingFocusRequest+=1}
    }
    private func slash(_ range:NSRange?,_ query:String){
        if let range {
            guard range.location != suppressedSlashStart else{return}
            slashRange=range;slashSource="/"+query;commandQuery=query
            if !commandOpen{animate{commandOpen=true}}
        } else {
            suppressedSlashStart=nil
            if slashRange != nil{closeCommands(restore:false)}
        }
    }
    private func validToken(_ range:NSRange?,source:String?)->Bool{
        guard let range=range else{return true}
        let body=draft.body as NSString
        guard range.location>=0,range.location<=body.length,range.length>0,range.length<=body.length-range.location,
              draft.selection.length==0,draft.selection.location==NSMaxRange(range),let source=source else{return false}
        return body.substring(with:range)==source
    }
    private func execute(_ cmd:WritingCommand){
        let token=slashRange,source=slashSource
        guard validToken(token,source:source) else{closeCommands(restore:false);return}
        guard !checklist || !unsupportedSelection || (cmd.key==nil && token==nil && cmd.id != "format-link") else{closeCommands(restore:false);return}
        if let key=cmd.key,let value=cmd.value {
            // Core verifies the same current slash range, removes only that
            // literal token and applies formatting in ONE history transaction.
            let accepted=onApplyStyle(key,value,token)
            closeCommands(restore:false);if accepted{writingFocusRequest+=1};return
        }
        if cmd.id=="format-link" {
            linkSlashRange=token;linkSlashSource=source
            closeCommands(restore:false);linkText="";showLink=true;return
        }
        if cmd.id=="editor-checklist" {
            let accepted=onApplyStyle("list","checklist",token)
            closeCommands(restore:false);if accepted{endEditing()};return
        }
        if cmd.id=="editor-undo" || cmd.id=="editor-redo" {
            guard token==nil else{return}
        } else if token != nil {
            guard onApplyStyle("handoff","",token) else{closeCommands(restore:false);return}
        }
        closeCommands(restore:false)
        switch cmd.id{
        case "checklist-toolbar-add":taskFocused=true
        case "editor-attach":endEditing();onAttach()
        case "editor-image":endEditing();onImage()
        case "editor-scan":endEditing();onScan()
        case "editor-voice":endEditing();onVoice()
        case "editor-undo":onUndo();writingFocusRequest+=1
        case "editor-redo":onRedo();writingFocusRequest+=1
        default:break
        }
    }
    private func beginWriting(_ field:String){
        if lastWritingField != field,slashRange != nil{closeCommands(restore:false)}
        lastWritingField=field
    }
    private var noteBodyBinding:Binding<String>{Binding(get:{draft.body},set:{draft.replaceText($0)})}
    private func noteWriting(_ u:CGFloat,_ height:CGFloat)->some View {
        ZStack(alignment:.topLeading) {
            EditorTextSurface(text:noteBodyBinding,selection:$draft.selection,font:nativeFont(36,u),ink:UIColor(ink),identifier:"note-body",richRuns:draft.richRuns,onSlash:slash,focusRequest:lastWritingField=="note-body" ? writingFocusRequest:0,
                              onBegin:{focusedBody=true;beginWriting("note-body")},onEnd:{focusedBody=false})
                .frame(height:max(220,height))
            if draft.body.isEmpty {
                txt("Start writing your note…",37,u).italic().foregroundColor(tertiary)
                    .padding(.top,2*u).allowsHitTesting(false).accessibilityHidden(true)
            }
        }.padding(.horizontal,5*u).padding(.top,15*u)
    }
    private func saveButton(_ u:CGFloat,compact:Bool=false)->some View {
        Button{endEditing();onSave()}label:{
            HStack(spacing:15*u){icon("checkmark",u,39);txt("Save",35,u,bold:true).lineLimit(1)}
                .frame(maxWidth:compact ? 201*u:.infinity).frame(height:compact ? 78*u:94*u)
                .foregroundColor(dark ? rgb(0xffedce):.white).background(plate(.save,true)).contentShape(Capsule())
        }.buttonStyle(.plain).disabled(!valid).accessibilityIdentifier("editor-save")
    }
    private func checklistContent(_ u:CGFloat)->some View {
        VStack(alignment:.leading,spacing:10*u) {
            if !dark || !draft.intro.isEmpty {introEditor(u)}
            else {Capsule().fill(gold.opacity(0.85)).frame(width:96*u,height:5*u).padding(.vertical,10*u)}
            ForEach(draft.tasks){task in taskRow(task,u)}
            HStack(spacing:22*u) {
                Button{addTask()}label:{
                    icon("plus",u,32).frame(width:53*u,height:53*u)
                        .background(RoundedRectangle(cornerRadius:17*u).fill(gold.opacity(0.23)))
                }.buttonStyle(.plain).accessibilityIdentifier("checklist-add")
                TextField(dark ? "Add a checklist item…":"Add a task…",text:$draftTask)
                    .font(f(33,u)).italic().focused($taskFocused).submitLabel(.done).onSubmit{addTask()}
                    .accessibilityIdentifier("checklist-task-input")
            }.padding(.top,15*u)
        }.padding(.horizontal,12*u).padding(.top,12*u)
    }
    private func addTask() {
        let value=draftTask.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.isEmpty {taskFocused=true;return}
        onAddTask(value)
        draftTask=""
        taskFocused=true
    }
    private func introEditor(_ u:CGFloat)->some View {
        HStack(alignment:.top,spacing:15*u) {
            RoundedRectangle(cornerRadius:1).fill(gold).frame(width:2,height:46*u)
            ZStack(alignment:.topLeading) {
                EditorTextSurface(text:$draft.intro,selection:introSelection,font:nativeFont(31,u),ink:UIColor(ink),identifier:"checklist-intro",scrollable:false,richRuns:introRichRuns,onSlash:{range,query in slash(range.flatMap{draft.canonicalRangeForIntroSelection($0)},query)},focusRequest:lastWritingField=="checklist-intro" ? writingFocusRequest:0,onBegin:{beginWriting("checklist-intro")})
                    .frame(minHeight:46*u)
                if draft.intro.isEmpty{txt("Add a checklist description…",30,u).italic().foregroundColor(tertiary).allowsHitTesting(false).accessibilityHidden(true)}
            }
        }.padding(.vertical,20*u)
    }
    private var introRichRuns:[RichRun]{
        var offset=0,result:[RichRun]=[]
        for line in draft.intro.components(separatedBy:"\n"){
            let local=NSRange(location:offset,length:line.utf16.count)
            if let source=draft.canonicalRangeForIntroSelection(local){
                result += NotesRichDisplay.project(draft.richRuns,onto:source).map{RichRun(start:$0.start+offset,end:$0.end+offset,key:$0.key,value:$0.value)}
            }
            offset += local.length+1
        }
        return result
    }
    private var introSelection:Binding<NSRange> {
        Binding(get:{introLocalSelection},set:{range in
            introLocalSelection=range
            guard let mapped=draft.canonicalRangeForIntroSelection(range) else {unsupportedSelection=true;return}
            unsupportedSelection=false;draft.selection=mapped
        })
    }
    private func taskSelection(_ task:EditorTask)->Binding<NSRange> {
        Binding(get:{
            guard let range=draft.taskTextRange(id:task.id) else{return NSRange(location:0,length:0)}
            let loc=min(max(0,draft.selection.location-range.location),range.length)
            return NSRange(location:loc,length:min(draft.selection.length,range.length-loc))
        },set:{range in
            guard let actual=draft.taskTextRange(id:task.id),range.location<=actual.length,range.length<=actual.length-range.location else{return}
            unsupportedSelection=false
            draft.selection=NSRange(location:actual.location+range.location,length:range.length)
        })
    }
    private func taskRow(_ task:EditorTask,_ u:CGFloat)->some View {
        VStack(spacing:5*u) {
            HStack(alignment:.top,spacing:25*u) {
                Button{onToggleTask(task.id)}label:{
                    ZStack {
                        Circle().strokeBorder(task.checked ? gold:tertiary,lineWidth:1.6).frame(width:49*u,height:49*u)
                        if task.checked {Circle().fill(rgb(dark ? 0x8a8040:0x788034)).frame(width:49*u,height:49*u);icon("checkmark",u,28).foregroundColor(.white)}
                    }.frame(minWidth:32,minHeight:32).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(task.checked ? "Mark incomplete":"Mark complete").accessibilityIdentifier("checklist-toggle-"+String(task.id)).accessibilityAddTraits(task.checked ? .isSelected:[])
                EditorTextSurface(text:Binding(get:{draft.tasks.first{$0.id==task.id}?.text ?? task.text},set:{onEditTask(task.id,$0)}),selection:taskSelection(task),font:nativeFont(34,u),ink:UIColor(task.checked ? tertiary:ink),identifier:"checklist-task-"+String(task.id),scrollable:false,struck:task.checked,richRuns:draft.taskTextRange(id:task.id).map{NotesRichDisplay.project(draft.richRuns,onto:$0)} ?? [],onSlash:{range,query in let mapped=range.flatMap{local in draft.taskTextRange(id:task.id).map{NSRange(location:$0.location+local.location,length:local.length)}};slash(mapped,query)},focusRequest:lastWritingField=="checklist-task-"+String(task.id) ? writingFocusRequest:0,onBegin:{beginWriting("checklist-task-"+String(task.id))})
                    .frame(minHeight:55*u)
                taskGrip(task,u)
            }
            if !dark {Rectangle().fill(gold.opacity(0.16)).frame(height:0.7).padding(.leading,77*u)}
        }.padding(.vertical,10*u)
        .onDrop(of:[taskDragType],isTargeted:nil){providers in
            guard let item=providers.first else{return false}
            _=item.loadDataRepresentation(forTypeIdentifier:taskDragType.identifier){data,_ in
                guard let data=data,let value=String(data:data,encoding:.utf8),let from=Int(value) else{return}
                DispatchQueue.main.async {
                    if draft.tasks.contains(where:{$0.id==from}) && draft.tasks.contains(where:{$0.id==task.id}) && from != task.id{onMoveTask(from,task.id)}
                }
            }
            return true
        }
    }
    private var taskDragType:UTType{UTType(exportedAs:"com.grapsee.notes.checklist-task")}
    private func taskGrip(_ task:EditorTask,_ u:CGFloat)->some View {
        let list=draft.tasks
        let index=list.firstIndex{$0.id==task.id} ?? 0
        return Menu {
            Button("Move up"){if index>0{onMoveTask(task.id,list[index-1].id)}}.disabled(index==0).accessibilityIdentifier("checklist-move-up-"+String(task.id))
            Button("Move down"){if index+1<list.count{onMoveTask(task.id,list[index+1].id)}}.disabled(index+1>=list.count).accessibilityIdentifier("checklist-move-down-"+String(task.id))
            Button("Delete task",role:.destructive){pendingTask=task.id;confirmDeleteTask=true}
        } label:{
            VStack(spacing:5*u){ForEach(0..<3){_ in HStack(spacing:5*u){Circle().frame(width:5*u,height:5*u);Circle().frame(width:5*u,height:5*u)}}}
                .foregroundColor(tertiary).frame(width:42*u,height:53*u).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Reorder task").accessibilityIdentifier("checklist-reorder-"+String(task.id))
        .onDrag{
            let provider=NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier:taskDragType.identifier,visibility:.ownProcess){completion in
                completion(Data(String(task.id).utf8),nil);return nil
            }
            return provider
        }
    }
    @ViewBuilder private func attachmentList(_ u:CGFloat)->some View {
        if !draft.attachments.isEmpty {
            txt("Attachments",31,u,bold:true)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:10*u) {
                ForEach(draft.attachments){item in
                    Button{endEditing();onViewAttachment(item)}label:{
                        VStack(alignment:.leading,spacing:8*u){
                            icon("doc",u,35).foregroundColor(gold)
                            txt(item.name,21,u).lineLimit(2)
                            txt(ByteCountFormatter.string(fromByteCount:Int64(item.byteCount),countStyle:.file),18,u).foregroundColor(tertiary)
                        }.padding(12*u).frame(maxWidth:.infinity,alignment:.leading).background(RoundedRectangle(cornerRadius:15*u).fill(surface.opacity(0.83)).overlay(RoundedRectangle(cornerRadius:15*u).stroke(gold.opacity(0.35))))
                    }.buttonStyle(.plain).accessibilityIdentifier("editor-attachment-"+item.id)
                    .contextMenu {Button("Remove attachment",role:.destructive){pendingAttachment=item.id;confirmDeleteAttachment=true}}
                }
            }
        }
    }
    private var tagSheet:some View {
        VStack(alignment:.leading,spacing:15) {
            Text("Note Tags").font(.system(.title2,design:.serif))
            if tags.isEmpty{Text("No tags yet. Create tags from the Tags page.").foregroundColor(tertiary)}
            ScrollView {
                ForEach(tags){tag in
                    Button {
                        if draft.tags.contains(tag.id){draft.tags.removeAll{$0==tag.id}}
                        else{draft.tags.append(tag.id)}
                    } label:{HStack{Text(tag.name);Spacer();Image(systemName:draft.tags.contains(tag.id) ? "checkmark.square.fill":"square")}}
                    .buttonStyle(.plain).padding(.vertical,9).accessibilityIdentifier("editor-tag-"+tag.id)
                }
            }
            Button("Done"){sheet=nil}.frame(maxWidth:.infinity).padding(10)
                .background(Capsule().fill(gold.opacity(0.22))).accessibilityIdentifier("editor-tags-done")
        }.padding(24).foregroundColor(ink).background(backdrop).presentationDetents([.medium,.large])
    }
    private var artworkSheet:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Note Artwork").font(.system(.title2,design:.serif))
            Text("Choose an artwork for your note cards. Automatic uses a stable decorative image.").font(.subheadline)
            Button {draft.artworkIndex=nil;sheet=nil} label:{HStack{Text("Automatic");Spacer();if draft.artworkIndex==nil{Image(systemName:"checkmark")}}.padding(12)}
                .buttonStyle(.plain).accessibilityIdentifier("editor-artwork-automatic")
            ScrollView {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12) {
                    ForEach(0..<10){index in
                        Button {draft.artworkIndex=index;sheet=nil} label:{
                            Image(prefix+"expand_thumb_"+String(index)).resizable().scaledToFill()
                                .frame(height:86).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:12))
                                .overlay(alignment:.topTrailing){if draft.artworkIndex==index {Image(systemName:"checkmark.circle.fill").padding(6)}}
                        }.buttonStyle(.plain).accessibilityLabel("Artwork "+String(index+1)).accessibilityIdentifier("editor-artwork-"+String(index))
                    }
                }
            }
        }.padding(24).foregroundColor(ink).background(backdrop).presentationDetents([.medium,.large])
    }
}
