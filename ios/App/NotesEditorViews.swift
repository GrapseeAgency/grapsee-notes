import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ImageIO
import CryptoKit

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
        guard location>=0,location<source.length else{return nil}
        // Text storage already indexes attribute intervals. Query the
        // longest actual callout and indentation runs instead of scanning
        // the document paragraph by paragraph on every native draw.
        let full=NSRange(location:0,length:source.length)
        var material=NSRange(),indent=NSRange()
        guard storage.attribute(.notesCallout,at:location,longestEffectiveRange:&material,in:full) as? UIColor != nil,
              storage.attribute(.notesCalloutX,at:location,longestEffectiveRange:&indent,in:full) != nil else{return nil}
        let group=NSIntersectionRange(material,indent)
        return group.length>0 ? group:nil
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
                        let visible=NSIntersectionRange(group,full.paragraphRange(for:chars))
                        let g=glyphRange(forCharacterRange:visible,actualCharacterRange:nil)
                        if g.length>0,let container=textContainer(forGlyphAt:g.location,effectiveRange:nil){
                            let bounds=boundingRect(forGlyphRange:g,in:container),line=lineFragmentRect(forGlyphAt:g.location,effectiveRange:nil)
                            let left=CGFloat((storage.attribute(.notesCalloutX,at:group.location,effectiveRange:nil) as? NSNumber)?.doubleValue ?? 0)
                            let rect=CGRect(x:origin.x+left,y:origin.y+bounds.minY-3,width:max(0,line.maxX-left-2),height:bounds.height+6)
                            var corners:UIRectCorner=[]
                            if visible.location==group.location{corners.formUnion([.topLeft,.topRight])}
                            if NSMaxRange(visible)==NSMaxRange(group){corners.formUnion([.bottomLeft,.bottomRight])}
                            let path=UIBezierPath(roundedRect:rect,byRoundingCorners:corners,cornerRadii:CGSize(width:7,height:7))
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
                    let visible=NSIntersectionRange(group,full.paragraphRange(for:chars))
                    let g=glyphRange(forCharacterRange:visible,actualCharacterRange:nil)
                    if g.length>0,let container=textContainer(forGlyphAt:g.location,effectiveRange:nil){
                        let bounds=boundingRect(forGlyphRange:g,in:container),firstLine=lineFragmentUsedRect(forGlyphAt:g.location,effectiveRange:nil)
                        let left=CGFloat((storage.attribute(.notesCalloutX,at:group.location,effectiveRange:nil) as? NSNumber)?.doubleValue ?? 0)
                        ctx.saveGState();ctx.setFillColor(accent.withAlphaComponent(0.78).cgColor)
                        ctx.fill(CGRect(x:origin.x+left+3,y:origin.y+bounds.minY,width:2,height:max(firstLine.height,bounds.height)))
                        ctx.restoreGState()
                        if visible.location==group.location,let glyph=UIImage(systemName:"lightbulb")?.withTintColor(accent,renderingMode:.alwaysOriginal){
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
private var notesCaretMotionAllowed:Bool{
    !UIAccessibility.isReduceMotionEnabled && (UserDefaults.standard.object(forKey:"grapsee.paper.animateCursor") as? Bool ?? true)
}
private func notesCaretExpandAnimation()->CAKeyframeAnimation{
    let pulse=CAKeyframeAnimation(keyPath:"transform.scale.y")
    pulse.values=[1.0,0.22,1.0]
    pulse.keyTimes=[0,0.5,1]
    pulse.timingFunctions=[CAMediaTimingFunction(name:.easeInEaseOut),CAMediaTimingFunction(name:.easeInEaseOut)]
    // Shared Android/iPhone motion: two 675 ms eased vertical legs,
    // with a visible stem throughout and no abrupt dwell or opacity change.
    pulse.duration=1.35;pulse.repeatCount = .infinity
    return pulse
}
final class NotesWritingView:UITextView {
    @objc func commitGrapseeWriting(){if markedTextRange != nil{unmarkText()}}
    private let writingCaret=UIView()
    private let animationKey="grapsee.caret.expand"
    private var shown=false
    private var scheduledIdle:DispatchWorkItem?
    private var observing=false
    private var suspended=false
    private var idleGeneration=0
    private(set) var directTouchEpoch=0
    var writingInk:UIColor = .label
    override func hitTest(_ point:CGPoint,with event:UIEvent?)->UIView?{
        let hit=super.hitTest(point,with:event)
        if hit != nil,event?.type == .touches,event?.allTouches?.contains(where:{$0.phase == .began})==true{directTouchEpoch &+= 1}
        return hit
    }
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
        guard canShow,notesCaretMotionAllowed else{return}
        let generation=idleGeneration
        let work=DispatchWorkItem{[weak self] in
            guard let self=self,self.idleGeneration==generation,self.canShow,notesCaretMotionAllowed else{return}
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
            else if !notesCaretMotionAllowed {stopIdle()}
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
final class NotesWritingField:UITextField{
    @objc func commitGrapseeWriting(){if markedTextRange != nil{unmarkText()}}
    private let pulseView=UIView()
    private var pending:DispatchWorkItem?
    private var generation=0
    private var showing=false
    private var observing=false
    private var suspended=false
    var writingInk:UIColor = .label
    var animatesWritingCaret=true
    private var eligible:Bool{
        animatesWritingCaret && !suspended && window != nil && UIApplication.shared.applicationState == .active &&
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
        guard eligible,notesCaretMotionAllowed else{return}
        let expected=generation
        let item=DispatchWorkItem{[weak self] in
            guard let self=self,self.generation==expected,self.eligible,notesCaretMotionAllowed else{return}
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
        if !showing || activity{schedule()}else if !notesCaretMotionAllowed{stop()}
        showing=true
    }
}
struct NotesSingleLineField:UIViewRepresentable{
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
    var animatesCaret:Bool=true
    var acceptsInput:Bool=true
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
        field.animatesWritingCaret=animatesCaret;field.isEnabled=acceptsInput
        return field
    }
    func updateUIView(_ field:NotesWritingField,context:Context){
        let c=context.coordinator;c.owner=self;c.applying=true;defer{c.applying=false}
        field.writingInk=caretInk;field.animatesWritingCaret=animatesCaret
        if field.isEnabled != acceptsInput{field.isEnabled=acceptsInput}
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
enum NotesPersonalizationUI {
    typealias Colors=(background:Color,ink:Color,muted:Color,accent:Color,pen:Color)
    private final class CachedColors:NSObject{
        let value:Colors
        init(_ value:Colors){self.value=value}
    }
    // The same theme is read by the header, every writing row, canvas,
    // controls, and caret on each update. Cache only non-sensitive palette
    // inputs, with a strict bound even while dragging a custom ColorPicker.
    private static let paletteCache:NSCache<NSString,CachedColors>={
        let cache=NSCache<NSString,CachedColors>();cache.countLimit=96;return cache
    }()
    static func hex(_ color:Color)->String {
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a)
        return String(format:"#%02X%02X%02X",Int((r*255).rounded()),Int((g*255).rounded()),Int((b*255).rounded()))
    }
    private static func luminance(_ color:Color)->Double{
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a)
        func channel(_ value:CGFloat)->Double{let x=Double(value);return x<=0.04045 ? x/12.92:pow((x+0.055)/1.055,2.4)}
        return 0.2126*channel(r)+0.7152*channel(g)+0.0722*channel(b)
    }
    static func contrast(_ first:Color,_ second:Color)->Double {
        let a=luminance(first),b=luminance(second)
        return (max(a,b)+0.05)/(min(a,b)+0.05)
    }
    static func colors(_ index:Int?,dark:Bool,paper:String?=nil,pen:String?=nil)->Colors? {
        guard index != nil || paper != nil || pen != nil else{return nil}
        let key="\(dark ? 1:0)|\(index.map(String.init) ?? "-")|\(paper ?? "-")|\(pen ?? "-")" as NSString
        if let cached=paletteCache.object(forKey:key){return cached.value}
        let theme=index.flatMap{index in noteThemes.first(where:{$0.index==index})}
        guard theme != nil || paper != nil || pen != nil else{return nil}
        let palette=theme.map{dark ? $0.dark:$0.light}
        func color(_ hex:String?,fallback:String)->Color{
            Color(uiColor:NotesRichDisplay.color(hex ?? fallback) ?? UIColor.label)
        }
        let background=color(paper ?? palette?.background,fallback:dark ? "#121B17":"#F9EED9")
        let baseInk=color(palette?.ink,fallback:dark ? "#F6E7CD":"#2B1D11")
        let readable:Color=contrast(.white,background)>contrast(.black,background) ? .white:.black
        // An intentional document pen is independent of readable controls.
        let ink=contrast(baseInk,background)>=4.5 ? baseInk:readable
        let documentPen=pen.map{color($0,fallback:dark ? "#F6E7CD":"#2B1D11")} ?? ink
        let baseMuted=color(palette?.muted,fallback:dark ? "#B3A68E":"#71644E")
        let muted=contrast(baseMuted,background)>=4.5 ? baseMuted:readable
        let baseAccent=color(palette?.accent,fallback:dark ? "#E4C47C":"#96732E")
        let accent=contrast(baseAccent,background)>=4.5 ? baseAccent:readable
        let resolved:Colors=(background,ink,muted,accent,documentPen)
        paletteCache.setObject(CachedColors(resolved),forKey:key)
        return resolved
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
        // Core stores lead-word on the actual first Unicode word range,
        // not a paragraph-wide attribute or manufactured text.
        for run in runs where run.start>=0 && run.end<=len && run.start<run.end {
            cuts.insert(run.start);cuts.insert(run.end);starts[run.start,default:[]].append(run);ends[run.end,default:[]].append(run)
        }
        let sorted=cuts.sorted()
        // All segments share the same dynamic-type multiplier and link ink.
        // Don't allocate the metric provider or resolve the same UIColor for
        // every span in a long formatted document.
        let metrics=UIFontMetrics(forTextStyle:.body)
        var resolvedLinkInk:UIColor?
        func documentLinkInk()->UIColor {
            if let cached=resolvedLinkInk{return cached}
            let value=linkInk(ink);resolvedLinkInk=value;return value
        }
        var v:[String:String]=[:]
        for (start,end) in zip(sorted,sorted.dropFirst()){
            for run in ends[start] ?? [] {v.removeValue(forKey:run.key)}
            for run in starts[start] ?? [] {v[run.key]=run.value}
            let nominalSize:CGFloat
            if let explicit=Int(v["size"] ?? ""),(12...40).contains(explicit) {
                // Persist the nominal point size; accessibility scales only
                // rendering and explicit size overrides the heading default.
                nominalSize=metrics.scaledValue(for:CGFloat(explicit))
            } else if let h=Int(v["heading"] ?? ""),(1...6).contains(h) {
                nominalSize=font.pointSize*CGFloat(1.75-Double(h)*0.1)
            } else {nominalSize=font.pointSize}
            let lead=v["lead-word"]=="true"
            let size=lead ? max(nominalSize,font.pointSize*1.55):nominalSize
            var base:UIFont
            switch v["font"] {case "sans":base = .systemFont(ofSize:size);case "serif":base = UIFont(name:"TimesNewRomanPSMT",size:size) ?? UIFont(descriptor:font.fontDescriptor,size:size);case "mono":base = .monospacedSystemFont(ofSize:size,weight:.regular);case "cursive":base = UIFont(name:"SnellRoundhand",size:size) ?? .italicSystemFont(ofSize:size);default:base = v["code"]=="true" ? .monospacedSystemFont(ofSize:size,weight:.regular):UIFont(descriptor:font.fontDescriptor,size:size)}
            if lead{base=UIFont(name:"Georgia-Bold",size:size) ?? .boldSystemFont(ofSize:size)}
            if v["code"]=="true" || v["code-block"]=="true"{base = .monospacedSystemFont(ofSize:size,weight:.regular)}
            var traits=base.fontDescriptor.symbolicTraits
            if lead || v["bold"]=="true" || v["heading"] != nil {traits.insert(.traitBold)};if v["italic"]=="true"{traits.insert(.traitItalic)}
            if let d=base.fontDescriptor.withSymbolicTraits(traits){base=UIFont(descriptor:d,size:size)}
            var a:[NSAttributedString.Key:Any]=[.font:base,.foregroundColor:v["color"].flatMap(color) ?? ink]
            if v["underline"]=="true"{a[.underlineStyle]=NSUnderlineStyle.single.rawValue}
            if struck || v["strike"]=="true"{a[.strikethroughStyle]=NSUnderlineStyle.single.rawValue}
            if let c=v["highlight"].flatMap(color){a[.backgroundColor]=c}
            if let link=v["link"],let url=URL(string:link){a[.link]=url;a[.underlineStyle]=NSUnderlineStyle.single.rawValue;if v["color"]==nil{a[.foregroundColor]=documentLinkInk()}}
            if v["code"]=="true" && a[.backgroundColor]==nil{a[.backgroundColor]=UIColor.secondarySystemFill}
            let p=NSMutableParagraphStyle();p.lineSpacing=3
            switch v["align"]{case "center":p.alignment = .center;case "right":p.alignment = .right;case "justify":p.alignment = .justified;default:p.alignment = .left}
            let level=max(0,min(4,Int(v["indent"] ?? "") ?? 0))
            a[.notesIndentLevel]=NSNumber(value:level)
            // Preserve four real levels while not narrowing accessibility text
            // to an unusable column on narrow handsets.
            var leading=CGFloat(level)*min(24,metrics.scaledValue(for:18))
            if v["callout"]=="true"{
                a[.notesCallout]=documentLinkInk();a[.notesCalloutX]=NSNumber(value:Double(leading))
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
    let id:String,title:String,group:String,icon:String,category:String
    let key:String?,value:String?,sample:UIColor?
    let indexedTitle:String,indexedAliases:String,search:String
    init(id:String,title:String,group:String,icon:String,key:String?=nil,value:String?=nil,sample:UIColor?=nil){
        self.id=id;self.title=title;self.group=group;self.icon=icon;self.key=key;self.value=value;self.sample=sample
        category=Self.category(id:id,key:key,group:group)
        indexedTitle=Self.normalized(title)
        indexedAliases=Self.normalized(Self.aliases(id:id,key:key,value:value))
        search=Self.normalized([title,category,group,key ?? "",value ?? "",id,indexedAliases].joined(separator:" "))
    }
    static func normalized(_ text:String)->String{
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale.current).lowercased()
    }
    private static func category(id:String,key:String?,group:String)->String{
        if ["heading","lead-word","list","quote","callout","code-block","clear"].contains(key ?? "") || ["editor-checklist","checklist-toolbar-add","checklist-description"].contains(id){return "Basic blocks"}
        switch key{
        case "align","indent":return "Paragraph layout"
        case "font":return "Typefaces"
        case "size":return "Text size"
        case "color":return "Text color"
        case "highlight":return "Highlights"
        default:return group=="Media" ? "Media":group=="History" ? "History":group=="Personalize" ? "Personalize":"Text styles"
        }
    }
    private static func aliases(id:String,key:String?,value:String?)->String{
        if key=="heading"{return "h"+(value ?? "")+" header section title"}
        if key=="lead-word"{return "first word lead word drop cap opening typography"}
        if key=="font"{return "font family typeface typography"}
        if key=="size"{return "font size text size point "+(value ?? "")}
        if key=="color"{return "ink foreground text colour font color palette"}
        if key=="highlight"{return "background mark marker highlight colour"}
        if key=="indent"{return value?.isEmpty==true ? "normal indent outdent reset indentation":"nest indent paragraph level "+(value ?? "")}
        if key=="align"{return "alignment paragraph "+(value ?? "")}
        let aliases=["bold":"b strong emphasis heavy","italic":"i italics slant emphasis","underline":"u underlined","strike":"strike strikethrough cross out","code":"inline code monospace","code-block":"code block preformatted monospaced programming","bullet":"unordered bullet dot list","numbered":"ordered numbers numbered list","quote":"blockquote citation quote","callout":"callout tip info note bulb highlight block","clear-formatting":"plain text normal paragraph reset clear formats","editor-checklist":"checklist to do task todo checkbox","checklist-toolbar-add":"new task checklist item add to do","checklist-description":"plain paragraph description prose intro text","editor-attach":"file document attachment insert","editor-image":"photo picture image gallery","editor-stickers":"sticker stickers decoration illustration kitten ocean stationery","editor-scan":"camera document scan","editor-voice":"voice audio microphone record stop","editor-undo":"undo history back","editor-redo":"redo history forward","format-link":"link hyperlink url website","editor-remove-link":"unlink remove hyperlink url","editor-cover-command":"cover artwork custom photo image import","editor-theme-command":"theme custom appearance paper background pen color","editor-template-command":"template starter layout checklist"]
        return aliases[id] ?? ""
    }
    func rank(_ query:String)->Int?{
        if query.isEmpty{return 0}
        let terms=query.split(whereSeparator:{ $0.isWhitespace })
        guard terms.allSatisfy({search.contains($0)}) else{return nil}
        if indexedTitle==query{return 1000}
        if indexedTitle.hasPrefix(query){return 850}
        if indexedAliases.split(separator:" ").contains(where:{$0==query}){return 730}
        if indexedTitle.contains(query){return 650}
        if indexedAliases.contains(query){return 510}
        return terms.reduce(0){$0+(indexedTitle.contains($1) ? 12: indexedAliases.contains($1) ? 8:3)}
    }
}
private struct WritingCommandSection:Identifiable{
    let id:String,commands:[WritingCommand]
}
private enum WritingCommands{
    static let categories=["Basic blocks","Text styles","Paragraph layout","Typefaces","Text size","Text color","Highlights","Media","Personalize","History"]
    static let all:[WritingCommand]={
        let glyphs=["bold":"bold","italic":"italic","underline":"underline","strike":"strikethrough","code":"chevron.left.forwardslash.chevron.right","font":"textformat","size":"textformat.size","heading":"textformat.size","align":"text.alignleft","list":"list.bullet","indent":"increase.indent","code-block":"chevron.left.forwardslash.chevron.right","callout":"lightbulb","quote":"quote.closing","clear":"eraser","color":"paintpalette","highlight":"highlighter"]
        var commands=richCommands.map{cmd in
            let glyph=cmd.id=="numbered" ? "list.number":cmd.key=="align" ? "text.align"+(cmd.value=="justify" ? "left":cmd.value):glyphs[cmd.key] ?? "textformat"
            return WritingCommand(id:cmd.id,title:cmd.label,group:cmd.category,icon:glyph,key:cmd.key,value:cmd.value,sample:["color","highlight"].contains(cmd.key) ? NotesRichDisplay.color(cmd.value):nil)
        }
        for (id,title,group,glyph) in [("editor-checklist","Convert to checklist","Insert","checklist"),("checklist-toolbar-add","Add checklist task","Insert","plus"),("checklist-description","Add or edit description","Insert","text.alignleft"),("editor-attach","Attach file","Media","paperclip"),("editor-image","Insert image","Media","photo"),("editor-stickers","Stickers","Media","star.square"),("editor-scan","Scan document","Media","viewfinder"),("editor-voice","Record or stop voice","Media","mic"),("editor-cover-command","Cover artwork","Personalize","photo.on.rectangle"),("editor-theme-command","Paper and pen","Personalize","paintpalette"),("editor-template-command","Templates","Personalize","doc.on.doc"),("editor-undo","Undo","History","arrow.uturn.backward"),("editor-redo","Redo","History","arrow.uturn.forward"),("format-link","Insert link","Text style","link"),("editor-remove-link","Remove link","Text style","link")]{commands.append(.init(id:id,title:title,group:group,icon:glyph))}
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
    var onReturn:((NSRange)->Bool)?=nil
    var onStructuralInput:((NSRange,String)->Bool)?=nil
    var onSlash:((NSRange?,String)->Void)?=nil
    var onDirectSelectionChange:(()->Void)?=nil
    var protectSelection:(()->Bool)?=nil
    var focusRequest:Int=0
    var onContentHeight:((CGFloat)->Void)?=nil
    var onBegin:()->Void={}
    var onEnd:()->Void={}
    final class Coordinator:NSObject,UITextViewDelegate {
        var owner:EditorTextSurface
        var applying=false
        var completedFocus=0
        var pendingFocus:Int?
        private var handledTouchEpoch=0
        var lastContentHeight:CGFloat=0
        var measuredWidth:CGFloat=0
        var renderedText:String?
        var renderedRuns:[RichRun]?
        var renderedFont:UIFont?
        var renderedInk:UIColor?
        var renderedStruck:Bool?
        var renderedCategory:UIContentSizeCategory?
        private var lastNativeValue:String
        private var lastSlash:NSRange?
        private var replacement:(old:String,range:NSRange,expected:String)?
        init(_ owner:EditorTextSurface){self.owner=owner;lastNativeValue=owner.text}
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
            if text=="\n",range==selected,let next=owner.onReturn,next(range){
                clearSlash();(view as? NotesWritingView)?.refreshCaret(activity:true);return false
            }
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
            let value=view.text ?? "";lastNativeValue=value;handledTouchEpoch=(view as? NotesWritingView)?.directTouchEpoch ?? handledTouchEpoch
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
            let epoch=(view as? NotesWritingView)?.directTouchEpoch ?? 0
            let direct=epoch != handledTouchEpoch
            handledTouchEpoch=epoch
            if direct && owner.selection != view.selectedRange{owner.onDirectSelectionChange?()}
            // UIKit may collapse selection while switching first responder to
            // the palette search or URL field. That is not an edit and must
            // not clear pending styles or create a history transaction.
            if !direct,owner.protectSelection?()==true{return}
            owner.selection=view.selectedRange
            if direct,let token=lastSlash,view.selectedRange.length != 0 || view.selectedRange.location != NSMaxRange(token){clearSlash()}
        }
        func textViewDidBeginEditing(_ view:UITextView){
            let epoch=(view as? NotesWritingView)?.directTouchEpoch ?? handledTouchEpoch,direct=epoch != handledTouchEpoch
            handledTouchEpoch=epoch;owner.onBegin()
            if !applying{
                if direct,owner.protectSelection?()==true{owner.onDirectSelectionChange?()}
                if direct || owner.protectSelection?() != true{owner.selection=view.selectedRange}
            }
            (view as? NotesWritingView)?.refreshCaret(activity:true)
        }
        func textViewDidEndEditing(_ view:UITextView){
            let final=view.text ?? ""
            // A structural Enter may already have split this row and focused
            // another real block. Never overwrite the model with its stale
            // outgoing UITextView text/selection.
            if !applying,!final.utf16.elementsEqual(lastNativeValue.utf16),view.markedTextRange==nil{
                lastNativeValue=final;owner.text=final;owner.selection=view.selectedRange
            }
            owner.onEnd();(view as? NotesWritingView)?.refreshCaret()
        }
        func requestFocus(_ view:UITextView,generation:Int){
            guard generation>0,completedFocus != generation,pendingFocus != generation else{return}
            pendingFocus=generation
            attemptFocus(view,generation:generation,remaining:9)
        }
        private func attemptFocus(_ view:UITextView,generation:Int,remaining:Int){
            DispatchQueue.main.asyncAfter(deadline:.now()+(remaining==9 ? 0:0.045)){[weak self,weak view] in
                guard let self=self,let view=view,self.pendingFocus==generation,self.owner.focusRequest==generation else{return}
                if view.window != nil,view.bounds.width>0,view.bounds.height>0{
                    let cursor=self.owner.selection,count=(view.text ?? "").utf16.count
                    let location=min(max(0,cursor.location),count)
                    let range=NSRange(location:location,length:min(max(0,cursor.length),count-location))
                    self.applying=true
                    let focused=view.isFirstResponder || view.becomeFirstResponder()
                    if focused{view.selectedRange=range;self.completedFocus=generation;self.pendingFocus=nil}
                    self.applying=false
                    if focused{return}
                }
                if remaining>0{self.attemptFocus(view,generation:generation,remaining:remaining-1)}
                else{self.pendingFocus=nil}
            }
        }
        func appliedNativeText(_ value:String){lastNativeValue=value}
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
        view.accessibilityLabel=identifier=="note-body" ? "Note body" : identifier=="checklist-intro" ? "Checklist introduction":identifier.hasPrefix("checklist-prose-") ? "Checklist paragraph":"Checklist task"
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
        if view.isScrollEnabled != scrollable{view.isScrollEnabled=scrollable}
        (view as? NotesWritingView)?.writingInk=caretInk ?? ink
        let category=view.traitCollection.preferredContentSizeCategory
        // SwiftUI updates this bridge on a command search, cursor movement,
        // metadata toggle and focus. Do not build and compare a complete
        // attributed document for each of those non-text events.
        let styleInputsChanged=c.renderedRuns != richRuns || c.renderedFont != font || c.renderedInk != ink ||
            c.renderedStruck != struck || c.renderedCategory != category
        let needsRender=(c.renderedText.map{!$0.utf16.elementsEqual(text.utf16)} ?? true) || styleInputsChanged
        if needsRender{
            let typing=view.typingAttributes
            let paragraph=typing[.paragraphStyle] as? NSParagraphStyle
            let normalParagraph=paragraph?.lineSpacing==3 && paragraph?.firstLineHeadIndent==0 && paragraph?.headIndent==0 && paragraph?.tailIndent==0 && paragraph?.alignment == .left
            // For a subsequent genuinely plain keystroke, UIKit already
            // owns the exact new text with its correct base attributes.
            // Never take this shortcut for rich/pending, structural, IME,
            // dynamic-size or style-changing edits.
            let plainNativeEdit = !styleInputsChanged && !struck && richRuns.isEmpty &&
                c.renderedText?.isEmpty==false && (view.text ?? "").utf16.elementsEqual(text.utf16) &&
                (typing[.font] as? UIFont)==font && (typing[.foregroundColor] as? UIColor)==ink && normalParagraph &&
                typing[.link]==nil && typing[.underlineStyle]==nil && typing[.strikethroughStyle]==nil && typing[.backgroundColor]==nil
            if !plainNativeEdit{
                let styled=NotesRichDisplay.attributed(text,runs:richRuns,font:font,ink:ink,struck:struck)
                if c.renderedInk != ink{view.linkTextAttributes=[.foregroundColor:NotesRichDisplay.linkInk(ink),.underlineStyle:NSUnderlineStyle.single.rawValue]}
                if view.attributedText?.isEqual(to:styled) != true{view.attributedText=styled}
            }
            c.renderedText=text;c.renderedRuns=richRuns;c.renderedFont=font;c.renderedInk=ink;c.renderedStruck=struck;c.renderedCategory=category
            c.appliedNativeText(text)
        }
        let count=(text as NSString).length
        let loc=min(max(0,cursor.location),count)
        let range=NSRange(location:loc,length:min(max(0,cursor.length),count-loc))
        if view.selectedRange != range {view.selectedRange=range}
        if focusRequest != 0 {c.requestFocus(view,generation:focusRequest)}
        else{c.pendingFocus=nil}
        (view as? NotesWritingView)?.refreshCaret()
        if onContentHeight != nil && (needsRender || abs(c.measuredWidth-view.bounds.width)>0.5) {
            c.measuredWidth=view.bounds.width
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

// A genuine imported image is decoded only when its source or required
// pixel budget changes. The bounded process-local cache contains decoded
// thumbnails keyed by SHA-256 + size, never copies of the original PNG.
private enum CoverThumbnailCache {
    private static let cache:NSCache<NSString,UIImage>={
        let cache=NSCache<NSString,UIImage>()
        cache.countLimit=48;cache.totalCostLimit=24*1024*1024
        return cache
    }()
    static func image(_ cover:NoteCoverImage,pixels:Int)->UIImage?{
        let digest=SHA256.hash(data:cover.data).map{String(format:"%02x",$0)}.joined()
        let key=(digest+"-"+String(pixels)) as NSString
        if let existing=cache.object(forKey:key){return existing}
        let sourceOptions:[CFString:Any]=[kCGImageSourceShouldCache:false]
        let thumbnailOptions:[CFString:Any]=[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true,
            kCGImageSourceThumbnailMaxPixelSize:pixels
        ]
        guard let source=CGImageSourceCreateWithData(cover.data as CFData,sourceOptions as CFDictionary),
              let cg=CGImageSourceCreateThumbnailAtIndex(source,0,thumbnailOptions as CFDictionary) else{return nil}
        let image=UIImage(cgImage:cg)
        cache.setObject(image,forKey:key,cost:cg.bytesPerRow*cg.height)
        return image
    }
}
struct CustomCoverThumbnail:View {
    let cover:NoteCoverImage
    var fit=false
    @Environment(\.displayScale) private var displayScale
    @State private var decoded:UIImage?
    @State private var decodedCover:NoteCoverImage?
    @State private var decodedPixels=0
    private struct Request:Equatable {let cover:NoteCoverImage;let pixels:Int}
    private func desiredPixels(_ size:CGSize)->Int{
        let width=max(1,CGFloat(cover.width)),height=max(1,CGFloat(cover.height))
        let multiplier=min(1,max(size.width*displayScale/width,size.height*displayScale/height))
        let wanted=max(64,ceil(max(width,height)*multiplier))
        return min(max(cover.width,cover.height),Int(ceil(wanted/64)*64))
    }
    var body:some View{
        GeometryReader{geometry in
            let pixels=desiredPixels(geometry.size)
            let request=Request(cover:cover,pixels:pixels)
            Group{
                if decodedCover==cover,let decoded{Image(uiImage:decoded).resizable().aspectRatio(contentMode:fit ? .fit:.fill)}
                else if decodedCover==cover && decodedPixels==pixels{
                    ZStack{Color.secondary.opacity(0.08);Image(systemName:"photo").accessibilityLabel("Cover image unavailable")}
                } else {ZStack{Color.secondary.opacity(0.08);ProgressView()}}
            }.frame(width:geometry.size.width,height:geometry.size.height).clipped()
                .task(id:request){
                    if decodedCover==cover,decoded != nil,decodedPixels>=pixels{return}
                    let image=await Task.detached(priority:.utility){CoverThumbnailCache.image(request.cover,pixels:request.pixels)}.value
                    guard !Task.isCancelled else{return}
                    decoded=image;decodedCover=request.cover;decodedPixels=request.pixels
                }
        }
    }
}
struct NotesCoverArtwork:View {
    @Environment(\.colorScheme) private var paperCoverScheme
    let custom:NoteCoverImage?
    let asset:String
    var paperIndex:Int?=nil
    var hidden=false
    var body:some View {
        Group {
            if hidden{Color.clear}
            else if let custom{CustomCoverThumbnail(cover:custom)}
            else if let paperIndex,let asset=PaperNoteArtwork.asset(index:paperIndex,dark:paperCoverScheme == .dark){
                Image(asset).resizable().scaledToFill()
            }
            else {Image(asset).resizable().scaledToFill()}
        }
    }
}
// One explicit document-cover projection for native writer/reader/visual
// output. The chooser/gallery keeps its existing thumbnail assets and IDs;
// only the two verified full-resolution source equivalents are promoted.
enum PaperDocumentCoverGeometry{
    static let widthToHeight:CGFloat=163/45
    static func hasExplicit(custom:NoteCoverImage?,paperIndex:Int?,artworkIndex:Int?,hidden:Bool)->Bool{
        !hidden && (custom != nil || paperIndex != nil || artworkIndex != nil)
    }
    static func asset(paperIndex:Int?,artworkIndex:Int?,dark:Bool)->String?{
        if let paperIndex{
            if paperIndex==3{return "paper_p4_document"}
            if paperIndex==0{return "paper_p5_document"}
            // These two existing book thumbnails include mock spines. The
            // actual paired document artwork is the corresponding genuine
            // crop; keep book thumbnails and automatic art unchanged.
            if paperIndex==5{return dark ? "paper_crop0d":"paper_crop0l"}
            if paperIndex==6{return dark ? "paper_crop1d":"paper_crop1l"}
            return PaperNoteArtwork.asset(index:paperIndex,dark:dark)
        }
        if let artworkIndex{return (dark ? "dark_":"light_")+"expand_thumb_"+String(artworkIndex)}
        return nil
    }
    static func value(custom:NoteCoverImage?,paperIndex:Int?,artworkIndex:Int?)->String{
        if custom != nil{return "Custom image"}
        if let paperIndex{return "Paper artwork "+String(paperIndex+1)}
        if let artworkIndex{return "Artwork "+String(artworkIndex+1)}
        return "No cover"
    }
    static func centerFillRect(source:CGSize,target:CGSize)->CGRect?{
        guard source.width.isFinite,source.height.isFinite,target.width.isFinite,target.height.isFinite,
              source.width>0,source.height>0,target.width>0,target.height>0 else{return nil}
        let scale=max(target.width/source.width,target.height/source.height)
        let size=CGSize(width:source.width*scale,height:source.height*scale)
        guard scale.isFinite,size.width.isFinite,size.height.isFinite else{return nil}
        return CGRect(x:(target.width-size.width)/2,y:(target.height-size.height)/2,width:size.width,height:size.height)
    }
}
struct PaperSelectedDocumentCover:View{
    let custom:NoteCoverImage?
    let paperIndex:Int?
    let artworkIndex:Int?
    let dark:Bool
    var body:some View{
        GeometryReader{geometry in
            Group{
                if let custom{CustomCoverThumbnail(cover:custom)}
                else if let asset=PaperDocumentCoverGeometry.asset(paperIndex:paperIndex,artworkIndex:artworkIndex,dark:dark),
                        let image=UIImage(named:asset),
                        let actual=PaperDocumentCoverGeometry.centerFillRect(source:image.size,target:geometry.size){
                    Image(uiImage:image).resizable().frame(width:actual.width,height:actual.height)
                        .position(x:actual.midX,y:actual.midY)
                }else{
                    ZStack{Color.secondary.opacity(0.08);PaperCopy(value:"Cover image unavailable",size:13,color:GrapseePaperPalette(dark:dark).secondary)}
                }
            }.frame(width:geometry.size.width,height:geometry.size.height).clipped()
        }.aspectRatio(PaperDocumentCoverGeometry.widthToHeight,contentMode:.fit).frame(maxWidth:.infinity)
    }
}
private struct EditorPressStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration)->some View {
        configuration.label.opacity(configuration.isPressed ? 0.76:1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97:1)
            .animation(reduceMotion ? nil:.easeOut(duration:0.12),value:configuration.isPressed)
    }
}
private struct EditorSceneView:View,Equatable {
    let dark:Bool
    let prefix:String
    let quietDesk:Bool
    let backdrop:Color
    let reduceMotion:Bool
    var body:some View {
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
}

private final class EditorViewBlockProjection:ObservableObject {
    struct Snapshot {
        let blocks:[EditorBlock]
        let byID:[Int:EditorBlock]
        let tasks:[EditorTask]
    }
    private var body:String?
    private var kind:NoteKind?
    private var version:Int?
    private var current:Snapshot?
    private var currentRuns:[RichRun]?
    private var runProjection:[NSRange:[RichRun]]=[:]
    private struct ContentKey{
        let title:String,body:String,kind:NoteKind,version:Int?
        let hasAttachments:Bool
        let cover:NoteCoverImage?
        func matches(_ other:ContentKey)->Bool{
            kind==other.kind && version==other.version && hasAttachments==other.hasAttachments && cover==other.cover &&
                title.utf8.elementsEqual(other.title.utf8) && body.utf8.elementsEqual(other.body.utf8)
        }
    }
    private var contentKey:ContentKey?
    private var contentValid=false
    func validContent(_ draft:EditorDraft)->Bool{
        let key=ContentKey(title:draft.title,body:draft.body,kind:draft.kind,version:draft.richVersion,
                           hasAttachments:!draft.attachments.isEmpty,cover:draft.customCover)
        if let contentKey,contentKey.matches(key){return contentValid}
        // Use the canonical predicate, not an inferred UI duplicate. A
        // valid private cover can require full PNG CRC validation, so the
        // fixed header, helper and Save face share one exact immutable read.
        let value=draft.validContent
        contentKey=key;contentValid=value
        return value
    }
    func snapshot(_ draft:EditorDraft)->Snapshot{
        // String's canonical equality is insufficient for UTF-16 offsets:
        // compare exact bytes and include the rich legacy-escape version.
        if let current,let body,kind==draft.kind,version==draft.richVersion,
           body.utf8.elementsEqual(draft.body.utf8){return current}
        let blocks=draft.blocks
        let tasks=blocks.compactMap{block in block.checked.map{EditorTask(id:block.id,text:block.text,checked:$0)}}
        let snapshot=Snapshot(blocks:blocks,byID:Dictionary(uniqueKeysWithValues:blocks.map{($0.id,$0)}),tasks:tasks)
        body=draft.body;kind=draft.kind;version=draft.richVersion;current=snapshot
        return snapshot
    }
    func projected(_ runs:[RichRun],onto range:NSRange)->[RichRun]{
        if currentRuns != runs{currentRuns=runs;runProjection.removeAll(keepingCapacity:true)}
        guard !runs.isEmpty else{return []}
        if let cached=runProjection[range]{return cached}
        let result=NotesRichDisplay.project(runs,onto:range)
        if runProjection.count>=96{runProjection.removeAll(keepingCapacity:true)}
        runProjection[range]=result
        return result
    }
}

/// A real device-local reminder is staged against the existing draft
/// identity. The scheduling service is not invoked until durable note Save.
/// Presentation only: recurrence plans and real scheduler/receipt states are
/// supplied by the sidecar. Never infer a delivery from the clock.
enum PaperReminderPresentation{
    static func repeatLabel(_ value:PaperReminderRepeat)->String{
        switch value{case .once:return "Never";case .daily:return "Every day";case .weekly:return "Every week"}
    }
    static func alertLabel(_ value:Int)->String{
        switch value{case 0:return "At the time";case 60:return "1 hour before";default:return "\(value) minutes before"}
    }
    static func date(_ value:Date,zoneID:String?)->String{
        let formatter=DateFormatter()
        formatter.dateStyle = .medium;formatter.timeStyle = .short
        if let zoneID,let zone=TimeZone(identifier:zoneID){formatter.timeZone=zone}
        return formatter.string(from:value)
    }
    static func time(_ value:Date,zoneID:String?)->String{
        let formatter=DateFormatter();formatter.dateStyle = .none;formatter.timeStyle = .short
        if let zoneID,let zone=TimeZone(identifier:zoneID){formatter.timeZone=zone}
        return formatter.string(from:value)
    }
    static func plan(selection:Date,existing:PaperReminder?,loadedDate:Date?,repeatMode:PaperReminderRepeat,alertMinutes:Int,zoneID:String)->PaperReminderPlan{
        let candidate=PaperReminderPlan(dueAt:selection,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID)
        // The next event is displayed for an existing recurring series. An
        // unchanged editor must retain its original wall-clock anchor.
        if let existing,selection==(loadedDate ?? existing.nextDueAt ?? existing.dueAt),
            candidate.repeatMode==existing.repeatMode,candidate.alertMinutes==existing.alertMinutes,candidate.zoneID==existing.zoneID{
            return existing.plan
        }
        return candidate
    }
    static func canConfirm(_ plan:PaperReminderPlan,existing:PaperReminder?,now:Date=Date())->Bool{
        guard plan.valid else{return false}
        if let existing,existing.plan==plan{return plan.next(after:now) != nil}
        return plan.dueAt.addingTimeInterval(-Double(plan.alertMinutes)*60)>now
    }
    static func status(_ row:PaperReminder)->String{
        guard row.status == .scheduled,row.repeatMode != .once else{return row.status.displayLabel}
        if row.nativeRepeating==true{return "Repeating reminder confirmed on this device"}
        if let count=row.confirmedOccurrenceCount,count>0,let through=row.confirmedThrough{
            return "\(count) upcoming alert\(count==1 ? "":"s") confirmed through "+date(through,zoneID:row.zoneID)
        }
        return "Next repeating alert is not yet confirmed"
    }
    static func eventDate(_ row:PaperReminder)->Date{row.lastDeliveredAt ?? row.nextDueAt ?? row.dueAt}
}

struct PaperReminderDraftSheet: View{
    let service:PaperReminderService?
    let draftID:UUID
    let savedNoteID:UUID?
    let onChanged:(Bool)->Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var dueAt=Date().addingTimeInterval(3600)
    @State private var loadedDate:Date?
    @State private var repeatMode:PaperReminderRepeat = .once
    @State private var alertMinutes=0
    @State private var zoneID=TimeZone.current.identifier
    @State private var minimumDate=Date()
    @State private var staged:PaperReminder?
    @State private var busy=false
    @State private var loading=true
    @State private var readable=true
    @State private var message:String?
    @State private var confirmOwner=UUID()
    @State private var confirmTask:Task<Void,Never>?
    private var palette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var selectedPlan:PaperReminderPlan{
        PaperReminderPresentation.plan(selection:dueAt,existing:staged,loadedDate:loadedDate,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID)
    }
    private var validSelection:Bool{PaperReminderPresentation.canConfirm(selectedPlan,existing:staged)}
    var body:some View{
        let owner=confirmOwner
        return ScrollView{
            VStack(alignment:.leading,spacing:16){
                HStack{
                    GrapseePaperIcon(name:"BellPlus",size:24,color:palette.action)
                    Text("Reminder").font(GrapseePaperTypography.font(22,bold:true)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button{dismiss()}label:{
                        GrapseePaperIcon(name:"X",size:18,color:palette.text).frame(width:44,height:44).contentShape(Rectangle())
                    }.disabled(busy).accessibilityLabel("Close reminder").accessibilityIdentifier("paper-reminder-close")
                }
                Text(savedNoteID==nil ? "Choose when your device should remind you. The reminder is scheduled only after this note is saved.":"Choose when your device should remind you about the saved note. Unsaved edits remain separate.")
                    .font(GrapseePaperTypography.font(15)).foregroundStyle(palette.secondary).fixedSize(horizontal:false,vertical:true)
                if let staged{
                    VStack(alignment:.leading,spacing:5){
                        Text(PaperReminderPresentation.date(staged.nextDueAt ?? staged.dueAt,zoneID:staged.zoneID)).font(.headline)
                        Text(staged.status == .staged && staged.plan.next(after:Date())==nil ? "The staged alert time passed. Choose a new time before saving.":PaperReminderPresentation.status(staged))
                            .font(.subheadline).foregroundStyle(palette.secondary)
                    }.accessibilityIdentifier("paper-reminder-staged")
                }
                DatePicker("Remind me",selection:$dueAt,in:minimumDate...,displayedComponents:[.date,.hourAndMinute])
                    .datePickerStyle(.compact).frame(minHeight:44)
                    .disabled(busy || loading)
                    .accessibilityIdentifier("paper-reminder-date")
                    .environment(\.timeZone,TimeZone(identifier:zoneID) ?? .current)
                Menu{
                    ForEach(PaperReminderRepeat.allCases,id:\.rawValue){value in
                        Button{repeatMode=value}label:{if repeatMode==value{Label(PaperReminderPresentation.repeatLabel(value),systemImage:"checkmark")}else{Text(PaperReminderPresentation.repeatLabel(value))}}
                    }
                }label:{reminderOption("Repeat",value:PaperReminderPresentation.repeatLabel(repeatMode))}
                    .disabled(busy || loading).accessibilityLabel("Repeat").accessibilityValue(PaperReminderPresentation.repeatLabel(repeatMode))
                    .accessibilityIdentifier("paper-reminder-repeat")
                Menu{
                    ForEach([0,5,15,60],id:\.self){value in Button{alertMinutes=value}label:{if alertMinutes==value{Label(PaperReminderPresentation.alertLabel(value),systemImage:"checkmark")}else{Text(PaperReminderPresentation.alertLabel(value))}}}
                }label:{reminderOption("Alert",value:PaperReminderPresentation.alertLabel(alertMinutes))}
                    .disabled(busy || loading).accessibilityLabel("Alert").accessibilityValue(PaperReminderPresentation.alertLabel(alertMinutes))
                    .accessibilityIdentifier("paper-reminder-alert")
                if repeatMode != .once || alertMinutes>0{
                    Text("Time zone: "+zoneID).font(.footnote).foregroundStyle(palette.secondary)
                    if zoneID != TimeZone.current.identifier{Button("Use current device time zone"){zoneID=TimeZone.current.identifier}.frame(minHeight:44).disabled(busy)}
                }
                if !validSelection && !loading{Text("Choose a future alert time, allowing for the selected early alert.").font(.footnote).foregroundStyle(palette.secondary)}

                if let message{
                    Text(message).font(.subheadline).foregroundStyle(palette.destructive)
                        .fixedSize(horizontal:false,vertical:true).accessibilityIdentifier("paper-reminder-feedback")
                }
                if busy || loading{ProgressView("Checking reminder…").accessibilityIdentifier("paper-reminder-progress")}
                Button{confirm(owner:owner)}label:{
                    Text(staged==nil ? "Set reminder":"Update reminder").font(GrapseePaperTypography.font(15,bold:true))
                        .foregroundStyle(palette.onPrimary).frame(maxWidth:.infinity,minHeight:44)
                        .background(palette.primaryFill,in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(service==nil || !readable || busy || loading || !validSelection)
                    .accessibilityIdentifier("paper-reminder-confirm")
                if staged != nil{
                    Button(role:.destructive,action:cancelStaged){
                        Label(savedNoteID==nil ? "Remove staged reminder":"Cancel reminder",systemImage:"trash")
                            .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                    }.disabled(busy || !readable).accessibilityIdentifier("paper-reminder-remove-stage")
                }
                Text("Private to this device. The notification will not contain note text.")
                    .font(.footnote).foregroundStyle(palette.secondary)
            }.padding(22).frame(maxWidth:540).frame(maxWidth:.infinity)
        }.foregroundStyle(palette.text).background(palette.background.ignoresSafeArea())
            .tint(palette.action).interactiveDismissDisabled(busy)
            .presentationDetents([.medium,.large]).task{await loadStaged()}
            .onDisappear{confirmTask?.cancel();confirmTask=nil;confirmOwner=UUID();busy=false}
    }
    private func loadStaged()async{
        defer{loading=false}
        guard let service else{readable=false;message="The local reminder store is unavailable.";return}
        do{
            if let savedNoteID{
                let rows=try await service.list()
                staged=rows.first{$0.noteID==savedNoteID && $0.status != .canceled}
            }else{
                staged=try service.staged(draftID:draftID)
                onChanged(staged != nil)
            }
            if let staged{adopt(staged)}
        }catch{readable=false;message="Reminders could not be read. The existing selection was not changed."}
    }
    private func adopt(_ row:PaperReminder){
        repeatMode=row.repeatMode;alertMinutes=row.alertMinutes;zoneID=row.zoneID ?? TimeZone.current.identifier
        let displayed=row.nextDueAt ?? row.dueAt
        if row.plan.next(after:Date()) != nil{
            if displayed>=minimumDate{dueAt=displayed}
            else if let next=row.plan.next(after:Date()){dueAt=next.dueAt}
            loadedDate=dueAt
        }else{
            dueAt=Date().addingTimeInterval(max(3600,Double(row.alertMinutes)*60+60));loadedDate=nil
        }
    }
    private func reminderOption(_ title:String,value:String)->some View{
        HStack{Text(title).font(GrapseePaperTypography.font(14));Spacer();Text(value).font(GrapseePaperTypography.font(13,bold:true));GrapseePaperIcon(name:"ChevronDown",size:14,color:palette.secondary)}
            .frame(minHeight:44).contentShape(Rectangle())
    }
    private func confirm(owner:UUID){
        guard confirmOwner==owner,let service,readable,!busy,!loading,validSelection else{return}
        let chosen=selectedPlan,confirmedSelection=staged
        busy=true;message=nil
        confirmTask=Task{@MainActor in
            defer{if confirmOwner==owner{busy=false;confirmTask=nil}}
            do{
                if savedNoteID==nil{
                    // Retain the user's exact explicit draft intention even
                    // when notification authorization is denied. Reconfirming
                    // an unchanged time preserves the existing staged ID.
                    let current=try service.staged(draftID:draftID)
                    guard current==confirmedSelection else{
                        staged=current;loadedDate=nil;if let current{adopt(current)};onChanged(current != nil)
                        message="The staged reminder changed. Review its current time before applying a change."
                        return
                    }
                    if let current,current.plan==chosen{
                        staged=current
                    }else{
                        let result=try await service.stage(draftID:draftID,dueAt:chosen.dueAt,expected:confirmedSelection,checkExpected:true,repeatMode:chosen.repeatMode,alertMinutes:chosen.alertMinutes,zoneID:chosen.zoneID ?? zoneID)
                        guard confirmOwner==owner,!Task.isCancelled else{return}
                        staged=result
                    }
                    guard confirmOwner==owner,!Task.isCancelled else{return}
                    loadedDate=dueAt;onChanged(true)
                    let permission=try? await service.requestPermission()
                    guard confirmOwner==owner,!Task.isCancelled else{return}
                    if permission==true{dismiss()}
                    else{
                        message=permission==false ?
                            "Reminder time kept in your draft. Notifications are disabled, so it is not scheduled. Save the note to retain it in Notifications and retry later.":
                            "Reminder time kept in your draft. Notification permission could not be confirmed. No notification has been scheduled."
                    }
                    return
                }
                guard let savedNoteID else{return}
                // This explicit Confirm is the only permission request here.
                // A denial or permission error must not discard the chosen
                // saved-note intent: the service records FAILED from the
                // actual OS authorization state without adding a notification.
                let permission=try? await service.requestPermission()
                guard confirmOwner==owner,!Task.isCancelled else{return}
                guard PaperReminderPresentation.canConfirm(chosen,existing:confirmedSelection) else{
                    message="That alert time passed while permission was pending. Choose a new time.";return
                }
                let current=try await service.list().first{$0.noteID==savedNoteID && $0.status != .canceled}
                guard confirmOwner==owner,!Task.isCancelled else{return}
                // Replacing a saved reminder requires the user to confirm
                // a new time. Reject an unseen concurrent replacement/cancel.
                guard current==confirmedSelection else{
                    staged=current;loadedDate=nil;if let current{adopt(current)}
                    message="This reminder changed while you were editing. Review its current time before applying a change."
                    return
                }
                let result:PaperReminder
                if let current,current.plan==chosen{
                    if current.status == .failed{
                        result=try await service.retry(id:current.id,expectedGeneration:current.generation)
                    }
                    else{result=current}
                }else{
                    result=try await service.scheduleSaved(noteID:savedNoteID,dueAt:chosen.dueAt,expected:confirmedSelection,checkExpected:true,repeatMode:chosen.repeatMode,alertMinutes:chosen.alertMinutes,zoneID:chosen.zoneID ?? zoneID)
                }
                guard confirmOwner==owner,!Task.isCancelled else{return}
                staged=result;loadedDate=dueAt
                if result.status != .scheduled{
                    message=result.failure ?? (permission==false ?
                        "Notification permission is disabled. The local reminder is retained; scheduling is not confirmed.":
                        result.status.displayLabel)
                }
            }catch{
                guard confirmOwner==owner,!Task.isCancelled else{return}
                message=(error as? LocalizedError)?.errorDescription ?? "The reminder change could not be verified. Your note is unchanged."
            }
        }
    }
    private func cancelStaged(){
        guard let service,readable,!busy else{return}
        busy=true;message=nil
        Task{@MainActor in
            defer{busy=false}
            do{
                if savedNoteID != nil{
                    guard let staged else{return}
                    let latest=try await service.list().first{$0.noteID==savedNoteID && $0.status != .canceled}
                    guard latest==staged else{self.staged=latest;loadedDate=nil;if let latest{adopt(latest)};message="The reminder changed. Review its current status before removing it.";return}
                    try await service.cancel(id:staged.id,expected:staged,checkExpected:true)
                }else{try service.cancelDraft(draftID:draftID,expected:staged,checkExpected:true);onChanged(false)}
                staged=nil;dismiss()
            }catch{message="The reminder cancellation could not be verified. Refresh its status before trying again."}
        }
    }
}

struct ReferenceNoteEditor: View {
    @Binding var draft:EditorDraft
    let folders:[NoteFolder]
    let tags:[NoteTag]
    let reminderService:PaperReminderService?
    let templateStore:PaperTemplateStore?
    let reminderStaged:Bool
    let reminderStatusUnavailable:Bool
    let activeRecoveryProtection:ActiveEditorProtection
    let onReminderStageChanged:(Bool)->Void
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
    let saving:Bool
    let customCoverCandidate:NoteCoverImage?
    let originalCoverCandidate:PaperVisual?
    let onChooseCustomCover:(Bool)->Void
    let onClearCustomCoverCandidate:()->Void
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
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo:.body) private var typeScale:CGFloat=1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var blockProjection=EditorViewBlockProjection()
    @State private var sheet:Sheet?
    private enum PendingCommit:Equatable {case save,draft}
    @State private var pendingCommit:PendingCommit?
    @State private var stagedArtwork:Int?
    @State private var stagedPaperCoverIndex:Int?
    @State private var stagedHideCover=false
    @State private var coverCatalogPage=0
    @State private var themeCatalogPage=0
    @State private var templateCatalogPage=0
    private static let catalogPageSize=4
    @State private var stagedCustomCover:NoteCoverImage?
    @State private var stagedOriginal:PaperVisual?
    @State private var keepOriginalCover=false
    @State private var stagedCatalogueTitle:String?
    private struct CoverChooserOwner{
        let id=UUID()
        let expected:EditorDraft
        func matches(_ current:EditorDraft)->Bool{
            current.id==expected.id && current.original==expected.original && current.origin==expected.origin &&
            current.updatedAt==expected.updatedAt && current.sameContent(expected)
        }
    }
    private struct CoverChooserCandidate:Equatable{
        let legacy:Int?
        let paper:Int?
        let custom:NoteCoverImage?
        let original:PaperVisual?
        let hidden:Bool
        let title:String?
    }
    private struct InstalledCoverRequest:Identifiable{
        let id=UUID()
        let owner:CoverChooserOwner
        let expected:CoverChooserCandidate
        var originals=false
    }
    @State private var coverChooserOwner:CoverChooserOwner?
    @State private var coverChooserVisible=false
    @State private var coverPhotoOwner:CoverChooserOwner?
    @State private var coverPhotoMismatch=false
    @State private var installedCoverRequest:InstalledCoverRequest?
    @State private var coverNestedSession:InstalledCoverRequest?
    @State private var coverPickerRequested=false
    @State private var queuedSheet:Sheet?
    private enum DismissedOption {case saveDraft,delete,checklist}
    @State private var dismissedOption:DismissedOption?
    @State private var coverError=""
    @State private var visualImport:UUID?
    @State private var visualMessage=""
    @State private var visualLabelOwner:PaperInlineVisual?
    @State private var visualLabelText="",visualLabelOpen=false
    @State private var pendingBookRemoval:PaperTemplateGroup?
    @State private var bookRemovalOwner:EditorDraft?
    @State private var visualIconOwner:EditorDraft?
    @State private var stagedTheme:Int?
    @State private var stagedPaper:String?
    @State private var stagedPen:String?
    @State private var themeError=""
    @State private var stagedTemplate:NoteTemplate?
    @State private var templateExpanded=false
    @State private var confirmTemplate=false
    @State private var templateMessage=""
    private struct WritingTarget{
        let body:String,selection:NSRange,field:String
        let typing:[String:String],token:NSRange?,source:String?,unsupported:Bool
    }
    @State private var commandTarget:WritingTarget?
    @State private var linkTarget:WritingTarget?
    @State private var commandSession=UUID()
    @State private var commandOpen=false
    @State private var commandQuery=""
    @State private var commandCategory="All"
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
    @State private var taskEntryReveal=0
    @State private var pendingAttachment:String?
    @State private var pendingTask:Int?
    @State private var confirmDeleteAttachment=false
    @State private var confirmDeleteTask=false
    private struct PaperTaskDrag{
        let token:UUID
        let source:EditorTaskActionSource
        let from:Int
    }
    @State private var paperTaskConfirmation=EditorTaskConfirmationGate()
    @State private var paperTaskDrag:PaperTaskDrag?
    @State private var paperTaskActionMismatch=false
    @State private var focusedBody=false
    @State private var showEmptyChecklistIntro=false
    @State private var unsupportedSelection=false
    @State private var titleFocused=false
    @State private var taskFocused=false
    @State private var paperTaskViewOverride:Bool?
    @AppStorage("grapsee.paper.editorLayout") private var paperEditorLayout="automatic"
    @State private var paperCompletedExpanded=true
    @State private var paperClearCompleted=false
    @State private var paperDueCandidate=Date()
    @State private var paperCoverCategory="All"
    @State private var paperDueOpen=false
    @State private var paperStickerSelection:String?
    @State private var paperStickerReveal=UUID()
    @State private var paperStickerRevealAfterDismiss:UUID?
    @State private var paperStickerOpenToken=UUID()
    @State private var paperStickerEditorActive=false
    private struct StickerPickerRequest{
        let id:UUID
        let source:PaperNoteStickerInsertSource
        var draftID:UUID{source.expected.id}
    }
    @State private var paperStickerRequest:StickerPickerRequest?
    private enum Sheet:String,Identifiable {case tags,artwork,themes,templates,options,folders,reminder,stickers,inlineIcons,writingPapers
        var id:String{rawValue}
    }
    private var checklist:Bool{draft.kind == .checklist}
    private var projectedBlocks:EditorViewBlockProjection.Snapshot {blockProjection.snapshot(draft)}
    private func currentBlock(_ id:Int)->EditorBlock?{projectedBlocks.byID[id]}
    private var dark:Bool{scheme == .dark}
    private var paperEditor:Bool{paper}
    private var paperChecklistView:Bool{checklist && (paperTaskViewOverride ?? (draft.original==nil || !projectedBlocks.blocks.contains{$0.checked==nil && !$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}))}
    private var paperPopulated:Bool{draft.original != nil || checklist}
    private var paperPalette:GrapseePaperPalette{.init(dark:dark)}
    private var prefix:String{dark ? "dark_":"light_"}
    private func rgb(_ v:Int)->Color{Color(red:Double((v>>16)&255)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255)}
    private var customColors:NotesPersonalizationUI.Colors? {NotesPersonalizationUI.colors(draft.themeIndex,dark:dark,paper:draft.paperColor,pen:draft.penColor)}
    private var ink:Color {customColors?.ink ?? (paperEditor ? paperPalette.text : (dark ? rgb(0xf6e7cd):rgb(0x2b1d11)))}
    private var documentPen:Color {customColors?.pen ?? ink}
    private var tertiary:Color {customColors?.muted ?? (paperEditor ? paperPalette.muted : (dark ? rgb(0xb3a68e):rgb(0x71644e)))}
    private var gold:Color {customColors?.accent ?? (paperEditor ? paperPalette.action : (dark ? rgb(0xe4c47c):rgb(0x96732e)))}
    private var caretInk:UIColor{UIColor(customColors?.accent ?? (paperEditor ? paperPalette.action:rgb(dark ? 0xccae68:0x8c6d36)))}
    private var surface:Color {customColors?.background ?? (paperEditor ? paperPalette.background:(dark ? rgb(checklist ? 0x201f1e:0x202b25):rgb(0xfdf1dd)))}
    private var backdrop:Color {((draft.themeIndex != nil || draft.paperColor != nil) ? customColors?.background:nil) ?? (paperEditor ? paperPalette.background:(checklist ? (dark ? rgb(0x111111):rgb(0xfbf5ed)) : (dark ? rgb(0x121b17):rgb(0xf9eed9))))}
    private var validURL:Bool{RichTextCore.canonicalValue(key:"link",value:linkText) != nil}
    private var hasSavableContent:Bool {blockProjection.validContent(draft)}
    private var valid:Bool {hasSavableContent && !mediaBusy && !saving}
    private var commitInProgress:Bool {saving || pendingCommit != nil}
    private var saveRequirement:String {
        checklist ? "Add a title, task, text, attachment or your own cover.":"Add a title, text, attachment or your own cover."
    }
    private var folderName:String{folders.first{$0.id==draft.folderId}?.name ?? "Inbox"}
    private var date:String{draft.updatedAt.formatted(date:.abbreviated,time:.shortened)}
    private var scaleText:CGFloat{min(2.3,max(0.85,typeScale))}
    private func f(_ value:CGFloat,_ u:CGFloat,bold:Bool=false)->Font {
        .custom(bold ? "Georgia-Bold":"Georgia",fixedSize:max(12,value*u)*scaleText)
    }
    private func nativeFont(_ value:CGFloat,_ u:CGFloat)->UIFont {
        if paperEditor{return GrapseePaperTypography.uiFont(max(15,value*u)*scaleText)}
        return UIFont(name:"Georgia",size:max(14,value*u)*scaleText) ?? .systemFont(ofSize:max(14,value*u)*scaleText)
    }
    private func txt(_ text:String,_ size:CGFloat,_ u:CGFloat,bold:Bool=false)->Text {
        Text(text).font(f(size,u,bold:bold))
    }
    private func icon(_ name:String,_ u:CGFloat,_ size:CGFloat=37)->some View{
        Image(systemName:name).font(.system(size:max(15,size*u),weight:.regular))
    }
    private func plate(_ tile:EditorChrome.Tile,_ selected:Bool=false)->some View{
        Group {
            if checklist || customColors != nil {
                Capsule().fill(selected ? (customColors?.accent ?? rgb(dark ? 0x51492a:0x747a39)):surface.opacity(dark ? 0.57 : 0.65))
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
            let condensedCommands=commandOpen && g.size.height<300
            ZStack {
                backdrop.ignoresSafeArea()
                if paperEditor {
                    if draft.templatePresentation?.layoutAttached==true || draft.hasVisuals {paperPopulatedWritingPage(g.size,u)}
                    else if paperChecklistView{paperChecklistPage(g.size,u)}
                    else if paperPopulated{paperPopulatedWritingPage(g.size,u)}
                    else{paperWritingPage(g.size,u)}
                }else{
                if !checklist && draft.themeIndex==nil && draft.paperColor==nil {editorScene(quietDesk:needsQuietDesk(height:g.size.height,unit:u))}
                VStack(spacing:0) {
                    Group{if condensedCommands{compactCommandHeader(u)}else if checklist{checklistHeader(u)}else{noteHeader(u)}}
                        .padding(.horizontal,checklist ? 53*u:61*u).padding(.top,10*u).frame(maxWidth:560).layoutPriority(2)
                    // Cover, theme, and templates are real initial-entry
                    // controls. Keep them outside the document scroll and
                    // always above the native keyboard, not behind More.
                    personalizationBar(u)
                        .padding(.horizontal,checklist ? 53*u:61*u).padding(.top,3).frame(maxWidth:560).layoutPriority(2)
                    saveStatusLine
                        .padding(.horizontal,checklist ? 53*u:61*u).padding(.top,2).frame(maxWidth:560)
                    ScrollViewReader{proxy in
                    ScrollView {
                        VStack(alignment:.leading,spacing:21*u) {
                            titleField(u)
                            if draft.customCover != nil || draft.artworkIndex != nil || draft.paperCoverIndex != nil {
                                NotesCoverArtwork(custom:draft.customCover,asset:prefix+"expand_thumb_"+String(draft.artworkIndex ?? 0),paperIndex:draft.paperCoverIndex,hidden:draft.hideCover==true)
                                    .frame(height:170*u).frame(maxWidth:.infinity).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius:12)).accessibilityLabel("Selected note cover")
                                    .accessibilityIdentifier("editor-selected-cover")
                                    .accessibilityValue(draft.customCover != nil ? "Custom image":draft.paperCoverIndex.map{"Paper artwork "+String($0+1)} ?? "Artwork "+String((draft.artworkIndex ?? 0)+1))
                            }
                            if checklist {checklistMetadata(u);checklistContent(u)}
                            else {
                                noteMetadata(u)
                                divider(u)
                                noteWriting(u,max(160,g.size.height-(commandOpen ? 640:410)*u)).id("note-body")
                            }
                            paperStickerEditorRegion
                            attachmentList(u)
                        }.padding(.horizontal,checklist ? 53*u:61*u).padding(.top,21*u)
                            .padding(.bottom,22*u).frame(maxWidth:560)
                    }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
                        .onChange(of:paperStickerReveal){_ in proxy.scrollTo("editor-sticker-board",anchor:.bottom)}
                        .onChange(of:writingFocusRequest){_ in
                            if checklist{proxy.scrollTo(lastWritingField,anchor:.center)}
                            else if lastWritingField=="note-body"{proxy.scrollTo("note-body",anchor:.top)}
                        }
                        .onChange(of:focusedBody){focused in
                            if !checklist && focused{proxy.scrollTo("note-body",anchor:.top)}
                        }
                        .onChange(of:taskEntryReveal){_ in
                            if checklist{proxy.scrollTo("checklist-task-input",anchor:.bottom)}
                        }
                        .onChange(of:taskFocused){focused in
                            if checklist && focused{proxy.scrollTo("checklist-task-input",anchor:.bottom)}
                        }
                        .onChange(of:g.size.height){_ in
                            // The native UITextField is not a SwiftUI
                            // FocusState target. Follow its actual trailing
                            // row after the keyboard changes the viewport.
                            if checklist && taskFocused{proxy.scrollTo("checklist-task-input",anchor:.bottom)}
                            else if !checklist && focusedBody{proxy.scrollTo("note-body",anchor:.top)}
                        }
                    }
                    if commandOpen{
                        commandPalette(u,height:paletteViewportHeight(g.size.height,u),width:min(g.size.width,560),condensed:condensedCommands)
                            .padding(.horizontal,12).padding(.bottom,4)
                    }
                    if !condensedCommands{
                    HStack(spacing:12*u){
                        writingControls(u)
                        Spacer(minLength:0)
                        if !checklist && !commandOpen {
                            circle("tag",u,"Manage tags",id:"editor-tags"){endEditing();sheet = .tags}
                            circle(draft.favorite ? "star.fill":"star",u,draft.favorite ? "Remove favorite":"Favorite",id:"editor-favorite"){draft.favorite.toggle()}
                                .foregroundColor(draft.favorite ? gold:ink).accessibilityAddTraits(draft.favorite ? .isSelected:[])
                            if !dynamicType.isAccessibilitySize{saveDraftButton(u)}
                        }
                    }.padding(.horizontal,33*u).padding(.bottom,12*u).frame(maxWidth:560)
                    if !checklist && dynamicType.isAccessibilitySize && !commandOpen {
                        HStack{Spacer();saveDraftButton(u)}.padding(.horizontal,33*u).padding(.bottom,6*u).frame(maxWidth:560)
                    }
                    }
                }.foregroundStyle(ink).accessibilityHidden(sheet != nil)
                }
            }
        }
        .onAppear{
            paperStickerEditorActive=true
            if paper && paperTaskViewOverride==nil{
                if checklist && paperEditorLayout != "automatic"{paperTaskViewOverride=paperEditorLayout=="checklist"}
                else{paperTaskViewOverride=paperChecklistView}
            }
        }
        .onChange(of:draft.body){_ in
            if let target=commandTarget,!sameBody(target){closeCommands(restore:false)}
            if let target=linkTarget,!sameBody(target){linkError="The document changed. Cancel and select the text again."}
        }
        .onChange(of:draft.id){_ in
            invalidatePaperTaskActions();paperStickerSelection=nil;paperStickerRequest=nil;paperStickerOpenToken=UUID()
            coverChooserOwner=nil;coverChooserVisible=false;coverPhotoOwner=nil;installedCoverRequest=nil;coverNestedSession=nil;coverPickerRequested=false;coverPhotoMismatch=false
        }
        .onDisappear{invalidatePaperTaskActions();paperStickerRequest=nil;paperStickerOpenToken=UUID();paperStickerEditorActive=false}
        .sheet(item:paperEditorModalBinding,onDismiss:afterEditorSheetDismiss){
            item in
            switch item {
            case .tags:tagSheet
            case .artwork:if paper{paperCoverPage}else{artworkSheet}
            case .themes:themeSheet
            case .templates:templateSheet
            case .options:optionsSheet
            case .folders:folderSheet
            case .reminder:PaperReminderDraftSheet(service:reminderService,draftID:draft.id,savedNoteID:draft.original?.id,onChanged:onReminderStageChanged)
            case .writingPapers:
                PaperOptionalStylePicker(role:"surface",p:paperPalette,close:{sheet=nil},choose:{row,bytes in
                    guard let owner=visualIconOwner,owner==draft,sheet == .writingPapers else{return}
                    sheet=nil;usePortable(NoteAttachment(name:row.title+".png",data:bytes),role:"paper",asset:row.id)
                })
            case .inlineIcons:
                PaperOwnedIconPicker(p:paperPalette,cancel:{sheet=nil},choose:{key in
                    guard visualIconOwner==draft,sheet == .inlineIcons,let bytes=PaperOwnedIconShelf.bytes(key) else{return}
                    sheet=nil;usePortable(NoteAttachment(name:key+".svg",data:bytes),role:"inline",asset:"paper-icon:"+key)
                })
            case .stickers:
                if let request=paperStickerRequest{
                    PaperNoteStickerPicker(close:{if paperStickerRequest?.id==request.id{paperStickerRequest=nil;sheet=nil}},
                        choose:{art in addPaperSticker(art,request:request)})
                }else{Text("Sticker selection is no longer active.").padding(22)}
            }
        }
        .fullScreenCover(item:paperEditorFullBinding,onDismiss:afterEditorSheetDismiss){item in
            if item == .artwork{paperCoverPage}else{paperTemplatePage}
        }
        .sheet(isPresented:$paperDueOpen){paperDueSheet}
        .onChange(of:customCoverCandidate){candidate in
            if candidate != nil{presentPendingCoverPhoto()}
        }
        .onChange(of:mediaBusy){busy in
            if !busy,coverPhotoOwner != nil,customCoverCandidate==nil,!coverPickerRequested{coverPhotoOwner=nil}
        }
        .alert("Image description",isPresented:$visualLabelOpen){
            TextField("Describe this image",text:$visualLabelText)
            Button("Cancel",role:.cancel){visualLabelOwner=nil}
            Button("Save"){defer{visualLabelOwner=nil};guard let item=visualLabelOwner,let updated=item.visual.relabel(visualLabelText) else{visualMessage="Use up to 240 characters without control characters.";return}
                var copy=draft;if copy.changeVisual(item,to:updated,anchorKind:item.anchorKind,anchorID:item.anchorId){draft=copy}}
        }
        .alert("Cover photo not applied",isPresented:$coverPhotoMismatch){Button("OK",role:.cancel){}}message:{
            Text("The note changed before the selected photo could be previewed. Your cover is unchanged. Choose the photo again.")
        }
        .overlay {
            if showLink{
                ZStack{
                    Color.black.opacity(0.43).ignoresSafeArea().onTapGesture{closeLink(restore:true)}
                    VStack(alignment:.leading,spacing:16){
                        Label("Link",systemImage:"link").font(.system(.title2,design:.serif)).foregroundStyle(ink)
                        TextField("https://",text:$linkText).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).textFieldStyle(.roundedBorder).accessibilityIdentifier("editor-link-url").onChange(of:linkText){_ in linkError=""}
                        if !linkText.isEmpty && !validURL{Text("Enter a valid HTTP or HTTPS address without credentials.").font(.footnote).foregroundStyle(tertiary)}
                        if !linkError.isEmpty{Text(linkError).font(.footnote).foregroundStyle(tertiary)}
                        HStack{
                            Button{closeLink(restore:true)}label:{Label("Cancel",systemImage:"xmark").font(.subheadline).frame(minHeight:44)}.buttonStyle(EditorPressStyle())
                            Spacer()
                            Button{
                                guard let value=RichTextCore.canonicalValue(key:"link",value:linkText) else{return}
                                if let target=linkTarget,restoreWritingTarget(target),onApplyStyle("link",value,target.token){closeLink(restore:true,applied:true)}
                                else{linkError="The selected text changed. Cancel and select it again."}
                            }label:{
                                Label("Apply",systemImage:"checkmark").font(.subheadline.weight(.semibold))
                                    .padding(.horizontal,14).frame(minWidth:86,minHeight:32)
                                    .background(Capsule().fill(gold.opacity(validURL ? 0.20:0.07)))
                                    .overlay(Capsule().strokeBorder(gold.opacity(validURL ? 0.65:0.25),lineWidth:0.8))
                                    .frame(minHeight:44).contentShape(Rectangle())
                            }.buttonStyle(EditorPressStyle()).disabled(!validURL).accessibilityIdentifier("editor-link-apply")
                        }
                    }.padding(22).background(surface,in:RoundedRectangle(cornerRadius:24)).overlay(RoundedRectangle(cornerRadius:24).stroke(gold.opacity(0.45),lineWidth:0.8)).padding(24)
                }
            }else if confirmDeleteAttachment {
                NotesDecisionCard(title:"Remove attachment?",message:"Only the copy attached to this draft is removed.",confirm:"Remove",cancel:"Cancel",destructive:true,action:{
                    if let id=pendingAttachment{onRemoveAttachment(id)};pendingAttachment=nil;confirmDeleteAttachment=false
                },dismiss:{pendingAttachment=nil;confirmDeleteAttachment=false})
            } else if paperClearCompleted {
                let request=paperTaskConfirmation.current
                NotesDecisionCard(title:"Clear completed tasks?",message:"Only completed tasks are removed from this draft. Other writing and attachments stay. You can undo this change.",confirm:"Clear",cancel:"Cancel",destructive:true,action:{
                    finishPaperTaskConfirmation(request,clear:true)
                },dismiss:{dismissPaperTaskConfirmation(request,clear:true)})
            } else if confirmDeleteTask {
                let request=paperTaskConfirmation.current,isPaper=paperEditor
                NotesDecisionCard(title:"Delete task?",message:"This removes the task from this draft.",confirm:"Delete",cancel:"Cancel",destructive:true,action:{
                    if isPaper{finishPaperTaskConfirmation(request,clear:false)}
                    else{if let id=pendingTask{onDeleteTask(id)};pendingTask=nil;confirmDeleteTask=false}
                },dismiss:{
                    if isPaper{dismissPaperTaskConfirmation(request,clear:false)}
                    else{pendingTask=nil;confirmDeleteTask=false}
                })
            } else if paperTaskActionMismatch{
                NotesDecisionCard(title:"Checklist changed",message:"Your current writing was kept. Choose the task again before changing it.",confirm:"OK",
                    action:{paperTaskActionMismatch=false},dismiss:{paperTaskActionMismatch=false})
            }
        }
        .toolbar {
            ToolbarItemGroup(placement:.keyboard) {
                Spacer()
                Button("Done"){endEditing()}.accessibilityIdentifier("editor-keyboard-done")
            }
        }
    }
    private func paperFullScreen(_ item:Sheet?)->Bool{paper && (item == .artwork || item == .templates)}
    private var paperEditorModalBinding:Binding<Sheet?>{
        Binding(get:{paperFullScreen(sheet) ? nil:sheet},set:{value in if value != nil || !paperFullScreen(sheet){sheet=value}})
    }
    private var paperEditorFullBinding:Binding<Sheet?>{
        Binding(get:{paperFullScreen(sheet) ? sheet:nil},set:{value in if value != nil || paperFullScreen(sheet){sheet=value}})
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
        EditorSceneView(dark:dark,prefix:prefix,quietDesk:quietDesk,backdrop:backdrop,reduceMotion:reduceMotion).equatable()
    }
    private func closeLink(restore:Bool,applied:Bool=false){
        if restore{suppressedSlashStart=linkTarget?.token?.location}
        if restore && !applied,let target=linkTarget{_ = restoreWritingTarget(target)}
        showLink=false;linkTarget=nil;linkSlashRange=nil;linkSlashSource=nil;linkError=""
        if restore{writingFocusRequest+=1}
    }
    private func endEditing() {
        // A Save tap can occur during an active IME composition. Commit the
        // actual visible native text before resigning and taking the durable
        // model snapshot; never send speculative text to the store.
        UIApplication.shared.sendAction(#selector(NotesWritingView.commitGrapseeWriting),to:nil,from:nil,for:nil)
        titleFocused=false;taskFocused=false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
        finishTaskEntry(refocus:false)
    }
    private func splitHeader(_ u:CGFloat)->Bool {dynamicType.isAccessibilitySize || u*934<340}
    private func compactCommandHeader(_ u:CGFloat)->some View{
        HStack(spacing:8){
            circle("arrow.left",u,"Back",id:"editor-cancel"){endEditing();onCancel()}
            Spacer(minLength:0)
            saveButton(u,compact:true).layoutPriority(2)
            moreMenu(u).layoutPriority(2)
        }.padding(.horizontal,-12*u)
    }
    private func noteHeader(_ u:CGFloat)->some View {
        VStack(spacing:4){
            HStack(spacing:14*u) {
                circle("arrow.left",u,"Back",id:"editor-cancel"){endEditing();onCancel()}
                Image(prefix+"leaf").resizable().scaledToFit().frame(width:60*u,height:75*u).accessibilityHidden(true)
                txt("Grapsee Notes",32,u,bold:true).lineLimit(1).minimumScaleFactor(0.62)
                Spacer(minLength:0)
                if !splitHeader(u){saveButton(u,compact:true).layoutPriority(2);moreMenu(u).layoutPriority(2)}
            }
            if splitHeader(u){
                HStack{Spacer();saveButton(u,compact:true).layoutPriority(2);moreMenu(u).layoutPriority(2)}
            }
        }.padding(.horizontal,-16*u)
    }
    private func checklistHeader(_ u:CGFloat)->some View {
        VStack(spacing:4){
            HStack(spacing:17*u) {
                circle("arrow.left",u,"Back",id:"editor-cancel"){endEditing();onCancel()}
                if dark {Rectangle().fill(gold).frame(width:1,height:42*u)}
                else {icon("checkmark.square",u,47).foregroundColor(gold)}
                txt("Checklist",36,u,bold:true).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:0)
                if !splitHeader(u){saveButton(u,compact:true).layoutPriority(2);moreMenu(u).layoutPriority(2)}
            }
            if splitHeader(u){
                HStack{Spacer();saveButton(u,compact:true).layoutPriority(2);moreMenu(u).layoutPriority(2)}
            }
        }.padding(.horizontal,-20*u)
    }
    private func showEditorSheet(_ next:Sheet){
        endEditing()
        if commandOpen{closeCommands(restore:false)}
        if sheet != nil{queuedSheet=next;sheet=nil}else{sheet=next}
    }
    private func afterEditorSheetDismiss(){
        // SwiftUI can deliver the previous sheet's dismissal after a later
        // cover chooser is already active. It cannot clear the newer choice.
        if sheet == .artwork,coverChooserOwner != nil{return}
        if sheet != .stickers{paperStickerRequest=nil}
        if sheet != .artwork{
            installedCoverRequest=nil;coverNestedSession=nil;stagedCatalogueTitle=nil;coverChooserVisible=false
            if queuedSheet != .artwork{coverChooserOwner=nil}
        }
        if let owner=paperStickerRevealAfterDismiss{
            paperStickerRevealAfterDismiss=nil
            if draft.id==owner{paperStickerReveal=UUID()}
        }
        if coverPickerRequested {
            coverPickerRequested=false
            guard let owner=coverPhotoOwner,owner.matches(draft) else{return}
            stagedOriginal=nil;stagedCustomCover=nil;stagedArtwork=nil;stagedPaperCoverIndex=nil;stagedHideCover=false
            onClearCustomCoverCandidate()
            DispatchQueue.main.async{
                guard coverPhotoOwner?.id==owner.id,owner.matches(draft),sheet==nil,!saving,!commitInProgress else{return}
                onChooseCustomCover(keepOriginalCover)
            }
        } else if let action=dismissedOption {
            dismissedOption=nil
            DispatchQueue.main.async{
                switch action {case .saveDraft:requestCommit(.draft);case .delete:onDelete();case .checklist:if paper{paperTaskViewOverride=true};onFormat(.checklist)}
            }
        } else if let next=queuedSheet {
            queuedSheet=nil
            DispatchQueue.main.async{sheet=next}
        } else if coverPhotoOwner != nil {
            // A different real sheet may have closed while Files was
            // returning. Retain only the exact still-active photo owner.
            if customCoverCandidate != nil{presentPendingCoverPhoto()}
        } else {
            // Candidate bytes are never retained as a canceled draft choice.
            stagedOriginal=nil;stagedCustomCover=nil;stagedArtwork=nil;stagedPaperCoverIndex=nil;stagedHideCover=false
            stagedTemplate=nil;templateExpanded=false
            onClearCustomCoverCandidate()
        }
    }
    private func openPaperStickerPicker(target:WritingTarget?=nil){
        guard paperStickerEditorActive,!mediaBusy,!commitInProgress,!saving else{return}
        if let target,!validToken(target){return}
        let owner=draft.id,token=UUID(),expectedSheet=sheet
        paperStickerOpenToken=token
        endEditing()
        DispatchQueue.main.async{
            guard paperStickerEditorActive,paperStickerOpenToken==token,draft.id==owner,sheet==expectedSheet,
                  !mediaBusy,!commitInProgress,!saving,target.map({validToken($0)}) ?? true else{return}
            let slash:PaperNoteStickerSlash?
            if let target,let range=target.token{
                guard let literal=target.source else{return}
                slash=PaperNoteStickerSlash(body:target.body,range:range,literal:literal,selection:target.selection,typing:target.typing)
            }else{slash=nil}
            // Capture after the actual native IME commit / focus transition.
            // The picker cannot retarget a later same-ID durable edit.
            paperStickerRequest=StickerPickerRequest(id:token,source:PaperNoteStickerInsertSource(expected:draft,slash:slash))
            showEditorSheet(.stickers)
        }
    }
    private func addPaperSticker(_ art:NoteStickerArt,request:StickerPickerRequest)->String?{
        guard paperStickerEditorActive,paperStickerRequest?.id==request.id,draft.id==request.draftID,sheet == .stickers,
              !mediaBusy,!commitInProgress,!saving else{return "The note changed. Reopen Stickers."}
        switch request.source.prepare(art,current:draft){
        case .staleDraft:return "The note changed. Reopen Stickers."
        case .invalidSlash:return "The writing changed. Reopen Stickers."
        case .rejected(.noRoom):return "There is no free space in this sticker region."
        case .rejected(.limit):return "This note has reached its sticker limit."
        case .rejected(.invalidArt):return "This sticker is unavailable or invalid."
        case .ready(let next,let added):
            // Exactly one accepted history binding write, including any
            // genuine slash trigger removal. The artwork stays portable.
            draft=next;paperStickerSelection=added.id;paperStickerRevealAfterDismiss=request.draftID
            paperStickerRequest=nil;sheet=nil
            return nil
        }
    }
    @ViewBuilder private var paperStickerEditorRegion:some View{
        if paperEditor{
            ForEach(paperVisuals(at:"end",id:nil,items:draft.inlineVisuals,model:draft.templatePresentation),id:\.id){item in PaperPortableVisualView(visual:item.visual)}
            if !visualMessage.isEmpty{Text(visualMessage).font(.footnote).accessibilityIdentifier("paper-media-message")}
            if let items=draft.inlineVisuals{
                Menu("Manage in-note images"){
                    ForEach(items,id:\.id){item in Menu(item.visual.record.alt.isEmpty ? "Illustration":item.visual.record.alt){
                        Button("Edit image description"){visualLabelText=item.visual.record.alt;visualLabelOwner=item;visualLabelOpen=true}
                        if !(draft.attachments.isEmpty){Menu("Replace with attachment"){ForEach(draft.attachments){file in Button(file.name){usePortable(file,role:"replace",replacement:item)}}}}
                        if draft.templatePresentation?.layoutAttached==true{
                            Menu("Move to section"){
                                Button("After the text"){var copy=draft;if copy.changeVisual(item,to:item.visual,anchorKind:"end",anchorID:nil){draft=copy}}
                                ForEach(draft.templatePresentation?.groups ?? [],id:\.id){g in
                                    Button(g.key.replacingOccurrences(of:"-",with:" ").capitalized){var copy=draft;if copy.changeVisual(item,to:item.visual,anchorKind:"group",anchorID:g.id){draft=copy}}
                                }
                            }
                        }
                        Button("Move earlier"){var d=draft;if d.moveVisual(item.id,by:-1){draft=d}}
                        Button("Move later"){var d=draft;if d.moveVisual(item.id,by:1){draft=d}}
                        Button("Remove from note",role:.destructive){var d=draft;if d.removeVisual(item.id){draft=d}}
                    }}
                }.frame(minHeight:44)
            }
            if draft.coverVisual != nil{Button("Clear selected cover"){draft.coverVisual=nil}.frame(minHeight:44)}
            if draft.paperVisual != nil{Button("Remove writing paper"){draft.paperVisual=nil}.frame(minHeight:44)}
        }
        if !draft.stickers.isEmpty{
            PaperNoteStickerEditorBoard(draft:$draft,selection:$paperStickerSelection,
                enabled:!mediaBusy && !commitInProgress && !saving,palette:paperPalette,
                onActivate:{endEditing();if commandOpen{closeCommands(restore:false)}},
                onAdd:{openPaperStickerPicker()})
                .id("editor-sticker-board")
        }
    }
    private var currentCoverCandidate:CoverChooserCandidate{
        .init(legacy:stagedArtwork,paper:stagedPaperCoverIndex,custom:stagedCustomCover,original:stagedOriginal,hidden:stagedHideCover,title:stagedCatalogueTitle)
    }
    private func coverPresented(_ owner:CoverChooserOwner?)->Bool{
        guard let owner else{return false}
        return sheet == .artwork && coverChooserVisible && coverChooserOwner?.id==owner.id
    }
    private func coverCurrent(_ owner:CoverChooserOwner?)->Bool{
        coverPresented(owner) && owner?.matches(draft)==true && !mediaBusy && !saving && !commitInProgress
    }
    private func coverEditable(_ owner:CoverChooserOwner?)->Bool{
        coverCurrent(owner) && coverNestedSession==nil && installedCoverRequest==nil
    }
    private func coverAppeared(_ owner:CoverChooserOwner?){
        if let owner,coverChooserOwner?.id==owner.id,sheet == .artwork{coverChooserVisible=true}
    }
    private func coverDisappeared(_ owner:CoverChooserOwner?){
        guard let owner,coverChooserOwner?.id==owner.id else{return}
        // The actual outer surface owns its visibility. A nested sheet is
        // still part of this current chooser, not a different draft route.
        if sheet == .artwork,coverNestedSession != nil{return}
        coverChooserVisible=false;coverChooserOwner=nil;installedCoverRequest=nil;coverNestedSession=nil
    }
    private func cancelCover(_ owner:CoverChooserOwner?){
        guard coverPresented(owner),coverNestedSession==nil,installedCoverRequest==nil else{return}
        coverChooserOwner=nil;coverChooserVisible=false;installedCoverRequest=nil;coverNestedSession=nil;coverPhotoOwner=nil;sheet=nil
    }
    private func selectCover(_ owner:CoverChooserOwner?,legacy:Int?=nil,paper:Int?=nil,hidden:Bool=false){
        guard coverEditable(owner),installedCoverRequest==nil else{return}
        stagedArtwork=legacy;stagedPaperCoverIndex=paper;stagedOriginal=nil;stagedCustomCover=nil;stagedCatalogueTitle=nil;stagedHideCover=hidden;coverError=""
    }
    private func requestCoverPhoto(_ owner:CoverChooserOwner?,keepOriginal:Bool=false){
        guard let owner,coverEditable(owner),installedCoverRequest==nil else{return}
        keepOriginalCover=keepOriginal;coverPhotoOwner=owner;coverPickerRequested=true;coverChooserOwner=nil;coverChooserVisible=false;sheet=nil
    }
    private func presentPendingCoverPhoto(){
        guard let photo=coverPhotoOwner,let candidate=customCoverCandidate else{return}
        guard photo.matches(draft) else{
            if coverPhotoOwner?.id==photo.id{coverPhotoOwner=nil;coverPhotoMismatch=true}
            return
        }
        guard sheet==nil,queuedSheet==nil,!saving,!commitInProgress else{return}
        DispatchQueue.main.async{
            guard coverPhotoOwner?.id==photo.id,photo.matches(draft),customCoverCandidate==candidate,
                  sheet==nil,queuedSheet==nil,!saving,!commitInProgress else{return}
            coverPhotoOwner=nil;coverChooserOwner=CoverChooserOwner(expected:draft);coverChooserVisible=false;installedCoverRequest=nil;coverNestedSession=nil
            stagedOriginal=originalCoverCandidate;stagedCustomCover=candidate;stagedCatalogueTitle=nil;stagedArtwork=nil;stagedPaperCoverIndex=nil;stagedHideCover=false;coverError=""
            sheet = .artwork
        }
    }
    private func openArtwork(){
        guard !mediaBusy,!commitInProgress,!saving,sheet==nil || sheet == .options else{return}
        endEditing()
        coverChooserOwner=CoverChooserOwner(expected:draft);coverChooserVisible=false;coverPhotoOwner=nil;installedCoverRequest=nil;coverNestedSession=nil;coverPickerRequested=false;coverPhotoMismatch=false
        stagedArtwork=draft.artworkIndex;stagedPaperCoverIndex=draft.paperCoverIndex;stagedOriginal=draft.coverVisual;stagedCustomCover=draft.customCover;stagedCatalogueTitle=nil;stagedHideCover=draft.hideCover==true;coverError=""
        coverCatalogPage=(draft.artworkIndex ?? 0)/Self.catalogPageSize
        paperCoverCategory="All"
        onClearCustomCoverCandidate()
        showEditorSheet(.artwork)
    }
    private func openInstalledCoverCatalogue(_ owner:CoverChooserOwner?,originals:Bool=false){
        guard let owner,coverEditable(owner) else{return}
        // Entry and return are distinct rendered outer action incarnations,
        // even if the actual pending cover bytes are unchanged on Cancel.
        let nested=CoverChooserOwner(expected:owner.expected)
        let request=InstalledCoverRequest(owner:nested,expected:currentCoverCandidate,originals:originals)
        coverChooserOwner=nested;coverNestedSession=request;installedCoverRequest=request
    }
    private func finishInstalledCover(_ request:InstalledCoverRequest){
        guard coverNestedSession?.id==request.id,coverPresented(request.owner) else{return}
        installedCoverRequest=nil;coverNestedSession=nil
        coverChooserOwner=CoverChooserOwner(expected:request.owner.expected)
    }
    private func installedCoverDismissed(){
        // Interactive cancellation can clear the actual sheet binding before
        // its callback. Never act on a newer still-presented nested request.
        guard installedCoverRequest==nil,let request=coverNestedSession else{return}
        finishInstalledCover(request)
    }
    @ViewBuilder private func installedCoverPicker(_ request:InstalledCoverRequest)->some View{
        if request.originals{
            PaperOriginalCoverPicker(p:paperPalette,close:{if installedCoverRequest?.id==request.id{finishInstalledCover(request)}},choose:{row,visual in
                guard installedCoverRequest?.id==request.id,coverNestedSession?.id==request.id,coverCurrent(request.owner),currentCoverCandidate==request.expected,
                      visual.record.sourceSha256==row.sha,visual.record.sourceAssetId==row.id else{return "This cover or note changed. Reopen the chooser."}
                stagedOriginal=visual;stagedCustomCover=nil;stagedCatalogueTitle=row.title;stagedArtwork=nil;stagedPaperCoverIndex=nil;stagedHideCover=false;coverError=""
                finishInstalledCover(request);return nil
            })
        }else{
        PaperCatalogueCoverPicker(role:"cover",close:{
            if installedCoverRequest?.id==request.id{finishInstalledCover(request)}
        },choose:{cover,entry in
            guard installedCoverRequest?.id==request.id,coverNestedSession?.id==request.id,coverCurrent(request.owner),currentCoverCandidate==request.expected,
                  cover.isValid else{return "The note or cover selection changed. Reopen installed artwork."}
            // Await the true selected original before enabling outer Apply, so a
            // fast tap cannot accidentally commit the compatibility thumbnail.
            var source:PaperVisual?
            do{
                if let row=try await PaperOriginalCoverLibrary.all().first(where:{$0.id==entry.id && $0.sha==entry.sourceSHA256}){
                    guard let bytes=try await PaperOriginalCoverLibrary.bytes(row) else{return "The original was removed. Choose a cover again."}
                    let original=try await Task.detached(priority:.userInitiated){try PaperPortableMediaImport.make(data:bytes,name:row.title+"."+row.type,asset:row.id)}.value
                    guard original.record.sourceSha256==row.sha else{return "The selected original changed."}
                    source=original
                }
            }catch{return "The original could not be loaded. Nothing has changed."}
            guard installedCoverRequest?.id==request.id,coverNestedSession?.id==request.id,coverCurrent(request.owner),currentCoverCandidate==request.expected else{return "The note or cover selection changed."}
            stagedOriginal=source;stagedCustomCover=cover;stagedCatalogueTitle=entry.title
            stagedArtwork=nil;stagedPaperCoverIndex=nil;stagedHideCover=false;coverError=""
            finishInstalledCover(request)
            return nil
        })}
    }
    private func openTheme(){
        stagedTheme=draft.themeIndex;stagedPaper=draft.paperColor;stagedPen=draft.penColor;themeError=""
        themeCatalogPage=(draft.themeIndex ?? 0)/Self.catalogPageSize
        showEditorSheet(.themes)
    }
    private func openTemplates(){
        stagedTemplate=nil;templateMessage="";confirmTemplate=false;templateExpanded=false;templateCatalogPage=0
        showEditorSheet(.templates)
    }
    private var coverSelectionLabel:String{
        if draft.hideCover==true{return "No cover"}
        if draft.customCover != nil{return "Custom image"}
        if let index=draft.paperCoverIndex{return "Paper artwork "+String(index+1)}
        return draft.artworkIndex.flatMap{index in noteCovers.first{$0.index==index}?.title} ?? "Automatic"
    }
    private var themeSelectionLabel:String{
        let name=draft.themeIndex.flatMap{index in noteThemes.first{$0.index==index}?.title} ?? "Original"
        return draft.paperColor != nil || draft.penColor != nil ? name+" · custom":name
    }
    private func appearancePill(_ glyph:String,_ title:String,status:String?,id:String,selected:Bool,action:@escaping()->Void)->some View{
        Button(action:action){
            VStack(spacing:3){
                HStack(spacing:5){
                    Image(systemName:glyph).font(.system(size:15,weight:.medium)).foregroundStyle(gold)
                    Text(title).font(.system(.subheadline,design:.serif).weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.68)
                }
                if let status{
                    Text(status).font(.caption2).foregroundStyle(tertiary).lineLimit(1).minimumScaleFactor(0.75)
                }
            }.frame(maxWidth:.infinity,minHeight:36).padding(.horizontal,5).padding(.vertical,2)
                .background(RoundedRectangle(cornerRadius:12).fill(surface.opacity(0.84)))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(gold.opacity(selected ? 0.72:0.30),lineWidth:selected ? 1:0.7))
                .frame(minHeight:45).contentShape(Rectangle())
        }.buttonStyle(EditorPressStyle()).accessibilityIdentifier(id).accessibilityLabel(title)
            .accessibilityValue(status ?? "").accessibilityHint("Open "+title+" choices")
    }
    private func personalizationBar(_ u:CGFloat)->some View{
        HStack(spacing:7){
            appearancePill("photo.on.rectangle","Cover",status:coverSelectionLabel,id:"editor-direct-cover",selected:draft.hideCover==true || draft.customCover != nil || draft.artworkIndex != nil || draft.paperCoverIndex != nil,action:openArtwork)
            appearancePill("paintpalette","Theme",status:themeSelectionLabel,id:"editor-direct-theme",selected:draft.themeIndex != nil || draft.paperColor != nil || draft.penColor != nil,action:openTheme)
            appearancePill("doc.on.doc","Templates",status:"Choose a layout",id:"editor-direct-templates",selected:false,action:openTemplates)
        }.disabled(mediaBusy || commitInProgress)
    }
    private var saveStatusLine:some View{
        Group{
            if commitInProgress{
                Label(pendingCommit == .draft ? "Saving draft…" : "Saving…",systemImage:"clock")
                    .accessibilityIdentifier("editor-save-progress")
            }else if mediaBusy{
                Label(recording ? "Stop recording before saving.":"Finish the media operation before saving.",systemImage:"exclamationmark.circle")
                    .accessibilityIdentifier("editor-save-media")
            }else if !hasSavableContent{
                Label(saveRequirement,systemImage:"info.circle")
                    .accessibilityIdentifier("editor-save-requirement")
            }else if let recoveryStatusText{
                Label(recoveryStatusText,systemImage:activeRecoveryProtection == .saved ? "checkmark.shield":"info.circle")
                    .accessibilityIdentifier("editor-active-recovery-status")
            }
        }.font(.caption2).foregroundStyle(tertiary).frame(maxWidth:.infinity,alignment:.leading)
            .fixedSize(horizontal:false,vertical:true)
    }
    private var recoveryStatusText:String?{
        switch activeRecoveryProtection{
        case .idle:return nil
        case .pending:return "Recovery copy pending"
        case .saved:return "Recovery copy saved"
        case .earlierKept:return "Earlier recovery copy kept; this editor is not protected yet"
        case .unavailable(let lastCopy):return lastCopy ? "Recovery update unavailable; last saved copy may still be available":"Recovery copy unavailable; save your changes explicitly"
        }
    }
    private func paletteViewportHeight(_ height:CGFloat,_ u:CGFloat)->CGFloat{
        // Keep a usable writing viewport where geometry allows. On very
        // compact keyboards the palette retains its own scrolling region
        // and may shrink, but does not swallow the fixed appearance/header.
        let condensed=commandOpen && height<300
        let header:CGFloat=condensed ? 46:splitHeader(u) ? 92:46
        let bottom:CGFloat=condensed ? 0:dynamicType.isAccessibilitySize && !checklist && !commandOpen ? 90:46
        let status:CGFloat=commitInProgress || mediaBusy || !hasSavableContent || recoveryStatusText != nil ? 30:0
        let available=height-header-bottom-44-status-(condensed ? 38:58)
        return max(condensed ? 100:140,min(condensed ? 180:300,min(height*(condensed ? 0.58:0.48),available)))
    }
    private func moreMenu(_ u:CGFloat)->some View {
        circle("ellipsis",u,"More options",id:"editor-more"){showEditorSheet(.options)}
    }
    private func optionRow(_ glyph:String,_ title:String,_ subtitle:String,id:String,destructive:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            HStack(spacing:12){
                Image(systemName:UIImage(systemName:glyph)==nil ? "doc":glyph).font(.system(size:22,weight:.medium)).foregroundStyle(destructive ? Color.red:gold)
                    .frame(width:42,height:42).background(RoundedRectangle(cornerRadius:12).fill(gold.opacity(0.12)))
                VStack(alignment:.leading,spacing:3){
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(ink)
                    Text(subtitle).font(.caption).foregroundStyle(tertiary).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0);Image(systemName:"chevron.right").font(.caption.weight(.semibold)).foregroundStyle(gold)
            }.padding(10).frame(maxWidth:.infinity,minHeight:54,alignment:.leading)
                .background(RoundedRectangle(cornerRadius:13).fill(surface.opacity(0.78)))
                .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(gold.opacity(0.23),lineWidth:0.8))
                .contentShape(Rectangle())
        }.buttonStyle(EditorPressStyle()).accessibilityIdentifier(id).accessibilityLabel(title).accessibilityHint(subtitle)
    }
    private var optionsSheet:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Label("More options",systemImage:"ellipsis.circle").font(.system(.title2,design:.serif)).foregroundStyle(ink)
                Spacer()
                Button{sheet=nil}label:{Image(systemName:"xmark").font(.system(size:17,weight:.semibold)).frame(width:44,height:44)}
                    .accessibilityLabel("Close options").accessibilityIdentifier("editor-options-close")
            }
            ScrollView{
                VStack(spacing:9){
                    optionRow("photo.on.rectangle","Note artwork","Choose a cover or import your own image.",id:"editor-cover-picker",action:openArtwork).disabled(mediaBusy || commitInProgress)
                    if paper{
                        optionRow("bell","Reminder",reminderStaged ? "Edit staged reminder.":"Set a private device-local reminder.",id:"editor-option-reminder"){
                            showEditorSheet(.reminder)
                        }.disabled(mediaBusy || commitInProgress)
                    }
                    optionRow("paintpalette","Note theme","Choose a theme, custom paper and pen.",id:"editor-theme-picker",action:openTheme)
                    optionRow("doc.on.doc","Templates","Start from editable writing or checklist blocks.",id:"editor-template-picker",action:openTemplates)
                    optionRow("doc","Save Draft","Keep your private unpublished changes.",id:"editor-option-save-draft"){dismissedOption = .saveDraft;sheet=nil}.disabled(commitInProgress)
                    optionRow(draft.pinned ? "pin.slash":"pin",draft.pinned ? "Unpin":"Pin","Manage pinned notes.",id:"editor-option-pin"){draft.pinned.toggle();sheet=nil}
                    optionRow(draft.favorite ? "star.slash":"star",draft.favorite ? "Remove favorite":"Favorite","Manage favorite notes.",id:"editor-option-favorite"){draft.favorite.toggle();sheet=nil}
                    optionRow("tag","Tags","Organize this note.",id:"editor-option-tags"){showEditorSheet(.tags)}
                    optionRow("folder","Folder","Move this note to a folder.",id:"editor-option-folder"){showEditorSheet(.folders)}
                    if paper && checklist{
                        optionRow("list.bullet.rectangle",paperChecklistView ? "Writing view":"Checklist view","Change the editor layout without changing the note or tasks.",id:"paper-editor-view-toggle"){
                            paperTaskViewOverride = !paperChecklistView;sheet=nil
                        }
                    }
                    if !checklist{optionRow("checklist","Edit as checklist","Convert selected writing to real tasks.",id:"editor-option-checklist"){dismissedOption = .checklist;sheet=nil}}
                    if draft.original != nil{optionRow("trash","Delete note","Remove this saved note after confirmation.",id:"editor-option-delete",destructive:true){dismissedOption = .delete;sheet=nil}.disabled(mediaBusy || saving)}
                }
            }
        }.padding(20).foregroundStyle(ink).background(backdrop).presentationDetents([.large])
    }
    private var folderSheet:some View{
        VStack(alignment:.leading,spacing:12){
            pickerBar("Folder","Choose where this note belongs.",doneID:"editor-folder-done"){sheet=nil}
            ScrollView{
                VStack(spacing:8){
                    optionRow(draft.folderId==nil ? "checkmark.circle":"tray","Inbox","Unfiled notes",id:"editor-folder-inbox"){draft.folderId=nil;sheet=nil}
                    ForEach(folders){folder in
                        optionRow(draft.folderId==folder.id ? "checkmark.circle":"folder",folder.name,"Move to this folder",id:"editor-folder-"+folder.id){draft.folderId=folder.id;sheet=nil}
                    }
                }
            }
        }.padding(20).foregroundStyle(ink).background(backdrop).presentationDetents([.large])
    }
    private func titleField(_ u:CGFloat)->some View{
        let size=paperEditor ? (paperChecklistView ? 27:paperPopulated ? 28:29)*scaleText:max(12,(checklist ? 55:60)*u)*scaleText
        let journal=paperEditor && draft.templatePresentation?.templateId=="paper-daily-journal"
        let font=paperEditor ? ((journal ? AdvancedTextRenderer.uiFont(family:"caveat",weight:400,italic:false,size:size):nil) ?? GrapseePaperTypography.uiFont(size,bold:true)):(UIFont(name:"Georgia-Bold",size:size) ?? .boldSystemFont(ofSize:size))
        return NotesSingleLineField(text:$draft.title,focused:$titleFocused,placeholder:paperEditor ? (paperChecklistView ? "Checklist title":"Title") : (checklist ? "Untitled Checklist":"Untitled Note"),
            font:font,ink:UIColor(documentPen),placeholderInk:UIColor(tertiary),caretInk:caretInk,identifier:"note-title",label:"Note title",returnKey:.next,shrink:true,
            onBegin:{if commandOpen{closeCommands(restore:false)}},
            onSubmit:{titleFocused=false;if let f=draft.templatePresentation?.groups.first?.fields.first,draft.templatePresentation?.layoutAttached==true{
                lastWritingField="paper-template-field-"+f.id;writingFocusRequest+=1
            }else if checklist{taskFocused=true}else{lastWritingField="note-body";writingFocusRequest+=1}})
             .frame(height:max(44,ceil(font.lineHeight*1.2)+4))
            .padding(.top,paperEditor ? 0:29*u).padding(.horizontal,(paperEditor || checklist) ? 0:20*u)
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
        HStack(spacing:8){
            Button{
                if commandOpen{closeCommands()}else{
                    if liveTaskID != nil {taskFocused=false;finishTaskEntry(refocus:false,selectEntry:true)}
                    slashRange=nil;slashSource=nil;commandQuery="";commandCategory="All";commandSession=UUID();commandTarget=freezeWritingTarget();animate{commandOpen=true}
                }
            }label:{icon(commandOpen ? "xmark":"plus",u,32).frame(width:44,height:44).background(Circle().fill(surface.opacity(0.84)).overlay(Circle().stroke(gold.opacity(0.45),lineWidth:0.8)))}
            .buttonStyle(.plain).accessibilityLabel(commandOpen ? "Close commands":"Insert or format").accessibilityIdentifier("editor-commands")
            if recording{Button{endEditing();onVoice()}label:{Label("Stop recording",systemImage:"stop.circle.fill").font(.subheadline).lineLimit(1).minimumScaleFactor(0.65).frame(minHeight:44)}.accessibilityIdentifier("editor-stop-recording")}
        }.foregroundStyle(gold)
    }
    private func currentLink()->String?{
        let target=commandTarget ?? linkTarget
        let selection=target.flatMap{sameBody($0) ? $0.selection:nil} ?? draft.selection
        if selection.length==0{
            let value=(target.flatMap{sameBody($0) ? $0.typing:nil} ?? draft.typingStyles)["link"] ?? RichTextCore.styles(at:selection.location,body:draft.body,runs:draft.richRuns)["link"]
            return value.flatMap{RichTextCore.canonicalValue(key:"link",value:$0)}
        }
        let urls=Set(draft.richRuns.filter{$0.key=="link"}.map(\.value))
        return urls.first{RichTextCore.covers(draft.richRuns,key:"link",value:$0,range:selection)}
    }
    private func availableCommands(link:String?)->[WritingCommand]{
        var leadDraft=draft
        if let target=commandTarget,sameBody(target){leadDraft.selection=target.selection}
        // For slash commands test the actual paragraph after token removal;
        // do not offer a first-word effect on an otherwise empty paragraph.
        let canLead:Bool
        if let token=slashRange{
            let source=leadDraft.body as NSString
            if token.location>=0,token.length>0,NSMaxRange(token)<=source.length {
                let stripped=source.replacingCharacters(in:token,with:"")
                let value=stripped as NSString
                let paragraph=value.lineRange(for:NSRange(location:min(token.location,value.length),length:0))
                canLead=RichTextCore.firstWordRange(body:stripped,within:paragraph) != nil
            }else{canLead=false}
        }else{canLead=leadDraft.leadWordRange() != nil}
        return WritingCommands.all.filter{cmd in
            if cmd.key=="lead-word" && !canLead{return false}
            if (cmd.id=="checklist-toolbar-add" || cmd.id=="checklist-description") && !checklist{return false}
            if !canInvokeMedia(cmd.id){return false}
            if cmd.id=="editor-remove-link" && (link==nil || (checklist && unsupportedSelection)){return false}
            if cmd.id=="editor-checklist" && checklist{return false}
            if cmd.id=="editor-undo" && (!canUndo || slashRange != nil){return false}
            if cmd.id=="editor-redo" && (!canRedo || slashRange != nil){return false}
            return true
        }
    }
    private func paletteSections(_ available:[WritingCommand])->[WritingCommandSection]{
        let q=WritingCommand.normalized(commandQuery.trimmingCharacters(in:.whitespacesAndNewlines))
            .trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        if !q.isEmpty{
            // Explicit tuple types and separate ranking/sort steps keep the
            // native SDK compiler from timing out on chained generic closures.
            var ranked:[(command:WritingCommand,score:Int)]=[]
            for command in available {
                if let score=command.rank(q){ranked.append((command:command,score:score))}
            }
            ranked.sort { left,right in
                if left.score != right.score{return left.score>right.score}
                return left.command.title.localizedStandardCompare(right.command.title) == ComparisonResult.orderedAscending
            }
            var groups:[String]=[],buckets:[String:[WritingCommand]]=[:]
            for (command,_) in ranked{if buckets[command.category]==nil{groups.append(command.category)};buckets[command.category,default:[]].append(command)}
            return groups.map{WritingCommandSection(id:$0,commands:buckets[$0] ?? [])}
        }
        if commandCategory != "All"{
            let rows=available.filter{$0.category==commandCategory}
            return rows.isEmpty ? []:[WritingCommandSection(id:commandCategory,commands:rows)]
        }
        let ids=checklist ? ["checklist-toolbar-add","checklist-description","bold","editor-attach"]:draft.selection.length>0 ? ["bold","italic","format-link","callout"]:["heading-2","bullet","callout","code-block"]
        let suggestions=ids.compactMap{id in available.first{$0.id==id}}
        let suggestionIDs=Set(suggestions.map(\.id))
        var sections:[WritingCommandSection]=suggestions.isEmpty ? []:[.init(id:"Suggested",commands:suggestions)]
        for category in WritingCommands.categories{
            let rows=available.filter{$0.category==category && !suggestionIDs.contains($0.id)}
            if !rows.isEmpty{sections.append(.init(id:category,commands:rows))}
        }
        return sections
    }
    private func activeValues()->[String:String]{
        let target=commandTarget
        let selection=target.flatMap{sameBody($0) ? $0.selection:nil} ?? draft.selection
        let typing=target.flatMap{sameBody($0) ? $0.typing:nil} ?? draft.typingStyles
        var targetDraft=draft;targetDraft.selection=selection
        let leadSelected=targetDraft.leadWordRange().map {RichTextCore.covers(draft.richRuns,key:"lead-word",value:"true",range:$0)} ?? false
        if selection.length==0{
            var values=RichTextCore.styles(at:selection.location,body:draft.body,runs:draft.richRuns).merging(typing){_,pending in pending}
            if leadSelected {values["lead-word"]="true"} else {values.removeValue(forKey:"lead-word")}
            return values
        }
        let paragraph=RichTextCore.paragraphRange(selection,in:draft.body)
        var values:[String:Set<String>]=[:]
        for run in draft.richRuns{
            let range=RichTextCore.paragraphKeys.contains(run.key) ? paragraph:selection
            if run.start<NSMaxRange(range),run.end>range.location{values[run.key,default:[]].insert(run.value)}
        }
        var selected:[String:String]=[:]
        for (key,candidates) in values{
            let range=RichTextCore.paragraphKeys.contains(key) ? paragraph:selection
            if let value=candidates.first(where:{RichTextCore.covers(draft.richRuns,key:key,value:$0,range:range)}){selected[key]=value}
        }
        if leadSelected{selected["lead-word"]="true"}else{selected.removeValue(forKey:"lead-word")}
        return selected
    }
    @ViewBuilder private func commandPreview(_ cmd:WritingCommand)->some View{
        let key=cmd.key ?? "",value=cmd.value ?? ""
        switch key{
        case "bold":Text("Aa").font(.system(size:22,weight:.bold))
        case "italic":Text("Aa").font(.system(size:22)).italic()
        case "underline":Text("Aa").font(.system(size:21)).underline()
        case "strike":Text("Aa").font(.system(size:21)).strikethrough()
        case "lead-word":
            HStack(alignment:.firstTextBaseline,spacing:1){Text("First").font(.system(size:17,weight:.bold,design:.serif));Text("…").font(.system(size:10))}
        case "heading":
            let level=Int(value) ?? 1
            Text("H"+value).font(.system(size:max(13,26-CGFloat(level)*2),weight:.bold,design:.serif))
        case "font":
            switch value{
            case "serif":Text("Aa").font(.custom("TimesNewRomanPSMT",size:21))
            case "mono":Text("Aa").font(.system(size:20,design:.monospaced))
            case "cursive":Text("Aa").font(.custom("SnellRoundhand",size:23))
            default:Text("Aa").font(.system(size:21))
            }
        case "size":Text("Aa").font(.system(size:min(26,max(10,CGFloat(Int(value) ?? 16)*0.68))))
        case "color":
            Text("Aa").font(.system(size:20,weight:.semibold)).foregroundStyle(Color(uiColor:cmd.sample ?? UIColor(ink)))
                .frame(width:38,height:32).background(dark ? Color.white.opacity(0.12):Color.black.opacity(0.05),in:RoundedRectangle(cornerRadius:5))
        case "highlight":
            Text("Aa").font(.system(size:17,weight:.medium)).foregroundStyle(Color.black.opacity(0.85))
                .frame(width:38,height:27).background(Color(uiColor:cmd.sample ?? .systemYellow),in:RoundedRectangle(cornerRadius:4))
        case "code","code-block":
            Text("x = 1").font(.system(size:11,design:.monospaced)).padding(5)
                .background(gold.opacity(key=="code-block" ? 0.16:0.09),in:RoundedRectangle(cornerRadius:key=="code-block" ? 5:3))
        case "callout","quote":
            HStack(spacing:4){RoundedRectangle(cornerRadius:1).fill(gold).frame(width:2,height:27)
                if key=="callout"{Image(systemName:"lightbulb").font(.system(size:14))}
                else{Image(systemName:"quote.closing").font(.system(size:13))}
            }.padding(4).background(gold.opacity(key=="callout" ? 0.16:0.06),in:RoundedRectangle(cornerRadius:5))
        case "indent":
            let level=CGFloat(Int(value) ?? 0)
            VStack(alignment:.leading,spacing:4){ForEach(0..<3){index in
                RoundedRectangle(cornerRadius:1).fill(ink.opacity(0.8)).frame(width:index==2 ? 15:25,height:2)
                    .padding(.leading,index==0 ? 0:level*3)
            }}.frame(width:39,alignment:.leading)
        case "align":
            let alignment:HorizontalAlignment=value=="center" ? .center:value=="right" ? .trailing:.leading
            VStack(alignment:alignment,spacing:4){ForEach(0..<3){index in RoundedRectangle(cornerRadius:1).fill(ink.opacity(0.8)).frame(width:value=="justify" ? 30:index==1 ? 18:30,height:2)}}
        case "list":
            VStack(alignment:.leading,spacing:3){ForEach(0..<2){index in HStack(spacing:4){Text(value=="numbered" ? String(index+1)+".":"•").font(.system(size:10));RoundedRectangle(cornerRadius:1).fill(ink.opacity(0.8)).frame(width:19,height:2)}}}
        default:
            if cmd.id=="format-link" || cmd.id=="editor-remove-link"{Text("Aa").font(.system(size:18)).underline().foregroundStyle(gold)}
            else{Image(systemName:cmd.icon).font(.system(size:21,weight:.regular))}
        }
    }
    private func commandTile(_ cmd:WritingCommand,selected:Bool)->some View{
        Button{execute(cmd)}label:{
            HStack(spacing:9){
                Group{
                    if cmd.key==nil && cmd.id != "format-link" && cmd.id != "editor-remove-link" {
                        Image(systemName:UIImage(systemName:cmd.icon)==nil ? "textformat":cmd.icon)
                            .font(.system(size:23,weight:.medium)).foregroundStyle(gold)
                    } else {
                        VStack(spacing:2){
                            Image(systemName:UIImage(systemName:cmd.icon)==nil ? "textformat":cmd.icon).font(.system(size:13,weight:.medium)).foregroundStyle(gold)
                            commandPreview(cmd).frame(width:39,height:29)
                        }
                    }
                }.frame(width:43,height:46).accessibilityHidden(true)
                Text(cmd.id=="editor-voice" && recording ? "Stop recording":cmd.title).font(.subheadline).lineLimit(dynamicType.isAccessibilitySize ? nil:2).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                if selected{Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(gold)}
            }.padding(.horizontal,8).frame(maxWidth:.infinity,minHeight:dynamicType.isAccessibilitySize ? 65:54,alignment:.leading)
            .background(dark ? Color.white.opacity(selected ? 0.10:0.035):Color.white.opacity(selected ? 0.72:0.48),in:RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).stroke(gold.opacity(selected ? 0.75:0.15),lineWidth:selected ? 1:0.6))
            .contentShape(Rectangle())
        }.buttonStyle(EditorPressStyle()).disabled(checklist && unsupportedSelection && (cmd.key != nil || cmd.id=="format-link"))
        .accessibilityIdentifier(cmd.id).accessibilityLabel(cmd.title).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func commandIsSelected(_ command:WritingCommand,values:[String:String],link:String?)->Bool{
        if command.id=="format-link"{return link != nil}
        guard let key=command.key,let value=command.value,!value.isEmpty else{return false}
        return values[key]==value
    }
    private func commandCategoryIcon(_ category:String)->String{
        switch category{
        case "All":return "square.grid.2x2"
        case "Basic blocks":return "list.bullet.rectangle"
        case "Text styles":return "textformat"
        case "Paragraph layout":return "text.alignleft"
        case "Typefaces":return "textformat.abc"
        case "Text size":return "textformat.size"
        case "Text color":return "paintpalette"
        case "Highlights":return "highlighter"
        case "Media":return "paperclip"
        case "Personalize":return "slider.horizontal.3"
        case "History":return "clock.arrow.circlepath"
        default:return "square.grid.2x2"
        }
    }
    private func commandCategoryChips(_ categories:[String])->some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:6){
                ForEach(categories,id:\.self){category in
                    Button{commandCategory=category}label:{
                        Label(category,systemImage:commandCategoryIcon(category))
                            .font(.caption.weight(commandCategory==category ? .semibold:.regular)).lineLimit(1)
                            .padding(.horizontal,11).padding(.vertical,6)
                            .background(Capsule().fill(gold.opacity(commandCategory==category ? 0.22:0.055)))
                            .frame(minHeight:44).contentShape(Rectangle())
                    }.buttonStyle(EditorPressStyle()).accessibilityIdentifier("editor-command-category-"+category.lowercased().replacingOccurrences(of:" ",with:"-"))
                        .accessibilityAddTraits(commandCategory==category ? .isSelected:[])
                }
            }
        }
    }
    private func commandPalette(_ u:CGFloat,height h:CGFloat,width:CGFloat,condensed:Bool=false)->some View{
        let link=currentLink()
        let available=availableCommands(link:link)
        let sections=paletteSections(available)
        let selected=activeValues()
        let columns=Array(repeating:GridItem(.flexible(),spacing:7,alignment:.top),count:dynamicType.isAccessibilitySize || width<340 ? 1:2)
        let categoryOptions=["All"]+WritingCommands.categories.filter{category in available.contains{$0.category==category}}
        return VStack(alignment:.leading,spacing:5){
            HStack(spacing:10){
                Image(systemName:"magnifyingglass").foregroundStyle(gold)
                TextField("Search blocks and formatting",text:$commandQuery).id(commandSession).font(.body).focused($commandFocused).accessibilityIdentifier("editor-command-search")
                    .onChange(of:commandQuery){value in if !value.isEmpty{commandCategory="All"}}
                if condensed{
                    Button{
                        commandFocused=false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
                    }label:{Image(systemName:"keyboard.chevron.compact.down").font(.system(size:19)).frame(width:44,height:44)}
                        .buttonStyle(EditorPressStyle()).accessibilityLabel("Hide keyboard").accessibilityIdentifier("editor-command-hide-keyboard")
                }
                Button{closeCommands()}label:{Image(systemName:"xmark.circle").font(.system(size:20)).frame(width:44,height:44)}
                    .buttonStyle(EditorPressStyle()).accessibilityLabel("Close commands")
                    .accessibilityIdentifier(condensed ? "editor-commands":"editor-command-close")
            }.padding(.leading,12).background(dark ? Color.white.opacity(0.045):Color.white.opacity(0.45),in:RoundedRectangle(cornerRadius:11))
            if commandQuery.isEmpty && h>=170{commandCategoryChips(categoryOptions)}
            if sections.isEmpty{Text("No matching commands").font(.footnote).foregroundStyle(tertiary).padding(12)}
            else{
                ScrollViewReader{proxy in
                    ScrollView{
                        LazyVStack(alignment:.leading,spacing:12){
                            if commandQuery.isEmpty && h<170{commandCategoryChips(categoryOptions)}
                            ForEach(sections){section in
                                VStack(alignment:.leading,spacing:6){
                                    Text(section.id).font(.caption.weight(.semibold)).foregroundStyle(tertiary).accessibilityAddTraits(.isHeader)
                                    LazyVGrid(columns:columns,alignment:.leading,spacing:7){
                                        ForEach(section.commands){cmd in
                                            commandTile(cmd,selected:commandIsSelected(cmd,values:selected,link:link))
                                        }
                                    }
                                }.id("writer-section-"+section.id)
                            }
                        }.padding(.vertical,4)
                    }.scrollDismissesKeyboard(.never)
                    .onChange(of:commandQuery){_ in
                        if let first=sections.first{proxy.scrollTo("writer-section-"+first.id,anchor:.top)}
                    }
                    .onChange(of:commandCategory){_ in
                        if let first=sections.first{proxy.scrollTo("writer-section-"+first.id,anchor:.top)}
                    }
                }
            }
        }.padding(9).background(surface,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).stroke(gold.opacity(0.45),lineWidth:0.7))
        .transition(.modifier(active:WritingReveal(progress:0,height:h),identity:WritingReveal(progress:1,height:h)))
        .frame(height:h).shadow(color:.black.opacity(dark ? 0.24:0.10),radius:8,y:4)
    }
    private func sameBody(_ target:WritingTarget)->Bool{draft.body.utf16.elementsEqual(target.body.utf16)}
    private func freezeWritingTarget(token:NSRange?=nil,source:String?=nil)->WritingTarget{
        var field=lastWritingField,selection=draft.selection
        if checklist{
            let blocks=projectedBlocks.blocks,caret=selection.location
            let chosen=blocks.first(where:{$0.textRange.location<=caret && caret<=NSMaxRange($0.textRange)}) ??
                blocks.first(where:{block in (block.checked==nil ? proseIdentifier(block.id,in:blocks):"checklist-task-"+String(block.id))==field}) ??
                blocks.first
            if let block=chosen{
                field=block.checked==nil ? proseIdentifier(block.id,in:blocks):"checklist-task-"+String(block.id)
                if caret<block.textRange.location || NSMaxRange(selection)>NSMaxRange(block.textRange){
                    selection=NSRange(location:block.textRange.location,length:0)
                }
            }
        }else{field="note-body"}
        return WritingTarget(body:draft.body,selection:selection,field:field,typing:draft.typingStyles,token:token,source:source,unsupported:unsupportedSelection)
    }
    private func validToken(_ target:WritingTarget)->Bool{
        guard sameBody(target),target.selection.location>=0,target.selection.location<=draft.body.utf16.count,
              target.selection.length>=0,target.selection.length<=draft.body.utf16.count-target.selection.location else{return false}
        guard let token=target.token else{return true}
        let body=draft.body as NSString
        return token.location>=0 && token.length>0 && token.location<=body.length && token.length<=body.length-token.location &&
            target.selection.length==0 && target.selection.location==NSMaxRange(token) &&
            target.source.map{body.substring(with:token).utf16.elementsEqual($0.utf16)}==true
    }
    private func restoreWritingTarget(_ target:WritingTarget)->Bool{
        guard validToken(target) else{return false}
        var restored=draft
        restored.selection=target.selection;restored.typingStyles=target.typing
        draft=restored;lastWritingField=target.field;unsupportedSelection=target.unsupported
        if checklist && (target.field=="checklist-intro" || target.field.hasPrefix("checklist-prose-")){showEmptyChecklistIntro=true}
        return true
    }
    private func invalidateDirectSelection(){
        if commandOpen{closeCommands(restore:false)}
    }
    private func closeCommands(restore:Bool=true){
        let target=commandTarget
        commandFocused=false
        if restore {
            suppressedSlashStart=target?.token?.location
            if let target{_ = restoreWritingTarget(target)}
        }
        slashRange=nil;slashSource=nil;commandTarget=nil;commandQuery="";commandCategory="All";commandSession=UUID()
        animate{commandOpen=false}
        if restore{writingFocusRequest+=1}
    }
    private func slash(_ range:NSRange?,_ query:String){
        if let range {
            guard range.location != suppressedSlashStart else{return}
            let source="/"+query
            slashRange=range;slashSource=source;commandQuery=query;commandCategory="All"
            commandTarget=freezeWritingTarget(token:range,source:source)
            if !commandOpen{commandSession=UUID();animate{commandOpen=true}}
        } else {
            suppressedSlashStart=nil
            if slashRange != nil{closeCommands(restore:false)}
        }
    }
    private func canInvokeMedia(_ id:String)->Bool{
        if ["editor-attach","editor-image","editor-stickers","editor-scan","editor-cover-command","editor-theme-command","editor-template-command"].contains(id){return !mediaBusy && !saving}
        if id=="editor-voice"{return !mediaBusy || recording}
        return true
    }
    private func execute(_ cmd:WritingCommand){
        guard let target=commandTarget,validToken(target),canInvokeMedia(cmd.id) else{closeCommands(restore:false);return}
        let token=target.token,source=target.source
        if cmd.id=="editor-undo" || cmd.id=="editor-redo"{
            guard token==nil else{closeCommands(restore:false);return}
            closeCommands(restore:false)
            if cmd.id=="editor-undo"{onUndo()}else{onRedo()}
            let restored=freezeWritingTarget()
            lastWritingField=restored.field
            if checklist && (restored.field.hasPrefix("checklist-prose-") || restored.field=="checklist-intro"){showEmptyChecklistIntro=true}
            writingFocusRequest+=1;return
        }
        guard !checklist || !target.unsupported || (cmd.key==nil && token==nil && cmd.id != "format-link" && cmd.id != "editor-remove-link") else{closeCommands(restore:false);return}
        guard restoreWritingTarget(target) else{closeCommands(restore:false);return}
        if let key=cmd.key,let value=cmd.value {
            // Core verifies the same current slash range, removes only that
            // literal token and applies formatting in ONE history transaction.
            let accepted=onApplyStyle(key,value,token)
            closeCommands(restore:false);if accepted{writingFocusRequest+=1};return
        }
        if cmd.id=="format-link" {
            linkTarget=target;linkSlashRange=token;linkSlashSource=source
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
        if cmd.id=="editor-stickers"{
            // Preserve literal slash writing on Cancel. The accepted sticker
            // and any exact slash trigger removal commit together, once.
            closeCommands(restore:false);openPaperStickerPicker(target:target);return
        }
        if token != nil {
            guard onApplyStyle("handoff","",token) else{closeCommands(restore:false);return}
        }
        closeCommands(restore:false)
        switch cmd.id{
        case "checklist-toolbar-add":appendTaskAndFocus()
        case "checklist-description":openChecklistDescription()
        case "editor-attach":endEditing();onAttach()
        case "editor-image":endEditing();onImage()
        case "editor-scan":endEditing();onScan()
        case "editor-voice":endEditing();onVoice()
        case "editor-cover-command":openArtwork()
        case "editor-theme-command":openTheme()
        case "editor-template-command":openTemplates()
        default:break
        }
    }
    private func beginWriting(_ field:String){
        if lastWritingField != field,commandOpen{closeCommands(restore:false)}
        lastWritingField=field
    }
    private var noteBodyBinding:Binding<String>{Binding(get:{draft.body},set:{draft.replaceText($0)})}
    private func noteWriting(_ u:CGFloat,_ height:CGFloat)->some View {
        ZStack(alignment:.topLeading) {
            EditorTextSurface(text:noteBodyBinding,selection:$draft.selection,font:paperEditor ? GrapseePaperTypography.uiFont(15.3*scaleText):nativeFont(36,u),ink:UIColor(documentPen),identifier:"note-body",caretInk:caretInk,richRuns:draft.richRuns,onReplacement:{value,range in draft.replaceText(value,replacing:range)},onStructuralInput:{range,value in draft.handleBlockInput(range:range,replacement:value)},onSlash:slash,onDirectSelectionChange:invalidateDirectSelection,protectSelection:{commandOpen || showLink},focusRequest:lastWritingField=="note-body" ? writingFocusRequest:0,onContentHeight:{measuredBodyHeight=$0},
                              onBegin:{focusedBody=true;beginWriting("note-body")},onEnd:{focusedBody=false})
                .frame(height:max(220,height))
            if draft.body.isEmpty {
                Group{
                    if paperEditor{Text("Start writing…").font(GrapseePaperTypography.font(15.3))}
                    else{txt("Start writing your note…",37,u).italic()}
                }.foregroundColor(tertiary).padding(.top,2*u).allowsHitTesting(false).accessibilityHidden(true)
            }
        }.padding(.horizontal,paperEditor ? 0:5*u).padding(.top,paperEditor ? 0:15*u)
    }
    private func requestCommit(_ action:PendingCommit){
        guard !commitInProgress else{return}
        pendingCommit=action
        endEditing()
        // One main-loop turn allows UIKit's final text/selection delegate
        // updates to settle before the existing durable host transaction.
        // The host owns validation, real pending I/O, and success/failure.
        DispatchQueue.main.async{
            guard pendingCommit==action else{return}
            if action == .save {onSave()} else {onSaveDraft()}
            pendingCommit=nil
        }
    }
    private func saveDraftButton(_ u:CGFloat)->some View{
        Button{requestCommit(.draft)}label:{
            HStack(spacing:6){
                Image(systemName:"doc").font(.system(size:15,weight:.medium)).foregroundStyle(gold)
                txt("Save Draft",26,u,bold:true).lineLimit(1).minimumScaleFactor(0.70)
            }.padding(.horizontal,10).frame(minWidth:88,minHeight:32)
                .background(Capsule().fill(surface.opacity(0.78)))
                .overlay(Capsule().strokeBorder(gold.opacity(0.45),lineWidth:0.8))
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(EditorPressStyle()).disabled(commitInProgress).accessibilityIdentifier("editor-save-draft")
            .accessibilityHint(mediaBusy ? "Finish the media operation first":"Save private draft")
    }
    private func saveFace(_ active:Bool)->some View{
        // Real native short/wide capsule, not the old tall ornamental
        // atlas crop. Match Grapsee's olive and warm gold surfaces.
        let defaultTop=dark ? rgb(0x706034):rgb(0x6C7538)
        let defaultBottom=dark ? rgb(0x4B4224):rgb(0x515924)
        let outline=dark ? rgb(0xC4A669):rgb(0xAB9149)
        return Group{
            if active{
                if let colors=customColors{Capsule().fill(colors.accent)}
                else{Capsule().fill(LinearGradient(colors:[defaultTop,defaultBottom],startPoint:.top,endPoint:.bottom))}
            }else{Capsule().fill(surface.opacity(0.88))}
        }.overlay(Capsule().strokeBorder(active ? (customColors?.accent ?? outline):gold.opacity(0.45),lineWidth:1.2))
            .overlay(Capsule().inset(by:2).strokeBorder(active ? Color.white.opacity(dark ? 0.13:0.24):Color.clear,lineWidth:0.6))
            .shadow(color:active ? Color.black.opacity(dark ? 0.2:0.11):.clear,radius:2,y:1)
    }
    private func saveButton(_ u:CGFloat,compact:Bool=false)->some View {
        let busy=commitInProgress
        let active=valid || busy
        let activeInk:Color = customColors.map{NotesPersonalizationUI.contrast(.white,$0.accent)>=NotesPersonalizationUI.contrast(.black,$0.accent) ? .white:.black} ?? (dark ? rgb(0xffedce):.white)
        let visualWidth=max(dynamicType.isAccessibilitySize ? 180:84,216*u)
        let visualHeight=max(dynamicType.isAccessibilitySize ? 44:29,74*u)
        return Button{requestCommit(.save)}label:{
            HStack(spacing:8*u){
                if busy {ProgressView().tint(activeInk).controlSize(.small)}
                else {icon(mediaBusy ? "clock":hasSavableContent ? "checkmark":"exclamationmark.circle",u,32)}
                txt(busy ? "Saving":"Save",32,u,bold:true).lineLimit(1).minimumScaleFactor(0.72)
            }.padding(.horizontal,8).frame(width:visualWidth,height:visualHeight)
                .foregroundColor(active ? activeInk:ink).background(saveFace(active))
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(EditorPressStyle()).disabled(busy).accessibilityIdentifier("editor-save")
            .accessibilityLabel(busy ? "Saving note":"Save")
            .accessibilityHint(busy ? "Saving your note":mediaBusy ? "Finish the current media operation first":valid ? "Save your note":saveRequirement)
    }
    private func proseIdentifier(_ id:Int,in blocks:[EditorBlock])->String{
        blocks.first(where:{$0.checked==nil})?.id==id ? "checklist-intro":"checklist-prose-"+String(id)
    }
    private func checklistContent(_ u:CGFloat)->some View {
        let projection=projectedBlocks
        let blocks=projection.blocks
        let tasks=projection.tasks
        return LazyVStack(alignment:.leading,spacing:10*u) {
            if dark && draft.body.isEmpty && !showEmptyChecklistIntro{
                Capsule().fill(gold.opacity(0.85)).frame(width:96*u,height:5*u).padding(.vertical,10*u)
            }
            ForEach(blocks.filter{$0.id != liveTaskID && !(dark && draft.body.isEmpty && !showEmptyChecklistIntro && $0.checked==nil)}){block in
                if let checked=block.checked{
                    taskRow(EditorTask(id:block.id,text:block.text,checked:checked),source:block.textRange,list:tasks,u)
                        .id("checklist-task-"+String(block.id))
                }else{
                    let identifier=proseIdentifier(block.id,in:blocks)
                    proseRow(block,identifier:identifier,u).id(identifier)
                }
            }
            HStack(spacing:22*u) {
                Button{addTask()}label:{
                    icon("plus",u,32).frame(width:53*u,height:53*u)
                        .background(RoundedRectangle(cornerRadius:17*u).fill(gold.opacity(0.23))).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Add task").accessibilityIdentifier("checklist-add")
                let taskSize=max(12,33*u)*scaleText
                let taskFont=UIFont(name:"Georgia-Italic",size:taskSize) ?? .italicSystemFont(ofSize:taskSize)
                NotesSingleLineField(text:taskEntryBinding,focused:$taskFocused,placeholder:dark ? "Add a checklist item…":"Add a task…",
                    font:taskFont,ink:UIColor(documentPen),placeholderInk:UIColor(tertiary),caretInk:caretInk,identifier:"checklist-task-input",label:"Add a checklist task",returnKey:.done,
                    onBegin:{if commandOpen{closeCommands(restore:false)};taskEntryReveal+=1},onEnd:{finishTaskEntry(refocus:false)},onSubmit:returnFromTaskEntry)
                    .frame(height:max(44,ceil(taskFont.lineHeight*1.2)+4))
            }.padding(.top,15*u).id("checklist-task-input")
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
        if refocus{taskFocused=true;taskEntryReveal+=1}
    }
    private func focusChecklist(_ caret:Int){
        let blocks=projectedBlocks.blocks
        let block=blocks.first(where:{$0.textRange.location==caret}) ??
            blocks.first(where:{$0.textRange.location<caret && caret<=NSMaxRange($0.textRange)})
        guard let block else{return}
        if block.checked==nil{showEmptyChecklistIntro=true}
        lastWritingField=block.checked==nil ? proseIdentifier(block.id,in:blocks):"checklist-task-"+String(block.id)
        taskFocused=false;unsupportedSelection=false
        draft.selection=NSRange(location:caret,length:0);writingFocusRequest+=1
    }
    private func appendTaskAndFocus(){
        finishTaskEntry(refocus:false)
        if let caret=draft.appendChecklistTask(){focusChecklist(caret)}
    }
    private func addTask(){
        if liveTaskID != nil || !draftTask.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{finishTaskEntry(refocus:true)}
        else{appendTaskAndFocus()}
    }
    private func returnFromTaskEntry(){
        if liveTaskID != nil || !draftTask.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
            finishTaskEntry(refocus:false)
            appendTaskAndFocus()
        }else{
            finishTaskEntry(refocus:false)
            if let caret=draft.appendChecklistProse(){focusChecklist(caret)}
        }
    }
    private func openChecklistDescription(){
        finishTaskEntry(refocus:false)
        showEmptyChecklistIntro=true
        if let first=projectedBlocks.blocks.first(where:{$0.checked==nil}){focusChecklist(NSMaxRange(first.textRange))}
        else if let caret=draft.appendChecklistProse(){focusChecklist(caret)}
    }
    private func blockSelection(_ id:Int)->Binding<NSRange>{
        Binding(get:{
            guard let range=currentBlock(id)?.textRange else{return NSRange(location:0,length:0)}
            let loc=min(max(0,draft.selection.location-range.location),range.length)
            return NSRange(location:loc,length:min(draft.selection.length,range.length-loc))
        },set:{range in
            guard let actual=currentBlock(id)?.textRange,range.location>=0,range.location<=actual.length,range.length<=actual.length-range.location else{return}
            unsupportedSelection=false;draft.selection=NSRange(location:actual.location+range.location,length:range.length)
        })
    }
    private func slashInBlock(_ id:Int,_ range:NSRange?,_ query:String){
        let mapped=range.flatMap{local in (currentBlock(id)?.textRange).map{NSRange(location:$0.location+local.location,length:local.length)}}
        slash(mapped,query)
    }
    private func returnInTask(_ id:Int,_ selection:NSRange)->Bool{
        guard let caret=draft.enterChecklistTask(id,selection:selection) else{return false}
        focusChecklist(caret);return true
    }
    private func returnInProse(_ id:Int,_ selection:NSRange)->Bool{
        guard let caret=draft.enterChecklistProse(id,selection:selection) else{return false}
        focusChecklist(caret);return true
    }
    private func proseRow(_ block:EditorBlock,identifier:String,_ u:CGFloat,compactMixedSpacing:Bool=false)->some View{
        // Real prose belongs at its source position, including below tasks
        // after an empty checkbox is exited. No aggregated intro projection
        // can silently move these paragraphs back above task rows.
        HStack(alignment:.top,spacing:15*u){
            if identifier=="checklist-intro" && !paperEditor{RoundedRectangle(cornerRadius:1).fill(gold.opacity(0.65)).frame(width:2,height:46*u)}
            ZStack(alignment:.topLeading){
                EditorTextSurface(text:Binding(get:{currentBlock(block.id).flatMap{$0.checked==nil ? $0.text:nil} ?? block.text},set:{draft.editProseBlock(block.id,text:$0)}),
                    selection:blockSelection(block.id),font:nativeFont(31,u),ink:UIColor(documentPen),identifier:identifier,caretInk:caretInk,scrollable:false,
                    richRuns:blockProjection.projected(draft.richRuns,onto:block.textRange),
                    onReplacement:{value,range in draft.editProseBlock(block.id,text:value,replacing:range)},
                    onReturn:{selection in returnInProse(block.id,selection)},onSlash:{range,query in slashInBlock(block.id,range,query)},onDirectSelectionChange:invalidateDirectSelection,protectSelection:{commandOpen || showLink},
                    focusRequest:lastWritingField==identifier ? writingFocusRequest:0,onBegin:{beginWriting(identifier)})
                    .frame(minHeight:44)
                if block.text.isEmpty && (!paperEditor || draft.original==nil || lastWritingField==identifier){
                    Group{
                        if paperEditor{Text(identifier=="checklist-intro" ? "Start writing…":"Continue writing…").font(GrapseePaperTypography.font(15.3))}
                        else{txt(identifier=="checklist-intro" ? "Add a checklist description…":"Continue writing…",30,u).italic()}
                    }.foregroundColor(tertiary)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }.padding(.top,paperEditor ? 2:(identifier=="checklist-intro" ? 12*u:4*u))
            .padding(.bottom,paperEditor ? (compactMixedSpacing ? 0:2):(identifier=="checklist-intro" ? 12*u:4*u))
    }
    private func applyPaperTaskAction(_ request:EditorTaskActionRequest){
        var updated=draft
        guard request.source.apply(request.action,to:&updated) else{paperTaskActionMismatch=true;return}
        draft=updated
    }
    private func performPaperTaskAction(_ source:EditorTaskActionSource,_ action:EditorTaskAction){
        withCommittedPaperInput{applyPaperTaskAction(.init(source:source,action:action))}
    }
    private func showPaperTaskConfirmation(_ source:EditorTaskActionSource,_ action:EditorTaskAction,clear:Bool=false){
        withCommittedPaperInput{
            guard paperTaskConfirmation.current==nil else{return}
            guard source.matches(draft) else{paperTaskActionMismatch=true;return}
            guard paperTaskConfirmation.present(.init(source:source,action:action)) else{return}
            if clear{paperClearCompleted=true}else{confirmDeleteTask=true}
        }
    }
    private func activePaperTaskConfirmation(_ request:EditorTaskActionRequest,clear:Bool)->Bool{
        paperTaskConfirmation.matches(request) && (clear ? paperClearCompleted:confirmDeleteTask)
    }
    private func dismissPaperTaskConfirmation(_ request:EditorTaskActionRequest?,clear:Bool){
        guard let request,activePaperTaskConfirmation(request,clear:clear),paperTaskConfirmation.cancel(request) else{return}
        if clear{paperClearCompleted=false}else{confirmDeleteTask=false}
    }
    private func finishPaperTaskConfirmation(_ request:EditorTaskActionRequest?,clear:Bool){
        guard let request,activePaperTaskConfirmation(request,clear:clear),!commitInProgress,
              paperTaskConfirmation.begin(request) else{return}
        // Retain the exact card token across the same native marked-text
        // boundary as Save, without confirming/dismissing a later card.
        endEditing()
        DispatchQueue.main.async{
            guard activePaperTaskConfirmation(request,clear:clear) else{return}
            if commitInProgress{dismissPaperTaskConfirmation(request,clear:clear);return}
            guard let accepted=paperTaskConfirmation.take(request) else{return}
            if clear{paperClearCompleted=false}else{confirmDeleteTask=false}
            applyPaperTaskAction(accepted)
        }
    }
    private func invalidatePaperTaskActions(){
        paperTaskDrag=nil
        if paperTaskConfirmation.current != nil{
            paperTaskConfirmation.invalidate();paperClearCompleted=false;confirmDeleteTask=false
        }
    }
    private func taskRow(_ task:EditorTask,source:NSRange,list:[EditorTask],_ u:CGFloat,compactMixedSpacing:Bool=false)->some View {
        let taskSource=EditorTaskActionSource(draft)
        return VStack(spacing:paperEditor ? 0:5*u) {
            HStack(alignment:.top,spacing:paperEditor ? 3:25*u) {
                Button{
                    if paperEditor{performPaperTaskAction(taskSource,.toggle(task.id))}
                    else{finishTaskEntry(refocus:false);onToggleTask(task.id)}
                }label:{
                    Group{
                        if paperEditor{
                            ZStack{
                                RoundedRectangle(cornerRadius:4).fill(task.checked ? paperPalette.primaryFill:Color.clear).frame(width:19,height:19)
                                RoundedRectangle(cornerRadius:4).strokeBorder(task.checked ? paperPalette.primaryFill:paperPalette.muted,lineWidth:1.2).frame(width:19,height:19)
                                if task.checked{GrapseePaperIcon(name:"Check",size:14,color:.white)}
                            }
                        }else{
                            ZStack{
                                Circle().strokeBorder(task.checked ? gold:tertiary,lineWidth:1.6).frame(width:49*u,height:49*u)
                                if task.checked {Circle().fill(rgb(dark ? 0x8a8040:0x788034)).frame(width:49*u,height:49*u);icon("checkmark",u,28).foregroundColor(.white)}
                            }
                        }
                    }.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(task.checked ? "Mark incomplete":"Mark complete").accessibilityIdentifier("checklist-toggle-"+String(task.id)).accessibilityAddTraits(task.checked ? .isSelected:[])
                EditorTextSurface(text:Binding(get:{currentBlock(task.id).flatMap{$0.checked != nil ? $0.text:nil} ?? task.text},set:{onEditTask(task.id,$0)}),selection:blockSelection(task.id),font:nativeFont(34,u),ink:UIColor(task.checked && draft.penColor==nil ? tertiary:documentPen),identifier:"checklist-task-"+String(task.id),caretInk:caretInk,scrollable:false,struck:task.checked,richRuns:blockProjection.projected(draft.richRuns,onto:source),onReplacement:{value,range in draft.editTask(task.id,text:value,replacing:range)},onReturn:{selection in returnInTask(task.id,selection)},onSlash:{range,query in slashInBlock(task.id,range,query)},onDirectSelectionChange:invalidateDirectSelection,protectSelection:{commandOpen || showLink},focusRequest:lastWritingField=="checklist-task-"+String(task.id) ? writingFocusRequest:0,onBegin:{beginWriting("checklist-task-"+String(task.id))})
                    .frame(minHeight:44)
                if !paperEditor || paperChecklistView{taskGrip(task,list:list,source:taskSource,u)}
            }
            if paperEditor{Rectangle().fill(paperPalette.divider).frame(height:0.7).padding(.leading,44)}
            else if !dark {Rectangle().fill(gold.opacity(0.16)).frame(height:0.7).padding(.leading,77*u)}
        }.padding(.vertical,paperEditor ? (compactMixedSpacing ? 0:1.5):10*u)
        .onDrop(of:[taskDragType],isTargeted:nil){providers in
            guard let item=providers.first else{return false}
            if paperEditor{return acceptPaperTaskDrop(item,task:task,source:taskSource)}
            _=item.loadDataRepresentation(forTypeIdentifier:taskDragType.identifier){data,_ in
                guard let data=data,let value=String(data:data,encoding:.utf8),let from=Int(value) else{return}
                DispatchQueue.main.async {
                    if currentBlock(from)?.checked != nil && currentBlock(task.id)?.checked != nil && from != task.id{finishTaskEntry(refocus:false);onMoveTask(from,task.id)}
                }
            }
            return true
        }
    }
    private var taskDragType:UTType{UTType(exportedAs:"com.grapsee.notes.checklist-task")}
    private func acceptPaperTaskDrop(_ item:NSItemProvider,task:EditorTask,source:EditorTaskActionSource)->Bool{
        guard let drag=paperTaskDrag else{return false}
        guard drag.source.matches(draft),source.matches(draft) else{
            paperTaskDrag=nil;paperTaskActionMismatch=true;return false
        }
        _=item.loadDataRepresentation(forTypeIdentifier:taskDragType.identifier){data,_ in
            guard let data,let value=String(data:data,encoding:.utf8),let token=UUID(uuidString:value) else{return}
            DispatchQueue.main.async{
                guard paperTaskDrag?.token==drag.token,token==drag.token else{return}
                if drag.from==task.id{paperTaskDrag=nil;return}
                withCommittedPaperInput{
                    guard paperTaskDrag?.token==drag.token else{return}
                    paperTaskDrag=nil
                    guard source.matches(draft) else{paperTaskActionMismatch=true;return}
                    applyPaperTaskAction(.init(source:drag.source,action:.move(from:drag.from,to:task.id)))
                }
            }
        }
        return true
    }
    private func taskGrip(_ task:EditorTask,list:[EditorTask],source:EditorTaskActionSource,_ u:CGFloat)->some View {
        let index=list.firstIndex{$0.id==task.id} ?? 0
        return Menu {
            Button{if index>0{
                if paperEditor{performPaperTaskAction(source,.move(from:task.id,to:list[index-1].id))}
                else{finishTaskEntry(refocus:false);onMoveTask(task.id,list[index-1].id)}
            }}label:{Label("Move up",systemImage:"arrow.up")}.disabled(index==0).accessibilityIdentifier("checklist-move-up-"+String(task.id))
            Button{if index+1<list.count{
                if paperEditor{performPaperTaskAction(source,.move(from:task.id,to:list[index+1].id))}
                else{finishTaskEntry(refocus:false);onMoveTask(task.id,list[index+1].id)}
            }}label:{Label("Move down",systemImage:"arrow.down")}.disabled(index+1>=list.count).accessibilityIdentifier("checklist-move-down-"+String(task.id))
            Button(role:.destructive){
                if paperEditor{showPaperTaskConfirmation(source,.delete([task.id]))}
                else{finishTaskEntry(refocus:false);pendingTask=task.id;confirmDeleteTask=true}
            }label:{Label("Delete task",systemImage:"trash")}
        } label:{
            Group{
                if paperEditor{GrapseePaperIcon(name:"GripVertical",size:17,color:paperPalette.secondary)}
                else{VStack(spacing:5*u){ForEach(0..<3){_ in HStack(spacing:5*u){Circle().frame(width:5*u,height:5*u);Circle().frame(width:5*u,height:5*u)}}}.foregroundColor(tertiary).frame(width:42*u,height:53*u)}
            }.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Reorder task").accessibilityIdentifier("checklist-reorder-"+String(task.id))
        .onDrag{
            let provider=NSItemProvider()
            if paperEditor{
                endEditing()
                guard source.matches(draft) else{paperTaskDrag=nil;paperTaskActionMismatch=true;return provider}
                let token=UUID()
                paperTaskDrag = .init(token:token,source:source,from:task.id)
                // Only an opaque, editor-local capability crosses the native
                // drag provider. A stale line number cannot target another note.
                provider.registerDataRepresentation(forTypeIdentifier:taskDragType.identifier,visibility:.ownProcess){completion in
                    completion(Data(token.uuidString.utf8),nil);return nil
                }
            }else{
                finishTaskEntry(refocus:false)
                provider.registerDataRepresentation(forTypeIdentifier:taskDragType.identifier,visibility:.ownProcess){completion in
                    completion(Data(String(task.id).utf8),nil);return nil
                }
            }
            return provider
        }
    }
    private func usePortable(_ item:NoteAttachment,role:String,asset:String?=nil,replacement:PaperInlineVisual?=nil){
        guard !saving,!mediaBusy,!commitInProgress else{return}
        let owner=draft,session=UUID(),field=lastWritingField
        visualImport=session;visualMessage=""
        Task{
            let result=await Task.detached(priority:.userInitiated){try? PaperPortableMediaImport.make(data:item.data,name:item.name,asset:asset)}.value
            guard session==visualImport,draft==owner,!saving,!mediaBusy,!commitInProgress else{return}
            visualImport=nil
            guard let visual=result else{visualMessage="This file is not a supported, bounded note image. The attachment is unchanged.";return}
            var next=draft
            if role=="replace"{
                guard let before=replacement,next.changeVisual(before,to:visual,anchorKind:before.anchorKind,anchorID:before.anchorId) else{return}
            }else if role=="cover"{next.coverVisual=visual;next.hideCover=nil}
            else if role=="paper"{next.paperVisual=visual}
            else{
                let prefix="paper-template-field-"
                let id=field.hasPrefix(prefix) ? String(field.dropFirst(prefix.count)):nil
                let anchored=id != nil && next.acceptsVisualAnchor("field",id)
                guard next.insertVisual(visual,at:anchored ? "field":"end",id:anchored ? id:nil) else{visualMessage="This note has reached its image limit.";return}
            }
            draft=next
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
                    .contextMenu {
                        if paperEditor{
                            Button("Insert image in note"){usePortable(item,role:"inline")}
                            Button("Set as note cover"){usePortable(item,role:"cover")}
                            Button("Set as writing paper"){usePortable(item,role:"paper")}
                        }
                        Button("Remove attachment",role:.destructive){pendingAttachment=item.id;confirmDeleteAttachment=true}
                    }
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
                    } label:{HStack{Label(tag.name,systemImage:"tag");Spacer();Image(systemName:draft.tags.contains(tag.id) ? "checkmark.square.fill":"square")}}
                    .buttonStyle(.plain).frame(minHeight:44).padding(.vertical,4).accessibilityIdentifier("editor-tag-"+tag.id)
                }
            }
            Button{sheet=nil}label:{
                Label("Done",systemImage:"checkmark").font(.subheadline.weight(.semibold))
                    .frame(maxWidth:.infinity,minHeight:32).background(Capsule().fill(gold.opacity(0.22)))
                    .overlay(Capsule().strokeBorder(gold.opacity(0.45),lineWidth:0.8))
                    .frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(EditorPressStyle()).accessibilityIdentifier("editor-tags-done")
        }.padding(24).foregroundColor(ink).background(backdrop).presentationDetents([.medium,.large])
    }
    private func pickerBar(_ title:String,_ subtitle:String,doneID:String,doneTitle:String="Done",enabled:Bool=true,onCancel:(()->Void)?=nil,onDone:@escaping()->Void)->some View {
        VStack(alignment:.leading,spacing:10){
            HStack {
                Button{if let onCancel{onCancel()}else{sheet=nil}}label:{Label("Cancel",systemImage:"xmark").font(.subheadline).frame(minHeight:44)}
                    .buttonStyle(EditorPressStyle()).accessibilityIdentifier("editor-personalization-cancel")
                Spacer()
                Button(action:onDone){
                    Label(doneTitle,systemImage:"checkmark").font(.subheadline.weight(.semibold))
                        .padding(.horizontal,14).frame(minWidth:86,minHeight:32)
                        .foregroundStyle(ink).background(Capsule().fill(gold.opacity(enabled ? 0.20:0.07)))
                        .overlay(Capsule().strokeBorder(gold.opacity(enabled ? 0.65:0.25),lineWidth:0.8))
                        .frame(minHeight:44).contentShape(Rectangle())
                }.buttonStyle(EditorPressStyle()).disabled(!enabled).accessibilityIdentifier(doneID)
            }
            Text(title).font(.system(.title2,design:.serif)).fontWeight(.semibold)
            Text(subtitle).font(.subheadline).foregroundStyle(tertiary).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func catalogSlice<Item>(_ items:[Item],page:Int)->[Item]{
        let offset=max(0,page)*Self.catalogPageSize
        return Array(items.dropFirst(offset).prefix(Self.catalogPageSize))
    }
    private func catalogGrid<Item:Identifiable,Tile:View>(_ items:[Item],@ViewBuilder tile:@escaping (Item)->Tile)->some View{
        let columns=dynamicType.isAccessibilitySize ? 1:2
        let rows=(items.count+columns-1)/columns
        return VStack(spacing:12){
            ForEach(0..<rows,id:\.self){row in
                HStack(alignment:.top,spacing:12){
                    ForEach(0..<columns,id:\.self){column in
                        let index=row*columns+column
                        if items.indices.contains(index){tile(items[index]).frame(maxWidth:.infinity).id(items[index].id)}
                        else{Color.clear.frame(maxWidth:.infinity).accessibilityHidden(true)}
                    }
                }
            }
        }
    }
    private func catalogPager(_ prefix:String,total:Int,page:Binding<Int>)->some View{
        let pages=max(1,(total+Self.catalogPageSize-1)/Self.catalogPageSize)
        let current=max(0,min(page.wrappedValue,pages-1))
        let start=total==0 ? 0:current*Self.catalogPageSize+1
        let end=min(total,(current+1)*Self.catalogPageSize)
        return HStack(spacing:8){
            catalogArrow(next:false,enabled:current>0,id:prefix+"-previous"){
                page.wrappedValue=max(0,current-1)
            }
            Spacer(minLength:2)
            VStack(spacing:2){
                Label("\(start)–\(end) of \(total)",systemImage:"square.grid.2x2")
                    .font(.subheadline.weight(.semibold))
                Text("Browse choices").font(.caption2).foregroundStyle(tertiary)
            }.accessibilityElement(children:.combine).accessibilityIdentifier(prefix+"-page")
                .accessibilityValue(String(current+1))
            Spacer(minLength:2)
            catalogArrow(next:true,enabled:current<pages-1,id:prefix+"-next"){
                page.wrappedValue=min(pages-1,current+1)
            }
        }.frame(minHeight:45)
    }
    private func catalogArrow(next:Bool,enabled:Bool,id:String,action:@escaping()->Void)->some View{
        Button(action:action){
            Image(systemName:next ? "chevron.right":"chevron.left")
                .font(.system(size:16,weight:.semibold))
                .foregroundStyle(enabled ? gold:tertiary.opacity(0.45))
                .frame(width:36,height:32).background(Capsule().fill(gold.opacity(enabled ? 0.16:0.05)))
                .overlay(Capsule().strokeBorder(gold.opacity(enabled ? 0.50:0.15),lineWidth:0.8))
                .frame(width:45,height:45).contentShape(Rectangle())
        }.buttonStyle(EditorPressStyle()).disabled(!enabled)
            .accessibilityLabel(next ? "Next choices":"Previous choices").accessibilityIdentifier(id)
    }
    private func selectedMark(_ selected:Bool)->some View {
        Image(systemName:selected ? "checkmark.circle.fill":"circle")
            .font(.system(size:20,weight:.semibold)).foregroundStyle(gold)
            .accessibilityHidden(true)
    }
    private func pickerBorder(_ selected:Bool)->some View {
        RoundedRectangle(cornerRadius:13).strokeBorder(gold.opacity(selected ? 0.95:0.25),lineWidth:selected ? 2:0.7)
    }
    @ViewBuilder private var selectedCoverPreview:some View {
        let legacy:NoteCover?=stagedArtwork.flatMap{index in noteCovers.first{$0.index==index}}
        if stagedHideCover{
            Text("No cover").font(.headline).frame(maxWidth:.infinity,minHeight:44).accessibilityIdentifier("editor-preset-cover-preview").accessibilityValue("No cover")
        }else if stagedCustomCover != nil || legacy != nil || stagedPaperCoverIndex != nil{
            selectedCoverPreviewContent(custom:stagedCustomCover,legacy:legacy,paperIndex:stagedPaperCoverIndex)
        }
    }
    private func selectedCoverPreviewContent(custom:NoteCoverImage?,legacy:NoteCover?,paperIndex:Int?)->some View{
        // Compute typed metadata separately from the native view builder;
        // the selected artwork/photo is still the exact staged candidate.
        let asset:String=legacy.map{prefix+"expand_thumb_"+String($0.index)} ?? ""
        let title:String
        let subtitle:String
        let value:String
        if custom != nil{
            title="Custom cover preview";subtitle="Your selected image. Tap Done to apply.";value="Custom image"
        }else if let paperIndex{
            title="Paper artwork "+String(paperIndex+1);subtitle=legacy?.meaning ?? "";value=title
        }else{
            title=legacy?.title ?? "Cover preview";subtitle=legacy?.meaning ?? ""
            value="Artwork "+String((legacy?.index ?? 0)+1)
        }
        let identifier:String=custom != nil ? "editor-custom-cover-preview":"editor-preset-cover-preview"
        return VStack(alignment:.leading,spacing:7){
            NotesCoverArtwork(custom:custom,asset:asset,paperIndex:paperIndex)
                .frame(height:dynamicType.isAccessibilitySize ? 82:124).frame(maxWidth:.infinity)
                .clipped().clipShape(RoundedRectangle(cornerRadius:12))
            selectedCoverPreviewDescription(title:title,subtitle:subtitle)
        }.padding(9).background(pickerBorder(true))
            .accessibilityElement(children:.combine)
            .accessibilityIdentifier(identifier).accessibilityValue(value)
    }
    private func selectedCoverPreviewDescription(title:String,subtitle:String)->some View{
        HStack(alignment:.top,spacing:8){
            Image(systemName:"photo.on.rectangle").foregroundStyle(gold)
            VStack(alignment:.leading,spacing:3){
                Text(title).font(.system(.headline,design:.serif))
                Text(subtitle).font(.caption).foregroundStyle(tertiary).lineLimit(2)
            }
            Spacer(minLength:0);selectedMark(true)
        }
    }
    private var artworkSheet:some View {
        let owner=coverChooserOwner,candidate=currentCoverCandidate
        return VStack(alignment:.leading,spacing:12) {
            pickerBar("Cover artwork","Choose a handcrafted cover or import your own image. Preview before applying.",doneID:"editor-artwork-done",enabled:coverEditable(owner),onCancel:{cancelCover(owner)}){
                applyCover(owner,candidate:candidate)
            }
            if !coverError.isEmpty{Label(coverError,systemImage:"exclamationmark.circle").font(.footnote).foregroundStyle(tertiary)}
            selectedCoverPreview
            catalogPager("editor-cover-catalog",total:noteCovers.count,page:Binding(get:{coverCatalogPage},set:{if coverEditable(owner){coverCatalogPage=$0}}))
            ScrollViewReader{reader in
            ScrollView {
                VStack(alignment:.leading,spacing:12){
                    optionRow("photo.badge.plus","Import your own image","Choose an image from Files, then preview and apply.",id:"editor-custom-cover-import"){
                        requestCoverPhoto(owner)
                    }.disabled(mediaBusy || saving)
                    Button{selectCover(owner)}label:{
                        HStack{Label("Automatic",systemImage:"sparkles");Spacer();selectedMark(!stagedHideCover && stagedArtwork==nil && stagedPaperCoverIndex==nil && stagedCustomCover==nil && stagedOriginal==nil)}
                            .padding(12).frame(minHeight:44).background(pickerBorder(!stagedHideCover && stagedArtwork==nil && stagedPaperCoverIndex==nil && stagedCustomCover==nil && stagedOriginal==nil))
                    }.buttonStyle(EditorPressStyle()).accessibilityIdentifier("editor-artwork-automatic").accessibilityAddTraits(!stagedHideCover && stagedArtwork==nil && stagedPaperCoverIndex==nil && stagedCustomCover==nil && stagedOriginal==nil ? .isSelected:[])
                    Button{selectCover(owner,hidden:true)}label:{
                        HStack{Label("Remove cover",systemImage:"nosign");Spacer();selectedMark(stagedHideCover)}
                            .padding(12).frame(minHeight:44).background(pickerBorder(stagedHideCover))
                    }.buttonStyle(EditorPressStyle()).accessibilityIdentifier("paper-cover-remove").accessibilityAddTraits(stagedHideCover ? .isSelected:[])
                    if paper || stagedPaperCoverIndex != nil{
                        HStack(spacing:6){
                            ForEach(PaperNoteArtwork.addedCovers.indices,id:\.self){index in
                                Button{selectCover(owner,paper:index)}label:{
                                    VStack(alignment:.leading,spacing:4){
                                        Image(PaperNoteArtwork.asset(index:index,dark:dark) ?? "").resizable().scaledToFill()
                                            .frame(height:72).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:8))
                                        HStack{Text("Paper "+String(index+1)).font(.caption);Spacer(minLength:0);selectedMark(stagedPaperCoverIndex==index)}
                                    }.padding(5).background(pickerBorder(stagedPaperCoverIndex==index)).contentShape(Rectangle())
                                }.buttonStyle(EditorPressStyle()).accessibilityLabel("Paper artwork "+String(index+1))
                                    .accessibilityIdentifier("editor-paper-artwork-"+String(index)).accessibilityAddTraits(stagedPaperCoverIndex==index ? .isSelected:[])
                            }
                        }
                    }
                    if noteCovers.isEmpty{Text("Cover collection unavailable.").font(.footnote).foregroundStyle(tertiary)}
                    catalogGrid(catalogSlice(noteCovers,page:coverCatalogPage)){cover in
                            Button {
                                guard catalogSlice(noteCovers,page:coverCatalogPage).contains(where:{$0.index==cover.index}) else{return}
                                selectCover(owner,legacy:cover.index)
                            } label:{
                                VStack(alignment:.leading,spacing:5) {
                                    Image(prefix+"expand_thumb_"+String(cover.index)).resizable().scaledToFill()
                                        .frame(height:90).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:9))
                                    HStack{Image(systemName:"photo").font(.caption).foregroundStyle(gold);Text(cover.title).font(.system(.subheadline,design:.serif)).fontWeight(.semibold);Spacer(minLength:0);selectedMark(stagedArtwork==cover.index)}
                                    Text(cover.meaning).font(.caption).foregroundStyle(tertiary).lineLimit(2)
                                }.padding(8).frame(maxWidth:.infinity,alignment:.leading).background(pickerBorder(stagedArtwork==cover.index))
                            }.buttonStyle(EditorPressStyle()).accessibilityLabel(cover.title).accessibilityIdentifier("editor-artwork-"+String(cover.index))
                                .accessibilityAddTraits(stagedArtwork==cover.index ? .isSelected:[])
                    }.id("cover-catalog-grid")
                    optionRow("books.vertical","Installed notebook covers","Browse private local artwork packs.",id:"paper-note-cover-catalogue"){
                        openInstalledCoverCatalogue(owner)
                    }.disabled(mediaBusy || saving)
                }
            }.accessibilityIdentifier("editor-cover-catalog-scroll")
                .onChange(of:coverCatalogPage){_ in reader.scrollTo("cover-catalog-grid",anchor:.top)}
            }
        }.padding(20).foregroundStyle(ink).background(backdrop).presentationDetents([.large])
            .onAppear{coverAppeared(owner)}.onDisappear{coverDisappeared(owner)}
            .sheet(item:$installedCoverRequest,onDismiss:installedCoverDismissed){request in installedCoverPicker(request)}
    }
    private var stagedColors:NotesPersonalizationUI.Colors{
        NotesPersonalizationUI.colors(stagedTheme,dark:dark,paper:stagedPaper,pen:stagedPen) ?? (dark ? rgb(0x121b17):rgb(0xf9eed9),dark ? rgb(0xf6e7cd):rgb(0x2b1d11),dark ? rgb(0xb3a68e):rgb(0x71644e),dark ? rgb(0xe4c47c):rgb(0x96732e),dark ? rgb(0xf6e7cd):rgb(0x2b1d11))
    }
    private var stagedThemeCustomized:Bool {stagedPaper != nil || stagedPen != nil}
    private func selectTheme(_ index:Int?){
        if index==stagedTheme{return}
        stagedTheme=index;stagedPaper=nil;stagedPen=nil;themeError=""
    }
    private func resetStagedTheme(){
        stagedTheme=nil;stagedPaper=nil;stagedPen=nil;themeError=""
    }
    private func quickSwatches(_ choices:[(String,String)],selection:Binding<String?>,kind:String)->some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:9){
                ForEach(choices.indices,id:\.self){index in
                    let choice=choices[index]
                    let color=Color(uiColor:NotesRichDisplay.color(choice.1) ?? UIColor.label)
                    let marked=selection.wrappedValue==choice.1
                    Button{selection.wrappedValue=choice.1}label:{
                        Circle().fill(color)
                            .overlay(Circle().strokeBorder(gold.opacity(marked ? 1:0.45),lineWidth:marked ? 3:1))
                            .overlay{
                                if marked{
                                    Image(systemName:"checkmark").font(.system(size:13,weight:.semibold))
                                        .foregroundStyle(NotesPersonalizationUI.contrast(.white,color)>NotesPersonalizationUI.contrast(.black,color) ? Color.white:Color.black)
                                }
                            }.frame(width:33,height:33).frame(width:44,height:44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(choice.0+" "+kind)
                        .accessibilityIdentifier("editor-"+kind+"-swatch-"+String(choice.1.dropFirst()).lowercased())
                        .accessibilityAddTraits(marked ? .isSelected:[])
                }
            }
        }
    }
    private var customColorControls:some View{
        VStack(alignment:.leading,spacing:8){
            HStack{
                ColorPicker(selection:Binding(get:{stagedColors.background},set:{stagedPaper=NotesPersonalizationUI.hex($0)}),supportsOpacity:false){Label("Custom paper color",systemImage:"doc") }
                    .accessibilityIdentifier("editor-paper-color").frame(minHeight:44)
                Button{stagedPaper=nil}label:{Label("Reset",systemImage:"arrow.counterclockwise").font(.subheadline).frame(minHeight:44)}.buttonStyle(EditorPressStyle()).disabled(stagedPaper==nil).accessibilityIdentifier("editor-paper-reset")
            }
            quickSwatches([("Cream","#F8EDDB"),("Sage","#E9F0DF"),("Rose","#FBE9E7"),("Slate","#DDE7F0"),("Night","#17251F")],selection:$stagedPaper,kind:"paper")
            HStack{
                ColorPicker(selection:Binding(get:{stagedColors.pen},set:{stagedPen=NotesPersonalizationUI.hex($0)}),supportsOpacity:false){Label("Custom pen color",systemImage:"pencil") }
                    .accessibilityIdentifier("editor-pen-color").frame(minHeight:44)
                Button{stagedPen=nil}label:{Label("Reset",systemImage:"arrow.counterclockwise").font(.subheadline).frame(minHeight:44)}.buttonStyle(EditorPressStyle()).disabled(stagedPen==nil).accessibilityIdentifier("editor-pen-reset")
            }
            quickSwatches([("Forest","#31462F"),("Walnut","#5B3625"),("Navy","#183A5B"),("Plum","#712C3A"),("Gold","#C6A65A")],selection:$stagedPen,kind:"pen")
            HStack{
                Text("Your writing preview").font(.system(.subheadline,design:.serif)).foregroundStyle(stagedColors.pen)
                Spacer();Circle().fill(stagedColors.accent).frame(width:12,height:12)
            }.padding(12).background(stagedColors.background,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(stagedColors.accent.opacity(0.35),lineWidth:0.8))
            if NotesPersonalizationUI.contrast(stagedColors.pen,stagedColors.background)<4.5{
                Text("This pen and paper have low contrast. Choose a clearer combination for comfortable reading.").font(.caption).foregroundStyle(tertiary)
            }
        }.padding(.bottom,8)
    }
    private var selectedThemePreview:some View{
        let theme=stagedTheme.flatMap{index in noteThemes.first{$0.index==index}}
        let colors=stagedColors
        return HStack(spacing:12){
            Text("Aa").font(.system(size:29,weight:.bold,design:.serif)).foregroundStyle(colors.pen)
            VStack(alignment:.leading,spacing:2){
                Label(stagedThemeCustomized ? (theme.map{$0.title+" · Custom"} ?? "Custom paper and pen"):(theme?.title ?? "Original Grapsee"),systemImage:"paintpalette").font(.subheadline.weight(.semibold))
                Text(stagedThemeCustomized ? "Your exact chosen paper and pen":"Preview of your actual paper and pen").font(.caption).foregroundStyle(colors.muted).lineLimit(2)
            };Spacer(minLength:0);Circle().fill(colors.accent).frame(width:15,height:15)
        }.foregroundStyle(colors.ink).padding(11).frame(maxWidth:.infinity,alignment:.leading)
            .background(colors.background,in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(colors.accent.opacity(0.48),lineWidth:0.8))
            .accessibilityElement(children:.combine).accessibilityIdentifier("editor-theme-preview")
            .accessibilityValue((theme.map{"Theme "+String($0.index+1)} ?? "Original")+(stagedThemeCustomized ? ", customized":""))
    }
    private var themeSheet:some View {
        VStack(alignment:.leading,spacing:12) {
            pickerBar("Note theme","Choose a preset or make your own paper and pen. A different preset replaces the custom colors.",doneID:"editor-theme-done"){
                var copy=draft
                guard copy.applyTheme(stagedTheme),copy.setPaperColor(stagedPaper),copy.setPenColor(stagedPen) else{
                    themeError="These colors could not be applied. Your note is unchanged.";return
                }
                draft=copy;sheet=nil
            }
            selectedThemePreview
            if !themeError.isEmpty{Label(themeError,systemImage:"exclamationmark.circle").font(.footnote).foregroundStyle(tertiary)}
            ScrollViewReader{reader in
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:dynamicType.isAccessibilitySize ? 1:2),spacing:8){
                    Button{resetStagedTheme()}label:{
                        HStack{Label("Original",systemImage:"leaf").font(.subheadline);Spacer(minLength:2);selectedMark(stagedTheme==nil && !stagedThemeCustomized)}
                            .padding(10).frame(minHeight:44).background(pickerBorder(stagedTheme==nil && !stagedThemeCustomized))
                    }.buttonStyle(EditorPressStyle()).accessibilityLabel("Original Grapsee")
                        .accessibilityIdentifier("editor-theme-original").accessibilityAddTraits(stagedTheme==nil && !stagedThemeCustomized ? .isSelected:[])
                    Button{
                        withAnimation(reduceMotion ? nil:.easeInOut(duration:0.2)){reader.scrollTo("manual-theme-colors",anchor:.top)}
                    }label:{
                        HStack{Label("Custom colors",systemImage:"slider.horizontal.3").font(.subheadline);Spacer(minLength:2);selectedMark(stagedThemeCustomized)}
                            .padding(10).frame(minHeight:44).background(pickerBorder(stagedThemeCustomized))
                    }.buttonStyle(EditorPressStyle()).accessibilityIdentifier("editor-theme-custom")
                        .accessibilityAddTraits(stagedThemeCustomized ? .isSelected:[])
                }
                catalogPager("editor-theme-catalog",total:noteThemes.count,page:$themeCatalogPage)
                if noteThemes.isEmpty{Text("Theme collection unavailable.").font(.footnote).foregroundStyle(tertiary)}
                ScrollView {
                    VStack(alignment:.leading,spacing:9){
                        Label("Customize your paper and pen",systemImage:"paintpalette").font(.system(.headline,design:.serif))
                        customColorControls
                    }.id("manual-theme-colors")
                catalogGrid(catalogSlice(noteThemes,page:themeCatalogPage)){theme in
                        Button{selectTheme(theme.index)}label: {
                            if let colors=NotesPersonalizationUI.colors(theme.index,dark:dark) {
                                VStack(alignment:.leading,spacing:7){
                                    HStack(alignment:.top){Text("Aa").font(.system(size:34,weight:.bold,design:.serif));Spacer();selectedMark(stagedTheme==theme.index)}
                                        .foregroundStyle(colors.ink)
                                    Rectangle().fill(colors.accent).frame(height:1)
                                    Label(theme.title,systemImage:"paintpalette").font(.system(.subheadline,design:.serif)).fontWeight(.semibold).foregroundStyle(colors.ink)
                                    Text(theme.meaning).font(.caption).foregroundStyle(colors.muted).lineLimit(2)
                                }.padding(12).frame(maxWidth:.infinity,minHeight:112,alignment:.leading)
                                    .background(colors.background,in:RoundedRectangle(cornerRadius:13)).overlay(pickerBorder(stagedTheme==theme.index))
                            }
                        }.buttonStyle(EditorPressStyle()).accessibilityLabel(theme.title).accessibilityIdentifier("editor-theme-"+String(theme.index))
                            .accessibilityAddTraits(stagedTheme==theme.index ? .isSelected:[])
                }.id("theme-catalog-grid")
                }.accessibilityIdentifier("editor-theme-catalog-scroll")
                    .onChange(of:themeCatalogPage){_ in reader.scrollTo("theme-catalog-grid",anchor:.top)}
            }
        }.padding(20).foregroundStyle(ink).background(backdrop).presentationDetents([.large])
    }
    private func applyStagedTemplate(_ confirmed:Bool){
        guard let template=stagedTemplate else{return}
        var copy=draft
        if !confirmed && draft.hasWrittenContent{
            confirmTemplate=true;return
        }
        if copy.applyTemplate(template,replaceConfirmed:confirmed){
            draft=copy;confirmTemplate=false;sheet=nil
        } else if !confirmed {
            templateMessage="This template could not be applied. Your note is unchanged."
        } else {
            confirmTemplate=false;templateMessage="This template could not be applied. Your note is unchanged."
        }
    }
    private static let templateIcons:[String:String]=["meeting-notes":"person.2","daily-planner":"calendar","weekly-review":"calendar.badge.clock","project-plan":"folder","study-notes":"book","reading-journal":"book.closed","research-brief":"magnifyingglass","brainstorm":"lightbulb","travel-plan":"map","gratitude-journal":"heart","habit-checklist":"checklist","grocery-list":"cart","packing-checklist":"suitcase","event-plan":"calendar.badge.plus","interview-notes":"person.crop.rectangle","budget-plan":"chart.bar","recipe":"fork.knife","workout-log":"figure.walk","learning-roadmap":"graduationcap","decision-record":"checkmark.seal"]
    private func templateIcon(_ template:NoteTemplate)->String {
        let fallback=template.kind == .checklist ? "checklist":"doc.richtext"
        let glyph=Self.templateIcons[template.id] ?? fallback
        return UIImage(systemName:glyph)==nil ? fallback:glyph
    }
    private func templatePreviewLine(_ template:NoteTemplate,_ line:String,_ index:Int)->some View{
        let lines=template.body.components(separatedBy:"\n")
        let start=lines.prefix(index).reduce(0){$0+$1.utf16.count+1}
        let length=line.utf16.count
        let heading=template.richRuns.first{$0.key=="heading" && $0.start<start+length && $0.end>start}.flatMap{Int($0.value)}
        return Group{
            if template.kind == .checklist,let task=RichTextCore.parseTaskLine(line){
                Label(task.text,systemImage:task.checked ? "checkmark.square.fill":"square").font(.body)
            } else if let heading{
                Text(line).font(.system(size:CGFloat(max(17,23-heading))*scaleText,weight:.bold,design:.serif))
            } else {Text(line.isEmpty ? " ":line).font(.body)}
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private var selectedTemplatePreview:some View{
        if let template=stagedTemplate{
            VStack(alignment:.leading,spacing:5){
                Label(template.noteTitle,systemImage:templateIcon(template)).font(.system(.headline,design:.serif))
                ForEach(Array(template.body.components(separatedBy:"\n").prefix(2).enumerated()),id:\.offset){line in
                    if template.kind == .checklist,let task=RichTextCore.parseTaskLine(line.element){
                        Label(task.text,systemImage:task.checked ? "checkmark.square":"square").font(.caption).foregroundStyle(tertiary)
                    }else{Text(line.element).font(.caption).foregroundStyle(tertiary).lineLimit(1)}
                }
            }.padding(10).frame(maxWidth:.infinity,alignment:.leading).background(pickerBorder(true))
                .accessibilityElement(children:.combine).accessibilityIdentifier("editor-template-preview")
                .accessibilityValue(template.id)
            Button{templateExpanded.toggle()}label:{
                Label(templateExpanded ? "Back to templates":"Read full preview",systemImage:templateExpanded ? "square.grid.2x2":"doc.text.magnifyingglass")
                    .font(.subheadline.weight(.medium)).frame(maxWidth:.infinity,minHeight:44)
                    .background(Capsule().fill(gold.opacity(0.12)))
                    .overlay(Capsule().strokeBorder(gold.opacity(0.36),lineWidth:0.8))
            }.buttonStyle(EditorPressStyle()).accessibilityIdentifier("editor-template-full-preview")
        }
    }
    private var templateSheet:some View {
        VStack(alignment:.leading,spacing:12){
            pickerBar("Templates","Start with editable prompts or a real checklist. Preview first; nothing is saved until you choose to save.",doneID:"editor-template-apply",doneTitle:"Use template",enabled:stagedTemplate != nil){applyStagedTemplate(false)}
            selectedTemplatePreview
            if !templateMessage.isEmpty{Text(templateMessage).font(.footnote).foregroundStyle(tertiary)}
            if noteTemplates.isEmpty{Text("Template collection unavailable.").font(.footnote).foregroundStyle(tertiary)}
            if !templateExpanded{catalogPager("editor-template-catalog",total:noteTemplates.count,page:$templateCatalogPage)}
            ScrollView {
                if templateExpanded,let template=stagedTemplate{
                    VStack(alignment:.leading,spacing:10){
                        Label(template.noteTitle,systemImage:templateIcon(template)).font(.system(.title3,design:.serif)).fontWeight(.bold)
                        ForEach(Array(template.body.components(separatedBy:"\n").enumerated()),id:\.offset){line in
                            templatePreviewLine(template,line.element,line.offset)
                        }
                    }.padding(15).frame(maxWidth:.infinity,alignment:.leading)
                        .background(pickerBorder(false)).accessibilityIdentifier("editor-template-full-content")
                }else{
                catalogGrid(catalogSlice(noteTemplates,page:templateCatalogPage)){template in
                        Button{stagedTemplate=template;templateExpanded=false}label:{
                            VStack(alignment:.leading,spacing:8){
                                HStack{Image(systemName:templateIcon(template)).foregroundStyle(gold);Spacer();selectedMark(stagedTemplate?.id==template.id)}
                                Text(template.title).font(.system(.headline,design:.serif))
                                Text(template.description).font(.caption).foregroundStyle(tertiary).lineLimit(3)
                            }.padding(12).frame(maxWidth:.infinity,minHeight:102,alignment:.leading).background(pickerBorder(stagedTemplate?.id==template.id))
                        }.buttonStyle(EditorPressStyle()).accessibilityLabel(template.title).accessibilityIdentifier("editor-template-"+template.id).accessibilityAddTraits(stagedTemplate?.id==template.id ? .isSelected:[])
                }
                }
            }.id(templateExpanded ? -1:templateCatalogPage)
                .accessibilityIdentifier("editor-template-catalog-scroll")
        }.padding(20).foregroundStyle(ink).background(backdrop).presentationDetents([.large])
            .accessibilityHidden(confirmTemplate)
            .overlay {
                if confirmTemplate {
                    NotesDecisionCard(title:"Replace note content?",message:"The selected template replaces the title, text and checklist. Your cover, theme, tags and attachments stay. You can undo this change.",confirm:"Replace",cancel:"Keep note",destructive:false,action:{applyStagedTemplate(true)},dismiss:{confirmTemplate=false})
                }
            }
    }
}

// Phase 1 blank-note page. Uses the same draft, UIKit writing surfaces,
// command engine, media callbacks, permission handling and transaction path.
extension ReferenceNoteEditor{
    private func paperEditorText(_ value:String,_ size:CGFloat,bold:Bool=false,color:Color)->some View{
        Text(value).font(GrapseePaperTypography.font(size,bold:bold))
            .tracking(GrapseePaperTypography.tracking(size,bold:bold)).foregroundStyle(color)
    }
    private func paperEditorButton(_ name:String,_ label:String,_ id:String,disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:name,size:21,color:disabled ? paperPalette.muted:paperPalette.text)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private var paperSave:some View{
        Button{requestCommit(.save)}label:{
            Group{
                if commitInProgress{ProgressView().tint(paperPalette.onPrimary)}
                else{paperEditorText("Save",15,bold:true,color:paperPalette.onPrimary)}
            }.frame(width:54,height:34)
                .background(paperPalette.primaryFill,in:RoundedRectangle(cornerRadius:12))
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(EditorPressStyle()).disabled(commitInProgress)
            .accessibilityLabel(commitInProgress ? "Saving note":"Save")
            .accessibilityIdentifier("editor-save")
            .accessibilityHint(valid ? "Save your note":saveRequirement)
    }
    private var paperEditorMore:some View{
        Button{showEditorSheet(.options)}label:{
            GrapseePaperIcon(name:"Ellipsis",size:20,color:paperPalette.text)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("More options").accessibilityIdentifier("editor-more")
    }
    // Respect the same native marked-text commit boundary as Save. Do not
    // mutate the model while UIKit still owns an incomplete IME composition.
    private func withCommittedPaperInput(restoreFocus:Bool=false,_ action:@escaping()->Void){
        guard !commitInProgress else{return}
        let wasTitle=titleFocused,wasBody=focusedBody,field=lastWritingField
        endEditing()
        DispatchQueue.main.async{
            guard !commitInProgress else{return}
            action()
            if restoreFocus && paperEditor && !commandOpen && !showLink {
                if wasTitle{titleFocused=true}
                else if wasBody || checklist{lastWritingField=field;writingFocusRequest+=1}
            }
        }
    }
    private var paperEditorHeader:some View{
        VStack(spacing:0){
            HStack(spacing:0){
                paperEditorButton("ChevronLeft","Back","editor-cancel"){endEditing();onCancel()}
                paperEditorText(paperChecklistView ? "Checklist":draft.original==nil ? "New note":"Edit note",16.6,bold:true,color:paperPalette.text).lineLimit(2)
                Spacer(minLength:2)
                if !dynamicType.isAccessibilitySize{
                    paperEditorButton("Undo2","Undo","editor-undo",disabled:!canUndo){withCommittedPaperInput(restoreFocus:true,onUndo)}
                    paperEditorButton("Redo2","Redo","editor-redo",disabled:!canRedo){withCommittedPaperInput(restoreFocus:true,onRedo)}
                    paperEditorMore
                }
                paperSave
            }.padding(.leading,8).padding(.trailing,16)
            if dynamicType.isAccessibilitySize{
                HStack{Spacer();paperEditorButton("Undo2","Undo","editor-undo",disabled:!canUndo){withCommittedPaperInput(restoreFocus:true,onUndo)}
                    paperEditorButton("Redo2","Redo","editor-redo",disabled:!canRedo){withCommittedPaperInput(restoreFocus:true,onRedo)};paperEditorMore}.padding(.trailing,16)
            }
        }
    }
    private var paperFolderLine:some View{
        HStack{
            Menu{folderChoices}label:{
                HStack(spacing:8){
                    GrapseePaperIcon(name:"Folder",size:17,color:paperPalette.secondary)
                    paperEditorText(draft.folderId==nil ? "All notes":folderName,12.8,bold:true,color:paperPalette.secondary)
                    GrapseePaperIcon(name:"ChevronDown",size:12,color:paperPalette.secondary)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityLabel("Folder, "+(draft.folderId==nil ? "All notes":folderName)).accessibilityIdentifier("editor-folder")
            Spacer()
            Button(action:openArtwork){
                HStack(spacing:16){
                    GrapseePaperIcon(name:"ImagePlus",size:18,color:paperPalette.action)
                    paperEditorText("Add cover",13,bold:true,color:paperPalette.action)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(mediaBusy || commitInProgress).accessibilityIdentifier("editor-direct-artwork")
        }.padding(.horizontal,22)
    }
    private func paperEditorTool(_ name:String,_ label:String,_ id:String,allowed:Bool=true,_ action:@escaping()->Void)->some View{
        Button(action:action){
            VStack(spacing:4){
                GrapseePaperIcon(name:name,size:22,color:allowed ? paperPalette.text:paperPalette.muted)
                paperEditorText(label,11.2,color:allowed ? paperPalette.text:paperPalette.muted)
                    .multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:55).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!allowed).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private var paperEditorToolbar:some View{
        VStack(spacing:5){
            Rectangle().fill(paperPalette.divider).frame(height:0.7)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:0),count:dynamicType.isAccessibilitySize ? 3:6),spacing:4){
                paperEditorTool("Type","Format","editor-commands"){
                    if commandOpen{closeCommands()}else{
                        withCommittedPaperInput{
                            slashRange=nil;slashSource=nil;commandQuery="";commandCategory="All"
                            commandSession=UUID();commandTarget=freezeWritingTarget();animate{commandOpen=true}
                        }
                    }
                }
                paperEditorTool("ListChecks","Checklist","editor-checklist"){
                    withCommittedPaperInput{_ = onApplyStyle("list","checklist",nil)}
                }
                paperEditorTool("Paperclip","Attach","editor-attach",allowed:!mediaBusy && !saving){endEditing();onAttach()}
                paperEditorTool("FileText","Writing paper","editor-writing-papers",allowed:!mediaBusy && !saving){
                    endEditing();visualIconOwner=draft;showEditorSheet(.writingPapers)
                }
                paperEditorTool("Shapes","Icons","editor-inline-icons",allowed:!mediaBusy && !saving){
                    endEditing();visualIconOwner=draft;showEditorSheet(.inlineIcons)
                }
                paperEditorTool("Image","Image","editor-image",allowed:!mediaBusy && !saving){endEditing();onImage()}
                paperEditorTool("ScanLine","Scan","editor-scan",allowed:!mediaBusy && !saving){endEditing();onScan()}
                paperEditorTool("Mic",recording ? "Stop":"Voice",recording ? "editor-stop-recording":"editor-voice",allowed:recording || (!mediaBusy && !saving)){endEditing();onVoice()}
            }.padding(.horizontal,6)
        }.background(backdrop.ignoresSafeArea(edges:.bottom))
    }
    private var paperTagLine:some View{
        HStack{
            Button{showEditorSheet(.tags)}label:{
                HStack(spacing:10){
                    GrapseePaperIcon(name:"Tags",size:19,color:paperPalette.secondary)
                    paperEditorText(draft.tags.isEmpty ? "Add tags":tags.filter{draft.tags.contains($0.id)}.map(\.name).joined(separator:", "),12.3,color:paperPalette.secondary).lineLimit(2)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("editor-tags")
            Spacer()
            Button{showEditorSheet(.reminder)}label:{
                GrapseePaperIcon(name:"BellPlus",size:18,color:reminderStaged ? paperPalette.action:paperPalette.secondary)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.disabled(mediaBusy || commitInProgress)
                .accessibilityLabel("Reminder").accessibilityValue(reminderStatusUnavailable ? "Reminder status unavailable":reminderStaged ? "Staged until note Save":"No staged reminder")
                .accessibilityIdentifier("paper-editor-reminder")
        }.padding(.leading,22).padding(.trailing,12).buttonStyle(.plain)
    }


    private var paperCoverCatalogOrder:[Int]{[5,6,3,0,8,7,9,2,4,1,10,11,12]}
    private func paperCoverCategoryMatches(_ index:Int)->Bool{
        switch paperCoverCategory{
        case "Nature":return [5,3,0,7,10,11].contains(index)
        case "Floral":return [5,6,2,12].contains(index)
        case "Food":return [8,9].contains(index)
        case "Animals":return [3,4].contains(index)
        default:return true
        }
    }
    private func legacyCoverCategoryMatches(_ index:Int)->Bool{
        switch paperCoverCategory{
        case "Nature":return [0,1,3,4,5,7,8,9,10,11,12,13,14,15,16,17,18,19].contains(index)
        case "Floral":return [1,4,13,15,19].contains(index)
        case "Food":return index==6
        case "Animals":return false
        default:return true
        }
    }
    private func paperCoverTitle(_ index:Int)->String{
        let titles=["Sailboat at dusk","Notebook and pencil","Purple irises","Kingfisher by the river","Sleeping kitten","Mountain meadow","Daisy and bee","Moonlit cottage","Cherries","Tea and croissant","Sailboat at sea","Moonlit cabin","Daisy stationery"]
        return titles.indices.contains(index) ? titles[index]:"Paper artwork"
    }
    private var paperAutomaticAsset:String{
        let value=draft.id.uuidString.lowercased().utf8.reduce(0){($0*31+Int($1))%8}
        return ["paper_p2","paper_p3",dark ? "paper_book0d":"paper_book0l",dark ? "paper_book1d":"paper_book1l"][value%4]
    }
    private var paperCoverPreviewValue:String{
        if let original=stagedOriginal,!stagedHideCover{return original.record.alt.isEmpty ? "Original-quality cover":original.record.alt}
        if stagedHideCover{return "No cover"}
        if stagedCustomCover != nil{return stagedCatalogueTitle ?? "Custom image"}
        if let index=stagedPaperCoverIndex{return paperCoverTitle(index)}
        if let index=stagedArtwork{return "Artwork "+String(index+1)}
        return "Automatic cover"
    }
    private var paperHiddenCoverPreview:some View{
        RoundedRectangle(cornerRadius:11).fill(paperPalette.fill)
            .overlay{paperEditorText("No cover",13,bold:true,color:paperPalette.secondary)}
    }
    @ViewBuilder private func paperCoverPreviewContent(asset:String)->some View{
        if stagedHideCover{paperHiddenCoverPreview}
        else if let original=stagedOriginal{PaperPortableVisualView(visual:original,banner:true)}
        else{NotesCoverArtwork(custom:stagedCustomCover,asset:asset,paperIndex:stagedPaperCoverIndex)}
    }
    private var paperCoverPreviewActual:some View{
        let asset:String
        if let index=stagedArtwork{asset=prefix+"expand_thumb_"+String(index)}
        else{asset=paperAutomaticAsset}
        let identifier:String=stagedCustomCover != nil ? "editor-custom-cover-preview":"editor-preset-cover-preview"
        let value:String=paperCoverPreviewValue
        return paperCoverPreviewContent(asset:asset)
            .frame(width:122,height:136).clipped().clipShape(RoundedRectangle(cornerRadius:11))
            .accessibilityElement(children:.ignore).accessibilityLabel("Selected cover preview")
            .accessibilityIdentifier(identifier).accessibilityValue(value)
    }
    private func applyCover(_ owner:CoverChooserOwner?,candidate:CoverChooserCandidate){
        guard coverEditable(owner),installedCoverRequest==nil,currentCoverCandidate==candidate else{return}
        var copy=draft
        let valid:Bool
        if candidate.hidden{copy.removeCover();valid=copy.hideCover==true}
        else if let selected=candidate.original{
            if let thumbnail=candidate.custom{valid=copy.setCustomCover(thumbnail)}else{valid=true}
            if valid{copy.coverVisual=selected;copy.hideCover=nil}
        }
        else if let selected=candidate.custom{valid=copy.setCustomCover(selected)}
        else if let selected=candidate.paper{valid=copy.selectPaperCover(selected)}
        else{valid=copy.selectArtwork(candidate.legacy)}
        if valid{draft=copy;coverChooserOwner=nil;coverChooserVisible=false;coverPhotoOwner=nil;coverNestedSession=nil;onClearCustomCoverCandidate();sheet=nil}
        else{coverError="This cover could not be applied. Your current note is unchanged."}
    }
    private var paperCoverPage:some View{
        let owner=coverChooserOwner,candidate=currentCoverCandidate
        return VStack(spacing:0){
            ZStack{
                paperEditorText("Choose cover",17.2,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
                HStack{
                    paperEditorButton("ChevronLeft","Back","paper-cover-back"){cancelCover(owner)}
                    Spacer()
                    Button{applyCover(owner,candidate:candidate)}label:{
                        paperEditorText("Apply",15,bold:true,color:paperPalette.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.disabled(!coverEditable(owner)).accessibilityIdentifier("editor-artwork-done")
                }.padding(.horizontal,12)
            }
            ScrollView{
                VStack(spacing:0){
                    paperCoverPreviewActual.padding(.top,18)
                    paperEditorText(draft.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "Untitled note":draft.title,16.6,bold:true,color:paperPalette.text).padding(.top,20)
                    if !coverError.isEmpty{paperEditorText(coverError,13,color:paperPalette.destructive).padding(.top,8)}
                    HStack(spacing:10){
                        Button{
                            requestCoverPhoto(owner)
                        }label:{
                            HStack(spacing:7){GrapseePaperIcon(name:"Images",size:19,color:paperPalette.action);paperEditorText("My photos",13.5,bold:true,color:paperPalette.text)}
                                .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("editor-custom-cover-import").disabled(mediaBusy || commitInProgress)
                        Button("Choose original-quality cover"){requestCoverPhoto(owner,keepOriginal:true)}
                            .frame(minHeight:44).accessibilityHint("Keeps original file bytes and metadata in this note and its exports")
                            .accessibilityIdentifier("editor-choose-original-cover")

                        Button{selectCover(owner,hidden:true)}label:{
                            HStack(spacing:7){GrapseePaperIcon(name:"CircleSlash",size:17,color:paperPalette.secondary);paperEditorText("Remove",13.5,bold:true,color:paperPalette.text)}
                                .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-cover-remove").accessibilityHint("Use no cover artwork").accessibilityAddTraits(stagedHideCover ? .isSelected:[])
                    }.padding(.top,27)
                    Rectangle().fill(paperPalette.divider).frame(height:0.7).padding(.top,12)
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack(spacing:5){
                            ForEach(["All","Nature","Floral","Food","Animals"],id:\.self){category in
                                Button{if coverEditable(owner),installedCoverRequest==nil{paperCoverCategory=category}}label:{
                                    paperEditorText(category,12.5,bold:true,color:category==paperCoverCategory ? paperPalette.action:paperPalette.text)
                                        .padding(.horizontal,12).frame(height:31)
                                        .background(category==paperCoverCategory ? paperPalette.tint:paperPalette.fill,in:Capsule())
                                        .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                                }.accessibilityIdentifier("paper-cover-category-"+category.lowercased()).accessibilityAddTraits(category==paperCoverCategory ? .isSelected:[])
                            }
                        }
                    }.padding(.top,20)
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:dynamicType.isAccessibilitySize ? 2:3),spacing:12){
                        ForEach(paperCoverCatalogOrder.filter{PaperNoteArtwork.addedCovers.indices.contains($0) && paperCoverCategoryMatches($0)},id:\.self){index in
                            paperCoverTile(title:paperCoverTitle(index),asset:PaperNoteArtwork.asset(index:index,dark:dark) ?? "",selected:!stagedHideCover && (stagedPaperCoverIndex==index || (stagedPaperCoverIndex==nil && stagedArtwork==nil && stagedCustomCover==nil && stagedOriginal==nil && PaperNoteArtwork.asset(index:index,dark:dark)==paperAutomaticAsset)),id:"editor-paper-artwork-"+String(index)){
                                guard paperCoverCategoryMatches(index) else{return};selectCover(owner,paper:index)
                            }
                        }
                    }.padding(.top,9)
                    Button{selectCover(owner)}label:{
                        HStack{paperEditorText("Automatic cover",13.5,bold:true,color:paperPalette.text);Spacer();if !stagedHideCover && stagedArtwork==nil && stagedPaperCoverIndex==nil && stagedCustomCover==nil && stagedOriginal==nil{GrapseePaperIcon(name:"Check",size:18,color:paperPalette.action)}}
                            .frame(minHeight:44).contentShape(Rectangle())
                    }.padding(.top,12).accessibilityIdentifier("editor-artwork-automatic")
                        .accessibilityAddTraits(!stagedHideCover && stagedArtwork==nil && stagedPaperCoverIndex==nil && stagedCustomCover==nil && stagedOriginal==nil ? .isSelected:[])
                    if !noteCovers.filter({legacyCoverCategoryMatches($0.index)}).isEmpty{
                        HStack{paperEditorText("Classic covers",16,bold:true,color:paperPalette.text);Spacer()}.padding(.top,24)
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:dynamicType.isAccessibilitySize ? 2:3),spacing:12){
                            ForEach(noteCovers.filter{legacyCoverCategoryMatches($0.index)}){cover in
                                paperCoverTile(title:cover.title,asset:prefix+"expand_thumb_"+String(cover.index),selected:stagedArtwork==cover.index,id:"editor-artwork-"+String(cover.index)){
                                    guard legacyCoverCategoryMatches(cover.index) else{return};selectCover(owner,legacy:cover.index)
                                }
                            }
                        }.padding(.top,10)
                    }
                    Button{openInstalledCoverCatalogue(owner,originals:true)}label:{
                        HStack{GrapseePaperIcon(name:"Image",size:20,color:paperPalette.action);paperEditorText("Original-resolution covers",14,bold:true,color:paperPalette.text);Spacer()}.frame(minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-note-original-cover-catalogue")
                    Button{openInstalledCoverCatalogue(owner)}label:{
                        HStack(spacing:9){
                            GrapseePaperIcon(name:"BookImage",size:20,color:paperPalette.action)
                            paperEditorText("Installed notebook covers",14,bold:true,color:paperPalette.text)
                            Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:paperPalette.secondary)
                        }.frame(minHeight:44).contentShape(Rectangle())
                    }.padding(.top,12).disabled(mediaBusy || commitInProgress)
                        .accessibilityIdentifier("paper-note-cover-catalogue")
                }.padding(.horizontal,22).padding(.bottom,24).frame(maxWidth:560)
            }.scrollIndicators(.hidden).accessibilityIdentifier("editor-cover-catalog-scroll")
        }.background(paperPalette.background.ignoresSafeArea()).buttonStyle(.plain)
            .onAppear{coverAppeared(owner)}.onDisappear{coverDisappeared(owner)}
            .sheet(item:$installedCoverRequest,onDismiss:installedCoverDismissed){request in installedCoverPicker(request)}
    }
    private func paperCoverTile(title:String,asset:String,selected:Bool,id:String,action:@escaping()->Void)->some View{
        Button(action:action){
            ZStack(alignment:.topTrailing){
                GeometryReader{geo in
                    Image(asset).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()
                        .clipShape(RoundedRectangle(cornerRadius:11))
                }.aspectRatio(106.0/116.0,contentMode:.fit)
                if selected{
                    GrapseePaperIcon(name:"Check",size:14,color:paperPalette.onPrimary)
                        .frame(width:24,height:24).background(paperPalette.primaryFill,in:Circle()).padding(5)
                }
            }.padding(4)
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(selected ? paperPalette.action:Color.clear,lineWidth:1.6))
                .contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private var paperTemplatePage:some View{
        PaperTemplateShelf(store:templateStore,sourceDraft:draft,requiresConfirmation:draft.hasWrittenContent,close:{sheet=nil},onChoose:{template,confirmed in
            var next=draft
            guard next.applyTemplate(template,replaceConfirmed:confirmed) else{return false}
            draft=next;sheet=nil;return true
        })
    }
    private var paperPopulatedFolderLine:some View{
        HStack(spacing:6){
            Menu{folderChoices}label:{
                HStack(spacing:5){
                    GrapseePaperIcon(name:"Folder",size:16,color:paperPalette.action)
                    paperEditorText(draft.folderId==nil ? "All notes":folderName,13,bold:true,color:paperPalette.action)
                    GrapseePaperIcon(name:"ChevronDown",size:13,color:paperPalette.action)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("editor-folder")
            Spacer(minLength:2)
            if paperChecklistView{
                Button{paperDueCandidate=draft.checklistDueAt ?? Date();paperDueOpen=true}label:{
                    HStack(spacing:6){
                        GrapseePaperIcon(name:"CalendarDays",size:16,color:paperPalette.action)
                        paperEditorText(draft.checklistDueAt.map(paperDueLabel) ?? "Due date",13,bold:true,color:paperPalette.action)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-checklist-due")
            }else{
                paperEditorButton("BellPlus","Reminder","paper-editor-reminder",disabled:mediaBusy || commitInProgress){showEditorSheet(.reminder)}
            }
        }.padding(.horizontal,22).buttonStyle(.plain)
    }
    private func paperDueLabel(_ date:Date)->String{
        let formatter=DateFormatter();formatter.setLocalizedDateFormatFromTemplate("d MMMM");return formatter.string(from:date)
    }
    private var paperDueSheet:some View{
        VStack(alignment:.leading,spacing:15){
            HStack{
                paperEditorText("Due date",20,bold:true,color:paperPalette.text)
                Spacer()
                paperEditorButton("X","Close","paper-due-close"){paperDueOpen=false}
            }
            DatePicker("Checklist due date",selection:$paperDueCandidate,displayedComponents:.date)
                .datePickerStyle(.graphical).tint(paperPalette.action).accessibilityIdentifier("paper-due-datepicker")
            paperEditorText("A due date belongs to this checklist. It does not create a notification.",13,color:paperPalette.secondary)
            Button{
                var next=draft;next.checklistDueAt=paperDueCandidate;draft=next;paperDueOpen=false
            }label:{
                paperEditorText("Apply date",15,bold:true,color:paperPalette.onPrimary)
                    .frame(maxWidth:.infinity,minHeight:49).background(paperPalette.primaryFill,in:RoundedRectangle(cornerRadius:15))
            }.buttonStyle(.plain).accessibilityIdentifier("paper-due-apply")
            if draft.checklistDueAt != nil{
                Button("Remove due date"){var next=draft;next.checklistDueAt=nil;draft=next;paperDueOpen=false}
                    .foregroundStyle(paperPalette.destructive).frame(minHeight:44).accessibilityIdentifier("paper-due-remove")
            }
            Spacer()
        }.padding(22).background(paperPalette.background.ignoresSafeArea())
    }
    private var paperPopulatedTags:some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:7){
                ForEach(tags.filter{draft.tags.contains($0.id)}){tag in
                    Button{showEditorSheet(.tags)}label:{
                        paperEditorText("#"+tag.name,12.5,bold:true,color:paperPalette.action)
                            .padding(.horizontal,10).frame(height:28).background(paperPalette.tint,in:RoundedRectangle(cornerRadius:9))
                            .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("editor-tag-"+tag.id)
                }
                paperEditorButton("Plus","Manage tags","editor-tags"){showEditorSheet(.tags)}
            }
        }.buttonStyle(.plain)
    }
    private func paperDocumentDate(_ date:Date)->String{
        let formatter=DateFormatter();formatter.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        let day=formatter.string(from:date);formatter.dateFormat="";formatter.dateStyle = .none;formatter.timeStyle = .short
        return day+"   ·   "+formatter.string(from:date)
    }
    private func paperMixedWriting(_ u:CGFloat,compactSpacing:Bool)->some View{
        let projection=projectedBlocks
        return LazyVStack(alignment:.leading,spacing:compactSpacing ? 0:3){
            ForEach(projection.blocks){block in
                if let checked=block.checked{
                    taskRow(EditorTask(id:block.id,text:block.text,checked:checked),source:block.textRange,list:projection.tasks,u,compactMixedSpacing:compactSpacing)
                        .id("checklist-task-"+String(block.id))
                }else{
                    let identifier=proseIdentifier(block.id,in:projection.blocks)
                    proseRow(block,identifier:identifier,u,compactMixedSpacing:compactSpacing).id(identifier)
                }
            }
            paperEditorButton("Plus","Add checklist item","checklist-add"){appendTaskAndFocus()}
        }
    }
    private func paperFormatAction(_ name:String,label:String,style:EditorFormat)->some View{
        paperEditorButton(name,label,"paper-format-"+style.rawValue,disabled:commitInProgress){
            withCommittedPaperInput(restoreFocus:true){onFormat(style)}
        }
    }
    private func structuredWriting(_ p:PaperTemplatePresentation)->some View{
        VStack(alignment:.leading,spacing:12){
            PaperDocumentProjection(model:p,text:draft.body,palette:paperPalette,onMetadata:{next in
            guard !commitInProgress,draft.templatePresentation==p,next.isValid(body:draft.body) else{return}
            var d=draft;d.templatePresentation=next;draft=d
        },visuals:draft.inlineVisuals,field:{field,r,text,style in structuredField(field,r,text,style:style)})
            if p.templateId=="paper-reading-log"{
                HStack{Button("Add book"){var d=draft;if d.addPaperBook(expected:p){draft=d}}.frame(minHeight:44)
                    if p.groups.count>1{Menu("Remove book"){
                        ForEach(Array(p.groups.enumerated()),id:\.element.id){i,g in Button("Entry "+String(i+1),role:.destructive){
                            bookRemovalOwner=draft;pendingBookRemoval=g
                        }}
                    }.frame(minHeight:44)}
                }
            }
        }.confirmationDialog("Remove this book entry?",isPresented:Binding(get:{pendingBookRemoval != nil},set:{if !$0{pendingBookRemoval=nil}}),titleVisibility:.visible){
            Button("Remove book",role:.destructive){
                guard let g=pendingBookRemoval,let owner=bookRemovalOwner,owner==draft else{return}
                var next=draft;if next.removePaperBook(id:g.id,expected:p){draft=next}
                pendingBookRemoval=nil;bookRemovalOwner=nil
            }
            Button("Cancel",role:.cancel){pendingBookRemoval=nil;bookRemovalOwner=nil}
        }message:{Text("Its written fields and rating will be removed together. Undo restores the entry.")}

    }
    private func structuredField(_ f:PaperTemplateField,_ range:NSRange,_ raw:String,style:PaperDocumentFieldTreatment)->some View {
        let task=f.kind=="task" ? RichTextCore.parseTaskLine(raw):nil
        let prefix=task?.prefixLength ?? 0,visible=task?.text ?? raw
        let fieldID="paper-template-field-"+f.id
        func currentRange()->NSRange?{draft.templatePresentation?.fieldRanges(body:draft.body)?[f.id]}
        func apply(_ newText:String,_ prefer:NSRange?){
            guard !commitInProgress else{return}
            let newRaw=(raw as NSString).substring(to:prefix)+newText
            let native=prefer.map{NSRange(location:$0.location+prefix,length:$0.length)}
            var d=draft;if d.replacePaperField(id:f.id,expected:raw,newValue:newRaw,preferred:native){draft=d}
        }
        let localSelection=Binding<NSRange>(get:{
            guard let r=currentRange() else{return NSRange(location:0,length:0)}
            let origin=r.location+prefix
            let n=max(0,r.length-prefix)
            let lo=min(n,max(0,draft.selection.location-origin))
            let hi=min(n,max(lo,NSMaxRange(draft.selection)-origin))
            return NSRange(location:lo,length:hi-lo)
        },set:{v in
            guard let r=currentRange(),v.location>=0,v.length>=0,v.location<=r.length-prefix,v.length<=r.length-prefix-v.location else{return}
            draft.selection=NSRange(location:r.location+prefix+v.location,length:v.length)
        })
        let actual=Binding<String>(get:{
            guard let r=currentRange() else{return visible}
            let now=(draft.body as NSString).substring(with:r)
            return f.kind=="task" ? (RichTextCore.parseTaskLine(now)?.text ?? now):now
        },set:{apply($0,nil)})
        let shown=NSRange(location:range.location+prefix,length:visible.utf16.count)
        return HStack(alignment:.top,spacing:6){
            if let task {Button{
                var d=draft
                let ns=raw as NSString
                let next=ns.replacingCharacters(in:task.checkboxRange,with:task.checked ? " ":"x")
                if d.replacePaperField(id:f.id,expected:raw,newValue:next){draft=d}
            }label:{GrapseePaperIcon(name:task.checked ? "Check":"Square",size:18,color:paperPalette.action).frame(width:44,height:44).contentShape(Rectangle())}
                .accessibilityLabel(task.checked ? "Mark incomplete": "Mark complete").buttonStyle(.plain)}
            EditorTextSurface(text:actual,selection:localSelection,font:GrapseePaperTypography.uiFont((style == .heading ? 18 : 15.3)*scaleText,bold:style == .heading),
                ink:UIColor(style == .accent ? paperPalette.blue:documentPen),identifier:fieldID,caretInk:caretInk,scrollable:false,struck:task?.checked==true,
                richRuns:NotesRichDisplay.project(draft.richRuns,onto:shown),onReplacement:{apply($0,$1)},onSlash:{token,query in
                    let r=currentRange();slash(token.flatMap{v in r.map{NSRange(location:$0.location+prefix+v.location,length:v.length)}},query)
                },onDirectSelectionChange:invalidateDirectSelection,protectSelection:{commandOpen || showLink},focusRequest:lastWritingField==fieldID ? writingFocusRequest:0,
                onBegin:{beginWriting(fieldID)}).frame(minHeight:44)
                .accessibilityLabel(f.key.hasPrefix("line-") ? (visible.isEmpty ? "Template text":String(visible.prefix(64))):f.key.replacingOccurrences(of:"-",with:" "))
        }.id(fieldID)
    }
    private var paperFormatStrip:some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:0){
                Button{
                    withCommittedPaperInput{slashRange=nil;slashSource=nil;commandQuery="";commandCategory="Typography";commandSession=UUID();commandTarget=freezeWritingTarget();animate{commandOpen=true}}
                }label:{paperEditorText("Aa",17,bold:true,color:paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityIdentifier("paper-format-typography").accessibilityLabel("Typography")
                paperFormatAction("Bold",label:"Bold",style:.bold)
                paperFormatAction("Italic",label:"Italic",style:.italic)
                paperFormatAction("Underline",label:"Underline",style:.underline)
                paperFormatAction("Strikethrough",label:"Strikethrough",style:.strikethrough)
                paperEditorButton("Highlighter","Highlight","paper-format-highlight"){
                    withCommittedPaperInput(restoreFocus:true){_ = onApplyStyle("highlight","#F8E7A1",nil)}
                }
                paperFormatAction("List",label:"Bulleted list",style:.bullet)
                paperFormatAction("ListOrdered",label:"Numbered list",style:.ordered)
            }.padding(.horizontal,13)
        }.buttonStyle(.plain).background(paperPalette.background)
    }
    @ViewBuilder private func paperSelectedWritingCover(bottom:CGFloat=0)->some View{
        if let chosen=draft.coverVisual,draft.hideCover != true{
            Button{guard draft.coverVisual==chosen,draft.hideCover != true else{return};openArtwork()}label:{
                PaperPortableVisualView(visual:chosen,banner:true,showsPlayback:false).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(mediaBusy || saving || commitInProgress).accessibilityLabel("Selected cover: "+chosen.record.alt)
             .accessibilityHint("Change or remove cover").accessibilityIdentifier("editor-selected-cover").padding(.bottom,bottom)
        }else if PaperDocumentCoverGeometry.hasExplicit(custom:draft.customCover,paperIndex:draft.paperCoverIndex,
                artworkIndex:draft.artworkIndex,hidden:draft.hideCover==true){
            let owner=draft.id,custom=draft.customCover,paperIndex=draft.paperCoverIndex,artworkIndex=draft.artworkIndex
            Button{
                // The displayed banner initiates the existing chooser only
                // for its same current draft/cover. The chooser still owns
                // the exact post-IME snapshot and actual Apply/Cancel.
                guard draft.id==owner,draft.customCover==custom,draft.paperCoverIndex==paperIndex,
                      draft.artworkIndex==artworkIndex,draft.hideCover != true else{return}
                openArtwork()
            }label:{
                PaperSelectedDocumentCover(custom:draft.customCover,paperIndex:draft.paperCoverIndex,artworkIndex:draft.artworkIndex,dark:dark)
                    .accessibilityHidden(true).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(mediaBusy || saving || commitInProgress)
                .accessibilityLabel("Selected note cover").accessibilityHint("Change or remove cover")
                .accessibilityIdentifier("editor-selected-cover")
                .accessibilityValue(PaperDocumentCoverGeometry.value(custom:draft.customCover,paperIndex:draft.paperCoverIndex,artworkIndex:draft.artworkIndex))
                .padding(.bottom,bottom)
        }
    }
    private func paperPopulatedWritingPage(_ size:CGSize,_ u:CGFloat)->some View{
        // Ordinary short mixed writing can reduce only noninteractive
        // between-row whitespace. Keep the real blank/prose fields,
        // 44pt task controls and scroll even when more content cannot fit.
        let compactMixedSpacing=checklist && size.height>=500 && size.height<790 && dynamicType <= .large && !commandOpen
        return VStack(spacing:0){
            paperEditorHeader
            if size.height>220{paperPopulatedFolderLine.padding(.top,6)}
            if saving || mediaBusy || recoveryStatusText != nil{saveStatusLine.padding(.horizontal,22)}
            ScrollViewReader{proxy in
                ScrollView{
                    VStack(alignment:.leading,spacing:0){
                        paperSelectedWritingCover(bottom:18).padding(.horizontal,-22)
                        if let model=draft.templatePresentation,["paper-daily-journal","paper-project-brief"].contains(model.templateId){
                            HStack(alignment:.top){titleField(u);Spacer(minLength:8);PaperDocumentTitleArtwork(model:model,p:paperPalette,change:{next in
                                guard draft.templatePresentation==model,next.isValid(body:draft.body) else{return}
                                var copy=draft;copy.templatePresentation=next;draft=copy
                            })}
                        }else if let model=draft.templatePresentation,let definition=PaperDocumentTemplates.resolve(model),definition.showsPageIcon {
                            HStack(alignment:.center,spacing:8){
                                GrapseePaperIcon(name:definition.pageIcon,size:20,color:paperDocumentAccent(model,paperPalette)).accessibilityHidden(true)
                                titleField(u)
                            }
                        }else{titleField(u)}
                        paperEditorText(paperDocumentDate(draft.updatedAt),12.8,color:paperPalette.secondary).padding(.top,3)
                        paperPopulatedTags.padding(.top,13)
                        Rectangle().fill(paperPalette.divider).frame(height:0.7).padding(.bottom,19)
                        if let presentation=draft.templatePresentation,presentation.layoutAttached {
                            structuredWriting(presentation)
                        }else if checklist{paperMixedWriting(u,compactSpacing:compactMixedSpacing)}
                        else{noteWriting(u,max(220,size.height-(commandOpen ? 460:340))).id("note-body")}
                        paperStickerEditorRegion
                        attachmentList(u).padding(.top,14)
                    }.padding(.horizontal,22).padding(.bottom,12).frame(maxWidth:560)
                     .background{PaperDocumentPaperSurface(visual:draft.paperVisual)}
                }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
                    .onChange(of:paperStickerReveal){_ in proxy.scrollTo("editor-sticker-board",anchor:.bottom)}
                    .onChange(of:writingFocusRequest){_ in proxy.scrollTo(lastWritingField,anchor:.center)}
                    .onChange(of:size.height){_ in if focusedBody || checklist{proxy.scrollTo(lastWritingField,anchor:.center)}}
            }
            if commandOpen{
                commandPalette(u,height:min(paletteViewportHeight(size.height,u),max(90,size.height*0.42)),width:min(size.width,560),condensed:size.height<300)
                    .padding(.horizontal,12).padding(.bottom,4)
            }else{paperFormatStrip}
            paperEditorToolbar.layoutPriority(2)
        }.foregroundStyle(ink).accessibilityHidden(sheet != nil)
    }
    private var paperChecklistProgress:some View{
        let count=projectedBlocks.tasks.count,done=projectedBlocks.tasks.filter(\.checked).count
        let ratio=count==0 ? 0:Double(done)/Double(count)
        return VStack(spacing:8){
            HStack{
                paperEditorText("\(done) of \(count) completed",13,color:paperPalette.secondary)
                Spacer()
                paperEditorText("\(Int((ratio*100).rounded()))%",13,bold:true,color:paperPalette.action)
            }
            ProgressView(value:ratio).tint(paperPalette.primaryFill).accessibilityLabel("Checklist progress").accessibilityValue("\(done) of \(count) complete")
        }.padding(.top,8).padding(.bottom,17)
    }
    private func paperChecklistEntry(_ u:CGFloat)->some View{
        HStack(spacing:4){
            Button{addTask()}label:{
                GrapseePaperIcon(name:"Plus",size:20,color:paperPalette.action).frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Add item").accessibilityIdentifier("checklist-add").buttonStyle(.plain)
            let font=GrapseePaperTypography.uiFont(14.5*scaleText,bold:true)
            NotesSingleLineField(text:taskEntryBinding,focused:$taskFocused,placeholder:"Add item",font:font,ink:UIColor(documentPen),placeholderInk:UIColor(paperPalette.action),caretInk:caretInk,identifier:"checklist-task-input",label:"Add checklist item",returnKey:.done,
                onBegin:{if commandOpen{closeCommands(restore:false)};taskEntryReveal+=1},onEnd:{finishTaskEntry(refocus:false)},onSubmit:returnFromTaskEntry)
                .frame(minHeight:44)
        }.id("checklist-task-input")
    }
    private func paperTaskSort(ascending:Bool){
        withCommittedPaperInput{
            var copy=draft
            let tasks=copy.tasks
            let slots=tasks.map(\.id)
            let desired=tasks.sorted{a,b in
                let comparison=a.text.localizedCaseInsensitiveCompare(b.text)
                if a.checked != b.checked{return !a.checked}
                if comparison == .orderedSame{return a.id<b.id}
                return ascending ? comparison == .orderedAscending:comparison == .orderedDescending
            }.map(\.id)
            var order=slots
            for (destination,wanted) in desired.enumerated(){
                guard let origin=order.firstIndex(of:wanted),origin != destination else{continue}
                copy.moveTask(slots[origin],slots[destination])
                order.remove(at:origin);order.insert(wanted,at:destination)
            }
            draft=copy
        }
    }
    private var paperChecklistBottom:some View{
        VStack(spacing:0){
            Rectangle().fill(paperPalette.divider).frame(height:0.7)
            HStack(spacing:0){
                Menu{
                    ForEach(0..<5,id:\.self){level in
                        Button(level==0 ? "No indentation":"Indent level "+String(level)){
                            withCommittedPaperInput(restoreFocus:true){_ = onApplyStyle("indent",level==0 ? "":String(level),nil)}
                        }
                    }
                }label:{paperChecklistMenuLabel("IndentIncrease","Indent")}
                    .accessibilityIdentifier("paper-checklist-indent")
                Menu{
                    Button("Sort A–Z"){paperTaskSort(ascending:true)}
                    Button("Sort Z–A"){paperTaskSort(ascending:false)}
                }label:{paperChecklistMenuLabel("ArrowDownWideNarrow","Sort")}.accessibilityIdentifier("paper-checklist-sort")
                paperEditorTool("CalendarDays","Due date","paper-checklist-date"){paperDueCandidate=draft.checklistDueAt ?? Date();paperDueOpen=true}
                paperEditorTool("Paperclip","Attach","editor-attach",allowed:!mediaBusy && !saving){endEditing();onAttach()}
                paperEditorTool("Tag","Tags","editor-tags"){showEditorSheet(.tags)}
            }.padding(.horizontal,5)
        }.background(backdrop.ignoresSafeArea(edges:.bottom))
    }
    private func paperChecklistMenuLabel(_ icon:String,_ label:String)->some View{
        VStack(spacing:4){
            GrapseePaperIcon(name:icon,size:20,color:paperPalette.text)
            paperEditorText(label,11.2,color:paperPalette.secondary)
        }.frame(maxWidth:.infinity,minHeight:55).contentShape(Rectangle())
    }
    private func paperChecklistPage(_ size:CGSize,_ u:CGFloat)->some View{
        let projection=projectedBlocks
        let open=projection.tasks.filter{!$0.checked}
        let completed=projection.tasks.filter(\.checked)
        let taskSource=EditorTaskActionSource(draft)
        return VStack(spacing:0){
            paperEditorHeader
            if size.height>220{paperPopulatedFolderLine.padding(.top,6)}
            if saving || mediaBusy || recoveryStatusText != nil{saveStatusLine.padding(.horizontal,22)}
            ScrollViewReader{proxy in
                ScrollView{
                    VStack(alignment:.leading,spacing:0){
                        paperSelectedWritingCover(bottom:18).padding(.horizontal,-22)
                        titleField(u)
                        paperChecklistProgress
                        if !projection.blocks.filter({$0.checked==nil && !$0.text.isEmpty}).isEmpty{
                            ForEach(projection.blocks.filter{$0.checked==nil && !$0.text.isEmpty}){block in
                                let identifier=proseIdentifier(block.id,in:projection.blocks)
                                proseRow(block,identifier:identifier,u).id(identifier)
                            }
                        }
                        LazyVStack(spacing:0){
                            ForEach(open.filter{$0.id != liveTaskID}){task in
                                if let block=projection.byID[task.id]{taskRow(task,source:block.textRange,list:open,u).id("checklist-task-"+String(task.id))}
                            }
                        }
                        paperChecklistEntry(u).padding(.top,2)
                        HStack{
                            Button{paperCompletedExpanded.toggle()}label:{
                                HStack(spacing:7){
                                    paperEditorText("Completed",16,bold:true,color:paperPalette.text)
                                    GrapseePaperIcon(name:paperCompletedExpanded ? "ChevronDown":"ChevronRight",size:16,color:paperPalette.secondary)
                                }.frame(minHeight:44).contentShape(Rectangle())
                            }.accessibilityIdentifier("paper-checklist-completed").accessibilityValue(paperCompletedExpanded ? "Expanded":"Collapsed")
                            Spacer()
                            Button{showPaperTaskConfirmation(taskSource,.delete(completed.map(\.id)),clear:true)}label:{
                                paperEditorText("Clear",13,bold:true,color:paperPalette.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                            }.disabled(completed.isEmpty).accessibilityIdentifier("paper-checklist-clear")
                        }.buttonStyle(.plain).padding(.top,12)
                        if paperCompletedExpanded{
                            LazyVStack(spacing:0){
                                ForEach(completed){task in
                                    if let block=projection.byID[task.id]{taskRow(task,source:block.textRange,list:completed,u).id("checklist-task-"+String(task.id))}
                                }
                            }
                        }
                        paperStickerEditorRegion
                        attachmentList(u).padding(.top,8)
                    }.padding(.horizontal,22).padding(.bottom,12).frame(maxWidth:560)
                }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
                    .onChange(of:paperStickerReveal){_ in proxy.scrollTo("editor-sticker-board",anchor:.bottom)}
                    .onChange(of:writingFocusRequest){_ in proxy.scrollTo(lastWritingField,anchor:.center)}
                    .onChange(of:taskEntryReveal){_ in proxy.scrollTo("checklist-task-input",anchor:.center)}
                    .onChange(of:taskFocused){focused in if focused{proxy.scrollTo("checklist-task-input",anchor:.center)}}
                    .onChange(of:size.height){_ in if taskFocused{proxy.scrollTo("checklist-task-input",anchor:.center)}}
            }
            if commandOpen{
                commandPalette(u,height:min(paletteViewportHeight(size.height,u),max(90,size.height*0.42)),width:min(size.width,560),condensed:size.height<300)
                    .padding(.horizontal,12).padding(.bottom,4)
            }
            paperChecklistBottom.layoutPriority(2)
        }.foregroundStyle(ink).accessibilityHidden(sheet != nil)
    }
    private func paperWritingPage(_ size:CGSize,_ u:CGFloat)->some View{
        VStack(spacing:0){
            paperEditorHeader
            if size.height>220{paperFolderLine.padding(.top,10)}
            if saving || mediaBusy || recoveryStatusText != nil {saveStatusLine.padding(.horizontal,22)}
            ScrollViewReader{proxy in
                ScrollView{
                    VStack(alignment:.leading,spacing:18){
                        paperSelectedWritingCover()
                        titleField(u)
                        noteWriting(u,max(220,size.height-(commandOpen ? 415:286))).id("note-body")
                        paperStickerEditorRegion
                        attachmentList(u)
                    }.padding(.horizontal,22).padding(.top,19).padding(.bottom,12).frame(maxWidth:560)
                }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
                    .onChange(of:paperStickerReveal){_ in proxy.scrollTo("editor-sticker-board",anchor:.bottom)}
                    .onChange(of:writingFocusRequest){_ in if lastWritingField=="note-body"{proxy.scrollTo("note-body",anchor:.top)}}
                    .onChange(of:size.height){_ in if focusedBody{proxy.scrollTo("note-body",anchor:.top)}}
            }
            if commandOpen{
                commandPalette(u,height:min(paletteViewportHeight(size.height,u),max(90,size.height*0.42)),width:min(size.width,560),condensed:size.height<300)
                    .padding(.horizontal,12).padding(.bottom,4)
            }
            if !focusedBody && !titleFocused && !commandOpen && size.height>430{
                paperTagLine.padding(.bottom,min(70,max(0,size.height*0.085)))
            }
            paperEditorToolbar.layoutPriority(2)
        }.foregroundStyle(ink).accessibilityHidden(sheet != nil)
    }
}


struct PaperTemplateShelf:View{
    let store:PaperTemplateStore?
    var sourceDraft:EditorDraft?=nil
    var requiresConfirmation=false
    let close:()->Void
    let onChoose:(NoteTemplate,Bool)->Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var snapshot:PaperTemplateSnapshot?
    @State private var section=0
    @State private var category="All"
    @State private var searchVisible=false
    @State private var searchText=""
    @State private var selected:NoteTemplate?
    // Freeze the current month and stable field instances once for every
    // displayed card. Opening a preview and choosing Use share this value.
    @State private var preparedCards:[String:NoteTemplate]=[:]
    @State private var busy=false
    @State private var error:String?
    @State private var showCreate=false
    @State private var customName=""
    @State private var customDescription=""
    @State private var customTitle=""
    @State private var customBody=""
    @State private var customChecklist=false
    @State private var useSourceDraft=false
    @State private var confirmReplace=false
    @State private var deleteCandidate:NoteTemplate?
    @State private var showDeleteConfirmation=false
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var builtins:[NoteTemplate]{paperAdditionalTemplates+noteTemplates}
    private var templates:[NoteTemplate]{
        let items=snapshot?.templates(builtIns:builtins) ?? builtins
        return items.filter{template in
            let saved=snapshot?.favoriteIDs.contains(template.id)==true
            let custom=snapshot?.customTemplates.contains(where:{$0.id==template.id})==true
            let query=searchText.trimmingCharacters(in:.whitespacesAndNewlines)
            let match=query.isEmpty || (template.title+" "+template.description+" "+template.noteTitle).localizedCaseInsensitiveContains(query)
            return (section==0 || section==1 && saved || section==2 && custom) && matchesCategory(template) && match
        }
    }
    var body:some View{
        VStack(spacing:0){
            shelfHeader
            if let error{
                PaperCopy(value:error,size:13,color:p.destructive).padding(.horizontal,22).padding(.vertical,5)
                    .accessibilityIdentifier("paper-template-feedback")
            }
            if busy{ProgressView().accessibilityLabel("Updating templates")}
            if let selected{preview(selected)}
            else{gallery}
        }.background(p.background.ignoresSafeArea()).foregroundStyle(p.text).buttonStyle(.plain)
            .task{await load()}
            .sheet(isPresented:$showCreate){customForm}
            .confirmationDialog("Replace writing?",isPresented:$confirmReplace,titleVisibility:.visible){
                Button("Replace title and writing",role:.destructive){
                    guard let selected else{return}
                    applyChoice(selected,replace:true)
                }
                Button("Keep current note",role:.cancel){}
            }message:{Text("Your cover, background, tags and attachments remain. You can undo this change.")}
            .confirmationDialog("Delete your template?",isPresented:$showDeleteConfirmation,titleVisibility:.visible){
                Button("Delete template",role:.destructive){if let template=deleteCandidate{remove(template)}}
                Button("Cancel",role:.cancel){deleteCandidate=nil}
            }message:{Text("Previously created notes are not removed or changed.")}
    }
    private var shelfHeader:some View{
        ZStack{
            PaperCopy(value:selected==nil ? "Templates":"Template",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
            HStack{
                Button{
                    if selected != nil{selected=nil}else{close()}
                }label:{GrapseePaperIcon(name:"ChevronLeft",size:23,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityLabel("Back").accessibilityIdentifier("paper-template-back")
                Spacer()
                if selected==nil{
                    Button{searchVisible.toggle();if !searchVisible{searchText=""}}label:{GrapseePaperIcon(name:"Search",size:21,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
                        .accessibilityIdentifier("paper-template-search-toggle").accessibilityLabel("Search templates")
                }
            }.padding(.horizontal,8)
        }
    }
    private var gallery:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:0){
                if searchVisible{
                    TextField("Find templates",text:$searchText).font(GrapseePaperTypography.font(14))
                        .padding(.horizontal,12).frame(minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:14))
                        .accessibilityIdentifier("paper-template-search")
                }
                HStack(spacing:3){
                    ForEach(0..<3){index in
                        Button{section=index;category="All"}label:{
                            PaperCopy(value:["Explore","Saved","My templates"][index],size:13.5,bold:section==index,color:section==index ? p.action:p.text)
                                .frame(maxWidth:.infinity,minHeight:44)
                                .background(section==index ? p.selectedSegment:Color.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-template-section-"+String(index)).accessibilityAddTraits(section==index ? .isSelected:[])
                    }
                }.padding(3).background(p.fill,in:RoundedRectangle(cornerRadius:13)).padding(.top,10)
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:6){
                        ForEach(["All","Planning","Work","Journal","Study"],id:\.self){value in
                            Button{category=value}label:{
                                PaperCopy(value:value,size:12.5,bold:true,color:value==category ? p.action:p.text)
                                    .padding(.horizontal,12).frame(height:32).background(value==category ? p.tint:p.fill,in:Capsule())
                                    .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                            }.accessibilityIdentifier("paper-template-category-"+value.lowercased()).accessibilityAddTraits(value==category ? .isSelected:[])
                        }
                    }
                }.padding(.top,13)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:18),count:dynamicType.isAccessibilitySize ? 1:2),spacing:14){
                    ForEach(templates){template in templateCard(template)}
                }.padding(.top,15)
                if templates.isEmpty{
                    PaperCopy(value:section==1 ? "No saved templates":section==2 ? "No custom templates":"No matching templates",size:15,color:p.secondary).padding(.vertical,25)
                }
                if section==2{
                    Button{openCreate(fromDraft:false)}label:{
                        HStack{GrapseePaperIcon(name:"Plus",size:19,color:p.action);PaperCopy(value:"Create template",size:14,bold:true,color:p.action);Spacer()}
                            .frame(minHeight:44).contentShape(Rectangle())
                    }.disabled(snapshot==nil || busy || store==nil).accessibilityIdentifier("paper-template-create")
                }
                if section==2 && sourceDraft?.hasWrittenContent==true{
                    Button{openCreate(fromDraft:true)}label:{
                        HStack{GrapseePaperIcon(name:"CopyPlus",size:19,color:p.action);PaperCopy(value:"Save current writing as a template",size:14,bold:true,color:p.action);Spacer()}
                            .frame(minHeight:44).contentShape(Rectangle())
                    }.disabled(snapshot==nil || busy || store==nil).accessibilityIdentifier("paper-template-create-from-draft")
                }
            }.padding(.horizontal,22).padding(.bottom,20).frame(maxWidth:560)
        }.scrollIndicators(.hidden).accessibilityIdentifier("editor-template-catalog-scroll")
    }
    private func matchesCategory(_ template:NoteTemplate)->Bool{
        if category=="All"{return true}
        let descriptor=(template.id+" "+template.title).lowercased()
        if category=="Journal"{return descriptor.contains("journal") || descriptor.contains("diary") || descriptor.contains("reading")}
        if category=="Study"{return descriptor.contains("study") || descriptor.contains("learn") || descriptor.contains("reading") || descriptor.contains("research")}
        if category=="Planning"{return ["planner","plan","weekly","habit","packing","event","travel","budget"].contains{descriptor.contains($0)}}
        return ["meeting","team","project","research","interview","brainstorm","decision","work"].contains{descriptor.contains($0)}
    }
    private func miniArt(_ template:NoteTemplate)->String?{
        switch template.id{
        case "paper-weekly-planner":return scheme == .dark ? "paper_crop0d":"paper_crop0l"
        case "paper-meeting-notes":return scheme == .dark ? "paper_crop1d":"paper_crop1l"
        case "paper-habit-tracker":return "paper_p3"
        default:return nil
        }
    }
    @ViewBuilder private func templateMini(_ template:NoteTemplate)->some View{
        if let frozen=preparedCards[template.id]?.preparedPaper,let d=PaperDocumentTemplates.resolve(frozen){
            GeometryReader{geo in
                let pageWidth:CGFloat=352,scale=geo.size.width/pageWidth
                VStack(alignment:.leading,spacing:9){
                    if let cover=PaperDocumentTemplates.defaultCover(d.id){
                        PaperSelectedDocumentCover(custom:nil,paperIndex:cover,artworkIndex:nil,dark:p.dark)
                    }
                    VStack(alignment:.leading,spacing:8){
                        PaperDocumentTitle(text:d.initialTitle,model:frozen,p:p,size:23)
                        PaperDocumentProjection(model:frozen,text:d.initialBody,palette:p,onMetadata:nil,field:{f,r,t,style in
                            PaperDocumentReadField(f:f,range:r,text:t,style:style,runs:d.initialRuns,p:p,pen:p.text,accent:paperDocumentAccent(frozen,p))
                        })
                    }.padding(.horizontal,14)
                }.frame(width:pageWidth,alignment:.topLeading).fixedSize(horizontal:false,vertical:true)
                    .scaleEffect(scale,anchor:.topLeading).frame(width:geo.size.width,height:geo.size.height,alignment:.topLeading).clipped()
                    .allowsHitTesting(false).accessibilityHidden(true)
            }.frame(height:146).background(p.surface,in:RoundedRectangle(cornerRadius:11)).clipShape(RoundedRectangle(cornerRadius:11))
                .overlay(RoundedRectangle(cornerRadius:11).strokeBorder(p.divider,lineWidth:0.7).allowsHitTesting(false))
        }else{classicTemplateMini(template)}
    }
    private func classicTemplateMini(_ template:NoteTemplate)->some View{
        VStack(alignment:.leading,spacing:5){
            if let art=miniArt(template){
                GeometryReader{geo in Image(art).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()}
                    .frame(height:42).clipShape(RoundedRectangle(cornerRadius:7)).accessibilityHidden(true)
            }
            PaperCopy(value:template.noteTitle,size:12.5,bold:true,color:p.text).lineLimit(1)
            ForEach(Array(template.body.components(separatedBy:"\n").filter{!$0.isEmpty}.prefix(miniArt(template)==nil ? 5:3).enumerated()),id:\.offset){row in
                HStack(spacing:4){
                    if template.checklist,let task=RichTextCore.parseTaskLine(row.element){
                        GrapseePaperIcon(name:task.checked ? "Check":"Square",size:8,color:p.action)
                        PaperCopy(value:task.text,size:9,color:p.text).lineLimit(1)
                    }else{
                        PaperCopy(value:row.element,size:9,color:p.text).lineLimit(1)
                    }
                    Spacer(minLength:0)
                }
                Rectangle().fill(p.divider).frame(height:0.6)
            }
            Spacer(minLength:0)
        }.padding(9).frame(maxWidth:.infinity,minHeight:146,maxHeight:146,alignment:.topLeading)
            .background(p.surface,in:RoundedRectangle(cornerRadius:11)).overlay(RoundedRectangle(cornerRadius:11).strokeBorder(p.divider,lineWidth:0.7))
            .overlay(alignment:.topTrailing){
                if template.id=="paper-daily-journal"{Image("paper_k8").resizable().scaledToFit().frame(width:48,height:47).padding(5).allowsHitTesting(false)}
            }
            .accessibilityHidden(true)
    }
    private func openDocumentPreview(_ template:NoteTemplate){
        guard let frozen=preparedCards[template.id] ?? PaperDocumentTemplates.prepare(template) else{error="This template could not be opened.";return}
        selected=frozen
    }
    private func templateCard(_ template:NoteTemplate)->some View{
        VStack(alignment:.leading,spacing:0){
            Button{openDocumentPreview(template)}label:{templateMini(template).contentShape(Rectangle())}
                .accessibilityLabel("Preview "+template.title).accessibilityIdentifier("editor-template-"+template.id)
            HStack(spacing:2){
                Button{openDocumentPreview(template)}label:{
                    PaperCopy(value:template.title,size:14,bold:true,color:p.text).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }.accessibilityLabel(template.title)
                Button{favorite(template)}label:{
                    ZStack{
                        if snapshot?.favoriteIDs.contains(template.id)==true{GrapseePaperIcon(name:"Bookmark",size:18,color:p.action);Circle().fill(p.action).frame(width:5,height:5).offset(x:7,y:-7)}
                        else{GrapseePaperIcon(name:"Bookmark",size:16,color:p.secondary)}
                    }.frame(width:44,height:44).contentShape(Rectangle())
                }.disabled(snapshot==nil || busy || store==nil).accessibilityLabel(snapshot?.favoriteIDs.contains(template.id)==true ? "Unsave template":"Save template")
                    .accessibilityIdentifier("paper-template-favorite-"+template.id)
                    .accessibilityAddTraits(snapshot?.favoriteIDs.contains(template.id)==true ? .isSelected:[])
            }
        }
    }
    private func preview(_ template:NoteTemplate)->some View{
        VStack(spacing:0){
            ScrollView{
                VStack(alignment:.leading,spacing:12){
                    PaperCopy(value:template.title,size:24,bold:true,color:p.text)
                    PaperCopy(value:template.description,size:14,color:p.secondary)
                    Rectangle().fill(p.divider).frame(height:0.7)
                    if let frozen=template.preparedPaper,let definition=PaperDocumentTemplates.resolve(frozen) {
                        if let cover=PaperDocumentTemplates.defaultCover(template.id) {
                            PaperSelectedDocumentCover(custom:nil,paperIndex:cover,artworkIndex:nil,dark:p.dark).padding(.horizontal,-22)
                        }
                        PaperDocumentTitle(text:definition.initialTitle,model:frozen,p:p,size:21)
                        PaperDocumentProjection(model:frozen,text:definition.initialBody,palette:p,onMetadata:nil,field:{f,range,text,style in
                            PaperDocumentReadField(f:f,range:range,text:text,style:style,runs:definition.initialRuns,p:p,pen:p.text,accent:paperDocumentAccent(frozen,p))
                        })
                    }else{
                    PaperCopy(value:template.noteTitle,size:21,bold:true,color:p.text)
                    ForEach(Array(template.body.components(separatedBy:"\n").enumerated()),id:\.offset){row in
                        if template.checklist,let task=RichTextCore.parseTaskLine(row.element){
                            HStack{GrapseePaperIcon(name:task.checked ? "Check":"Square",size:17,color:p.action);PaperCopy(value:task.text,size:15,color:p.text)}
                        }else{PaperCopy(value:row.element.isEmpty ? " ":row.element,size:15,color:p.text)}
                    }
                    }
                    if snapshot?.customTemplates.contains(where:{$0.id==template.id})==true{
                        Button("Delete custom template",role:.destructive){deleteCandidate=template;showDeleteConfirmation=true}
                            .frame(minHeight:44).accessibilityIdentifier("paper-template-delete")
                    }
                }.padding(22).frame(maxWidth:560,alignment:.leading)
                    .accessibilityIdentifier("editor-template-full-content")
            }
            Button{
                if requiresConfirmation{confirmReplace=true}else{applyChoice(template,replace:false)}
            }label:{
                PaperCopy(value:"Use template",size:15,bold:true,color:p.onPrimary)
                    .frame(maxWidth:.infinity,minHeight:49).background(p.primaryFill,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
            }.padding(.horizontal,22).padding(.vertical,8).accessibilityIdentifier("editor-template-apply")
        }
    }
    private func applyChoice(_ template:NoteTemplate,replace:Bool){
        // Only the actual accepted template application returns to the
        // gallery; Cancel or an unavailable owner retains the full preview.
        guard selected==template else{return}
        if onChoose(template,replace){selected=nil;error=nil}
        else{error=replace ? "The template could not be applied. The current note was kept.":"The template could not be applied."}
    }
    private func openCreate(fromDraft:Bool){
        useSourceDraft=fromDraft && sourceDraft != nil
        customName=""
        customDescription=""
        customTitle=useSourceDraft ? sourceDraft?.title ?? "":""
        customBody=useSourceDraft ? sourceDraft?.body ?? "":""
        customChecklist=useSourceDraft && sourceDraft?.kind == .checklist
        showCreate=true
    }
    private var customForm:some View{
        NavigationStack{
            Form{
                Section("Template"){
                    TextField("Name",text:$customName).accessibilityIdentifier("paper-template-name")
                    TextField("Description",text:$customDescription)
                }
                Section("Writing"){
                    TextField("Note title",text:$customTitle).disabled(useSourceDraft)
                    if useSourceDraft{
                        PaperCopy(value:sourceDraft.map{$0.kind == .checklist ? RichTextCore.checklistVisibleBody($0.body):$0.body} ?? "",size:14,color:p.text)
                        Text("The current writing and formatting are copied. Attachments and cover are not copied.")
                    }else{
                        Toggle("Checklist",isOn:$customChecklist)
                        TextEditor(text:$customBody).frame(minHeight:160).accessibilityIdentifier("paper-template-body")
                    }
                }
            }.scrollContentBackground(.hidden).background(p.background).navigationTitle("New template")
                .toolbar{
                    ToolbarItem(placement:.cancellationAction){Button("Cancel"){showCreate=false}.disabled(busy)}
                    ToolbarItem(placement:.confirmationAction){Button("Save"){saveCustom()}.disabled(busy || customName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || customTitle.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).accessibilityIdentifier("paper-template-save")}
                }
        }.interactiveDismissDisabled(busy)
    }
    private func load()async{
        let items=builtins,instant=Date(),zone=TimeZone.current
        let prepared=await Task.detached(priority:.utility){Dictionary(uniqueKeysWithValues:items.compactMap{record->(String,NoteTemplate)? in
            guard let frozen=PaperDocumentTemplates.prepare(record,at:instant,zone:zone),frozen.preparedPaper != nil else{return nil}
            return (record.id,frozen)
        })}.value
        guard !Task.isCancelled else{return};preparedCards=prepared
        guard let store else{return}
        do{let value=try await Task.detached(priority:.utility){try store.snapshot()}.value
            guard !Task.isCancelled else{return};snapshot=value
        }catch{self.error="Saved templates could not be read. Existing templates are unchanged."}
    }
    private func mutate(_ work:@escaping @Sendable(PaperTemplateStore,PaperTemplateSnapshot)throws->PaperTemplateSnapshot,onSaved:@escaping()->Void={}){
        guard !busy,let store,let snapshot else{return}
        busy=true;error=nil
        Task{@MainActor in
            defer{busy=false}
            do{let result=try await Task.detached(priority:.userInitiated){try work(store,snapshot)}.value
                self.snapshot=result;onSaved()
            }catch{self.error="The template change was not saved. Existing templates were kept.";await load()}
        }
    }
    private func favorite(_ template:NoteTemplate){
        guard let snapshot else{return}
        let desired = !snapshot.favoriteIDs.contains(template.id)
        mutate({store,current in try store.setFavorite(expected:current,id:template.id,favorite:desired)})
    }
    private func saveCustom(){
        let name=customName,description=customDescription,title=customTitle,checklist=customChecklist
        let body:String,runs:[RichRun]
        if useSourceDraft,let sourceDraft{body=sourceDraft.body;runs=sourceDraft.richRuns}
        else{
            let imported=RichTextCore.importLegacy(customBody,kind:checklist ? .checklist:.note)
            body=imported.body;runs=imported.runs
        }
        mutate({store,current in try store.saveCustom(expected:current,id:nil,title:name,description:description,noteTitle:title,body:body,checklist:checklist,runs:runs)},onSaved:{showCreate=false;section=2;category="All"})
    }
    private func remove(_ template:NoteTemplate){
        deleteCandidate=nil
        mutate({store,current in try store.deleteCustom(expected:current,id:template.id)},onSaved:{selected=nil})
    }
}

// Ordinary-note artwork is an independent transparent region, not rich-text
// markup, an attachment, a cover, or a Drawing Studio object.
enum PaperNoteStickerImages {
    private static let cache:NSCache<NSString,UIImage> = {
        let value=NSCache<NSString,UIImage>()
        value.countLimit=32;value.totalCostLimit=16*1024*1024
        return value
    }()
    static func image(_ art:NoteStickerArt)->UIImage?{
        guard art.isValid else{return nil}
        let key=art.sha256 as NSString
        if let stored=cache.object(forKey:key){return stored}
        guard let source=CGImageSourceCreateWithData(art.data as CFData,nil),
              let raw=CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
              raw.width==art.pixelWidth,raw.height==art.pixelHeight else{return nil}
        let decoded=UIImage(cgImage:raw)
        cache.setObject(decoded,forKey:key,cost:raw.width*raw.height*4)
        return decoded
    }
    static func heightUnits(_ stickers:[NoteStickerPlacement])->Double{
        guard let bottom=stickers.map(\.bottom).max() else{return 0}
        return min(NoteStickerLimits.maximumHeight,max(0,bottom+0.025))
    }
}
private struct PaperNoteStickerVisual:View{
    let placement:NoteStickerPlacement
    let bodyWidth:CGFloat
    var selected=false
    var color:Color = .accentColor
    var body:some View{
        let w=bodyWidth*CGFloat(placement.width),h=bodyWidth*CGFloat(placement.height)
        Group{
            if let image=PaperNoteStickerImages.image(placement.art){
                Image(uiImage:image).resizable().scaledToFit()
            }else{
                Text("Sticker unavailable").font(.caption2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }.frame(width:w,height:h)
            .overlay{if selected{RoundedRectangle(cornerRadius:2).strokeBorder(color,lineWidth:1.3)}}
            .rotationEffect(.degrees(placement.rotationDegrees))
    }
}
struct PaperNoteStickerReaderBoard:View{
    let stickers:[NoteStickerPlacement]
    var body:some View{
        if !stickers.isEmpty{
            GeometryReader{geo in
                ZStack(alignment:.topLeading){
                    ForEach(stickers){item in
                        PaperNoteStickerVisual(placement:item,bodyWidth:geo.size.width)
                            .position(x:CGFloat(item.centerX)*geo.size.width,y:CGFloat(item.centerY)*geo.size.width)
                            .accessibilityLabel(item.art.title)
                            .accessibilityIdentifier("detail-sticker-"+item.id)
                    }
                }.frame(width:geo.size.width,height:geo.size.height).clipped()
            }.aspectRatio(CGFloat(1/PaperNoteStickerImages.heightUnits(stickers)),contentMode:.fit)
                .frame(maxWidth:.infinity,alignment:.leading)
                .accessibilityElement(children:.contain).accessibilityIdentifier("detail-sticker-board")
        }
    }
}
private struct PaperNoteStickerEditorBoard:View{
    @Binding var draft:EditorDraft
    @Binding var selection:String?
    let enabled:Bool
    let palette:GrapseePaperPalette
    let onActivate:()->Void
    let onAdd:()->Void
    @State private var feedback:String?
    private struct GestureOwner{
        let token:UUID
        let draftID:UUID
        let placement:NoteStickerPlacement
    }
    @State private var gestureOwner:GestureOwner?
    @State private var preview:NoteStickerPlacement?
    @State private var gestureTranslation=CGSize.zero
    @State private var gestureScale:CGFloat=1
    @State private var gestureRotation:Double=0
    @GestureState private var dragActive=false
    private var displayed:[NoteStickerPlacement]{
        draft.stickers.map{item in item.id==preview?.id ? (preview ?? item):item}
    }
    private var selected:NoteStickerPlacement?{
        draft.stickers.first{$0.id==selection}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:8){
            HStack{
                PaperCopy(value:"Stickers",size:14,bold:true,color:palette.text)
                Spacer()
                Button(action:onAdd){
                    Label("Add sticker",systemImage:"plus")
                        .font(GrapseePaperTypography.font(13,bold:true))
                        .foregroundStyle(palette.action).padding(.horizontal,4)
                        .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.disabled(!enabled || preview != nil).accessibilityIdentifier("editor-sticker-add")
            }
            board
            selectorStrip
            if let selected{controls(selected,owner:draft.id)}
            if let feedback{
                PaperCopy(value:feedback,size:12.8,color:palette.destructive)
                    .accessibilityIdentifier("editor-sticker-feedback")
            }
        }.padding(.vertical,6).buttonStyle(.plain)
            .onChange(of:draft.id){_ in selection=nil;resetGesture()}
            .onChange(of:draft.stickers){_ in
                if let selection,!draft.stickers.contains(where:{$0.id==selection}){self.selection=nil}
                if let gestureOwner,!draft.stickers.contains(gestureOwner.placement){resetGesture()}
            }
            .onChange(of:selection){_ in resetGesture()}
            .onChange(of:dragActive){active in
                if !active {
                    let token=gestureOwner?.token
                    DispatchQueue.main.async{
                        if !dragActive,gestureOwner?.token==token{resetGesture()}
                    }
                }
            }
            .onDisappear{resetGesture()}
            .accessibilityElement(children:.contain).accessibilityIdentifier("editor-sticker-region")
    }
    private var board:some View{
        GeometryReader{geo in
            ZStack(alignment:.topLeading){
                ForEach(displayed){item in
                    artwork(item,width:geo.size.width,owner:draft.id)
                        .position(x:CGFloat(item.centerX)*geo.size.width,y:CGFloat(item.centerY)*geo.size.width)
                }
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
        }.aspectRatio(CGFloat(1/PaperNoteStickerImages.heightUnits(displayed)),contentMode:.fit)
            .frame(maxWidth:.infinity,alignment:.leading)
            .accessibilityElement(children:.contain).accessibilityIdentifier("editor-sticker-canvas")
    }
    @ViewBuilder private func artwork(_ item:NoteStickerPlacement,width:CGFloat,owner:UUID)->some View{
        let actual=draft.stickers.first{$0.id==item.id} ?? item
        let selected=selection==item.id
        let label=PaperNoteStickerVisual(placement:item,bodyWidth:width,selected:selected,color:palette.action).accessibilityHidden(true)
        let button=Button{
            guard enabled,draft.id==owner,draft.stickers.contains(actual) else{return}
            onActivate();selection=actual.id;feedback=nil
        }label:{label}
            .disabled(!enabled)
            .accessibilityIdentifier("editor-sticker-placement-"+item.id)
            .accessibilityLabel(item.art.title)
            .accessibilityValue(positionValue(item))
            .accessibilityAddTraits(selected ? .isSelected:[])
            // Small precise artwork stays tappable visually. Its separate
            // native 44pt selector always supplies a reliable AX target.
            .accessibilityHidden(CGFloat(item.width)*width<44 || CGFloat(item.height)*width<44)
        if selected && enabled{
            button.highPriorityGesture(transformGesture(actual,width:width,owner:owner))
        }else{button}
    }
    private var selectorStrip:some View{
        let owner=draft.id
        return ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:7){
                ForEach(draft.stickers){item in
                    Button{
                        guard enabled,draft.id==owner,draft.stickers.contains(item) else{return}
                        onActivate();selection=item.id;feedback=nil
                    }label:{
                        PaperCopy(value:item.art.title,size:12.5,bold:selection==item.id,color:selection==item.id ? palette.action:palette.text)
                            .lineLimit(1).padding(.horizontal,10).frame(minWidth:44,minHeight:44)
                            .background(selection==item.id ? palette.tint:palette.fill,in:RoundedRectangle(cornerRadius:10))
                            .contentShape(Rectangle())
                    }.disabled(!enabled || preview != nil)
                        .accessibilityIdentifier("editor-sticker-select-"+item.id)
                        .accessibilityLabel("Select "+item.art.title)
                        .accessibilityAddTraits(selection==item.id ? .isSelected:[])
                }
            }
        }
    }
    private func controls(_ item:NoteStickerPlacement,owner:UUID)->some View{
        let value=preview ?? item
        return VStack(alignment:.leading,spacing:6){
            HStack{
                PaperCopy(value:item.art.title,size:15,bold:true,color:palette.text)
                Spacer()
                Button("Done"){
                    guard draft.id==owner,selection==item.id else{return}
                    selection=nil;resetGesture();feedback=nil
                }
                    .font(GrapseePaperTypography.font(13,bold:true)).foregroundStyle(palette.action)
                    .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    .accessibilityIdentifier("editor-sticker-done")
            }
            PaperCopy(value:positionValue(value),size:12.5,color:palette.secondary)
                .accessibilityIdentifier("editor-sticker-geometry")
            LazyVGrid(columns:[GridItem(.adaptive(minimum:76),spacing:6)],spacing:6){
                editButton("Left",icon:"ArrowLeft",id:"editor-sticker-left"){move(item,owner:owner,x:-0.035)}
                editButton("Right",icon:"ArrowRight",id:"editor-sticker-right"){move(item,owner:owner,x:0.035)}
                editButton("Up",icon:"ArrowUp",id:"editor-sticker-up"){move(item,owner:owner,y:-0.035)}
                editButton("Down",icon:"ArrowDown",id:"editor-sticker-down"){move(item,owner:owner,y:0.035)}
                editButton("Smaller",icon:"Minus",id:"editor-sticker-smaller"){move(item,owner:owner,scale:0.88)}
                editButton("Larger",icon:"Plus",id:"editor-sticker-larger"){move(item,owner:owner,scale:1.12)}
                editButton("Rotate left",icon:"RotateCcw",id:"editor-sticker-rotate-left"){move(item,owner:owner,rotation:-15)}
                editButton("Rotate right",icon:"RotateCw",id:"editor-sticker-rotate-right"){move(item,owner:owner,rotation:15)}
                editButton("Remove",icon:"Trash2",id:"editor-sticker-remove",destructive:true){remove(item,owner:owner)}
            }
        }
    }
    private func editButton(_ title:String,icon:String,id:String,destructive:Bool=false,action:@escaping()->Void)->some View{
        let color=destructive ? palette.destructive:palette.text
        return Button(action:action){
            VStack(spacing:3){
                GrapseePaperIcon(name:icon,size:18,color:color)
                PaperCopy(value:title,size:11.2,color:color).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:44).padding(.horizontal,2).contentShape(Rectangle())
                .background(palette.fill,in:RoundedRectangle(cornerRadius:9))
        }.disabled(!enabled || preview != nil).accessibilityLabel(title).accessibilityIdentifier(id)
    }
    private func positionValue(_ item:NoteStickerPlacement)->String{
        let x=Int((item.centerX*100).rounded()),y=Int((item.centerY*100).rounded())
        let width=Int((item.width*100).rounded()),angle=Int(item.rotationDegrees.rounded())
        return "X \(x)%, Y \(y)%, width \(width)%, rotation \(angle)°"
    }
    private func move(_ expected:NoteStickerPlacement,owner:UUID,x:Double=0,y:Double=0,scale:Double=1,rotation:Double=0){
        guard enabled,draft.id==owner,selection==expected.id,
              let next=expected.moved(centerX:expected.centerX+x,centerY:expected.centerY+y,
                                      width:expected.width*scale,rotationDegrees:expected.rotationDegrees+rotation) else{return}
        commit(expected,next:next,owner:owner)
    }
    private func commit(_ expected:NoteStickerPlacement,next:NoteStickerPlacement,owner:UUID){
        guard enabled,draft.id==owner,selection==expected.id else{return}
        guard next != expected else{return}
        var updated=draft
        guard updated.replaceSticker(expected:expected,next:next) else{
            feedback="This sticker changed. Select it again.";return
        }
        // One true binding/history write for one completed gesture or action.
        draft=updated;feedback=nil
    }
    private func remove(_ expected:NoteStickerPlacement,owner:UUID){
        guard enabled,draft.id==owner,selection==expected.id else{return}
        var updated=draft
        guard updated.removeSticker(expected:expected) else{feedback="This sticker changed. Select it again.";return}
        selection=nil;resetGesture();draft=updated;feedback=nil
    }
    private func transformGesture(_ expected:NoteStickerPlacement,width:CGFloat,owner:UUID)->some Gesture{
        let translation=DragGesture(minimumDistance:6,coordinateSpace:.global)
        let shape=SimultaneousGesture(MagnificationGesture(minimumScaleDelta:0.02),
                                      RotationGesture(minimumAngleDelta:.degrees(2)))
        return SimultaneousGesture(translation,shape)
            .updating($dragActive){_,state,_ in state=true}
            .onChanged{value in
                updateGesture(expected,width:width,owner:owner,translation:value.first?.translation,
                              scale:value.second?.first,rotation:value.second?.second?.degrees)
            }.onEnded{value in
                // Ending a cancelled or superseded gesture must not acquire
                // a new owner or clear a different current gesture.
                guard let started=gestureOwner,started.draftID==owner,started.placement==expected else{return}
                updateGesture(expected,width:width,owner:owner,translation:value.first?.translation,
                              scale:value.second?.first,rotation:value.second?.second?.degrees)
                guard let active=gestureOwner,active.token==started.token,let next=preview else{return}
                resetGesture();commit(active.placement,next:next,owner:active.draftID)
            }
    }
    private func updateGesture(_ expected:NoteStickerPlacement,width:CGFloat,owner:UUID,
                               translation:CGSize?,scale:CGFloat?,rotation:Double?){
        guard enabled,draft.id==owner,selection==expected.id,width>0 else{resetGesture();return}
        if gestureOwner==nil{
            guard draft.stickers.contains(expected) else{return}
            onActivate();gestureOwner=GestureOwner(token:UUID(),draftID:owner,placement:expected)
            gestureTranslation = .zero;gestureScale=1;gestureRotation=0
        }
        guard let active=gestureOwner,active.draftID==draft.id,active.placement.id==selection,
              draft.stickers.contains(active.placement) else{resetGesture();return}
        if let translation{gestureTranslation=translation}
        if let scale,scale.isFinite,scale>0{gestureScale=scale}
        if let rotation,rotation.isFinite{gestureRotation=rotation}
        let base=active.placement
        // All simultaneously recognized transform components share the same
        // exact initial placement and one local candidate. Only final
        // completion mutates the actual editor history.
        preview=base.moved(centerX:base.centerX+Double(gestureTranslation.width/width),
            centerY:base.centerY+Double(gestureTranslation.height/width),
            width:base.width*Double(gestureScale),rotationDegrees:base.rotationDegrees+gestureRotation)
    }
    private func resetGesture(){
        gestureOwner=nil;preview=nil;gestureTranslation = .zero;gestureScale=1;gestureRotation=0
    }
}

/// Exact displayed source identity, not just a reusable catalogue ID.
private struct PaperAssetThumbnailKey:Equatable {
    let store:ObjectIdentifier,entry:PaperAssetEntry,role:String
}
private struct PaperAssetDecodedThumbnail:@unchecked Sendable{let image:UIImage}
private func paperAssetThumbnail(_ store:PaperAssetCatalogStore,entry:PaperAssetEntry,role:String)throws->PaperAssetDecodedThumbnail?{
    let bytes=try store.loadPreview(entry,role:role)
    try Task.checkCancellation()
    guard let input=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
          let properties=CGImageSourceCopyPropertiesAtIndex(input,0,nil) as? [CFString:Any],
          (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue==entry.width,
          (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue==entry.height,
          let raw=CGImageSourceCreateThumbnailAtIndex(input,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:384,kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
          raw.width>0,raw.height>0,max(raw.width,raw.height)<=384 else{return nil}
    try Task.checkCancellation()
    return PaperAssetDecodedThumbnail(image:UIImage(cgImage:raw))
}
private struct PaperStickerPickerThumbnail:View{
    let entry:PaperAssetEntry
    let store:PaperAssetCatalogStore
    let enabled:Bool
    let selected:Bool
    let choose:()->Void
    @Environment(\.colorScheme) private var scheme
    @State private var image:UIImage?
    @State private var imageKey:PaperAssetThumbnailKey?
    @State private var failureKey:PaperAssetThumbnailKey?
    @State private var owner=UUID()
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var thumbnailKey:PaperAssetThumbnailKey{.init(store:ObjectIdentifier(store),entry:entry,role:"sticker")}
    private var displayed:UIImage?{imageKey==thumbnailKey ? image:nil}
    private var failed:Bool{failureKey==thumbnailKey}
    var body:some View{
        let rendered=thumbnailKey
        return Button(action:choose){
            VStack(spacing:7){
                ZStack{
                    RoundedRectangle(cornerRadius:12).fill(p.fill)
                    if let image=displayed{Image(uiImage:image).resizable().scaledToFit().padding(8).accessibilityHidden(true)}
                    else if failed{
                        PaperCopy(value:"Artwork unavailable",size:12.5,color:p.secondary).multilineTextAlignment(.center).padding(6)
                    }else{ProgressView().accessibilityLabel("Loading actual artwork")}
                }.frame(height:108)
                    .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(selected ? p.action:Color.clear,lineWidth:2))
                PaperCopy(value:entry.title,size:13,bold:true,color:p.text)
                    .multilineTextAlignment(.center).lineLimit(3).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled || displayed==nil)
            .accessibilityLabel(entry.title)
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityIdentifier("paper-sticker-art-"+entry.id)
            .task(id:rendered){await load(rendered)}
            .onDisappear{owner=UUID();image=nil;imageKey=nil;failureKey=nil}
    }
    @MainActor private func load(_ key:PaperAssetThumbnailKey)async{
        guard key==thumbnailKey,!Task.isCancelled else{return}
        let token=UUID(),source=store,expected=entry,expectedRole=key.role
        owner=token;image=nil;imageKey=nil;failureKey=nil
        do{
            let result=try await PaperAssetPreviewLanes.shared.run{
                try paperAssetThumbnail(source,entry:expected,role:expectedRole)
            }
            guard owner==token,key==thumbnailKey,!Task.isCancelled else{return}
            image=result?.image;imageKey=result==nil ? nil:key;failureKey=result==nil ? key:nil
        }catch{
            guard owner==token,key==thumbnailKey,!Task.isCancelled else{return}
            failureKey=key
        }
    }
}

// One real presented catalogue owns each asynchronously requested read.
private struct PaperAssetReadKey:Hashable,Sendable {
    let presentation:UUID
    let request:UUID
    func mayStart(current:Self,active:Bool,loading:Bool,blocked:Bool,cancelled:Bool)->Bool{
        self==current && active && loading && !blocked && !cancelled
    }
    func mayPublish(current:Self,token:UUID,owner:UUID,active:Bool,cancelled:Bool)->Bool{
        self==current && token==owner && active && !cancelled
    }
}
private struct PaperAssetManagerOwner:Equatable,Sendable {
    let id:UUID
    let presentation:UUID
    func isCurrent(id:UUID?,presentation:UUID,active:Bool)->Bool{
        self.id==id && self.presentation==presentation && active
    }
}
private struct PaperAssetManagerRequest {
    let owner:PaperAssetManagerOwner
    let store:PaperAssetCatalogStore
    init(presentation:UUID,store:PaperAssetCatalogStore){
        owner=PaperAssetManagerOwner(id:UUID(),presentation:presentation);self.store=store
    }
}

private struct PaperNoteStickerPicker:View{
    let close:()->Void
    /// Nil means actual accepted insertion; an error retains the complete
    /// picker and current note, including a previously typed slash trigger.
    let choose:(NoteStickerArt)->String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var store:PaperAssetCatalogStore?
    @State private var snapshot:PaperAssetCatalogSnapshot?
    @State private var filterGeneration=UUID()
    @State private var browse:PaperAssetBrowseProjection?
    @State private var query=""
    @State private var category:String?
    @State private var selectedEntry:PaperAssetEntry?
    @State private var showPacks=false
    @State private var managerRequest:PaperAssetManagerRequest?
    @State private var presentationID=UUID()
    @State private var refreshID=UUID()
    @State private var focused=false
    @State private var loading=true
    @State private var busyID:String?
    @State private var error:String?
    @State private var owner=UUID()
    @State private var active=false
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var readKey:PaperAssetReadKey{.init(presentation:presentationID,request:refreshID)}
    private var browseKey:PaperAssetBrowseKey{.init(presentation:presentationID,read:refreshID,generation:filterGeneration,role:"sticker",query:query,category:category)}
    private var currentBrowse:PaperAssetBrowseProjection?{browse?.key==browseKey ? browse:nil}
    private var categories:[String]{browse?.key.sameRead(as:browseKey)==true ? browse?.categories ?? []:[]}
    private var entries:[PaperAssetEntry]{currentBrowse?.rows ?? []}
    var body:some View{
        let rendered=readKey,renderedOwner=owner,renderedBrowse=browseKey
        return VStack(spacing:0){
            HStack{
                Button{
                    guard active,rendered.presentation==presentationID,managerRequest==nil else{return}
                    endPresentation();close()
                }label:{
                    GrapseePaperIcon(name:"X",size:22,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Cancel sticker selection").accessibilityIdentifier("paper-sticker-picker-close")
                Spacer()
                PaperCopy(value:"Stickers",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                Spacer()
                Button{requestRefresh(rendered,renderedOwner)}label:{
                    GrapseePaperIcon(name:"RotateCw",size:21,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.disabled(loading || busyID != nil).accessibilityLabel("Refresh installed stickers")
                    .accessibilityIdentifier("paper-sticker-picker-refresh")
            }.padding(.horizontal,8).frame(minHeight:44)
            VStack(alignment:.leading,spacing:10){
                HStack(spacing:9){
                    GrapseePaperIcon(name:"Search",size:18,color:p.secondary)
                    NotesSingleLineField(text:Binding(get:{query},set:{value in
                        guard active,readKey==rendered,managerRequest==nil,!(busyID != nil) else{return}
                        if !query.utf16.elementsEqual(value.utf16){query=value;selectedEntry=nil;filterGeneration=UUID()}
                    }),focused:$focused,placeholder:"Find stickers",
                        font:GrapseePaperTypography.uiFont(14),ink:UIColor(p.text),placeholderInk:UIColor(p.secondary),caretInk:UIColor(p.action),
                        identifier:"paper-sticker-picker-search",label:"Find stickers",returnKey:.search,animatesCaret:false,acceptsInput:busyID==nil,
                        onSubmit:{focused=false}).frame(minHeight:44)
                }.padding(.horizontal,12).background(p.fill,in:RoundedRectangle(cornerRadius:12))
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:6){
                        categoryButton("All",value:nil)
                        ForEach(categories,id:\.self){value in
                            categoryButton(value.replacingOccurrences(of:"-",with:" ").capitalized,value:value)
                        }
                    }
                }
                Button{
                    openPacks(rendered,renderedOwner)
                }label:{
                    HStack{
                        GrapseePaperIcon(name:"FolderPlus",size:18,color:p.action)
                        PaperCopy(value:"Add / manage packs",size:13.5,bold:true,color:p.action)
                        Spacer()
                        GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.disabled(store==nil || loading || busyID != nil || managerRequest != nil).accessibilityIdentifier("paper-sticker-manage-packs")
                if let currentBrowse{
                    PaperCopy(value:"\(currentBrowse.rows.count) of \(currentBrowse.total) installed stickers",size:12.8,color:p.secondary)
                        .accessibilityIdentifier("paper-sticker-picker-count")
                }
                if loading{ProgressView("Checking installed artwork…")}
                else if snapshot != nil && currentBrowse==nil && managerRequest==nil{ProgressView("Finding artwork…")}
                if busyID != nil{ProgressView("Preparing selected artwork…").accessibilityIdentifier("paper-sticker-picker-loading-choice")}
                if let error{
                    PaperCopy(value:error,size:13,color:p.destructive).fixedSize(horizontal:false,vertical:true)
                        .accessibilityIdentifier("paper-sticker-picker-error")
                }
            }.padding(.horizontal,22).padding(.vertical,10)
            ScrollView{
                if let store,!loading,managerRequest==nil,currentBrowse != nil{
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:typeSize.isAccessibilitySize ? 1:2),spacing:16){
                        ForEach(entries){entry in
                            PaperStickerPickerThumbnail(entry:entry,store:store,enabled:busyID==nil,selected:selectedEntry==entry){
                                guard active,readKey==rendered,owner==renderedOwner,renderedBrowse==browseKey,busyID==nil,managerRequest==nil,self.store===store,entries.contains(entry) else{return}
                                selectedEntry=entry;focused=false;error=nil
                            }
                        }
                    }.padding(.horizontal,22).padding(.bottom,22)
                    if entries.isEmpty{
                        PaperCopy(value:"No matching installed stickers.",size:14,color:p.secondary)
                            .padding(22).accessibilityIdentifier("paper-sticker-picker-empty")
                    }
                }
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            insertAction.padding(.horizontal,22).padding(.vertical,8)
        }.background(p.background.ignoresSafeArea()).foregroundStyle(p.text).buttonStyle(.plain)
            .accessibilityElement(children:.contain).accessibilityIdentifier("paper-sticker-picker")
            .onAppear{beginPresentation()}
            .task(id:rendered){await refresh(rendered)}
            .task(id:renderedBrowse){await filter(renderedBrowse)}
            .sheet(isPresented:$showPacks){
                if let request=managerRequest{
                    PaperAssetPackManager(store:request.store,close:{closePacks(request)})
                        .id(request.owner.id)
                }
            }
            .onChange(of:showPacks){visible in
                if !visible,let request=managerRequest{finishPacks(request)}
            }
            .onDisappear{endPresentation()}
    }
    private var insertAction:some View{
        let entry=selectedEntry,source=store,key=readKey,renderedOwner=owner,renderedBrowse=browseKey
        return Button{
            guard active,readKey==key,owner==renderedOwner,renderedBrowse==browseKey,managerRequest==nil,let entry,let source,selectedEntry==entry,self.store===source,entries.contains(entry) else{return}
            insert(entry,source:source)
        }label:{
            PaperCopy(value:"Insert sticker",size:15,bold:true,color:p.onPrimary)
                .frame(maxWidth:.infinity,minHeight:49)
                .background(p.primaryFill.opacity(entry==nil ? 0.4:1),in:RoundedRectangle(cornerRadius:14))
                .contentShape(Rectangle())
        }.disabled(entry==nil || source==nil || currentBrowse==nil || loading || busyID != nil || managerRequest != nil)
            .accessibilityLabel("Insert sticker").accessibilityValue(entry?.title ?? "No sticker selected")
            .accessibilityIdentifier("paper-sticker-picker-insert")
    }
    private func categoryButton(_ title:String,value:String?)->some View{
        let key=readKey,renderedOwner=owner
        return Button{
            guard active,key==readKey,renderedOwner==owner,!loading,busyID==nil,managerRequest==nil else{return}
            if category != value{category=value;selectedEntry=nil;filterGeneration=UUID()};focused=false
        }label:{
            PaperCopy(value:title,size:13,bold:category==value,color:category==value ? p.action:p.text)
                .padding(.horizontal,12).frame(minWidth:44,minHeight:44)
                .background(category==value ? p.tint:p.fill,in:Capsule()).contentShape(Rectangle())
        }.disabled(loading || busyID != nil || managerRequest != nil).accessibilityIdentifier("paper-sticker-category-"+(value ?? "all"))
            .accessibilityAddTraits(category==value ? .isSelected:[])
    }
    @MainActor private func beginPresentation(){
        guard !active else{return}
        active=true;presentationID=UUID();busyID=nil
        managerRequest=nil;showPacks=false;scheduleRead()
    }
    @MainActor private func endPresentation(){
        active=false;presentationID=UUID();refreshID=UUID();owner=UUID();filterGeneration=UUID();browse=nil
        selectedEntry=nil;busyID=nil;managerRequest=nil;showPacks=false;loading=true;snapshot=nil;store=nil
    }
    @MainActor private func scheduleRead(){
        refreshID=UUID();owner=UUID();filterGeneration=UUID();browse=nil;loading=true;error=nil;selectedEntry=nil;snapshot=nil;store=nil
    }
    @MainActor private func requestRefresh(_ key:PaperAssetReadKey,_ renderedOwner:UUID){
        guard active,key==readKey,renderedOwner==owner,!loading,busyID==nil,managerRequest==nil else{return}
        scheduleRead()
    }
    @MainActor private func openPacks(_ key:PaperAssetReadKey,_ renderedOwner:UUID){
        guard active,key==readKey,renderedOwner==owner,!loading,busyID==nil,managerRequest==nil,let store else{return}
        selectedEntry=nil;focused=false;filterGeneration=UUID()
        managerRequest=PaperAssetManagerRequest(presentation:presentationID,store:store);showPacks=true
    }
    private func currentPacks(_ request:PaperAssetManagerRequest)->Bool{
        request.owner.isCurrent(id:managerRequest?.owner.id,presentation:presentationID,active:active)
    }
    private func closePacks(_ request:PaperAssetManagerRequest){
        guard currentPacks(request) else{return}
        showPacks=false
    }
    private func finishPacks(_ request:PaperAssetManagerRequest){
        // Only the current real sheet's transition to not-presented can
        // request a new read. A delayed earlier onDismiss task is not used.
        guard !showPacks,currentPacks(request) else{return}
        managerRequest=nil;scheduleRead()
    }
    @MainActor private func filter(_ key:PaperAssetBrowseKey)async{
        guard active,key==browseKey,!loading,managerRequest==nil,!(busyID != nil),let source=store,let snapshot else{return}
        let token=owner
        let worker=Task.detached(priority:.userInitiated){try PaperAssetBrowseProjection.make(snapshot,key:key)}
        do{
            let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
            guard result.key.mayPublish(current:browseKey,owner:token,currentOwner:owner,active:active,
                blocked:(loading || managerRequest != nil || busyID != nil),cancelled:Task.isCancelled),store===source else{return}
            browse=result
            if let category,!result.categories.contains(category){self.category=nil;selectedEntry=nil;filterGeneration=UUID()}
        }catch{ /* Cancellation never publishes stale search results. */ }
    }
    @MainActor private func refresh(_ key:PaperAssetReadKey)async{
        guard key.mayStart(current:readKey,active:active,loading:loading,
                           blocked:(busyID != nil || managerRequest != nil),cancelled:Task.isCancelled) else{return}
        let token=UUID();owner=token
        let worker=Task.detached(priority:.userInitiated){()->(PaperAssetCatalogStore,PaperAssetCatalogSnapshot) in
            let store=try PaperAssetCatalogStore.open()
            return (store,try store.snapshot())
        }
        do{
            let (source,current)=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
            guard key.mayPublish(current:readKey,token:token,owner:owner,active:active,cancelled:Task.isCancelled) else{return}
            store=source;snapshot=current;loading=false;filterGeneration=UUID()
        }catch{
            guard key.mayPublish(current:readKey,token:token,owner:owner,active:active,cancelled:Task.isCancelled) else{return}
            snapshot=nil;store=nil;loading=false;self.error="Installed stickers could not be read safely. Your note is unchanged."
        }
    }
    @MainActor private func insert(_ entry:PaperAssetEntry,source:PaperAssetCatalogStore){
        guard active,!loading,busyID==nil,store===source,selectedEntry==entry,entries.contains(entry) else{return}
        focused=false;let token=UUID(),pickedBrowse=browseKey;owner=token;busyID=entry.id;error=nil
        Task{@MainActor in
            defer{if owner==token{busyID=nil}}
            do{
                let art=try await Task.detached(priority:.userInitiated){try source.loadSticker(entry)}.value
                guard active,owner==token,pickedBrowse==browseKey,busyID==entry.id,store===source,selectedEntry==entry,entries.contains(entry) else{return}
                guard art.catalogId==entry.id,art.sha256==entry.sha256 else{
                    error="Selected artwork changed. Refresh the installed catalog.";return
                }
                if let failure=choose(art){error=failure}
            }catch{
                guard active,owner==token else{return}
                self.error="The selected sticker is unavailable or changed. Your note is unchanged."
            }
        }
    }
}

/// Real in-app pack manager. Optional packs are user-provided local
/// .gpaperpack files, never network downloads or automatically installed.
struct PaperAssetPackManager:View{
    let store:PaperAssetCatalogStore
    let close:()->Void
    @Environment(\.colorScheme) private var scheme
    @State private var snapshot:PaperAssetCatalogSnapshot?
    private struct ImportRequest:Identifiable{
        let id=UUID()
        let pageOwner:UUID
    }
    @State private var importRequest:ImportRequest?
    @State private var loading=true
    @State private var busy=false
    @State private var active=false
    @State private var owner=UUID()
    @State private var presentationID=UUID()
    @State private var refreshID=UUID()
    @State private var message:String?
    private struct Removal:Identifiable{
        let id:UUID
        let expected:PaperAssetPackStatus
    }
    @State private var removal:Removal?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var readKey:PaperAssetReadKey{.init(presentation:presentationID,request:refreshID)}
    var body:some View{
        let rendered=readKey,renderedOwner=owner
        return VStack(spacing:0){
            HStack{
                Button{
                    guard active,rendered.presentation==presentationID,!busy,importRequest==nil else{return}
                    endPresentation();close()
                }label:{
                    GrapseePaperIcon(name:"X",size:21,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.disabled(busy).accessibilityLabel("Close artwork packs").accessibilityIdentifier("paper-packs-close")
                Spacer()
                PaperCopy(value:"Artwork packs",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                Spacer()
                Button{requestRefresh(rendered,renderedOwner)}label:{
                    GrapseePaperIcon(name:"RotateCw",size:20,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.disabled(busy || loading).accessibilityLabel("Refresh packs").accessibilityIdentifier("paper-packs-refresh")
            }.padding(.horizontal,8)
            ScrollView{
                VStack(alignment:.leading,spacing:14){
                    PaperCopy(value:"Install an artwork pack from a local file. Existing saved stickers, covers and folders keep their embedded artwork.",size:14,color:p.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                    Button{
                        guard active,readKey==rendered,owner==renderedOwner,!busy,!loading,importRequest==nil else{return}
                        importRequest=ImportRequest(pageOwner:owner)
                    }label:{
                        Label("Import .gpaperpack",systemImage:"square.and.arrow.down")
                            .font(GrapseePaperTypography.font(15,bold:true)).foregroundStyle(p.onPrimary)
                            .frame(maxWidth:.infinity,minHeight:49)
                            .background(p.primaryFill,in:RoundedRectangle(cornerRadius:14)).contentShape(Rectangle())
                    }.disabled(busy || loading || importRequest != nil).accessibilityIdentifier("paper-packs-import")
                    if loading || busy{ProgressView(busy ? "Updating local packs…":"Checking installed packs…")}
                    if let message{PaperCopy(value:message,size:13,color:p.secondary).accessibilityIdentifier("paper-packs-feedback")}
                    if let snapshot{
                        ForEach(snapshot.packs,id:\.id){pack in packRow(pack)}
                    }
                }.padding(22).frame(maxWidth:540).frame(maxWidth:.infinity,alignment:.top)
            }.scrollIndicators(.hidden)
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .accessibilityElement(children:.contain).accessibilityIdentifier("paper-asset-pack-manager")
            .onAppear{beginPresentation()}
            .task(id:rendered){await refresh(rendered)}
            .onDisappear{endPresentation()}
            .interactiveDismissDisabled(busy)
            .sheet(item:$importRequest){request in
                PaperPackFilePicker{url in
                    guard active,owner==request.pageOwner,importRequest?.id==request.id else{return}
                    importRequest=nil
                    if let url{install(url)}
                }
            }
            .overlay{
                if let request=removal{
                    let warning="Remove "+request.expected.title+" from the local catalogue? Artwork already embedded in notes remains unchanged."
                    NotesDecisionCard(title:"Remove installed pack?",message:warning,
                        confirm:"Remove pack",cancel:"Cancel",destructive:true,headerGlyph:"trash",confirmGlyph:"trash",
                        action:{
                            guard removal?.id==request.id else{return}
                            removal=nil;remove(request.expected)
                        },dismiss:{if removal?.id==request.id{removal=nil}})
                        .accessibilityElement(children:.contain).accessibilityIdentifier("paper-packs-remove-confirmation")
                }
            }
    }
    private func packRow(_ pack:PaperAssetPackStatus)->some View{
        let rendered=readKey,renderedOwner=owner
        return VStack(alignment:.leading,spacing:6){
            HStack(alignment:.top){
                VStack(alignment:.leading,spacing:5){
                    PaperCopy(value:pack.title,size:15,bold:true,color:p.text).fixedSize(horizontal:false,vertical:true)
                    PaperCopy(value:pack.installed ? (pack.bundled ? "Included · Installed":"Installed"):"Not installed",size:12.5,color:p.secondary)
                        .accessibilityIdentifier("paper-pack-status-"+pack.id)
                    PaperCopy(value:"\(pack.entryCount) items · "+ByteCountFormatter.string(fromByteCount:pack.byteCount,countStyle:.file),size:12,color:p.secondary)
                    if let problem=pack.problem{PaperCopy(value:problem,size:12,color:p.destructive).fixedSize(horizontal:false,vertical:true)}
                }.frame(maxWidth:.infinity,alignment:.leading)
                if pack.installed && !pack.bundled{
                    Button{
                        guard active,readKey==rendered,owner==renderedOwner,!busy,!loading,importRequest==nil,snapshot?.packs.contains(pack)==true else{return}
                        removal=Removal(id:UUID(),expected:pack)
                    }label:{
                        GrapseePaperIcon(name:"Trash2",size:20,color:p.destructive)
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.disabled(busy || loading).accessibilityLabel("Remove "+pack.title)
                        .accessibilityIdentifier("paper-pack-remove-"+pack.id)
                }else if !pack.installed{
                    PaperCopy(value:"Import its local file above",size:12,color:p.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
            Rectangle().fill(p.divider).frame(height:0.7)
        }.frame(maxWidth:.infinity,alignment:.leading)
            .accessibilityElement(children:.contain).accessibilityIdentifier("paper-pack-"+pack.id)
    }
    @MainActor private func beginPresentation(){
        guard !active else{return}
        active=true;presentationID=UUID();busy=false;removal=nil;importRequest=nil;scheduleRead()
    }
    @MainActor private func endPresentation(){
        active=false;presentationID=UUID();refreshID=UUID();owner=UUID();removal=nil;importRequest=nil;loading=true;snapshot=nil
    }
    @MainActor private func scheduleRead(){
        refreshID=UUID();owner=UUID();loading=true;snapshot=nil;message=nil
    }
    @MainActor private func requestRefresh(_ key:PaperAssetReadKey,_ renderedOwner:UUID){
        guard active,key==readKey,renderedOwner==owner,!loading,!busy,importRequest==nil,removal==nil else{return}
        scheduleRead()
    }
    @MainActor private func refresh(_ key:PaperAssetReadKey)async{
        guard key.mayStart(current:readKey,active:active,loading:loading,
                           blocked:(busy || importRequest != nil || removal != nil),cancelled:Task.isCancelled) else{return}
        let token=UUID();owner=token
        let source=store
        let worker=Task.detached(priority:.utility){try source.snapshot()}
        do{
            let current=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
            guard key.mayPublish(current:readKey,token:token,owner:owner,active:active,cancelled:Task.isCancelled) else{return}
            snapshot=current;loading=false
        }catch{
            guard key.mayPublish(current:readKey,token:token,owner:owner,active:active,cancelled:Task.isCancelled) else{return}
            loading=false;snapshot=nil;message="The local pack catalogue could not be read safely."
        }
    }
    @MainActor private func install(_ url:URL){
        guard active,!busy,!loading else{return}
        // A Files provider may label a genuine .gpaperpack as image/png
        // or arbitrary binary data. The explicit picker permits data files,
        // but only the exact user-chosen pack extension can reach scoped IO.
        guard url.isFileURL,url.pathExtension.lowercased()=="gpaperpack" else{
            message="Choose a .gpaperpack file. No artwork was imported.";return
        }
        let token=UUID(),source=store;owner=token;busy=true;message=nil
        Task{@MainActor in
            defer{if owner==token{busy=false}}
            do{
                let result=try await Task.detached(priority:.userInitiated){try source.install(from:url)}.value
                let current=try await Task.detached(priority:.utility){try source.snapshot()}.value
                guard active,owner==token else{return}
                snapshot=current
                if result.installed,result.problem==nil,current.packs.contains(result){
                    message="Installed "+result.title+" (\(result.entryCount) items)."
                }else{message="Pack status changed. Review the current local catalogue."}
            }catch{
                guard active,owner==token else{return}
                message="This pack could not be installed or checked. Refresh for the actual local status."
                snapshot=nil
            }
        }
    }
    @MainActor private func remove(_ expected:PaperAssetPackStatus){
        guard active,!busy,!loading,importRequest==nil,expected.installed,!expected.bundled,snapshot?.packs.contains(expected)==true else{return}
        let token=UUID(),source=store;owner=token;busy=true;message=nil
        Task{@MainActor in
            defer{if owner==token{busy=false}}
            do{
                let removed=try await Task.detached(priority:.userInitiated){try source.remove(expected:expected)}.value
                let current=try await Task.detached(priority:.utility){try source.snapshot()}.value
                guard active,owner==token else{return}
                snapshot=current
                if current.confirmsRemoval(of:expected,removed:removed){message="Removed "+expected.title+" from the local catalogue. Saved artwork remains."}
                else{message="Pack status changed or removal could not be confirmed. Review the current local catalogue."}
            }catch{
                guard active,owner==token else{return}
                snapshot=nil;message="The pack could not be removed or checked safely. Refresh for the current local status."
            }
        }
    }
}

/// The native Files picker owns one immutable request and delivers one
/// selection or cancellation. The manager separately verifies the active
/// request before opening the security-scoped file in the actual store.
private struct PaperPackFilePicker:UIViewControllerRepresentable{
    let completion:(URL?)->Void
    func makeCoordinator()->Coordinator{Coordinator(completion:completion)}
    func makeUIViewController(context:Context)->UIDocumentPickerViewController{
        // Only this explicit Add Pack route accepts generic file data.
        // The manager verifies the filename before the existing strict
        // regular-file/header/manifest/digest validation can access it.
        let picker=UIDocumentPickerViewController(forOpeningContentTypes:[.data],asCopy:false)
        picker.allowsMultipleSelection=false;picker.delegate=context.coordinator
        return picker
    }
    func updateUIViewController(_ controller:UIDocumentPickerViewController,context:Context){}
    final class Coordinator:NSObject,UIDocumentPickerDelegate{
        private let completion:(URL?)->Void
        private var completed=false
        init(completion:@escaping(URL?)->Void){self.completion=completion}
        private func finish(_ url:URL?){guard !completed else{return};completed=true;completion(url)}
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]){finish(urls.first)}
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){finish(nil)}
    }
}

private struct PaperCatalogueCoverTile:View{
    let entry:PaperAssetEntry
    let role:String
    let store:PaperAssetCatalogStore
    let selected:Bool
    let enabled:Bool
    let choose:()->Void
    @Environment(\.colorScheme) private var scheme
    @State private var image:UIImage?
    @State private var imageKey:PaperAssetThumbnailKey?
    @State private var failureKey:PaperAssetThumbnailKey?
    @State private var owner=UUID()
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var thumbnailKey:PaperAssetThumbnailKey{.init(store:ObjectIdentifier(store),entry:entry,role:role)}
    private var displayed:UIImage?{imageKey==thumbnailKey ? image:nil}
    private var failed:Bool{failureKey==thumbnailKey}
    var body:some View{
        let rendered=thumbnailKey
        return Button(action:choose){
            VStack(spacing:7){
                ZStack{
                    RoundedRectangle(cornerRadius:12).fill(p.fill)
                    if let image=displayed{Image(uiImage:image).resizable().scaledToFit().padding(7)}
                    else if failed{PaperCopy(value:"Artwork unavailable",size:12,color:p.secondary).multilineTextAlignment(.center)}
                    else{ProgressView()}
                }.frame(height:120)
                    .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(selected ? p.action:Color.clear,lineWidth:2))
                    .accessibilityHidden(true)
                PaperCopy(value:entry.title,size:13,bold:true,color:p.text).lineLimit(3).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled || displayed==nil)
            .accessibilityIdentifier("paper-catalogue-cover-"+entry.id).accessibilityLabel(entry.title)
            .accessibilityAddTraits(selected ? .isSelected:[])
            .task(id:rendered){await load(rendered)}
            .onDisappear{owner=UUID();image=nil;imageKey=nil;failureKey=nil}
    }
    @MainActor private func load(_ key:PaperAssetThumbnailKey)async{
        guard key==thumbnailKey,!Task.isCancelled else{return}
        let token=UUID(),source=store,expected=entry,expectedRole=key.role
        owner=token;image=nil;imageKey=nil;failureKey=nil
        do{
            let result=try await PaperAssetPreviewLanes.shared.run{
                try paperAssetThumbnail(source,entry:expected,role:expectedRole)
            }
            guard owner==token,key==thumbnailKey,!Task.isCancelled else{return}
            image=result?.image;imageKey=result==nil ? nil:key;failureKey=result==nil ? key:nil
        }catch{
            guard owner==token,key==thumbnailKey,!Task.isCancelled else{return}
            failureKey=key
        }
    }
}

/// Installed artwork picker for the actual existing note/folder cover draft.
/// Selection is local until Apply artwork, and the caller still owns its
/// original explicit Save/Apply action.
struct PaperCatalogueCoverPicker:View{
    let role:String
    let close:()->Void
    let choose:@MainActor (NoteCoverImage,PaperAssetEntry) async->String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var store:PaperAssetCatalogStore?
    @State private var snapshot:PaperAssetCatalogSnapshot?
    @State private var filterGeneration=UUID()
    @State private var browse:PaperAssetBrowseProjection?
    @State private var query=""
    @State private var category:String?
    @State private var selected:PaperAssetEntry?
    @State private var showPacks=false
    @State private var managerRequest:PaperAssetManagerRequest?
    @State private var presentationID=UUID()
    @State private var refreshID=UUID()
    @State private var focused=false
    @State private var loading=true
    @State private var busy=false
    @State private var active=false
    @State private var owner=UUID()
    @State private var error:String?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var readKey:PaperAssetReadKey{.init(presentation:presentationID,request:refreshID)}
    private var browseKey:PaperAssetBrowseKey{.init(presentation:presentationID,read:refreshID,generation:filterGeneration,role:role,query:query,category:category)}
    private var currentBrowse:PaperAssetBrowseProjection?{browse?.key==browseKey ? browse:nil}
    private var categories:[String]{browse?.key.sameRead(as:browseKey)==true ? browse?.categories ?? []:[]}
    private var rows:[PaperAssetEntry]{currentBrowse?.rows ?? []}
    var body:some View{
        let rendered=readKey,renderedOwner=owner,renderedBrowse=browseKey
        return VStack(spacing:0){
            HStack{
                Button{
                    guard active,rendered.presentation==presentationID,managerRequest==nil else{return}
                    endPresentation();close()
                }label:{
                    GrapseePaperIcon(name:"X",size:21,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Cancel artwork").accessibilityIdentifier("paper-catalogue-cover-cancel")
                Spacer()
                PaperCopy(value:role=="folder" ? "Folder artwork":"Notebook covers",size:17.2,bold:true,color:p.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button{requestRefresh(rendered,renderedOwner)}label:{
                    GrapseePaperIcon(name:"RotateCw",size:20,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.disabled(loading || busy).accessibilityLabel("Refresh installed artwork")
            }.padding(.horizontal,8)
            VStack(alignment:.leading,spacing:9){
                HStack(spacing:9){
                    GrapseePaperIcon(name:"Search",size:18,color:p.secondary)
                    NotesSingleLineField(text:Binding(get:{query},set:{value in
                        guard active,readKey==rendered,managerRequest==nil,!(busy) else{return}
                        if !query.utf16.elementsEqual(value.utf16){query=value;selected=nil;filterGeneration=UUID()}
                    }),focused:$focused,placeholder:"Find artwork",
                        font:GrapseePaperTypography.uiFont(14),ink:UIColor(p.text),placeholderInk:UIColor(p.secondary),caretInk:UIColor(p.action),
                        identifier:"paper-catalogue-cover-search",label:"Find artwork",returnKey:.search,animatesCaret:false,acceptsInput:!busy,
                        onSubmit:{focused=false}).frame(minHeight:44)
                }.padding(.horizontal,12).background(p.fill,in:RoundedRectangle(cornerRadius:12))
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:6){
                        categoryButton("All",value:nil)
                        ForEach(categories,id:\.self){value in categoryButton(value.replacingOccurrences(of:"-",with:" ").capitalized,value:value)}
                    }
                }
                Button{openPacks(rendered,renderedOwner)}label:{
                    HStack{
                        GrapseePaperIcon(name:"FolderPlus",size:18,color:p.action)
                        PaperCopy(value:"Add / manage packs",size:13.5,bold:true,color:p.action)
                        Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.disabled(store==nil || loading || busy || managerRequest != nil).accessibilityIdentifier("paper-catalogue-cover-manage-packs")
                if let currentBrowse{
                    PaperCopy(value:"\(currentBrowse.rows.count) of \(currentBrowse.total) installed artworks",size:12.8,color:p.secondary)
                        .accessibilityIdentifier("paper-catalogue-cover-count")
                }
                if loading || busy{ProgressView(busy ? "Preparing selected artwork…":"Checking installed artwork…")}
                else if snapshot != nil && currentBrowse==nil && managerRequest==nil{ProgressView("Finding artwork…")}
                if let error{PaperCopy(value:error,size:13,color:p.destructive).accessibilityIdentifier("paper-catalogue-cover-error")}
            }.padding(.horizontal,22).padding(.vertical,8)
            ScrollView{
                if let store,!loading,managerRequest==nil,currentBrowse != nil{
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:typeSize.isAccessibilitySize ? 1:2),spacing:14){
                        ForEach(rows){entry in
                            PaperCatalogueCoverTile(entry:entry,role:role,store:store,selected:selected==entry,enabled:!busy){
                                guard active,readKey==rendered,owner==renderedOwner,renderedBrowse==browseKey,!busy,managerRequest==nil,self.store===store,rows.contains(entry) else{return}
                                selected=entry;focused=false;error=nil
                            }
                        }
                    }.padding(.horizontal,22).padding(.bottom,18)
                    if rows.isEmpty{PaperCopy(value:"No matching installed artwork.",size:14,color:p.secondary).padding(20)}
                }
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            applyButton.padding(.horizontal,22).padding(.vertical,8)
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .accessibilityElement(children:.contain).accessibilityIdentifier("paper-catalogue-cover-picker")
            .onAppear{beginPresentation()}
            .task(id:rendered){await refresh(rendered)}
            .task(id:renderedBrowse){await filter(renderedBrowse)}
            .sheet(isPresented:$showPacks){
                if let request=managerRequest{
                    PaperAssetPackManager(store:request.store,close:{closePacks(request)})
                        .id(request.owner.id)
                }
            }
            .onChange(of:showPacks){visible in
                if !visible,let request=managerRequest{finishPacks(request)}
            }
            .onDisappear{endPresentation()}
    }
    private var applyButton:some View{
        let entry=selected,source=store,key=readKey,renderedOwner=owner,renderedBrowse=browseKey
        return Button{
            guard active,readKey==key,owner==renderedOwner,renderedBrowse==browseKey,managerRequest==nil,let entry,let source,selected==entry,self.store===source,rows.contains(entry) else{return}
            apply(entry,source:source)
        }label:{
            PaperCopy(value:"Apply artwork",size:15,bold:true,color:p.onPrimary)
                .frame(maxWidth:.infinity,minHeight:49).background(p.primaryFill.opacity(entry==nil ? 0.4:1),in:RoundedRectangle(cornerRadius:14))
                .contentShape(Rectangle())
        }.disabled(entry==nil || source==nil || currentBrowse==nil || loading || busy || managerRequest != nil)
            .accessibilityLabel("Apply artwork").accessibilityValue(entry?.title ?? "No artwork selected")
            .accessibilityIdentifier("paper-catalogue-cover-apply")
    }
    private func categoryButton(_ title:String,value:String?)->some View{
        let key=readKey,renderedOwner=owner
        return Button{
            guard active,key==readKey,renderedOwner==owner,!loading,!busy,managerRequest==nil else{return}
            if category != value{category=value;selected=nil;filterGeneration=UUID()};focused=false
        }label:{
            PaperCopy(value:title,size:13,bold:category==value,color:category==value ? p.action:p.text)
                .padding(.horizontal,12).frame(minWidth:44,minHeight:44).background(category==value ? p.tint:p.fill,in:Capsule())
                .contentShape(Rectangle())
        }.disabled(loading || busy || managerRequest != nil).accessibilityIdentifier("paper-catalogue-cover-category-"+(value ?? "all"))
            .accessibilityAddTraits(category==value ? .isSelected:[])
    }
    @MainActor private func beginPresentation(){
        guard !active else{return}
        active=true;presentationID=UUID();busy=false
        managerRequest=nil;showPacks=false;scheduleRead()
    }
    @MainActor private func endPresentation(){
        active=false;presentationID=UUID();refreshID=UUID();owner=UUID();filterGeneration=UUID();browse=nil
        selected=nil;busy=false;managerRequest=nil;showPacks=false;loading=true;snapshot=nil;store=nil
    }
    @MainActor private func scheduleRead(){
        refreshID=UUID();owner=UUID();filterGeneration=UUID();browse=nil;loading=true;error=nil;selected=nil;snapshot=nil;store=nil
    }
    @MainActor private func requestRefresh(_ key:PaperAssetReadKey,_ renderedOwner:UUID){
        guard active,key==readKey,renderedOwner==owner,!loading,!busy,managerRequest==nil else{return}
        scheduleRead()
    }
    @MainActor private func openPacks(_ key:PaperAssetReadKey,_ renderedOwner:UUID){
        guard active,key==readKey,renderedOwner==owner,!loading,!busy,managerRequest==nil,let store else{return}
        selected=nil;focused=false;filterGeneration=UUID()
        managerRequest=PaperAssetManagerRequest(presentation:presentationID,store:store);showPacks=true
    }
    private func currentPacks(_ request:PaperAssetManagerRequest)->Bool{
        request.owner.isCurrent(id:managerRequest?.owner.id,presentation:presentationID,active:active)
    }
    private func closePacks(_ request:PaperAssetManagerRequest){
        guard currentPacks(request) else{return}
        showPacks=false
    }
    private func finishPacks(_ request:PaperAssetManagerRequest){
        // Only the current real sheet's transition to not-presented can
        // request a new read. A delayed earlier onDismiss task is not used.
        guard !showPacks,currentPacks(request) else{return}
        managerRequest=nil;scheduleRead()
    }
    @MainActor private func filter(_ key:PaperAssetBrowseKey)async{
        guard active,key==browseKey,!loading,managerRequest==nil,!(busy),let source=store,let snapshot else{return}
        let token=owner
        let worker=Task.detached(priority:.userInitiated){try PaperAssetBrowseProjection.make(snapshot,key:key)}
        do{
            let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
            guard result.key.mayPublish(current:browseKey,owner:token,currentOwner:owner,active:active,
                blocked:(loading || managerRequest != nil || busy),cancelled:Task.isCancelled),store===source else{return}
            browse=result
            if let category,!result.categories.contains(category){self.category=nil;selected=nil;filterGeneration=UUID()}
        }catch{ /* Cancellation never publishes stale search results. */ }
    }
    @MainActor private func refresh(_ key:PaperAssetReadKey)async{
        guard key.mayStart(current:readKey,active:active,loading:loading,
                           blocked:(busy || managerRequest != nil),cancelled:Task.isCancelled) else{return}
        let token=UUID();owner=token
        let worker=Task.detached(priority:.userInitiated){()->(PaperAssetCatalogStore,PaperAssetCatalogSnapshot) in
            let source=try PaperAssetCatalogStore.open()
            return (source,try source.snapshot())
        }
        do{
            let (source,current)=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
            guard key.mayPublish(current:readKey,token:token,owner:owner,active:active,cancelled:Task.isCancelled) else{return}
            store=source;snapshot=current;loading=false;filterGeneration=UUID()
        }catch{
            guard key.mayPublish(current:readKey,token:token,owner:owner,active:active,cancelled:Task.isCancelled) else{return}
            store=nil;snapshot=nil;loading=false;self.error="Installed artwork could not be read safely."
        }
    }
    @MainActor private func apply(_ entry:PaperAssetEntry,source:PaperAssetCatalogStore){
        guard active,!loading,!busy,selected==entry,store===source,
              entry.roles.contains(role),rows.contains(entry) else{return}
        let token=UUID(),pickedBrowse=browseKey;owner=token;busy=true;focused=false;error=nil
        Task{@MainActor in
            defer{if owner==token{busy=false}}
            do{
                let cover=try await Task.detached(priority:.userInitiated){try source.loadCover(entry)}.value
                guard active,owner==token,pickedBrowse==browseKey,selected==entry,store===source,rows.contains(entry) else{return}
                if let failure=await choose(cover,entry),active,owner==token,selected==entry{error=failure}
            }catch{
                guard active,owner==token else{return}
                self.error="Selected artwork is unavailable or changed. The current choice is unchanged."
            }
        }
    }
}
