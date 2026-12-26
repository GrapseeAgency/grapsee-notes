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
    static let notesListX = NSAttributedString.Key("GrapseeNotesListX")
    static let notesIndentLevel = NSAttributedString.Key("GrapseeNotesIndentLevel")
    static let notesQuoteX = NSAttributedString.Key("GrapseeNotesQuoteX")
    static let notesCodeBlock = NSAttributedString.Key("GrapseeNotesCodeBlock")
    static let notesCodeBlockX = NSAttributedString.Key("GrapseeNotesCodeBlockX")
    static let notesCallout = NSAttributedString.Key("GrapseeNotesCallout")
    static let notesCalloutX = NSAttributedString.Key("GrapseeNotesCalloutX")
}
// Matches the Android writer: parent numbering resumes after nested
// items, deeper counters reset, and plain/bulleted paragraphs break a run.
struct NotesWritingListCounter{
    private var levels=Array(repeating:0,count:5)
    mutating func next(kind:String?,level rawLevel:Int)->Int{
        guard kind=="numbered" else{levels=Array(repeating:0,count:5);return 0}
        let level=max(0,min(4,rawLevel))
        if level<4{for i in (level+1)...4{levels[i]=0}}
        levels[level]+=1;return levels[level]
    }
}
final class NotesWritingLayout:NSLayoutManager {
    /// Adjacent paragraphs with the same real callout level form one
    /// material/rail. This is layout metadata, never a serialized icon or
    /// prefix added to a user's writing.
    private func calloutGroup(at location:Int,in storage:NSAttributedString,source:NSString)->NSRange?{
        guard location>=0,location<source.length,storage.attribute(.notesCallout,at:location,effectiveRange:nil) as? UIColor != nil else{return nil}
        let offset=(storage.attribute(.notesCalloutX,at:location,effectiveRange:nil) as? NSNumber)?.doubleValue ?? 0
        func belongs(_ at:Int)->Bool{
            guard at>=0,at<source.length,storage.attribute(.notesCallout,at:at,effectiveRange:nil) as? UIColor != nil else{return false}
            return (storage.attribute(.notesCalloutX,at:at,effectiveRange:nil) as? NSNumber)?.doubleValue==offset
        }
        let paragraph=source.paragraphRange(for:NSRange(location:location,length:0))
        var start=paragraph.location,end=NSMaxRange(paragraph)
        while start>0{
            let prior=source.paragraphRange(for:NSRange(location:start-1,length:0))
            guard prior.location<start,belongs(prior.location) else{break}
            start=prior.location
        }
        while end<source.length{
            let next=source.paragraphRange(for:NSRange(location:end,length:0))
            guard next.location==end,next.length>0,belongs(next.location) else{break}
            end=NSMaxRange(next)
        }
        return NSRange(location:start,length:end-start)
    }
    override func drawBackground(forGlyphRange glyphs:NSRange,at origin:CGPoint){
        if let storage=textStorage,let ctx=UIGraphicsGetCurrentContext(),glyphs.length>0{
            let chars=characterRange(forGlyphRange:glyphs,actualGlyphRange:nil),full=storage.string as NSString
            if chars.location<full.length {
                var i=full.paragraphRange(for:NSRange(location:chars.location,length:0)).location,calloutThrough = -1
                while i<min(full.length,NSMaxRange(chars)){
                    let paragraph=full.paragraphRange(for:NSRange(location:i,length:0))
                    guard paragraph.length>0 else{break}
                    if i>=calloutThrough,let group=calloutGroup(at:i,in:storage,source:full),
                       let accent=storage.attribute(.notesCallout,at:group.location,effectiveRange:nil) as? UIColor{
                        calloutThrough=NSMaxRange(group)
                        let g=glyphRange(forCharacterRange:group,actualCharacterRange:nil)
                        if g.length>0,let container=textContainer(forGlyphAt:g.location,effectiveRange:nil){
                            let bounds=boundingRect(forGlyphRange:g,in:container),line=lineFragmentRect(forGlyphAt:g.location,effectiveRange:nil)
                            let left=CGFloat((storage.attribute(.notesCalloutX,at:group.location,effectiveRange:nil) as? NSNumber)?.doubleValue ?? 0)
                            let rect=CGRect(x:origin.x+left,y:origin.y+bounds.minY-3,width:max(0,line.maxX-left-2),height:bounds.height+6)
                            let path=UIBezierPath(roundedRect:rect,cornerRadius:7)
                            ctx.saveGState();ctx.setFillColor(accent.withAlphaComponent(0.105).cgColor);ctx.addPath(path.cgPath);ctx.fillPath()
                            ctx.setStrokeColor(accent.withAlphaComponent(0.28).cgColor);ctx.setLineWidth(0.7);ctx.addPath(path.cgPath);ctx.strokePath();ctx.restoreGState()
                        }
                    }
                    if let color=storage.attribute(.notesCodeBlock,at:i,effectiveRange:nil) as? UIColor{
                        let g=glyphRange(forCharacterRange:paragraph,actualCharacterRange:nil)
                        if g.length>0,let container=textContainer(forGlyphAt:g.location,effectiveRange:nil){
                            let bounds=boundingRect(forGlyphRange:g,in:container)
                            let line=lineFragmentRect(forGlyphAt:g.location,effectiveRange:nil)
                            let x=(storage.attribute(.notesCodeBlockX,at:i,effectiveRange:nil) as? NSNumber)?.doubleValue ?? 0
                            let left=CGFloat(x)
                            let rect=CGRect(x:origin.x+left,y:origin.y+bounds.minY-2,width:max(0,line.maxX-left-2),height:max(0,bounds.height+4))
                            ctx.saveGState();ctx.setFillColor(color.cgColor);ctx.addPath(UIBezierPath(roundedRect:rect,cornerRadius:5).cgPath);ctx.fillPath();ctx.restoreGState()
                        }
                    }
                    i=NSMaxRange(paragraph)
                }
            }
        }
        // UIKit's selection and explicit inline highlight draws on top of the
        // paragraph-wide material rather than being obscured by it.
        super.drawBackground(forGlyphRange:glyphs,at:origin)
    }
    override func drawGlyphs(forGlyphRange glyphs:NSRange,at origin:CGPoint){
        super.drawGlyphs(forGlyphRange:glyphs,at:origin)
        guard let storage=textStorage,let ctx=UIGraphicsGetCurrentContext(),glyphs.length>0 else{return}
        let chars=characterRange(forGlyphRange:glyphs,actualGlyphRange:nil),full=storage.string as NSString
        guard chars.location<full.length else{return}
        let first=full.paragraphRange(for:NSRange(location:chars.location,length:0)).location
        var i=first
        if (storage.attribute(.notesList,at:first,effectiveRange:nil) as? String)=="numbered"{
            while i>0{
                let prior=full.paragraphRange(for:NSRange(location:i-1,length:0))
                guard prior.location<i,(storage.attribute(.notesList,at:prior.location,effectiveRange:nil) as? String)=="numbered" else{break}
                i=prior.location
            }
        }
        var counter=NotesWritingListCounter(),calloutThrough = -1
        while i<min(full.length,NSMaxRange(chars)){
            let p=full.paragraphRange(for:NSRange(location:i,length:0))
            guard p.length>0 else{break}
            let list=storage.attribute(.notesList,at:i,effectiveRange:nil) as? String
            let level=(storage.attribute(.notesIndentLevel,at:i,effectiveRange:nil) as? NSNumber)?.intValue ?? 0
            let number=counter.next(kind:list,level:level)
            if i>=first{
                let glyph=glyphIndexForCharacter(at:i)
                let line=lineFragmentUsedRect(forGlyphAt:glyph,effectiveRange:nil)
                let x=origin.x+line.minX,y=origin.y+line.minY
                let ink=storage.attribute(.foregroundColor,at:i,effectiveRange:nil) as? UIColor ?? .label
                if i>=calloutThrough,let group=calloutGroup(at:i,in:storage,source:full),
                   let accent=storage.attribute(.notesCallout,at:group.location,effectiveRange:nil) as? UIColor{
                    calloutThrough=NSMaxRange(group)
                    let g=glyphRange(forCharacterRange:group,actualCharacterRange:nil)
                    if g.length>0,let container=textContainer(forGlyphAt:g.location,effectiveRange:nil){
                        let bounds=boundingRect(forGlyphRange:g,in:container),firstLine=lineFragmentUsedRect(forGlyphAt:g.location,effectiveRange:nil)
                        let left=CGFloat((storage.attribute(.notesCalloutX,at:group.location,effectiveRange:nil) as? NSNumber)?.doubleValue ?? 0)
                        ctx.saveGState();ctx.setFillColor(accent.withAlphaComponent(0.78).cgColor)
                        ctx.fill(CGRect(x:origin.x+left+3,y:origin.y+bounds.minY,width:2,height:max(firstLine.height,bounds.height)))
                        ctx.restoreGState()
                        if let glyph=UIImage(systemName:"lightbulb")?.withTintColor(accent,renderingMode:.alwaysOriginal){
                            let size=min(19,max(13,firstLine.height*0.88))
                            glyph.draw(in:CGRect(x:origin.x+left+9,y:origin.y+firstLine.midY-size/2,width:size,height:size))
                        }
                    }
                }
                if let list{
                    let mark=list=="numbered" ? String(number)+".":"•"
                    let font=storage.attribute(.font,at:i,effectiveRange:nil) as? UIFont ?? .preferredFont(forTextStyle:.body)
                    let markerX=(storage.attribute(.notesListX,at:i,effectiveRange:nil) as? NSNumber).map{origin.x+CGFloat($0.doubleValue)} ?? (x-27)
                    (mark as NSString).draw(at:CGPoint(x:markerX,y:y),withAttributes:[.font:font,.foregroundColor:ink])
                }
                if storage.attribute(.notesQuote,at:i,effectiveRange:nil) as? Bool == true{
                    let quoteX=(storage.attribute(.notesQuoteX,at:i,effectiveRange:nil) as? NSNumber).map{origin.x+CGFloat($0.doubleValue)} ?? (x-12)
                    let paragraphGlyphs=glyphRange(forCharacterRange:p,actualCharacterRange:nil)
                    let height=textContainer(forGlyphAt:glyph,effectiveRange:nil).map{boundingRect(forGlyphRange:paragraphGlyphs,in:$0).height} ?? line.height
                    ctx.saveGState();ctx.setFillColor(ink.withAlphaComponent(0.45).cgColor);ctx.fill(CGRect(x:quoteX,y:y,width:2,height:max(line.height,height)));ctx.restoreGState()
                }
            }
            i=NSMaxRange(p)
        }
    }
}
private func notesCaretExpandAnimation()->CAKeyframeAnimation{
    let pulse=CAKeyframeAnimation(keyPath:"transform.scale.y")
    pulse.values=[1.0,0.22,1.0]
    pulse.keyTimes=[0,0.5,1]
    pulse.timingFunctions=[CAMediaTimingFunction(name:.easeInEaseOut),CAMediaTimingFunction(name:.easeInEaseOut)]
    // Shared Android/iPhone motion: two 750 ms eased vertical legs,
    // with a visible stem throughout and no abrupt dwell or opacity change.
    pulse.duration=1.5;pulse.repeatCount = .infinity
    return pulse
}
final class NotesWritingView:UITextView {
    private let writingCaret=UIView()
    private let animationKey="grapsee.caret.expand"
    private var shown=false
    private var scheduledIdle:DispatchWorkItem?
    private var observing=false
    private var suspended=false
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
        !suspended && window != nil && UIApplication.shared.applicationState == .active &&
        (window?.windowScene == nil || window?.windowScene?.activationState == .foregroundActive) &&
        isFirstResponder && selectedRange.length==0 && markedTextRange==nil && selectedTextRange != nil
    }
    override func layoutSubviews(){super.layoutSubviews();refreshCaret()}
    @objc private func caretEnvironmentChanged(_ notification:Notification){
        if notification.name==UIApplication.didBecomeActiveNotification{suspended=false}
        refreshCaret(activity:true)
    }
    @objc private func caretWillResign(_ notification:Notification){
        suspended=true;stopIdle();writingCaret.isHidden=true;shown=false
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
            self.writingCaret.layer.add(notesCaretExpandAnimation(),forKey:self.animationKey)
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
            let h=max(base.height,(typingAttributes[.font] as? UIFont)?.lineHeight ?? 22)*1.20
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
// The title and task entry remain native single-line inputs (including
// Return, IME, accessibility and selection handles), but use the same
// vertically expanding caret as the rich writing surface.
private final class NotesWritingField:UITextField{
    private let pulseView=UIView()
    private var pending:DispatchWorkItem?
    private var generation=0
    private var showing=false
    private var observing=false
    private var suspended=false
    var writingInk:UIColor = .label
    private var eligible:Bool{
        !suspended && window != nil && UIApplication.shared.applicationState == .active &&
        (window?.windowScene == nil || window?.windowScene?.activationState == .foregroundActive) &&
        isFirstResponder && markedTextRange==nil && selectedTextRange?.isEmpty==true
    }
    override func didMoveToWindow(){
        super.didMoveToWindow()
        if window != nil && !observing{
            observing=true
            let center=NotificationCenter.default
            center.addObserver(self,selector:#selector(environmentChanged(_:)),name:UIAccessibility.reduceMotionStatusDidChangeNotification,object:nil)
            center.addObserver(self,selector:#selector(environmentChanged(_:)),name:UIApplication.didBecomeActiveNotification,object:nil)
            center.addObserver(self,selector:#selector(willResign(_:)),name:UIApplication.willResignActiveNotification,object:nil)
        }
        refreshCaret(activity:true)
    }
    deinit{pending?.cancel();NotificationCenter.default.removeObserver(self)}
    @objc private func environmentChanged(_ n:Notification){
        if n.name==UIApplication.didBecomeActiveNotification{suspended=false}
        refreshCaret(activity:true)
    }
    @objc private func willResign(_ n:Notification){suspended=true;refreshCaret(activity:true)}
    private func stop(){
        generation &+= 1;pending?.cancel();pending=nil
        pulseView.layer.removeAnimation(forKey:"grapsee.fieldCaret.expand")
        pulseView.transform = .identity
    }
    private func schedule(){
        stop()
        guard eligible,!UIAccessibility.isReduceMotionEnabled else{return}
        let expected=generation
        let item=DispatchWorkItem{[weak self] in
            guard let self=self,self.generation==expected,self.eligible,!UIAccessibility.isReduceMotionEnabled else{return}
            self.pending=nil;self.pulseView.layer.add(notesCaretExpandAnimation(),forKey:"grapsee.fieldCaret.expand")
        }
        pending=item;DispatchQueue.main.asyncAfter(deadline:.now()+0.45,execute:item)
    }
    override func layoutSubviews(){super.layoutSubviews();refreshCaret()}
    func refreshCaret(activity:Bool=false){
        guard eligible,let selection=selectedTextRange else{
            stop();showing=false;pulseView.isHidden=true
            if tintColor != writingInk{tintColor=writingInk}
            return
        }
        if pulseView.superview==nil{pulseView.isUserInteractionEnabled=false;pulseView.accessibilityElementsHidden=true;addSubview(pulseView)}
        let base=super.caretRect(for:selection.start),height=min(max(base.height,font?.lineHeight ?? 22)*1.20,max(1,bounds.height-1))
        pulseView.bounds=CGRect(x:0,y:0,width:2,height:height);pulseView.center=CGPoint(x:base.midX,y:base.midY)
        pulseView.backgroundColor=writingInk;pulseView.isHidden=false
        bringSubviewToFront(pulseView)
        if tintColor != .clear{tintColor = .clear}
        if !showing || activity{schedule()}else if UIAccessibility.isReduceMotionEnabled{stop()}
        showing=true
    }
}
private struct NotesSingleLineField:UIViewRepresentable{
    @Binding var text:String
    @Binding var focused:Bool
    let placeholder:String
    let font:UIFont
    let ink:UIColor
    let placeholderInk:UIColor
    let caretInk:UIColor
    let identifier:String
    let label:String
    let returnKey:UIReturnKeyType
    var shrink:Bool=false
    var onBegin:()->Void={}
    var onEnd:()->Void={}
    var onSubmit:()->Void={}
    final class Coordinator:NSObject,UITextFieldDelegate{
        var owner:NotesSingleLineField
        var applying=false
        var lastPublishedText:String
        init(_ owner:NotesSingleLineField){self.owner=owner;lastPublishedText=owner.text}
        private func publish(_ field:UITextField){
            let value=field.text ?? ""
            guard !value.utf16.elementsEqual(lastPublishedText.utf16) else{return}
            lastPublishedText=value;owner.text=value
        }
        @objc func changed(_ field:NotesWritingField){
            field.refreshCaret(activity:true)
            if !applying,field.markedTextRange==nil{publish(field)}
        }
        func textFieldDidBeginEditing(_ textField:UITextField){
            owner.focused=true;owner.onBegin();(textField as? NotesWritingField)?.refreshCaret(activity:true)
        }
        func textFieldDidEndEditing(_ textField:UITextField){
            // Capture an actual final IME change, but never resurrect the
            // already-published text after Add cleared the SwiftUI entry.
            publish(textField);owner.focused=false;owner.onEnd()
            (textField as? NotesWritingField)?.refreshCaret(activity:true)
        }
        func textFieldDidChangeSelection(_ textField:UITextField){(textField as? NotesWritingField)?.refreshCaret(activity:true)}
        func textFieldShouldReturn(_ textField:UITextField)->Bool{
            if textField.markedTextRange != nil{return false}
            publish(textField);owner.onSubmit();return false
        }
    }
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIView(context:Context)->NotesWritingField{
        let field=NotesWritingField()
        field.delegate=context.coordinator;field.addTarget(context.coordinator,action:#selector(Coordinator.changed(_:)),for:.editingChanged)
        field.borderStyle = .none;field.backgroundColor = .clear;field.autocorrectionType = .default
        field.adjustsFontForContentSizeCategory=true
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        field.setContentHuggingPriority(.defaultLow,for:.horizontal)
        field.accessibilityIdentifier=identifier;field.accessibilityLabel=label;field.returnKeyType=returnKey
        field.writingInk=caretInk;field.font=font;field.textColor=ink;field.tintColor=caretInk
        return field
    }
    func updateUIView(_ field:NotesWritingField,context:Context){
        let c=context.coordinator;c.owner=self;c.applying=true;defer{c.applying=false}
        field.writingInk=caretInk
        if field.markedTextRange==nil{
            field.font=font;field.textColor=ink;field.returnKeyType=returnKey
            field.adjustsFontSizeToFitWidth=shrink;field.minimumFontSize=shrink ? font.pointSize*0.55:font.pointSize
            let hint=NSAttributedString(string:placeholder,attributes:[.font:font,.foregroundColor:placeholderInk])
            if field.attributedPlaceholder?.isEqual(to:hint) != true{field.attributedPlaceholder=hint}
            if !(field.text ?? "").utf16.elementsEqual(text.utf16){field.text=text;c.lastPublishedText=text}
        }
        if focused != field.isFirstResponder{
            let requested=focused
            DispatchQueue.main.async{
                guard field.window != nil,c.owner.focused==requested else{return}
                if requested && !field.isFirstResponder{field.becomeFirstResponder()}
                else if !requested && field.isFirstResponder{field.resignFirstResponder()}
            }
        }
        field.refreshCaret()
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:NotesWritingField,context:Context)->CGSize?{
        guard let width=proposal.width,width>0 else{return nil}
        return CGSize(width:width,height:max(44,ceil(font.lineHeight*1.2)+4))
    }
}
enum NotesRichDisplay {
    static func color(_ hex:String)->UIColor?{
        guard hex.count==7,hex.first=="#",let n=UInt32(hex.dropFirst(),radix:16) else{return nil}
        return UIColor(red:CGFloat((n>>16)&255)/255,green:CGFloat((n>>8)&255)/255,blue:CGFloat(n&255)/255,alpha:1)
    }
    static func linkInk(_ ink:UIColor)->UIColor{
        var white:CGFloat=0,alpha:CGFloat=0
        let lightInk:Bool
        if ink.getWhite(&white,alpha:&alpha){lightInk=white>0.5}
        else{
            var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0
            ink.getRed(&r,green:&g,blue:&b,alpha:&alpha);lightInk=(0.2126*r+0.7152*g+0.0722*b)>0.5
        }
        return lightInk ? UIColor(red:0.894,green:0.769,blue:0.486,alpha:1):UIColor(red:0.588,green:0.451,blue:0.180,alpha:1)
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
            if v["code"]=="true" || v["code-block"]=="true"{base = .monospacedSystemFont(ofSize:size,weight:.regular)}
            var traits=base.fontDescriptor.symbolicTraits
            if v["bold"]=="true" || v["heading"] != nil {traits.insert(.traitBold)};if v["italic"]=="true"{traits.insert(.traitItalic)}
            if let d=base.fontDescriptor.withSymbolicTraits(traits){base=UIFont(descriptor:d,size:size)}
            var a:[NSAttributedString.Key:Any]=[.font:base,.foregroundColor:v["color"].flatMap(color) ?? ink]
            if v["underline"]=="true"{a[.underlineStyle]=NSUnderlineStyle.single.rawValue}
            if struck || v["strike"]=="true"{a[.strikethroughStyle]=NSUnderlineStyle.single.rawValue}
            if let c=v["highlight"].flatMap(color){a[.backgroundColor]=c}
            if let link=v["link"],let url=URL(string:link){a[.link]=url;a[.underlineStyle]=NSUnderlineStyle.single.rawValue;if v["color"]==nil{a[.foregroundColor]=linkInk(ink)}}
            if v["code"]=="true" && a[.backgroundColor]==nil{a[.backgroundColor]=UIColor.secondarySystemFill}
            let p=NSMutableParagraphStyle();p.lineSpacing=3
            switch v["align"]{case "center":p.alignment = .center;case "right":p.alignment = .right;case "justify":p.alignment = .justified;default:p.alignment = .left}
            let metrics=UIFontMetrics(forTextStyle:.body)
            let level=max(0,min(4,Int(v["indent"] ?? "") ?? 0))
            a[.notesIndentLevel]=NSNumber(value:level)
            // Preserve four real levels while not narrowing accessibility text
            // to an unusable column on narrow handsets.
            var leading=CGFloat(level)*min(24,metrics.scaledValue(for:18))
            if v["callout"]=="true"{
                a[.notesCallout]=linkInk(ink);a[.notesCalloutX]=NSNumber(value:Double(leading))
                leading+=min(42,metrics.scaledValue(for:34));p.tailIndent = -9
                p.paragraphSpacingBefore=5;p.paragraphSpacing=5
            }
            if v["code-block"]=="true" {
                a[.notesCodeBlock]=ink.withAlphaComponent(0.085)
                a[.notesCodeBlockX]=NSNumber(value:Double(leading))
                leading+=min(13,metrics.scaledValue(for:9));p.tailIndent = -9
                p.paragraphSpacingBefore=5;p.paragraphSpacing=5
            }
            if v["quote"]=="true"{
                a[.notesQuote]=true;a[.notesQuoteX]=NSNumber(value:Double(leading))
                leading+=min(22,metrics.scaledValue(for:14))
            }
            if let list=v["list"]{
                a[.notesList]=list;a[.notesListX]=NSNumber(value:Double(leading))
                leading+=min(40,metrics.scaledValue(for:28))
            }
            p.firstLineHeadIndent=leading;p.headIndent=leading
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
        let glyphs=["bold":"bold","italic":"italic","underline":"underline","strike":"strikethrough","code":"chevron.left.forwardslash.chevron.right","font":"textformat","size":"textformat.size","heading":"textformat.size","align":"text.alignleft","list":"list.bullet","indent":"increase.indent","code-block":"chevron.left.forwardslash.chevron.right","callout":"lightbulb","quote":"quote.closing","clear":"eraser","color":"paintpalette","highlight":"highlighter"]
        var commands=richCommands.map{cmd in
            WritingCommand(id:cmd.id,title:cmd.label,group:cmd.category,icon:glyphs[cmd.key] ?? "textformat",key:cmd.key,value:cmd.value,sample:["color","highlight"].contains(cmd.key) ? NotesRichDisplay.color(cmd.value):nil)
        }
        for (id,title,group,glyph) in [("editor-checklist","Convert to checklist","Insert","checklist"),("checklist-toolbar-add","Add checklist task","Insert","plus"),("checklist-description","Add or edit description","Insert","text.alignleft"),("editor-attach","Attach file","Media","paperclip"),("editor-image","Insert image","Media","photo"),("editor-scan","Scan document","Media","viewfinder"),("editor-voice","Record or stop voice","Media","mic"),("editor-undo","Undo","History","arrow.uturn.backward"),("editor-redo","Redo","History","arrow.uturn.forward"),("format-link","Insert link","Text style","link"),("editor-remove-link","Remove link","Text style","link")]{commands.append(.init(id:id,title:title,group:group,icon:glyph))}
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
    var caretInk:UIColor?=nil
    var scrollable:Bool=true
    var struck:Bool=false
    var richRuns:[RichRun]=[]
    var onReplacement:((String,NSRange)->Void)?=nil
    var onStructuralInput:((NSRange,String)->Bool)?=nil
    var onSlash:((NSRange?,String)->Void)?=nil
    var focusRequest:Int=0
    var onContentHeight:((CGFloat)->Void)?=nil
    var onBegin:()->Void={}
    var onEnd:()->Void={}
    final class Coordinator:NSObject,UITextViewDelegate {
        var owner:EditorTextSurface
        var applying=false
        var lastFocus=0
        var lastContentHeight:CGFloat=0
        private var lastSlash:NSRange?
        private var replacement:(old:String,range:NSRange,expected:String)?
        init(_ owner:EditorTextSurface){self.owner=owner}
        private func clearSlash(){
            guard lastSlash != nil else{return}
            lastSlash=nil;owner.onSlash?(nil,"")
        }
        func textView(_ view:UITextView,shouldChangeTextIn range:NSRange,replacementText text:String)->Bool{
            // UIKit supplies the actual edit position, which is essential when
            // identical/repeated characters make a common-prefix diff ambiguous.
            // During IME composition the model stays unchanged; its final event
            // falls back to the core's prior-caret-aware replacement.
            replacement=nil
            let old=owner.text,source=old as NSString
            guard !applying,view.markedTextRange==nil,(view.text ?? "").utf16.elementsEqual(old.utf16),
                  range.location>=0,range.location<=source.length,range.length>=0,range.length<=source.length-range.location,
                  Range(range,in:old) != nil else{return true}
            // A second Return (or safe Backspace) in an empty trailing
            // styled paragraph exits the actual block without inserting or
            // deleting a fake marker. IME and normal text stay native.
            let selected=view.selectedRange
            let returnAtCaret=text=="\n" && range.length==0 && range.location==selected.location
            let backwardAtCaret=text.isEmpty && range.length>0 && NSMaxRange(range)==selected.location
            if selected.length==0,(returnAtCaret || backwardAtCaret),let structural=owner.onStructuralInput,structural(range,text){
                clearSlash();(view as? NotesWritingView)?.refreshCaret(activity:true);return false
            }
            replacement=(old,range,source.replacingCharacters(in:range,with:text))
            return true
        }
        func textViewDidChange(_ view:UITextView) {
            (view as? NotesWritingView)?.refreshCaret(activity:true)
            guard !applying else{return}
            let actual=replacement;replacement=nil
            guard view.markedTextRange==nil else{clearSlash();return}
            let value=view.text ?? ""
            if let actual,let apply=owner.onReplacement,actual.old.utf16.elementsEqual(owner.text.utf16),actual.expected.utf16.elementsEqual(value.utf16){
                apply(value,actual.range)
            } else {owner.text=value}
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
        view.writingInk=caretInk ?? ink
        view.delegate=context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top:3,left:0,bottom:3,right:0)
        view.textContainer.lineFragmentPadding=0
        view.adjustsFontForContentSizeCategory=true
        view.keyboardDismissMode = .interactive
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        view.accessibilityLabel=identifier=="note-body" ? "Note body" : identifier=="checklist-intro" ? "Checklist introduction":"Checklist task"
        view.accessibilityIdentifier=identifier
        view.isScrollEnabled=scrollable
        view.font=font;view.textColor=ink;view.tintColor=caretInk ?? ink;view.linkTextAttributes=[.foregroundColor:NotesRichDisplay.linkInk(ink),.underlineStyle:NSUnderlineStyle.single.rawValue]
        return view
    }
    func updateUIView(_ view:UITextView,context:Context) {
        let c=context.coordinator,cursor=selection
        c.owner=self
        guard view.markedTextRange==nil else{return}
        c.applying=true;defer{c.applying=false}
        view.isScrollEnabled=scrollable
        (view as? NotesWritingView)?.writingInk=caretInk ?? ink
        view.linkTextAttributes=[.foregroundColor:NotesRichDisplay.linkInk(ink),.underlineStyle:NSUnderlineStyle.single.rawValue]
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
        if onContentHeight != nil {
            DispatchQueue.main.async {
                guard view.window != nil,let report=c.owner.onContentHeight else{return}
                view.layoutIfNeeded()
                let measured=view.layoutManager.usedRect(for:view.textContainer).height+view.textContainerInset.top+view.textContainerInset.bottom
                guard measured.isFinite,abs(c.lastContentHeight-measured)>1 else{return}
                c.lastContentHeight=measured;report(measured)
            }
        }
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
    let mediaBusy:Bool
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
    @State private var linkError=""
    @State private var measuredBodyHeight:CGFloat=0
    @FocusState private var commandFocused:Bool
    @State private var draftTask=""
    @State private var liveTaskID:Int?
    @State private var pendingAttachment:String?
    @State private var pendingTask:Int?
    @State private var confirmDeleteAttachment=false
    @State private var confirmDeleteTask=false
    @State private var focusedBody=false
    @State private var introLocalSelection=NSRange(location:0,length:0)
    @State private var showEmptyChecklistIntro=false
    @State private var unsupportedSelection=false
    @State private var titleFocused=false
    @State private var taskFocused=false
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
    private var caretInk:UIColor{UIColor(rgb(dark ? 0xccae68:0x8c6d36))}
    private var surface:Color {dark ? rgb(checklist ? 0x201f1e:0x202b25):rgb(0xfdf1dd)}
    private var backdrop:Color {checklist ? (dark ? rgb(0x111111):rgb(0xfbf5ed)) : (dark ? rgb(0x121b17):rgb(0xf9eed9))}
    private var validURL:Bool{RichTextCore.canonicalValue(key:"link",value:linkText) != nil}
    private var valid:Bool {draft.validContent && !mediaBusy}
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
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    var body:some View {
        GeometryReader {g in
            let u=min(g.size.width,560)/934
            ZStack {
                backdrop.ignoresSafeArea()
                if !checklist {editorScene(quietDesk:needsQuietDesk(height:g.size.height,unit:u))}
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
                            Button{endEditing();onSaveDraft()}label:{txt("Save Draft",26,u,bold:true).padding(.horizontal,18*u).frame(minHeight:44)}.buttonStyle(.plain).disabled(mediaBusy).accessibilityIdentifier("editor-save-draft")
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
                    Color.black.opacity(0.43).ignoresSafeArea().onTapGesture{closeLink(restore:true)}
                    VStack(alignment:.leading,spacing:16){
                        Text("Link").font(.title2).foregroundStyle(ink)
                        TextField("https://",text:$linkText).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).textFieldStyle(.roundedBorder).accessibilityIdentifier("editor-link-url").onChange(of:linkText){_ in linkError=""}
                        if !linkText.isEmpty && !validURL{Text("Enter a valid HTTP or HTTPS address without credentials.").font(.footnote).foregroundStyle(tertiary)}
                        if !linkError.isEmpty{Text(linkError).font(.footnote).foregroundStyle(tertiary)}
                        HStack{
                            Button("Cancel"){closeLink(restore:true)}.frame(minHeight:44)
                            Spacer()
                            Button("Apply"){
                                guard let value=RichTextCore.canonicalValue(key:"link",value:linkText) else{return}
                                if validToken(linkSlashRange,source:linkSlashSource),onApplyStyle("link",value,linkSlashRange){closeLink(restore:true)}
                                else{linkError="The selected text changed. Cancel and select it again."}
                            }.frame(minHeight:44).disabled(!validURL).accessibilityIdentifier("editor-link-apply")
                        }
                    }.padding(22).background(surface,in:RoundedRectangle(cornerRadius:24)).overlay(RoundedRectangle(cornerRadius:24).stroke(gold.opacity(0.45),lineWidth:0.8)).padding(24)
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
    private func needsQuietDesk(height:CGFloat,unit:CGFloat)->Bool{
        let start:CGFloat=dark ? 1028:1090
        let deskTop=max(350*unit,height-(1684-start)*unit)
        // The exact art remains for short, idle documents. Use actual native
        // content height and keyboard/focus state to quiet only the lower art
        // as the writing reaches it, never remove the familiar header scene.
        let room=max(100,deskTop-(460*unit+44))
        return focusedBody || titleFocused || commandFocused || commandOpen || showLink || measuredBodyHeight>room
    }
    private func editorScene(quietDesk:Bool)->some View {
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
        }.overlay{
            GeometryReader{scene in
                let fit=min(scene.size.width/934,scene.size.height/1684)
                let start:CGFloat=dark ? 1028:1090
                let top=max(350*fit,scene.size.height-(1684-start)*fit)
                let bottom=scene.size.height-339*fit
                let gradient=Gradient(stops:[.init(color:backdrop.opacity(0),location:0),.init(color:backdrop.opacity(0.94),location:0.20),.init(color:backdrop.opacity(0.94),location:0.79),.init(color:backdrop.opacity(0),location:1)])
                LinearGradient(gradient:gradient,startPoint:.top,endPoint:.bottom)
                    .frame(height:max(0,bottom-top)).offset(y:top).opacity(quietDesk ? 1:0)
                    .animation(reduceMotion ? nil:.easeInOut(duration:0.24),value:quietDesk)
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
    private func closeLink(restore:Bool){
        if restore {suppressedSlashStart=linkSlashRange?.location}
        showLink=false;linkSlashRange=nil;linkSlashSource=nil;linkError=""
        if restore{writingFocusRequest+=1}
    }
    private func endEditing() {
        titleFocused=false;taskFocused=false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
        finishTaskEntry(refocus:false)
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
            Button {endEditing();onSaveDraft()} label:{Label("Save Draft",systemImage:"doc")}.disabled(mediaBusy)
            Button {draft.pinned.toggle()} label:{Label(draft.pinned ? "Unpin":"Pin",systemImage:draft.pinned ? "pin.slash":"pin")}
            if checklist {Button {draft.favorite.toggle()} label:{Label(draft.favorite ? "Remove favorite":"Favorite",systemImage:"star")}}
            Button {endEditing();sheet = .tags} label:{Label("Tags",systemImage:"tag")}
            Menu("Folder") {folderChoices}
            Button {endEditing();sheet = .artwork} label:{Label("Note artwork",systemImage:"photo")}
            if !checklist {Button {endEditing();onFormat(.checklist)} label:{Label("Edit as checklist",systemImage:"checklist")}}
            if draft.original != nil {
                Button(role:.destructive){endEditing();onDelete()}label:{Label("Delete note",systemImage:"trash")}.disabled(mediaBusy)
            }
        } label:{icon("ellipsis",u,35).frame(width:78*u,height:78*u).background(plate(.circle)).frame(minWidth:44,minHeight:44).contentShape(Rectangle())}
        .buttonStyle(.plain).accessibilityLabel("More options").accessibilityIdentifier("editor-more")
    }
    private func titleField(_ u:CGFloat)->some View{
        let size=max(12,(checklist ? 55:60)*u)*scaleText
        let font=UIFont(name:"Georgia-Bold",size:size) ?? .boldSystemFont(ofSize:size)
        return NotesSingleLineField(text:$draft.title,focused:$titleFocused,placeholder:checklist ? "Untitled Checklist":"Untitled Note",
            font:font,ink:UIColor(ink),placeholderInk:UIColor(tertiary),caretInk:caretInk,identifier:"note-title",label:"Note title",returnKey:.next,shrink:true,
            onBegin:{if commandOpen{closeCommands(restore:false)}},
            onSubmit:{titleFocused=false;if checklist{taskFocused=true}else{lastWritingField="note-body";writingFocusRequest+=1}})
            .frame(height:max(44,ceil(font.lineHeight*1.2)+4)).padding(.top,29*u).padding(.horizontal,checklist ? 0:20*u)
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
                .frame(minHeight:44).contentShape(Rectangle())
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
                    Button {sheet = .tags} label:{HStack(spacing:8*u){icon("tag",u,27);txt(tag.name,24,u)}.padding(.horizontal,14*u).padding(.vertical,9*u).background(Capsule().fill(surface.opacity(0.6)).overlay(Capsule().stroke(gold.opacity(0.2),lineWidth:0.8))).frame(minHeight:44).contentShape(Rectangle())}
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
                if commandOpen{closeCommands()}else{
                    if liveTaskID != nil { taskFocused=false;finishTaskEntry(refocus:false,selectEntry:true) }
                    slashRange=nil;commandQuery="";animate{commandOpen=true}
                }
            }label:{icon(commandOpen ? "xmark":"plus",u,32).frame(width:44,height:44).background(Circle().stroke(gold.opacity(0.35),lineWidth:0.8))}
            .buttonStyle(.plain).accessibilityLabel(commandOpen ? "Close commands":"Insert or format").accessibilityIdentifier("editor-commands")
            if recording{Button{endEditing();onVoice()}label:{Label("Stop recording",systemImage:"stop.circle.fill").font(.subheadline).frame(minHeight:44)}.accessibilityIdentifier("editor-stop-recording")}
            Spacer()
        }.foregroundStyle(gold)
    }
    private var results:[WritingCommand]{
        let q=commandQuery.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return WritingCommands.all.filter{cmd in
            if (cmd.id=="checklist-toolbar-add" || cmd.id=="checklist-description") && !checklist{return false}
            if !canInvokeMedia(cmd.id){return false}
            if cmd.id=="editor-remove-link" && (currentLink()==nil || (checklist && unsupportedSelection)){return false}
            if cmd.id=="editor-checklist" && checklist{return false}
            if cmd.id=="editor-undo" && (!canUndo || slashRange != nil){return false}
            if cmd.id=="editor-redo" && (!canRedo || slashRange != nil){return false}
            if q.isEmpty{return true}
            return q.split(separator:" ").allSatisfy{cmd.search.contains($0)}
        }
    }
    private func currentLink()->String?{
        let selection=draft.selection
        if selection.length==0{
            let value=draft.typingStyles["link"] ?? RichTextCore.styles(at:selection.location,body:draft.body,runs:draft.richRuns)["link"]
            return value.flatMap{RichTextCore.canonicalValue(key:"link",value:$0)}
        }
        let urls=Set(draft.richRuns.filter{$0.key=="link"}.map(\.value))
        return urls.first{RichTextCore.covers(draft.richRuns,key:"link",value:$0,range:selection)}
    }
    private func active(_ command:WritingCommand)->Bool{
        if command.id=="format-link"{return currentLink() != nil}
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
    private func canInvokeMedia(_ id:String)->Bool{
        if ["editor-attach","editor-image","editor-scan"].contains(id){return !mediaBusy}
        if id=="editor-voice"{return !mediaBusy || recording}
        return true
    }
    private func execute(_ cmd:WritingCommand){
        let token=slashRange,source=slashSource
        guard canInvokeMedia(cmd.id) else{closeCommands(restore:false);return}
        guard validToken(token,source:source) else{closeCommands(restore:false);return}
        guard !checklist || !unsupportedSelection || (cmd.key==nil && token==nil && cmd.id != "format-link" && cmd.id != "editor-remove-link") else{closeCommands(restore:false);return}
        if let key=cmd.key,let value=cmd.value {
            // Core verifies the same current slash range, removes only that
            // literal token and applies formatting in ONE history transaction.
            let accepted=onApplyStyle(key,value,token)
            closeCommands(restore:false);if accepted{writingFocusRequest+=1};return
        }
        if cmd.id=="format-link" {
            linkSlashRange=token;linkSlashSource=source
            let existing=currentLink() ?? ""
            closeCommands(restore:false);linkText=existing;linkError="";showLink=true;return
        }
        if cmd.id=="editor-remove-link" {
            guard currentLink() != nil else{closeCommands(restore:false);return}
            let accepted=onApplyStyle("link","",token)
            closeCommands(restore:false);if accepted{writingFocusRequest+=1};return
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
        case "checklist-description":openChecklistDescription()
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
            EditorTextSurface(text:noteBodyBinding,selection:$draft.selection,font:nativeFont(36,u),ink:UIColor(ink),identifier:"note-body",caretInk:caretInk,richRuns:draft.richRuns,onReplacement:{value,range in draft.replaceText(value,replacing:range)},onStructuralInput:{range,value in draft.handleBlockInput(range:range,replacement:value)},onSlash:slash,focusRequest:lastWritingField=="note-body" ? writingFocusRequest:0,onContentHeight:{measuredBodyHeight=$0},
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
                .foregroundColor(dark ? rgb(0xffedce):.white).background(plate(.save,true)).frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!valid).accessibilityIdentifier("editor-save")
    }
    private func checklistContent(_ u:CGFloat)->some View {
        VStack(alignment:.leading,spacing:10*u) {
            if !dark || !draft.intro.isEmpty || showEmptyChecklistIntro {introEditor(u)}
            else {Capsule().fill(gold.opacity(0.85)).frame(width:96*u,height:5*u).padding(.vertical,10*u)}
            ForEach(draft.tasks.filter{$0.id != liveTaskID}){task in taskRow(task,u)}
            HStack(spacing:22*u) {
                Button{addTask()}label:{
                    icon("plus",u,32).frame(width:53*u,height:53*u)
                        .background(RoundedRectangle(cornerRadius:17*u).fill(gold.opacity(0.23))).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("checklist-add")
                let taskSize=max(12,33*u)*scaleText
                let taskFont=UIFont(name:"Georgia-Italic",size:taskSize) ?? .italicSystemFont(ofSize:taskSize)
                NotesSingleLineField(text:taskEntryBinding,focused:$taskFocused,placeholder:dark ? "Add a checklist item…":"Add a task…",
                    font:taskFont,ink:UIColor(ink),placeholderInk:UIColor(tertiary),caretInk:caretInk,identifier:"checklist-task-input",label:"Add a checklist task",returnKey:.done,
                    onBegin:{if commandOpen{closeCommands(restore:false)}},onEnd:{finishTaskEntry(refocus:false)},onSubmit:addTask)
                    .frame(height:max(44,ceil(taskFont.lineHeight*1.2)+4))

            }.padding(.top,15*u)
        }.padding(.horizontal,12*u).padding(.top,12*u)
    }
    private var taskEntryBinding:Binding<String>{
        Binding(get:{draftTask},set:{syncTaskEntry($0)})
    }
    private func syncTaskEntry(_ input:String){
        guard checklist else{return}
        let value=input.components(separatedBy:.newlines).joined(separator:" ")
        draftTask=value
        let meaningful = !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        var updated=draft
        if let id=liveTaskID,let task=updated.tasks.first(where:{$0.id==id}){
            if !meaningful{
                updated.deleteTask(id);liveTaskID=nil;draft=updated
            }else if !task.text.utf16.elementsEqual(value.utf16){
                updated.editTask(id,text:value);draft=updated
            }
        }else if meaningful{
            // Create the actual task at the first nonblank character. Keep
            // the native trailing input and focus stable while it is edited;
            // the live row is excluded from the list until Add/blur.
            let oldIDs=Set(updated.tasks.map(\.id))
            updated.addTask(value)
            if let row=updated.tasks.last,!oldIDs.contains(row.id){
                liveTaskID=row.id;draft=updated
            }
        }else{liveTaskID=nil}
    }
    private func finishTaskEntry(refocus:Bool,selectEntry:Bool=false){
        guard checklist else{return}
        // Defensive sync also covers a native IME's last committed value.
        if !draftTask.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {syncTaskEntry(draftTask)}
        if selectEntry,let id=liveTaskID{lastWritingField="checklist-task-"+String(id)}
        liveTaskID=nil;draftTask=""
        if refocus{taskFocused=true}
    }
    private func addTask() {finishTaskEntry(refocus:true)}
    private func openChecklistDescription(){
        // The empty dark reference remains entirely blank at rest. The
        // contextual command opens its real prose field, just as light does.
        showEmptyChecklistIntro=true
        lastWritingField="checklist-intro";unsupportedSelection=false
        let end=NSRange(location:draft.intro.utf16.count,length:0)
        introLocalSelection=end
        if let canonical=draft.canonicalRangeForIntroSelection(end){draft.selection=canonical}
        writingFocusRequest+=1
    }
    private func introEditor(_ u:CGFloat)->some View {
        HStack(alignment:.top,spacing:15*u) {
            RoundedRectangle(cornerRadius:1).fill(gold).frame(width:2,height:46*u)
            ZStack(alignment:.topLeading) {
                EditorTextSurface(text:$draft.intro,selection:introSelection,font:nativeFont(31,u),ink:UIColor(ink),identifier:"checklist-intro",caretInk:caretInk,scrollable:false,richRuns:introRichRuns,onReplacement:{value,range in draft.replaceIntro(value,replacing:range)},onSlash:{range,query in slash(range.flatMap{draft.canonicalRangeForIntroSelection($0)},query)},focusRequest:lastWritingField=="checklist-intro" ? writingFocusRequest:0,onBegin:{beginWriting("checklist-intro")})
                    .frame(minHeight:44)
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
        Binding(get:{
            // Slash removal, rich formatting, undo/redo and draft resumption
            // update the canonical selection without a UIKit delegate event.
            // Restore precisely to the projected prose position, not stale
            // local coordinates. A genuinely cross-task selection remains
            // visible but is not eligible for formatting.
            if !unsupportedSelection,let restored=draft.introSelection(forCanonical:draft.selection){return restored}
            let n=draft.intro.utf16.count,loc=min(introLocalSelection.location,n)
            return NSRange(location:loc,length:min(introLocalSelection.length,n-loc))
        },set:{range in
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
                Button{finishTaskEntry(refocus:false);onToggleTask(task.id)}label:{
                    ZStack {
                        Circle().strokeBorder(task.checked ? gold:tertiary,lineWidth:1.6).frame(width:49*u,height:49*u)
                        if task.checked {Circle().fill(rgb(dark ? 0x8a8040:0x788034)).frame(width:49*u,height:49*u);icon("checkmark",u,28).foregroundColor(.white)}
                    }.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(task.checked ? "Mark incomplete":"Mark complete").accessibilityIdentifier("checklist-toggle-"+String(task.id)).accessibilityAddTraits(task.checked ? .isSelected:[])
                EditorTextSurface(text:Binding(get:{draft.tasks.first{$0.id==task.id}?.text ?? task.text},set:{onEditTask(task.id,$0)}),selection:taskSelection(task),font:nativeFont(34,u),ink:UIColor(task.checked ? tertiary:ink),identifier:"checklist-task-"+String(task.id),caretInk:caretInk,scrollable:false,struck:task.checked,richRuns:draft.taskTextRange(id:task.id).map{NotesRichDisplay.project(draft.richRuns,onto:$0)} ?? [],onReplacement:{value,range in draft.editTask(task.id,text:value,replacing:range)},onSlash:{range,query in let mapped=range.flatMap{local in draft.taskTextRange(id:task.id).map{NSRange(location:$0.location+local.location,length:local.length)}};slash(mapped,query)},focusRequest:lastWritingField=="checklist-task-"+String(task.id) ? writingFocusRequest:0,onBegin:{beginWriting("checklist-task-"+String(task.id))})
                    .frame(minHeight:44)
                taskGrip(task,u)
            }
            if !dark {Rectangle().fill(gold.opacity(0.16)).frame(height:0.7).padding(.leading,77*u)}
        }.padding(.vertical,10*u)
        .onDrop(of:[taskDragType],isTargeted:nil){providers in
            guard let item=providers.first else{return false}
            _=item.loadDataRepresentation(forTypeIdentifier:taskDragType.identifier){data,_ in
                guard let data=data,let value=String(data:data,encoding:.utf8),let from=Int(value) else{return}
                DispatchQueue.main.async {
                    if draft.tasks.contains(where:{$0.id==from}) && draft.tasks.contains(where:{$0.id==task.id}) && from != task.id{finishTaskEntry(refocus:false);onMoveTask(from,task.id)}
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
            Button("Move up"){if index>0{finishTaskEntry(refocus:false);onMoveTask(task.id,list[index-1].id)}}.disabled(index==0).accessibilityIdentifier("checklist-move-up-"+String(task.id))
            Button("Move down"){if index+1<list.count{finishTaskEntry(refocus:false);onMoveTask(task.id,list[index+1].id)}}.disabled(index+1>=list.count).accessibilityIdentifier("checklist-move-down-"+String(task.id))
            Button("Delete task",role:.destructive){finishTaskEntry(refocus:false);pendingTask=task.id;confirmDeleteTask=true}
        } label:{
            VStack(spacing:5*u){ForEach(0..<3){_ in HStack(spacing:5*u){Circle().frame(width:5*u,height:5*u);Circle().frame(width:5*u,height:5*u)}}}
                .foregroundColor(tertiary).frame(width:42*u,height:53*u).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Reorder task").accessibilityIdentifier("checklist-reorder-"+String(task.id))
        .onDrag{
            finishTaskEntry(refocus:false)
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
                    .buttonStyle(.plain).frame(minHeight:44).padding(.vertical,4).accessibilityIdentifier("editor-tag-"+tag.id)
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
