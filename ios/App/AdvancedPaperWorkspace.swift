import Foundation
import SwiftUI
import UIKit

private enum PaperWorkspaceTab:String,CaseIterable,Identifiable{
    case canvas,paper,background,advanced
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
    var icon:String{
        switch self{case .canvas:return "rectangle.dashed";case .paper:return "doc";case .background:return "square.half.filled";case .advanced:return "gearshape"}
    }
}
// The serial actor performs the full existing engine validation away from
// SwiftUI. Cancelled queued requests skip work; only the exact current
// document + numeric draft may publish a real validated preview.
private struct PaperDimensionRequest:Equatable,Sendable{
    let document:DrawingDocument
    let width,height,dpi:Int
    var dirty:Bool{width != document.width || height != document.height || dpi != (document.resolutionDpi ?? 300)}
}
private struct PaperDimensionResult:Sendable{
    let request:PaperDimensionRequest
    let candidate:DrawingEngine?
    let failure:String?
}
private actor PaperDimensionValidator{
    static let shared=PaperDimensionValidator()
    func validate(_ request:PaperDimensionRequest)->PaperDimensionResult?{
        guard !Task.isCancelled else{return nil}
        guard AdvancedPaperPresets.valid(width:request.width,height:request.height),(36...1200).contains(request.dpi) else{
            return .init(request:request,candidate:nil,failure:"Use 64–4096 pixels per side and 36–1200 DPI.")
        }
        var candidate=DrawingEngine(document:request.document)
        guard !Task.isCancelled else{return nil}
        guard candidate.document==request.document else{
            return .init(request:request,candidate:nil,failure:"The current document cannot be validated for resizing.")
        }
        guard candidate.setAdvancedPaperDimensions(width:request.width,height:request.height,dpi:request.dpi) else{
            return .init(request:request,candidate:nil,failure:candidate.lastError ?? "These dimensions cannot preserve the current artwork.")
        }
        guard !Task.isCancelled else{return nil}
        candidate.clearSelection()
        return .init(request:request,candidate:candidate,failure:nil)
    }
}

// Both dimension cells retain their reference typography/px suffix, but
// the WHOLE existing cell is now one real native editable UITextField.
// The suffix is part of the same control, not an inactive sibling hit area.
@MainActor
private struct PaperNativeDimensionField:UIViewRepresentable {
    @Binding var text:String
    let title,id:String
    let palette:GrapseePaperPalette
    let accepts:(String)->Bool
    let focusChanged:@MainActor (UUID,Bool)->Void
    @MainActor final class Coordinator:NSObject,UITextFieldDelegate{
        var owner:PaperNativeDimensionField
        let focusToken=UUID()
        var active=true
        let suffix=UILabel()
        let accessory=UIView()
        init(_ owner:PaperNativeDimensionField){self.owner=owner}
        func textField(_ field:UITextField,shouldChangeCharactersIn range:NSRange,replacementString string:String)->Bool{
            guard active else{return false}
            let old=field.text ?? ""
            guard let r=Range(range,in:old) else{return false}
            return owner.accepts(old.replacingCharacters(in:r,with:string))
        }
        @objc func edited(_ field:UITextField){
            guard active else{return}
            let value=field.text ?? ""
            // Preserve the same immediate exact numeric draft validation,
            // including an empty/invalid-range draft. Never commit a Resize.
            guard owner.accepts(value) else{field.text=owner.text;return}
            if value != owner.text{owner.text=value}
        }
        func textFieldDidBeginEditing(_ field:UITextField){if active{owner.focusChanged(focusToken,true)}}
        func textFieldDidEndEditing(_ field:UITextField){if active{owner.focusChanged(focusToken,false)}}
    }
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIView(context:Context)->UITextField{
        let field=UITextField()
        let c=context.coordinator
        field.borderStyle = .none;field.backgroundColor = .clear
        field.keyboardType = .numberPad;field.textAlignment = .right
        field.delegate=c;field.addTarget(c,action:#selector(Coordinator.edited(_:)),for:.editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        field.setContentHuggingPriority(.defaultLow,for:.horizontal)
        field.accessibilityIdentifier=id;field.accessibilityLabel=title
        field.isAccessibilityElement=true
        let leading=UIView(frame:CGRect(x:0,y:0,width:7,height:1))
        leading.isUserInteractionEnabled=false
        field.leftView=leading;field.leftViewMode = .always
        c.suffix.text="px";c.suffix.textAlignment = .left
        c.suffix.isAccessibilityElement=false;c.suffix.isUserInteractionEnabled=false
        c.accessory.isUserInteractionEnabled=false;c.accessory.accessibilityElementsHidden=true
        c.accessory.addSubview(c.suffix)
        field.rightView=c.accessory;field.rightViewMode = .always
        return field
    }
    func updateUIView(_ field:UITextField,context:Context){
        let c=context.coordinator;c.owner=self
        let font=UIFontMetrics(forTextStyle:.body).scaledFont(for:GrapseePaperTypography.uiFont(13,bold:true),compatibleWith:field.traitCollection)
        let suffixFont=UIFontMetrics(forTextStyle:.body).scaledFont(for:GrapseePaperTypography.uiFont(11.8,bold:true),compatibleWith:field.traitCollection)
        field.font=font;field.textColor=UIColor(palette.text);field.tintColor=UIColor(palette.action)
        let placeholder=NSAttributedString(string:title,attributes:[.font:font,.foregroundColor:UIColor(palette.secondary)])
        if field.attributedPlaceholder?.isEqual(to:placeholder) != true{field.attributedPlaceholder=placeholder}
        if field.text != text,field.markedTextRange==nil{field.text=text}
        c.suffix.font=suffixFont;c.suffix.textColor=UIColor(palette.text);c.suffix.sizeToFit()
        let width=ceil(c.suffix.bounds.width),height=ceil(c.suffix.bounds.height)
        let size=CGSize(width:width+10,height:max(44,height))
        if c.accessory.frame.size != size{c.accessory.frame.size=size;field.setNeedsLayout()}
        c.suffix.frame=CGRect(x:3,y:(size.height-height)/2,width:width,height:height)
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:UITextField,context:Context)->CGSize?{
        guard let width=proposal.width,width.isFinite,width>0 else{return nil}
        let lineHeight=max(uiView.font?.lineHeight ?? 0,context.coordinator.suffix.font?.lineHeight ?? 0)
        return CGSize(width:width,height:max(44,ceil(lineHeight+10)))
    }
    static func dismantleUIView(_ field:UITextField,coordinator:Coordinator){
        // An obsolete field may neither write a new draft nor clear the
        // focus of a newer field incarnation. Release only its exact owner.
        coordinator.active=false
        field.removeTarget(coordinator,action:#selector(Coordinator.edited(_:)),for:.editingChanged)
        field.delegate=nil
        if field.isFirstResponder{field.resignFirstResponder()}
        let token=coordinator.focusToken,onFocus=coordinator.owner.focusChanged
        Task{@MainActor in onFocus(token,false)}
    }
}

@MainActor
struct AdvancedPaperWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paperEnabled
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperMoreOptions=false
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var tab:PaperWorkspaceTab = .canvas
    @State private var widthInput=1080
    @State private var heightInput=1536
    @State private var dpiInput=300
    @State private var lockRatio=false
    @State private var aspectRatio=1.0
    private enum PaperDimensionFocus:Hashable{case width,height,dpi}
    @FocusState private var paperDimensionFocus:PaperDimensionFocus?
    @State private var paperNativeDimensionFocus:UUID?
    private var paperDimensionEditing:Bool{paperDimensionFocus != nil || paperNativeDimensionFocus != nil}
    @State private var useSurfaceColour=true
    @State private var presetExpanded=true
    @State private var message=""
    @State private var dimensionResult:PaperDimensionResult?
    @State private var dimensionGeneration:UUID?
    @State private var previewExitOwner=UUID()
    // The Paper numeric fields retain even an empty/invalid input; do not
    // depend on a numberPad's deferred commit when an actual route is tapped.
    @State private var paperWidthText="1080"
    @State private var paperHeightText="1536"
    @State private var paperDpiText="300"

    private var document:DrawingDocument{engine.document}
    private var actualDpi:Int{document.resolutionDpi ?? 300}
    private var presetId:String{
        AdvancedPaperPresets.ids.first{ id in
            guard let dimensions=AdvancedPaperPresets.fromId(id,dpi:actualDpi)else{return false}
            return dimensions.width==document.width && dimensions.height==document.height
        } ?? "custom"
    }

    var body:some View{
        ZStack{
            if paperEnabled{paperCanvasSettings}
            else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:railItems,onMore:onMore).frame(width:metrics.x(83))}
                    canvasColumn.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{settingsPanel.frame(width:metrics.x(414));layersPanel.frame(width:metrics.x(267))}
                }.frame(maxHeight:.infinity)
                if layout.bottom{bottomNavigation}
            }.padding(.horizontal,metrics.edge)
            }
            if !message.isEmpty{
                VStack{Spacer();Text(message).font(.caption).padding(10).modifier(AdvancedPlate(radius:12)).padding(8)
                    .accessibilityIdentifier("advanced-paper-feedback")}
                    .allowsHitTesting(false)
            }
        }.onAppear{
            sync()
            if paperEnabled{previewExitGate?.register(owner:previewExitOwner,proposal:paperExitDecision)}
        }.onDisappear{
            dimensionGeneration=nil;dimensionResult=nil
            previewExitGate?.unregister(owner:previewExitOwner)
        }
            .onChange(of:document.width){_ in sync()}
            .onChange(of:document.height){_ in sync()}
            .onChange(of:document.resolutionDpi){_ in sync()}
            .task(id:paperEnabled ? dimensionRequest:nil){await validateCurrentDimensions()}
    }

    private var paperCanvasSettings:some View{
        PaperAdvancedColumns(engine:$engine,page:.canvasPaper,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            paperCanvasDimensionsPreview
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:7){
                    PaperAdvancedSegments(items:[PaperWorkspaceTab.canvas,.paper],selection:tab == .canvas ? .canvas:.paper,title:{$0.title},
                        id:{"advanced-paper-tab-"+$0.rawValue},choose:{tab=$0})
                    if tab == .canvas{paperCanvasDimensionInputs}
                    else{surfaceSection}
                    DisclosureGroup(isExpanded:$paperMoreOptions){
                        if tab != .canvas{dimensionsSection}
                        backgroundSection
                        advancedSection
                        layersPanel.frame(minHeight:230)
                        presetRow
                    }label:{PaperCopy(value:"More canvas options",size:12.5,bold:true,color:p.secondary).frame(minHeight:44)}
                        .accessibilityIdentifier("paper-canvas-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.scrollDismissesKeyboard(.interactively).accessibilityIdentifier("advanced-paper-settings")
        })
    }
    private var paperDraftPreset:String{
        AdvancedPaperPresets.ids.first{id in
            guard let dimensions=AdvancedPaperPresets.fromId(id,dpi:dpiInput)else{return false}
            return dimensions.width==widthInput && dimensions.height==heightInput
        } ?? "custom"
    }
    private var paperCanvasDimensionInputs:some View{
        VStack(alignment:.leading,spacing:9){
            PaperAdvancedMenu(title:"Size",items:AdvancedPaperPresets.ids,selection:paperDraftPreset,
                label:{id in id=="custom" ? "Custom":id.uppercased()},id:"advanced-paper-size-preset",choose:{id in
                    guard id != "custom" else{return}
                    guard let size=AdvancedPaperPresets.fromId(id,dpi:dpiInput) else{toast("Preset exceeds supported dimensions at this DPI");return}
                    setPaperDimensionDraft(width:size.width,height:size.height)
                })
            if paperDimensionEditing{paperDimensionKeyboardDone}
            HStack(spacing:2){
                paperDimensionField("Width",value:widthBinding,text:$paperWidthText,id:"advanced-paper-width")
                Button{
                    lockRatio.toggle();if lockRatio{aspectRatio=Double(max(1,widthInput))/Double(max(1,heightInput))}
                }label:{
                    GrapseePaperIcon(name:"Link2",size:17,color:lockRatio ? p.action:p.muted)
                        .frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel(lockRatio ? "Unlock aspect ratio":"Lock aspect ratio").accessibilityIdentifier("advanced-paper-lock-ratio")
                    .accessibilityAddTraits(lockRatio ? .isSelected:[])
                paperDimensionField("Height",value:heightBinding,text:$paperHeightText,id:"advanced-paper-height")
            }
            PaperAdvancedMenu(title:"Resolution",items:Array(Set([72,96,150,200,240,300,600,1200,dpiInput])).sorted(),selection:dpiInput,
                label:{"\($0) dpi"},id:"advanced-paper-resolution-list",choose:{setPaperDpi($0)})
            PaperAdvancedToggle(title:"Transparent",value:Binding(get:{document.transparentPaper ?? false},set:{enabled in
                apply(engine.setTransparentPaper(enabled),"Paper transparency could not be changed")
            }),id:"advanced-paper-transparent")
            PaperAdvancedPrimary(title:"Resize canvas",id:"advanced-paper-dimensions-apply",disabled:!dimensionsReady){
                dismissDimensionKeyboard();applyDimensions()
            }
            if let status=dimensionStatus{
                PaperCopy(value:status,size:11.5,color:p.secondary).fixedSize(horizontal:false,vertical:true)
                    .accessibilityIdentifier("paper-canvas-dimension-status")
            }
        }
    }
    private var paperDimensionKeyboardDone:some View{
        HStack{
            Spacer()
            Button("Done",action:dismissDimensionKeyboard)
                .font(GrapseePaperTypography.font(13,bold:true)).foregroundStyle(p.action)
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                .accessibilityIdentifier("paper-dimension-keyboard-done")
        }
    }
    private func acceptsPaperNumericInput(_ text:String)->Bool{
        guard text.count<=12 else{return false}
        return text.allSatisfy{character in
            guard let value=character.wholeNumberValue else{return false}
            return (0...9).contains(value)
        }
    }
    private func setPaperDpi(_ value:Int){dpiInput=value;paperDpiText=String(value)}
    private func paperNumericValue(_ text:String)->Int?{
        if text.isEmpty{return 0}
        var digits=""
        for character in text{
            guard let value=character.wholeNumberValue,(0...9).contains(value) else{return nil}
            digits.append(String(value))
        }
        return Int(digits)
    }
    private func paperDimensionField(_ title:String,value:Binding<Int>,text:Binding<String>,id:String)->some View{
        let isWidth=id=="advanced-paper-width"
        let editing=Binding<String>(get:{text.wrappedValue},set:{new in
            // Digit edits publish their actual parsed draft immediately; an
            // empty or overlarge candidate remains invalid until corrected.
            guard acceptsPaperNumericInput(new) else{return}
            text.wrappedValue=new;value.wrappedValue=paperNumericValue(new) ?? 0
            if lockRatio{
                if isWidth{paperHeightText=String(heightInput)}else{paperWidthText=String(widthInput)}
            }
        })
        return PaperNativeDimensionField(text:editing,title:title,id:id,palette:p,accepts:acceptsPaperNumericInput,focusChanged:{token,focused in
            if focused{paperNativeDimensionFocus=token}
            else if paperNativeDimensionFocus==token{paperNativeDimensionFocus=nil}
        }).frame(minWidth:44,maxWidth:.infinity,minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:11))
    }
    private var paperExactDpiField:some View{
        let editing=Binding<String>(get:{paperDpiText},set:{new in
            guard acceptsPaperNumericInput(new) else{return}
            paperDpiText=new;dpiInput=paperNumericValue(new) ?? 0
        })
        return HStack(spacing:3){
            TextField("DPI",text:editing).keyboardType(.numberPad)
                .font(GrapseePaperTypography.font(13,bold:true)).multilineTextAlignment(.trailing)
                .focused($paperDimensionFocus,equals:.dpi)
                .accessibilityLabel("DPI").accessibilityIdentifier("advanced-paper-resolution-input")
            PaperCopy(value:"DPI",size:11.8,bold:true,color:p.text)
        }.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:11))
    }
    private func dismissDimensionKeyboard(){
        paperDimensionFocus=nil;paperNativeDimensionFocus=nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }
    private func setPaperDimensionDraft(width:Int,height:Int){
        widthInput=width;heightInput=height;paperWidthText=String(width);paperHeightText=String(height)
        if lockRatio{aspectRatio=Double(width)/Double(max(1,height))}
    }
    private var dimensionRequest:PaperDimensionRequest{.init(document:document,width:widthInput,height:heightInput,dpi:dpiInput)}
    private var exactDimensionResult:PaperDimensionResult?{
        guard let dimensionResult,dimensionResult.request==dimensionRequest else{return nil}
        return dimensionResult
    }
    private var dimensionsReady:Bool{!dimensionRequest.dirty || exactDimensionResult?.candidate != nil}
    private var dimensionStatus:String?{
        guard dimensionRequest.dirty else{return nil}
        if let result=exactDimensionResult{
            if result.candidate != nil{return nil}
            return (result.failure ?? "These dimensions are invalid.")+" Current artwork is unchanged."
        }
        return "Validating proposed dimensions… Current artwork is unchanged."
    }
    private func validateCurrentDimensions() async{
        guard paperEnabled else{return}
        let generation=UUID(),request=dimensionRequest
        dimensionGeneration=generation;dimensionResult=nil
        previewExitGate?.refresh(owner:previewExitOwner)
        guard request.dirty else{return}
        let result=await PaperDimensionValidator.shared.validate(request)
        guard !Task.isCancelled,dimensionGeneration==generation,request==dimensionRequest else{return}
        dimensionResult=result
        previewExitGate?.refresh(owner:previewExitOwner)
    }
    private var paperCanvasCandidate:DrawingEngine{
        if let candidate=exactDimensionResult?.candidate{return candidate}
        // While validating/invalid show only the genuine current document;
        // the visible status and readouts never pretend the draft was applied.
        var current=engine;current.clearSelection();return current
    }
    private func paperExitDecision()->PaperPreviewExitDecision?{
        let request=dimensionRequest
        guard paperEnabled,request.dirty else{return nil}
        if paperDimensionEditing{dismissDimensionKeyboard()}
        return .init(title:"Keep canvas changes?",message:"The proposed canvas size or print resolution is not applied yet.",canApply:dimensionsReady,apply:{
            guard request==dimensionRequest,dimensionsReady else{toast("The canvas or proposed dimensions changed. Review the current values.");return false}
            dismissDimensionKeyboard();return applyDimensions()
        },discard:{
            guard request==dimensionRequest else{toast("The canvas or proposed dimensions changed. Review the current values.");return false}
            dismissDimensionKeyboard();sync();return true
        },afterAction:{
            guard paperEnabled,document.id==request.document.id else{return}
            dimensionGeneration=nil;dimensionResult=nil;sync()
        })
    }
    private var paperCanvasDimensionsPreview:some View{
        let candidate=paperCanvasCandidate,doc=candidate.document
        return VStack(spacing:10){
            HStack(spacing:12){
                Rectangle().fill(p.secondary).frame(height:0.7)
                PaperCopy(value:"\(doc.width) px",size:11,bold:true,color:p.secondary).fixedSize()
                    .frame(minWidth:82,minHeight:23).background(p.fill,in:RoundedRectangle(cornerRadius:7))
                    .accessibilityLabel("Canvas width").accessibilityValue("\(doc.width) px")
                    .accessibilityIdentifier("paper-canvas-width-readout")
                Rectangle().fill(p.secondary).frame(height:0.7)
            }.padding(.horizontal,25)
            HStack(spacing:8){
                VStack(spacing:10){
                    Rectangle().fill(p.secondary).frame(width:0.7)
                    PaperCopy(value:"\(doc.height) px",size:11,bold:true,color:p.secondary).fixedSize()
                        .frame(minWidth:80,minHeight:24).background(p.fill,in:RoundedRectangle(cornerRadius:6))
                        .rotationEffect(.degrees(-90)).frame(width:24,height:80)
                        .accessibilityLabel("Canvas height").accessibilityValue("\(doc.height) px")
                        .accessibilityIdentifier("paper-canvas-height-readout")
                    Rectangle().fill(p.secondary).frame(width:0.7)
                }.frame(width:24)
                PaperAdvancedLiveCanvas(engine:.constant(candidate),zoom:$zoom,pan:false,showGuides:false).allowsHitTesting(false)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            PaperCopy(value:paperSurfaceName(doc),size:13,bold:true,color:p.secondary)
                .accessibilityValue(doc.transparentPaper==true ? "Stored background "+doc.background.uppercased():doc.background.uppercased())
                .accessibilityIdentifier("paper-canvas-surface-name")
        }.padding(.horizontal,24).padding(.vertical,14)
            // Retain this real viewport marker while preserving the actual
            // dimension, surface/RGB and native canvas child identifiers.
            .accessibilityElement(children:.contain)
            .accessibilityIdentifier("advanced-paper-viewport")
    }
    private func paperSurfaceName(_ doc:DrawingDocument)->String{
        if doc.transparentPaper==true{return "Transparent"}
        // A colour-family label comes from the actual custom RGB, not a
        // list of reference fixture hexes. Accessibility retains the exact
        // stored backing colour so a family name never loses information.
        let hex=doc.background.uppercased()
        if hex.count==7,hex.first=="#",let rgb=UInt32(hex.dropFirst(),radix:16){
            let r=(rgb>>16)&255,g=(rgb>>8)&255,b=rgb&255
            if r>=244,g>=230,(190...235).contains(b),r>=g,g>b{return "Warm ivory"}
            if min(r,g,b)>=248,max(r,g,b)-min(r,g,b)<=4{return "White"}
        }
        if let surface=doc.advancedPaperSurface.flatMap({AdvancedPaperSurface(rawValue:$0)}){return surface.rawValue.capitalized+" · "+doc.background.uppercased()}
        return doc.background.uppercased()
    }
    private var railItems:[CanvasRailAction]{[
        route("select","Select","square.dashed",.selection),
        route("brush","Brush","paintbrush",.brushLibrary),
        tool("ink","Ink","pencil.tip","ink.fine"),
        tool("pencil","Pencil","pencil","pencil.graphite"),
        tool("eraser","Eraser","eraser","erase.hard"),
        tool("blend","Blend","drop","blend.smudge"),
        route("materials","Materials","leaf",.materials),
        route("text","Text","textformat",.typography),
        route("import","Import","photo",.importExport),
        route("shapes","Shapes","cube",.shapes)
    ]}
    private func route(_ id:String,_ title:String,_ icon:String,_ page:AdvancedDrawingPage)->CanvasRailAction{
        CanvasRailAction(id:id,title:title,icon:icon,action:{onPageChange(page)})
    }
    private func tool(_ id:String,_ title:String,_ icon:String,_ tool:String)->CanvasRailAction{
        CanvasRailAction(id:id,title:title,icon:icon,selected:engine.toolId==tool,action:{
            if !engine.selectTool(tool){toast("Tool unavailable")}
        })
    }

    private var canvasColumn:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-paper-viewport",padding:10){
            VStack(spacing:metrics.gap){
                AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,rulers:true)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                presetRow
            }
        }
    }
    private var presetRow:some View{
        HStack(spacing:6){
            AdvancedChip(title:"Canvas Presets",symbol:presetExpanded ? "chevron.up":"chevron.down",metrics:metrics,id:"advanced-paper-presets"){
                presetExpanded.toggle()
            }.frame(width:max(98,metrics.x(188)))
            if presetExpanded{
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:5){
                        ForEach(AdvancedPaperPresets.ids,id:\.self){id in presetTile(id)}
                    }
                }.accessibilityIdentifier("advanced-paper-preset-scroll")
            }else{
                Text(presetTitle(paperEnabled ? paperDraftPreset:presetId)).font(.system(size:metrics.font(18),design:.serif)).foregroundStyle(AdvancedTheme.secondary)
            }
        }
    }
    private func presetTile(_ id:String)->some View{
        let selected=(paperEnabled ? paperDraftPreset:presetId)==id
        return Button{
            if paperEnabled{
                tab = .canvas
                guard id != "custom" else{return}
                if let size=AdvancedPaperPresets.fromId(id,dpi:dpiInput){setPaperDimensionDraft(width:size.width,height:size.height)}
                else{toast("That physical preset exceeds the 4096 px limit at \(dpiInput) DPI. Lower the print DPI and try again.")}
                return
            }
            if id=="custom"{tab = .canvas;sync();return}
            if engine.setAdvancedPaperPreset(id,dpi:dpiInput){sync();toast("Canvas preset applied")}
            else{toast("That physical preset exceeds the 4096 px limit at \(dpiInput) DPI. Lower the print DPI and try again.")}
        }label:{
            VStack(spacing:4){
                Image(systemName:id=="custom" ? "rectangle.dashed":id=="square" ? "square":"rectangle")
                    .font(.system(size:metrics.font(26,floor:17))).foregroundStyle(AdvancedTheme.glyph)
                Text(presetTitle(id)).font(.system(size:metrics.font(16,floor:10),design:.serif)).lineLimit(2).multilineTextAlignment(.center)
            }.padding(3).frame(width:max(52,metrics.x(95)),height:max(51,metrics.x(86)))
                .modifier(AdvancedPlate(selected:selected,radius:8,subtle:true,glow:selected))
        }.accessibilityIdentifier("advanced-paper-preset-"+id).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func presetTitle(_ id:String)->String{
        switch id{
        case "a4":return "A4\n(297×210)"
        case "a3":return "A3\n(420×297)"
        case "square":return "Square\n(1:1)"
        case "16:9":return "16:9\n(1920×1080)"
        case "4:3":return "4:3\n(1600×1200)"
        default:return "Custom"
        }
    }

    private var settingsPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-paper-settings",padding:10){
            VStack(spacing:metrics.gap){
                HStack(spacing:2){
                    ForEach(PaperWorkspaceTab.allCases){item in
                        AdvancedChip(title:item.title,symbol:item.icon,metrics:metrics,selected:tab==item,
                                     id:"advanced-paper-tab-"+item.rawValue,minimum:39){tab=item}
                    }
                }
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:metrics.gap){
                        switch tab{
                        case .canvas:
                            dimensionsSection
                            AdvancedRule()
                            surfaceSection
                        case .paper:surfaceSection
                        case .background:backgroundSection
                        case .advanced:advancedSection
                        }
                    }
                }.accessibilityIdentifier("advanced-paper-settings-scroll")
            }
        }
    }
    private var dimensionsSection:some View{
        VStack(alignment:.leading,spacing:7){
            AdvancedTitle(title:"Canvas Settings",metrics:metrics){EmptyView()}
            AdvancedMenu(title:"Size",values:AdvancedPaperPresets.ids,selected:paperEnabled ? paperDraftPreset:presetId,label:{presetTitle($0).replacingOccurrences(of:"\n",with:" ")},
                         onPick:{id in
                if paperEnabled{
                    if id=="custom"{return}
                    if let size=AdvancedPaperPresets.fromId(id,dpi:dpiInput){setPaperDimensionDraft(width:size.width,height:size.height)}
                    else{toast("Preset exceeds the supported pixel dimensions at this DPI")}
                    return
                }
                if id=="custom"{sync()}
                else if engine.setAdvancedPaperPreset(id,dpi:dpiInput){sync()}
                else{toast("Preset exceeds the supported pixel dimensions at this DPI")}
            },metrics:metrics,id:"advanced-paper-size-preset")
            if paperEnabled && paperDimensionEditing && tab != .canvas{paperDimensionKeyboardDone}
            HStack(spacing:4){
                Text("W").font(.caption)
                exactDimension("Width",value:widthBinding,id:"advanced-paper-width")
                AdvancedIconButton(symbol:lockRatio ? "link":"link.badge.plus",label:lockRatio ? "Unlock aspect ratio":"Lock aspect ratio",
                                   id:"advanced-paper-lock-ratio",metrics:metrics,selected:lockRatio){
                    lockRatio.toggle()
                    if lockRatio{aspectRatio=Double(max(1,widthInput))/Double(max(1,heightInput))}
                }
                Text("H").font(.caption)
                exactDimension("Height",value:heightBinding,id:"advanced-paper-height")
            }
            HStack(spacing:5){
                AdvancedMenu(title:"Resolution",values:[72,96,150,200,240,300,600,1200],selected:dpiInput,
                             label:{"\($0) DPI"},onPick:{if paperEnabled{setPaperDpi($0)}else{dpiInput=$0}},metrics:metrics,id:"advanced-paper-resolution-list")
                if paperEnabled{paperExactDpiField}else{exactDimension("DPI",value:$dpiInput,id:"advanced-paper-resolution-input",suffix:" DPI")}
            }
            AdvancedChip(title:"Apply size & resolution",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-paper-dimensions-apply"){
                if paperEnabled{dismissDimensionKeyboard()};applyDimensions()
            }.disabled(paperEnabled && !dimensionsReady)
            if paperEnabled && tab != .canvas,let status=dimensionStatus{
                PaperCopy(value:status,size:11.5,color:p.secondary)
                    .accessibilityIdentifier("paper-canvas-dimension-status")
            }
            HStack{
                Text("Colour Mode").font(.system(size:metrics.font(17,floor:11),design:.serif))
                Spacer()
                Label("RGB (sRGB)",systemImage:"lock").font(.system(size:metrics.font(16,floor:11),design:.serif))
                    .padding(7).modifier(AdvancedPlate(radius:9,subtle:true))
            }.accessibilityIdentifier("advanced-paper-colour-mode")
            AdvancedToggle(title:"Transparent Background",value:Binding(get:{document.transparentPaper ?? false},set:{enabled in
                apply(engine.setTransparentPaper(enabled),"Paper transparency could not be changed")
            }),metrics:metrics,id:"advanced-paper-transparent")
            Text("Current: \(document.width) × \(document.height) px · \(actualDpi) DPI")
                .font(.caption).foregroundStyle(AdvancedTheme.secondary)
        }
    }
    private var widthBinding:Binding<Int>{
        Binding(get:{widthInput},set:{new in
            widthInput=new
            if lockRatio,aspectRatio>0,(1...4096).contains(new){heightInput=boundedRatioDimension(Double(new)/aspectRatio)}
        })
    }
    private var heightBinding:Binding<Int>{
        Binding(get:{heightInput},set:{new in
            heightInput=new
            if lockRatio,(1...4096).contains(new){widthInput=boundedRatioDimension(Double(new)*aspectRatio)}
        })
    }
    private func boundedRatioDimension(_ value:Double)->Int{
        guard value.isFinite else{return 0}
        // An out-of-range ratio draft remains explicitly invalid; no hidden resize.
        return Int(min(4097,max(0,value.rounded())))
    }
    @ViewBuilder private func exactDimension(_ title:String,value:Binding<Int>,id:String,suffix:String=" px")->some View{
        if paperEnabled && id=="advanced-paper-width"{paperDimensionField(title,value:value,text:$paperWidthText,id:id)}
        else if paperEnabled && id=="advanced-paper-height"{paperDimensionField(title,value:value,text:$paperHeightText,id:id)}
        else{HStack(spacing:1){
            TextField(title,value:value,format:.number.grouping(.never)).keyboardType(.numberPad)
                .multilineTextAlignment(.trailing).font(.system(size:metrics.font(17,floor:11),design:.serif))
                .accessibilityIdentifier(id)
            Text(suffix).font(.system(size:metrics.font(14,floor:10),design:.serif))
        }.padding(5).frame(minHeight:metrics.hit(35))
            .modifier(AdvancedPlate(radius:9,subtle:true))}
    }
    @discardableResult private func applyDimensions()->Bool{
        guard (36...1200).contains(dpiInput),AdvancedPaperPresets.valid(width:widthInput,height:heightInput)else{
            toast("Use 64–4096 pixels per side and 36–1200 DPI; the existing canvas is unchanged.");return false
        }
        if paperEnabled{
            guard dimensionsReady else{toast(dimensionStatus ?? "Wait for the exact proposed dimensions to validate.");return false}
            if !dimensionRequest.dirty{return true}
        }
        if engine.setAdvancedPaperDimensions(width:widthInput,height:heightInput,dpi:dpiInput){sync();toast("Canvas dimensions and print resolution updated");return true}
        toast(paperEnabled ? (engine.lastError ?? "Dimensions could not be changed; existing artwork is unchanged"):"Dimensions could not be changed; existing artwork is unchanged");return false
    }
    private func sync(){
        widthInput=document.width;heightInput=document.height;dpiInput=actualDpi
        paperWidthText=String(widthInput);paperHeightText=String(heightInput);paperDpiText=String(dpiInput)
        if lockRatio{aspectRatio=Double(document.width)/Double(document.height)}
    }

    private var surfaceSection:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedTitle(title:"Paper & Surface",metrics:metrics){EmptyView()}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:4),spacing:7){
                ForEach(AdvancedPaperSurface.allCases){surfaceTile($0)}
            }
            AdvancedToggle(title:"Use surface default colour",value:$useSurfaceColour,metrics:metrics,id:"advanced-paper-default-colour")
            AdvancedToggle(title:"Paper texture",value:Binding(get:{document.paperTexture},set:{enabled in
                apply(engine.setPaperTexture(enabled),"Paper texture could not be changed")
            }),metrics:metrics,id:"advanced-paper-texture")
            AdvancedChip(title:"Restore legacy paper",symbol:"arrow.counterclockwise",metrics:metrics,id:"advanced-paper-legacy-surface"){
                apply(engine.setAdvancedPaperSurface(nil,useDefaultColor:false),"Could not restore the original surface")
            }
        }
    }
    private func surfaceTile(_ surface:AdvancedPaperSurface)->some View{
        Button{
            if engine.setAdvancedPaperSurface(surface.rawValue,useDefaultColor:useSurfaceColour){toast(surface.title+" surface applied")}
            else{toast("Paper surface could not be applied")}
        }label:{
            VStack(spacing:3){
                PaperSurfaceTile(surface:surface)
                    .frame(height:max(37,metrics.x(76)))
                    .modifier(AdvancedPlate(selected:document.advancedPaperSurface==surface.rawValue,radius:10,glow:document.advancedPaperSurface==surface.rawValue))
                Text(surface.title).font(.system(size:metrics.font(16,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.55)
            }
        }.accessibilityIdentifier("advanced-paper-surface-"+surface.rawValue)
            .accessibilityAddTraits(document.advancedPaperSurface==surface.rawValue ? .isSelected:[])
    }
    private var backgroundSection:some View{
        VStack(alignment:.leading,spacing:9){
            AdvancedTitle(title:"Background",metrics:metrics){EmptyView()}
            ColorPicker("Paper colour",selection:Binding(get:{AdvancedTheme.colour(document.background)},set:{new in
                if let value=hex(new){apply(engine.setBackground(value),"Background colour could not be changed")}
            }),supportsOpacity:false).accessibilityIdentifier("advanced-paper-background-colour")
            AdvancedToggle(title:"Transparent background",value:Binding(get:{document.transparentPaper ?? false},set:{enabled in
                apply(engine.setTransparentPaper(enabled),"Transparency could not be changed")
            }),metrics:metrics,id:"advanced-paper-background-transparent")
            surfaceSection
        }
    }
    private var advancedSection:some View{
        VStack(alignment:.leading,spacing:6){
            dimensionsSection
            Text("Pixel dimensions define the drawing resolution. DPI is print metadata; it is written to supported export formats without inventing additional pixels. The drawing engine uses RGB sRGB.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            Text("Pixel count: \(document.width*document.height)").font(.caption).foregroundStyle(AdvancedTheme.secondary)
        }
    }
    private var layersPanel:some View{
        VStack(spacing:metrics.gap){
            AdvancedPanel(metrics:metrics,id:"advanced-paper-layers",padding:8){
                VStack(spacing:5){
                    AdvancedTitle(title:"Layers (\(document.activeFrame.layers.count))",metrics:metrics){
                        AdvancedIconButton(symbol:"plus",label:"Add layer",id:"advanced-paper-add-layer",metrics:metrics,disabled:document.activeFrame.layers.count>=24){
                            if !engine.addLayer(){toast("Layer limit reached")}
                        }
                    }
                    AdvancedRule()
                    ScrollView(.vertical,showsIndicators:true){
                        VStack(spacing:4){
                            ForEach(Array(document.activeFrame.layers.reversed()),id:\.id){paperLayerRow($0)}
                        }
                    }
                    AdvancedChip(title:"Layers & Compositing",symbol:"square.3.layers.3d",metrics:metrics,id:"advanced-paper-open-layers"){
                        onPageChange(.layers)
                    }
                }
            }
            Image("advanced_paper_book_foliage").resizable().scaledToFit().frame(maxHeight:metrics.x(141))
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    private func paperLayerRow(_ layer:DrawingLayer)->some View{
        let active=layer.id==document.activeLayerId
        return HStack(spacing:4){
            Button{apply(engine.setLayer(layer.id,visible:!layer.visible),"Layer visibility failed")}label:{
                Image(systemName:layer.visible ? "eye":"eye.slash").foregroundStyle(AdvancedTheme.glyph).frame(width:24,height:34)
            }.accessibilityIdentifier("advanced-paper-layer-visible-"+layer.id)
            Button{apply(engine.selectLayer(layer.id),"Layer is unavailable")}label:{
                HStack(spacing:5){
                    AdvancedLayerThumbnail(document:document,layer:layer)
                        .frame(width:max(31,metrics.x(55)),height:max(31,metrics.x(48)))
                    VStack(alignment:.leading,spacing:2){
                        Text(layer.name).font(.system(size:metrics.font(17,floor:11),design:.serif)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(layer.blendMode.capitalized+" · \(Int((layer.opacity*100).rounded()))%")
                            .font(.system(size:metrics.font(14,floor:9))).foregroundStyle(AdvancedTheme.secondary).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Spacer(minLength:2)
                }
            }.accessibilityIdentifier("advanced-paper-layer-"+layer.id).accessibilityAddTraits(active ? .isSelected:[])
            if layer.locked{Image(systemName:"lock.fill").foregroundStyle(AdvancedTheme.glyph)}
        }.padding(4).frame(minHeight:metrics.hit(62)).modifier(AdvancedPlate(selected:active,radius:7,subtle:true))
    }
    private var bottomNavigation:some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:4){
                CanvasFooterAction(title:"Presets",icon:"paintbrush",id:"advanced-paper-nav-presets",metrics:metrics,selected:tab == .canvas){tab = .canvas}
                CanvasFooterAction(title:"Brushes",icon:"paintbrush.pointed",id:"advanced-paper-nav-brushes",metrics:metrics){onPageChange(.brushLibrary)}
                CanvasFooterAction(title:"Materials",icon:"square.3.layers.3d",id:"advanced-paper-nav-materials",metrics:metrics){onPageChange(.materials)}
                CanvasFooterAction(title:"Textures",icon:"waveform",id:"advanced-paper-nav-textures",metrics:metrics){tab = .paper}
                CanvasFooterAction(title:"Colours",icon:"circle.lefthalf.filled",id:"advanced-paper-nav-colour",metrics:metrics){onPageChange(.colourStudio)}
                CanvasFooterAction(title:"Patterns",icon:"square.grid.2x2",id:"advanced-paper-nav-patterns",metrics:metrics){onPageChange(.materials)}
                CanvasFooterAction(title:"Stamps",icon:"photo",id:"advanced-paper-nav-stamps",metrics:metrics){onPageChange(.materials)}
                CanvasFooterAction(title:"3D Assets",icon:"cube",id:"advanced-paper-nav-3d",metrics:metrics){
                    onPageChange(.importExport)
                }
                Rectangle().fill(AdvancedTheme.border).frame(width:0.6,height:metrics.x(57))
                CanvasFooterAction(title:"Favourites",icon:"star",id:"advanced-paper-nav-favourites",metrics:metrics){onPageChange(.materials)}
                CanvasFooterAction(title:"Recent",icon:"clock",id:"advanced-paper-nav-recent",metrics:metrics){onPageChange(.materials)}
                CanvasFooterAction(title:"My Library",icon:"folder",id:"advanced-paper-nav-library",metrics:metrics){onPageChange(.materials)}
            }.padding(5)
        }.frame(height:max(53,metrics.x(85))).modifier(AdvancedPlate(radius:metrics.x(30),subtle:true))
            .accessibilityIdentifier("advanced-paper-bottom-navigation")
    }
    private func hex(_ color:Color)->String?{
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a),r.isFinite,g.isFinite,b.isFinite else{return nil}
        func byte(_ x:CGFloat)->Int{Int((min(1,max(0,x))*255).rounded())}
        return AdvancedColourMath.fromRGB(red:byte(r),green:byte(g),blue:byte(b))
    }
    private func apply(_ success:Bool,_ failure:String){if !success{toast(engine.lastError ?? failure)}}
    private func toast(_ text:String){message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}}
}
private struct PaperSurfaceTile:View {
    let surface:AdvancedPaperSurface
    @State private var image:UIImage?
    var body:some View{
        ZStack{
            AdvancedTheme.colour(surface.defaultHex)
            if let image{Image(uiImage:image).resizable().scaledToFill()}
        }.clipped().clipShape(RoundedRectangle(cornerRadius:9))
            .task(id:surface.rawValue){
                let name=surface.rawValue,hex=surface.defaultHex
                let bytes=await Task.detached(priority:.utility){
                    DrawingStudioRenderer.advancedPaperTile(surfaceId:name,backgroundHex:hex)?.pngData()
                }.value
                guard !Task.isCancelled else{return}
                image=bytes.flatMap{UIImage(data:$0)}
            }.accessibilityHidden(true)
    }
}
