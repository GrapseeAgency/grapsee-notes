import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ImageIO

// Native, stateful drawing workspace. Reference images contribute only isolated
// illustrations and an empty paper swatch; controls and text remain live views.
struct DrawingStudioSaved: Identifiable, Sendable {
    let ownerID: UUID
    let document: DrawingDocument
    var id: String { ownerID.uuidString + ":" + document.id }
}

private struct StudioPalette {
    let dark: Bool
    var canvas:Color { dark ? Color(red:31.0/255,green:34.0/255,blue:32.0/255) : Color(red:0.98,green:0.95,blue:0.85) }
    var background:Color { dark ? Color(red:9.0/255,green:13.0/255,blue:12.0/255) : Color(red:0.97,green:0.94,blue:0.85) }
    var top:Color { dark ? Color(red:32.0/255,green:39.0/255,blue:29.0/255) : Color(red:1,green:0.98,blue:0.92) }
    var surface:Color { dark ? Color(red:13.0/255,green:19.0/255,blue:15.0/255) : Color(red:0.94,green:0.90,blue:0.77) }
    var ink:Color { dark ? Color(red:245.0/255,green:235.0/255,blue:208.0/255) : Color(red:0.18,green:0.19,blue:0.09) }
    var glyph:Color { dark ? Color(red:0.99,green:0.92,blue:0.65) : Color(red:0.39,green:0.35,blue:0.11) }
    var secondary:Color { dark ? Color(red:0.80,green:0.77,blue:0.66) : Color(red:0.38,green:0.37,blue:0.29) }
    var outline:Color { dark ? Color(red:0.51,green:0.49,blue:0.34).opacity(0.75) : Color(red:0.63,green:0.56,blue:0.36).opacity(0.8) }
    var selected:Color { Color(red:0.39,green:0.45,blue:0.13) }
    var selectedInk:Color { Color(red:1,green:0.98,blue:0.83) }
}

private struct StudioSurface: ViewModifier {
    let palette: StudioPalette
    let selected: Bool
    let radius: CGFloat
    func body(content:Content)->some View {
        let outline=selected ? palette.glyph : palette.outline
        content.background {
            RoundedRectangle(cornerRadius:radius).fill(LinearGradient(
                colors:selected ? [palette.selected.opacity(0.96),Color(red:0.16,green:0.22,blue:0.05)] : [palette.top,palette.surface],
                startPoint:.topLeading,endPoint:.bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(outline,lineWidth:selected ? 0.9:0.55))
        .overlay(RoundedRectangle(cornerRadius:radius).inset(by:2).strokeBorder(.white.opacity(selected ? 0.14:0.035),lineWidth:0.45))
    }
}

private struct StudioPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration)->some View {
        configuration.label.opacity(configuration.isPressed ? 0.82:1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97:1)
    }
}

private struct StudioIllustration: View {
    let index:Int
    var body:some View {
        Canvas { context,size in
            guard index>=0,index<36,size.width>0,size.height>0 else{return}
            let side=min(size.width,size.height)
            let origin=CGPoint(x:(size.width-side)/2,y:(size.height-side)/2)
            var clipped=context
            clipped.clip(to:Path(CGRect(origin:origin,size:CGSize(width:side,height:side))))
            let x=origin.x-CGFloat(index%6)*side,y=origin.y-CGFloat(index/6)*side
            clipped.draw(clipped.resolve(Image("drawing_glyph_atlas")), in:CGRect(x:x,y:y,width:6*side,height:6*side))
        }.accessibilityHidden(true)
    }
}

// Reference-derived line art is an atlas of isolated glyphs, never a
// screenshot of a control. Every button retains its native target and state.
private struct StudioReferenceGlyph:View {
    let index:Int
    let tint:Color
    var body:some View{
        Canvas{context,size in
            guard (0..<38).contains(index),size.width>0,size.height>0 else{return}
            let side=min(size.width,size.height)
            let x=(size.width-side)/2,y=(size.height-side)/2
            var layer=context
            layer.clip(to:Path(CGRect(x:x,y:y,width:side,height:side)))
            layer.draw(layer.resolve(Image("drawing_reference_controls")),in:CGRect(x:x-CGFloat(index%7)*side,y:y-CGFloat(index/7)*side,width:7*side,height:6*side))
        }.colorMultiply(tint).accessibilityHidden(true)
    }
}
private enum StudioReferencePlateKind:Equatable {case chrome,card,shell,chip}
private struct StudioReferencePlate:ViewModifier {
    let palette:StudioPalette
    let kind:StudioReferencePlateKind
    let selected:Bool
    let radius:CGFloat
    let line:CGFloat
    var glow:Bool=false
    func body(content:Content)->some View {
        let colours:[Color]={
            if selected{return [Color(red:0.43,green:0.51,blue:0.16),Color(red:0.24,green:0.31,blue:0.075),Color(red:0.12,green:0.17,blue:0.04)]}
            if !palette.dark{return [palette.top,palette.surface]}
            switch kind{
            case .shell:return [Color(red:21.0/255,green:28.0/255,blue:22.0/255),Color(red:9.0/255,green:15.0/255,blue:11.0/255)]
            case .card:return [Color(red:34.0/255,green:39.0/255,blue:29.0/255),Color(red:19.0/255,green:25.0/255,blue:18.0/255)]
            case .chrome:return [Color(red:31.0/255,green:37.0/255,blue:29.0/255),Color(red:15.0/255,green:21.0/255,blue:16.0/255)]
            case .chip:return [Color(red:24.0/255,green:30.0/255,blue:22.0/255),Color(red:13.0/255,green:20.0/255,blue:15.0/255)]
            }
        }()
        let border=selected ? palette.selectedInk:palette.outline.opacity(kind == .shell ? 1:0.72)
        content.background{
            RoundedRectangle(cornerRadius:radius).fill(LinearGradient(colors:colours,startPoint:.topLeading,endPoint:.bottomTrailing))
        }.overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(border,lineWidth:selected ? max(line,0.95):line))
            .shadow(color:selected && glow ? Color(red:0.62,green:0.68,blue:0.21).opacity(0.32):.clear,radius:selected && glow ? 8:0)
    }
}
private struct StudioRatioSlider:View {
    let palette:StudioPalette
    let value:Double
    let bounds:ClosedRange<Double>
    let title:String
    let reading:String
    let id:String
    let unit:CGFloat
    let logarithmic:Bool
    let onSet:(Double)->Void
    private var fraction:Double {
        if logarithmic{return min(1,max(0,log(max(bounds.lowerBound,value)/bounds.lowerBound)/log(bounds.upperBound/bounds.lowerBound)))}
        return min(1,max(0,(value-bounds.lowerBound)/(bounds.upperBound-bounds.lowerBound)))
    }
    private func set(_ position:Double){
        let f=min(1,max(0,position))
        onSet(logarithmic ? bounds.lowerBound*pow(bounds.upperBound/bounds.lowerBound,f):bounds.lowerBound+(bounds.upperBound-bounds.lowerBound)*f)
    }
    var body:some View{
        GeometryReader{g in
            let knob=max(8,21*unit)
            let available=max(1,g.size.width-knob)
            let centre=knob/2+CGFloat(fraction)*available
            ZStack(alignment:.leading){
                Capsule().fill(palette.dark ? Color(red:0.24,green:0.26,blue:0.19):Color(red:0.72,green:0.70,blue:0.58)).frame(height:max(2,5*unit))
                Capsule().fill(LinearGradient(colors:[Color(red:0.58,green:0.66,blue:0.21),palette.selected],startPoint:.leading,endPoint:.trailing)).frame(width:max(0,centre),height:max(2,5*unit))
                Circle().fill(LinearGradient(colors:[Color(red:0.50,green:0.59,blue:0.18),Color(red:0.24,green:0.32,blue:0.07)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .overlay(Circle().strokeBorder(palette.glyph.opacity(0.86),lineWidth:max(0.5,1.3*unit))).frame(width:knob,height:knob).offset(x:centre-knob/2)
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged{point in set(Double((point.location.x-knob/2)/available))})
        }.frame(height:max(24,37*unit))
            .accessibilityElement(children:.ignore).accessibilityLabel(title).accessibilityValue(reading).accessibilityIdentifier(id)
            .accessibilityAdjustableAction{direction in
                switch direction{case .increment:set(fraction+0.05);case .decrement:set(fraction-0.05);@unknown default:break}
            }
    }
}

private struct StudioExportFile: FileDocument {
    static var readableContentTypes:[UTType] { [.png,.gif,.svg,.json,.data,UTType(filenameExtension:"psd") ?? .data,UTType(filenameExtension:"gdraw") ?? .data] }
    let bytes:Data
    init(bytes:Data){self.bytes=bytes}
    init(configuration:ReadConfiguration)throws {
        guard let data=configuration.file.regularFileContents else{throw CocoaError(.fileReadCorruptFile)}
        bytes=data
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {FileWrapper(regularFileWithContents:bytes)}
}
private struct StudioShareItem:Identifiable,Sendable {
    let id=UUID()
    let url:URL
    let directory:URL
}
private struct StudioNativeShare: UIViewControllerRepresentable {
    let item:StudioShareItem
    let completion:(Bool)->Void
    func makeUIViewController(context:Context)->UIActivityViewController{
        let sheet=UIActivityViewController(activityItems:[item.url],applicationActivities:nil)
        sheet.completionWithItemsHandler={_,completed,_,_ in completion(completed)}
        return sheet
    }
    func updateUIViewController(_ uiViewController:UIActivityViewController,context:Context){}
}
private enum StudioPanel:String,Equatable {case more,rename,category,brushes,shapes,layers,groups,colour,guides,text,transform,anchors,settings,canvas,export,exportPreview,docs,presets,frames,playback,confirmClose,confirmNew,confirmOpen,confirmImport,confirmDeleteLayer,confirmDeleteFrame}
private enum StudioTab:String,CaseIterable {case canvas,tools,brushes,layers,colour,settings
    var name:String{rawValue.capitalized}
    var symbol:String{switch self{case .canvas:return "house";case .tools:return "square.grid.2x2";case .brushes:return "paintbrush";case .layers:return "square.3.layers.3d";case .colour:return "paintpalette";case .settings:return "gearshape"}}
}
private enum StudioFilter:String,CaseIterable {case all,recent,favourites,custom,packs
    var name:String{self == .all ? "All Tools":rawValue.capitalized}
    var symbol:String {switch self{case .all:return "square.grid.2x2";case .recent:return "clock";case .favourites:return "star";case .custom:return "slider.horizontal.3";case .packs:return "square.3.layers.3d"}}
}
private struct StudioRailItem:Identifiable {
    let id:String,title:String,symbol:String,toolID:String
    static let items:[Self]=[
        .init(id:"pencil",title:"Pencil",symbol:"pencil",toolID:"pencil.graphite"),.init(id:"brush",title:"Brush",symbol:"paintbrush.pointed",toolID:"paint.watercolour"),
        .init(id:"ink",title:"Ink",symbol:"pencil.tip",toolID:"ink.fine"),.init(id:"eraser",title:"Eraser",symbol:"eraser",toolID:"erase.hard"),
        .init(id:"blend",title:"Blend",symbol:"drop",toolID:"blend.smudge"),.init(id:"shapes",title:"Shapes",symbol:"square.on.circle",toolID:"shape.rectangle"),
        .init(id:"select",title:"Select",symbol:"square.dashed",toolID:"select.rect"),.init(id:"layers",title:"Layers",symbol:"square.3.layers.3d",toolID:"layer.manage"),
        .init(id:"colour",title:"Colour",symbol:"paintpalette",toolID:"color.palette"),.init(id:"guides",title:"Guides",symbol:"ruler",toolID:"guide.grid"),
        .init(id:"text",title:"Text",symbol:"textformat",toolID:"text.insert"),.init(id:"transform",title:"Transform",symbol:"arrow.up.and.down.and.arrow.left.and.right",toolID:"transform.move"),
        .init(id:"import",title:"Import",symbol:"photo",toolID:"import.image"),.init(id:"fill",title:"Fill",symbol:"paintbrush",toolID:"fill.solid")]
}

@MainActor
struct DrawingStudioView: View {
    let onClose:()->Void
    let onSave:(DrawingDocument)async throws->Void
    let savedDrawings:()async->[DrawingStudioSaved]
    let onOpen:(DrawingStudioSaved)async throws->DrawingDocument
    let onNew:()->DrawingDocument
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var engine:DrawingEngine
    @State private var saved:DrawingDocument?
    @State private var opened:DrawingDocument
    @State private var library=false
    @State private var focusCanvas=false
    @State private var zoom=1.0
    @State private var pan=false
    @State private var panel:StudioPanel?
    @State private var activeCategory="pencils"
    @State private var family="Essential"
    @State private var filter:StudioFilter = .all
    @State private var query=""
    @FocusState private var librarySearchFocused:Bool
    @State private var textInput=""
    @State private var textStyle="serif"
    @State private var nameInput=""
    @State private var groupInput=""
    @State private var anchorObjectID=""
    @State private var anchorIndex=0
    @State private var anchorX=0.5
    @State private var anchorY=0.5
    @State private var warpX=0.2
    @State private var warpY=0.0

    @State private var widthInput=1080
    @State private var heightInput=1536
    @State private var currentColour=Color(red:0.40,green:0.47,blue:0.15)
    @State private var secondaryColour=Color.white
    @State private var importing=false
    @State private var importProject=false
    @State private var pendingImported:DrawingDocument?
    @State private var exportPreviewImage:UIImage?
    @State private var exportReceipt=""
    @State private var shareItem:StudioShareItem?
    @State private var shareCleanup:URL?

    @State private var exporting=false
    @State private var exportFile:StudioExportFile?
    @State private var exportType:UTType = .png
    @State private var exportName="Drawing.png"
    @State private var busy=false
    @State private var feedback:String?
    @State private var error:String?
    @State private var pendingOpen:DrawingStudioSaved?
    @State private var deleteID:String?
    @State private var playbackImage:UIImage?
    @State private var playbackRunning=false
    @State private var savedItems:[DrawingStudioSaved]=[]
    @State private var touched=false

    init(document:DrawingDocument,alreadySaved:Bool=false,onClose:@escaping()->Void,onSave:@escaping(DrawingDocument)async throws->Void,
         savedDrawings:@escaping()async->[DrawingStudioSaved],onOpen:@escaping(DrawingStudioSaved)async throws->DrawingDocument,onNew:@escaping()->DrawingDocument) {
        _engine=State(initialValue:DrawingEngine(document:document));_opened=State(initialValue:document)
        _saved=State(initialValue:alreadySaved ? document:nil)
        self.onClose=onClose;self.onSave=onSave;self.savedDrawings=savedDrawings;self.onOpen=onOpen;self.onNew=onNew
    }
    private var p:StudioPalette {StudioPalette(dark:scheme == .dark)}
    private var dirty:Bool {engine.document != (saved ?? opened)}
    private var status:String {busy ? "Saving…" : (saved != nil && !dirty ? "Saved":"Draft")}
    private var currentTool:DrawingTool? {DrawingCatalog.find(engine.toolId)}
    private var selectedRail:String {
        if engine.toolId.hasPrefix("pencil."){return "pencil"}
        if engine.toolId.hasPrefix("paint.") || engine.toolId.hasPrefix("texture.") || engine.toolId.hasPrefix("stamp."){return "brush"}
        if engine.toolId.hasPrefix("ink.") {return "ink"}
        if engine.toolId.hasPrefix("erase."){return "eraser"}
        if engine.toolId.hasPrefix("blend."){return "blend"}
        if engine.toolId.hasPrefix("shape.") || engine.toolId.hasPrefix("path.") || engine.toolId.hasPrefix("diagram."){return "shapes"}
        if engine.toolId.hasPrefix("select."){return "select"}
        if engine.toolId.hasPrefix("color."){return "colour"}
        if engine.toolId.hasPrefix("transform."){return "transform"}
        return engine.toolId.components(separatedBy:".").first ?? ""
    }
    private var activeFrame:DrawingFrame? {engine.document.frames.first(where:{$0.id==engine.document.activeFrameId})}
    private var activeLayer:DrawingLayer? {activeFrame?.layers.first(where:{$0.id==engine.document.activeLayerId})}
    var body:some View {
        GeometryReader{geometry in
            let width=min(geometry.size.width,700)
            let u=width/934
            let dense = !typeSize.isAccessibilitySize && width>=340 && geometry.size.height>=570
            ZStack{
                ZStack{
                    if p.dark && library{
                        Color(red:12.0/255,green:18.0/255,blue:13.0/255).ignoresSafeArea()
                        Canvas{context,size in
                            guard u>0,size.width>0,size.height>0 else{return}
                            let sample=context.resolve(Image("drawing_library_texture"))
                            let tw=max(8,256*u),th=max(3,56*u)
                            for x in stride(from:CGFloat.zero,to:size.width,by:tw){
                                for y in stride(from:CGFloat.zero,to:size.height,by:th){context.draw(sample,in:CGRect(x:x,y:y,width:tw,height:th))}
                            }
                        }.opacity(0.58).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                        LinearGradient(colors:[Color.black.opacity(0.06),Color.clear,Color.black.opacity(0.17)],startPoint:.top,endPoint:.bottom).ignoresSafeArea().allowsHitTesting(false)
                    } else {
                        p.background.ignoresSafeArea()
                        LinearGradient(colors:p.dark ? [Color(red:10.0/255,green:16.0/255,blue:14.0/255),p.background,Color(red:6.0/255,green:11.0/255,blue:10.0/255)] : [p.top,p.background,p.surface],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
                    }
                    if library {toolsLibrary(u,dense:dense,safeTop:geometry.safeAreaInsets.top)}
                    else{canvasPage(u,dense:dense)}
                }.frame(width:width,height:geometry.size.height)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .accessibilityHidden(panel != nil || busy)
                    .allowsHitTesting(panel == nil && !busy)
                if let panel{panelOverlay(panel)}
                if let feedback{
                    VStack{Spacer();Text(feedback).font(.system(size:12,weight:.medium)).foregroundStyle(p.ink).padding(10).modifier(StudioSurface(palette:p,selected:false,radius:15)).padding(.bottom,15).accessibilityIdentifier("drawing-feedback")}.allowsHitTesting(false)
                }
                if busy{ZStack{Color.black.opacity(0.18).ignoresSafeArea();ProgressView("Working…").padding(18).foregroundStyle(p.ink).modifier(StudioSurface(palette:p,selected:false,radius:16))}.accessibilityIdentifier("drawing-busy")}
            }
        }
        .foregroundStyle(p.ink).tint(p.selected)
        .buttonStyle(StudioPress())
        .accessibilityIdentifier("drawing-studio")
        .interactiveDismissDisabled()
        .onChange(of:library){visible in if !visible{librarySearchFocused=false}}
        .onChange(of:panel){presented in
            if presented != nil{librarySearchFocused=false}
            Task{@MainActor in
                await Task.yield()
                guard panel==presented else{return}
                UIAccessibility.post(notification:.screenChanged,argument:nil)
            }
        }
        .onAppear {
            guard !touched else{return}
            touched=true
            if saved == nil{
                var blank=engine.document
                if scheme == .light{blank.background="#F4E9D2";blank.brush.color="#3D4922"}
                engine=DrawingEngine(document:blank);opened=blank
            }
            currentColour=color(engine.brush.color);secondaryColour=color(engine.document.secondaryColor)
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:importProject ? [.json,.data]:[.image,.svg,UTType(filenameExtension:"psd") ?? .data],allowsMultipleSelection:false,onCompletion:importImage)
        .sheet(item:$shareItem,onDismiss:{
            if let shareCleanup{try? FileManager.default.removeItem(at:shareCleanup);self.shareCleanup=nil}
        }){item in
            StudioNativeShare(item:item){completed in
                shareItem=nil
                if completed{showFeedback("Drawing shared")}
            }
        }
        .fileExporter(isPresented:$exporting,document:exportFile,contentType:exportType,defaultFilename:exportName){result in
            switch result{case .success: showFeedback("Drawing exported");case .failure(let failure): if (failure as NSError).code != NSUserCancelledError{error="The drawing could not be exported."}}
            exportFile=nil
        }
        .alert("Drawing Studio",isPresented:Binding(get:{error != nil},set:{if !$0{error=nil}})){Button("OK"){error=nil}} message:{Text(error ?? "")}
    }

    // MARK: Canvas reference geometry (934 × 1684 source)
    // Width uses one common source unit. Height above/below the work area is
    // anchored to its original chrome, while the actual document viewport uses
    // all remaining portrait height. Standard rail shows all fifteen controls;
    // accessibility or unusually short geometry has real scrolling, not overlap.
    private func glyph(_ index:Int,_ side:CGFloat,selected:Bool=false)->some View{
        StudioReferenceGlyph(index:index,tint:(p.dark || selected) ? .white:p.glyph).frame(width:side,height:side)
    }
    private func referenceButton(_ index:Int,label:String,id:String,u:CGFloat,visualWidth:CGFloat=58,visualHeight:CGFloat=58,slot:CGFloat=72,selected:Bool=false,disabled:Bool=false,large:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            glyph(index,32*u,selected:selected)
                .frame(width:visualWidth*u,height:visualHeight*u)
                .modifier(StudioReferencePlate(palette:p,kind:.chip,selected:selected,radius:visualHeight*u/2,line:max(0.55,1.45*u),glow:selected))
                .frame(width:large ? max(44,slot*u):slot*u,height:max(44,visualHeight*u)).contentShape(Rectangle())
        }.disabled(disabled).opacity(disabled ? 0.48:1)
            .accessibilityIdentifier(id).accessibilityLabel(label)
    }
    private func canvasPage(_ u:CGFloat,dense:Bool)->some View{
        VStack(spacing:0){
            if !focusCanvas{
                canvasHeader(u,dense:dense).padding(.top,13*u)
                canvasTitle(u,dense:dense).padding(.top,max(12,30*u)).padding(.bottom,22*u)
            }else{
                HStack{Button{focusCanvas=false}label:{Label("Return to tools",systemImage:"arrow.down.right.and.arrow.up.left").font(.system(size:14))}.accessibilityIdentifier("drawing-focus-exit")
                    Spacer()
                    referenceButton(4,label:"Save drawing",id:"drawing-save",u:u,visualWidth:72,visualHeight:55,slot:84,selected:true,large:true,action:save)
                }.padding(.horizontal,16).frame(minHeight:44)
            }
            HStack(spacing:12*u){
                if !focusCanvas{rail(u,dense:dense)}
                ZStack{
                    color(engine.document.background)
                    DrawingCanvas(engine:$engine,zoom:$zoom,pan:pan)
                }.clipShape(RoundedRectangle(cornerRadius:26*u))
                    .overlay(RoundedRectangle(cornerRadius:26*u).strokeBorder(p.dark ? Color(red:0.70,green:0.67,blue:0.57):p.outline,lineWidth:max(0.55,1.3*u)))
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }.padding(.leading,13*u).padding(.trailing,18*u)
            if !focusCanvas{
                brushControls(u,dense:dense).padding(.top,20*u)
                familyBar(u,dense:dense).padding(.top,12*u)
            }
        }.padding(.bottom,12*u)
    }
    private func canvasBrand(_ u:CGFloat,large:Bool=false)->some View{
        HStack(spacing:7*u){
            StudioIllustration(index:21).frame(width:62*u,height:65*u)
            VStack(alignment:.leading,spacing:2*u){
                Text("Grapsee Notes").font(.system(size:large ? max(14,28*u):28*u,weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.82)
                Text("Drawing & Sketch Canvas").font(.system(size:large ? max(11,19.5*u):19.5*u,design:.serif)).lineLimit(1).allowsTightening(true).minimumScaleFactor(0.70).layoutPriority(1)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.accessibilityElement(children:.combine)
    }
    private func canvasHeader(_ u:CGFloat,dense:Bool)->some View{
        let h=dense ? max(36,66*u):44
        return Group{
            if dense{
                ZStack(alignment:.topLeading){
                    referenceButton(0,label:"Back",id:"drawing-back",u:u,visualWidth:61,visualHeight:60,slot:76,action:closeRequest).position(x:64*u,y:h/2)
                    canvasBrand(u).frame(width:298*u,height:h,alignment:.leading).position(x:264*u,y:h/2)
                    Rectangle().fill(p.outline).frame(width:max(0.5,1.4*u),height:52*u).position(x:421*u,y:h/2)
                    referenceButton(1,label:"Undo",id:"drawing-undo",u:u,visualWidth:55,visualHeight:54,slot:70,disabled:!engine.canUndo){engine.undo()}.position(x:486*u,y:h/2)
                    referenceButton(2,label:"Redo",id:"drawing-redo",u:u,visualWidth:55,visualHeight:54,slot:70,disabled:!engine.canRedo){engine.redo()}.position(x:560*u,y:h/2)
                    zoomMenu(u).frame(width:143*u,height:h).position(x:674*u,y:h/2)
                    referenceButton(4,label:"Save drawing",id:"drawing-save",u:u,visualWidth:72,visualHeight:54,slot:79,selected:true,disabled:busy,action:save).position(x:798*u,y:h/2)
                    referenceButton(5,label:"Drawing options",id:"drawing-more",u:u,visualWidth:60,visualHeight:59,slot:72){panel = .more}.position(x:880*u,y:h/2)
                }.frame(width:934*u,height:h)
            }else{
                VStack(spacing:6){
                    HStack{referenceButton(0,label:"Back",id:"drawing-back",u:u,large:true,action:closeRequest);canvasBrand(u,large:true);referenceButton(5,label:"Drawing options",id:"drawing-more",u:u,large:true){panel = .more}}
                    HStack(spacing:8){
                        referenceButton(1,label:"Undo",id:"drawing-undo",u:u,disabled:!engine.canUndo,large:true){engine.undo()}
                        referenceButton(2,label:"Redo",id:"drawing-redo",u:u,disabled:!engine.canRedo,large:true){engine.redo()}
                        zoomMenu(u).frame(minWidth:65)
                        Spacer()
                        referenceButton(4,label:"Save drawing",id:"drawing-save",u:u,visualWidth:72,visualHeight:54,selected:true,disabled:busy,large:true,action:save)
                    }
                }.padding(.horizontal,12)
            }
        }
    }
    private func titleTools(_ u:CGFloat,large:Bool)->some View{
        HStack(spacing:0){
            titleIcon(7,label:"Fit canvas",id:"drawing-fit",u:u,large:large){zoom=1;pan=false}
            Rectangle().fill(p.outline.opacity(0.65)).frame(width:0.5,height:33*u)
            titleIcon(8,label:"Toggle drawing grid",id:"drawing-grid",u:u,large:large,selected:engine.document.guide.kind=="grid"){toggleGrid()}
            Rectangle().fill(p.outline.opacity(0.65)).frame(width:0.5,height:33*u)
            titleIcon(9,label:"Layers",id:"drawing-layers",u:u,large:large){panel = .layers}
        }.padding(.horizontal,4*u).modifier(StudioReferencePlate(palette:p,kind:.chip,selected:false,radius:27*u,line:max(0.55,1.3*u)))
    }
    private func titleIcon(_ glyphID:Int,label:String,id:String,u:CGFloat,large:Bool,selected:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            glyph(glyphID,30*u,selected:selected)
                .frame(width:large ? 47:68*u,height:max(44,51*u))
                .background(selected ? p.selected.opacity(0.68):.clear,in:RoundedRectangle(cornerRadius:10*u))
                .contentShape(Rectangle())
        }.accessibilityIdentifier(id).accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func canvasTitle(_ u:CGFloat,dense:Bool)->some View{
        let title=Button{openRename()}label:{
            HStack(spacing:9*u){
                Text(engine.document.title).font(.system(size:dense ? 37*u:max(17,37*u),weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.72)
                glyph(6,27*u)
            }.frame(minHeight:44).contentShape(Rectangle())
        }.accessibilityIdentifier("drawing-title")
        let badge=HStack(spacing:7*u){
            Circle().fill(p.selected).frame(width:8*u,height:8*u)
            Text(status).font(.system(size:dense ? 18*u:max(10,18*u),design:.serif)).lineLimit(1)
        }.padding(.horizontal,14*u).frame(height:35*u)
            .modifier(StudioReferencePlate(palette:p,kind:.chip,selected:false,radius:18*u,line:max(0.5,1*u)))
            .accessibilityElement(children:.ignore).accessibilityLabel(status).accessibilityIdentifier("drawing-status")
        return Group{
            if dense{
                HStack(spacing:12*u){
                    title
                    badge
                    Spacer(minLength:8*u)
                    titleTools(u,large:false)
                }.padding(.leading,49*u).padding(.trailing,24*u).frame(height:max(32,54*u))
            } else {
                VStack(alignment:.leading,spacing:4){
                    HStack{title;badge;Spacer(minLength:0)}
                    HStack{Spacer();titleTools(u,large:true)}
                }.padding(.horizontal,12)
            }
        }
    }

    private func zoomMenu(_ u:CGFloat)->some View{
        let factors:[Double]=[0.25,0.5,0.75,1.0,1.28,1.5,2,3,4]
        let zoomPercent=Int((zoom*100).rounded())
        return Menu{
            ForEach(factors,id:\.self){factor in zoomOption(factor)}
            Button("Fit canvas"){zoom=1;pan=false}
            Button(pan ? "Return to drawing":"Pan canvas"){pan.toggle()}
            Button(focusCanvas ? "Show controls":"Focus canvas"){focusCanvas.toggle()}
        }label:{
            zoomMenuLabel(u,percent:zoomPercent)
        }
        .accessibilityIdentifier("drawing-zoom")
        .accessibilityLabel("Zoom \(zoomPercent) percent")
    }
    private func zoomOption(_ factor:Double)->some View{
        let title="\(Int((factor*100).rounded()))%"
        return Button(title){zoom=factor}
    }
    private func zoomMenuLabel(_ u:CGFloat,percent:Int)->some View{
        let reading="\(percent)%"
        let size:CGFloat=max(9,20*u)
        let ink:Color=pan ? p.selectedInk:p.ink
        let plate=StudioReferencePlate(palette:p,kind:.chip,selected:pan,radius:28*u,line:max(0.55,1.4*u))
        return HStack(spacing:8*u){
            glyph(3,29*u,selected:pan)
            Text(reading).font(.system(size:size,weight:.medium)).foregroundStyle(ink)
            glyph(15,16*u,selected:pan)
        }.lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal,13*u)
            .frame(height:54*u).modifier(plate)
            .frame(minHeight:44).contentShape(Rectangle())
    }
    private func rail(_ u:CGFloat,dense:Bool)->some View{
        GeometryReader{g in
            let count=CGFloat(StudioRailItem.items.count+1)
            let padding=6*u
            let fitted=(g.size.height-padding*2)/count
            let fitAll=dense && fitted>=28
            let row=fitAll ? fitted:max(44,77*u)
            VStack(spacing:0){
                if fitAll{railRows(u,row:row,large:false).padding(padding)}
                else{ScrollView(.vertical,showsIndicators:true){railRows(u,row:row,large:true).padding(padding)}.accessibilityIdentifier("drawing-rail-scroll")}
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
                .modifier(StudioReferencePlate(palette:p,kind:.shell,selected:false,radius:30*u,line:max(0.55,1.25*u)))
                .accessibilityElement(children:.contain).accessibilityIdentifier("drawing-rail")
        }.frame(width:dense ? 112*u:max(49,112*u))
    }

    private func railRows(_ u:CGFloat,row:CGFloat,large:Bool)->some View{
        let items=StudioRailItem.items
        let indices:[Int]=Array(items.indices)
        return VStack(spacing:0){
            ForEach(indices,id:\.self){index in
                railToolButton(items[index],index:index,u:u,row:row,large:large)
            }
            railMoreButton(u,row:row)
        }
    }
    private func railToolButton(_ item:StudioRailItem,index:Int,u:CGFloat,row:CGFloat,large:Bool)->some View{
        let selected=selectedRail==item.id
        let side:CGFloat=large ? max(17,37*u):37*u
        let fontSize:CGFloat=large ? max(10,18*u):max(7.6,18*u)
        let tint:Color=(p.dark || selected) ? .white:p.glyph
        let ink:Color=selected ? p.selectedInk:p.ink
        let traits:AccessibilityTraits=selected ? .isSelected:[]
        return Button{railAction(item)}label:{
            VStack(spacing:3*u){
                StudioIllustration(index:22+index).frame(width:side,height:side).colorMultiply(tint)
                Text(item.title).font(.system(size:fontSize,design:.serif))
                    .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.78)
            }.frame(maxWidth:.infinity,minHeight:row,maxHeight:row).contentShape(Rectangle())
                .background{
                    if selected{
                        Color.clear.modifier(StudioReferencePlate(palette:p,kind:.chip,selected:true,radius:23*u,line:max(0.65,1.4*u),glow:true))
                    }
                }
        }.accessibilityIdentifier("drawing-toolbar-"+item.id)
            .accessibilityLabel(item.title).accessibilityAddTraits(traits)
    }
    private func railMoreButton(_ u:CGFloat,row:CGFloat)->some View{
        Button{library=true;filter = .all;query=""}label:{
            glyph(5,27*u).frame(width:48*u,height:48*u)
                .modifier(StudioReferencePlate(palette:p,kind:.chip,selected:false,radius:25*u,line:max(0.55,1.2*u)))
                .frame(maxWidth:.infinity,minHeight:row,maxHeight:row).contentShape(Rectangle())
        }.accessibilityLabel("Complete tools library").accessibilityIdentifier("drawing-toolbar-more")
    }
    private func brushControls(_ u:CGFloat,dense:Bool)->some View{
        VStack(spacing:6*u){
            Capsule().fill(LinearGradient(colors:[p.outline,p.glyph.opacity(0.55),p.outline],startPoint:.leading,endPoint:.trailing)).frame(width:64*u,height:max(2,4*u)).accessibilityHidden(true)
            if dense{
                HStack(spacing:18*u){
                    brushPreview(u).frame(width:161*u)
                    brushSeparator(u)
                    brushSlider("Size",value:engine.brush.size,range:0.5...512,valueLabel:"\(Int(engine.brush.size.rounded())) px",id:"drawing-brush-size",u:u,logarithmic:true){engine.setBrush(size:$0)}.frame(width:124*u)
                    brushSlider("Opacity",value:engine.brush.opacity,range:0...1,valueLabel:"\(Int((engine.brush.opacity*100).rounded()))%",id:"drawing-brush-opacity",u:u){engine.setBrush(opacity:$0)}.frame(width:132*u)
                    brushSlider("Smoothing",value:engine.brush.smoothing,range:0...1,valueLabel:"\(Int((engine.brush.smoothing*100).rounded()))%",id:"drawing-brush-smoothing",u:u){engine.setBrush(smoothing:$0)}.frame(width:123*u)
                    brushSeparator(u)
                    colourButton(u)
                    referenceButton(11,label:"Save current brush preset",id:"drawing-add-preset",u:u,visualWidth:53,visualHeight:53,slot:54){nameInput="";panel = .presets}
                    referenceButton(12,label:"Colour pick",id:"drawing-colour-pick",u:u,visualWidth:53,visualHeight:53,slot:54,selected:engine.toolId=="color.pick"){activate("color.pick")}
                }.frame(maxWidth:.infinity,minHeight:115*u)
            }else{
                VStack(spacing:8){
                    HStack{brushPreview(u).frame(width:max(62,161*u));Spacer();colourButton(u);referenceButton(11,label:"Save current brush preset",id:"drawing-add-preset",u:u,large:true){nameInput="";panel = .presets};referenceButton(12,label:"Colour pick",id:"drawing-colour-pick",u:u,selected:engine.toolId=="color.pick",large:true){activate("color.pick")}}
                    HStack(spacing:8){
                        brushSlider("Size",value:engine.brush.size,range:0.5...512,valueLabel:"\(Int(engine.brush.size.rounded())) px",id:"drawing-brush-size",u:u,logarithmic:true){engine.setBrush(size:$0)}
                        brushSlider("Opacity",value:engine.brush.opacity,range:0...1,valueLabel:"\(Int((engine.brush.opacity*100).rounded()))%",id:"drawing-brush-opacity",u:u){engine.setBrush(opacity:$0)}
                        brushSlider("Smoothing",value:engine.brush.smoothing,range:0...1,valueLabel:"\(Int((engine.brush.smoothing*100).rounded()))%",id:"drawing-brush-smoothing",u:u){engine.setBrush(smoothing:$0)}
                    }
                }
            }
        }.padding(.horizontal,13*u).padding(.vertical,8*u)
            .modifier(StudioReferencePlate(palette:p,kind:.shell,selected:false,radius:39*u,line:max(0.65,1.5*u)))
            .padding(.leading,14*u).padding(.trailing,15*u)
            .accessibilityElement(children:.contain).accessibilityIdentifier("drawing-brush-panel")
    }
    private func brushPreview(_ u:CGFloat)->some View{
        Button{panel = .brushes}label:{
            VStack(spacing:2*u){
                glyph(10,22*u)
                if let sample=DrawingStudioRenderer.brushPreview(brush:engine.brush,toolId:engine.toolId,dark:p.dark){
                    Image(uiImage:sample).resizable().scaledToFit().frame(height:68*u).accessibilityHidden(true)
                }else{
                    Text(currentTool?.name ?? "Brush").font(.system(size:max(9,20*u),design:.serif)).foregroundStyle(p.secondary).lineLimit(2)
                        .frame(height:68*u)
                }
            }.padding(7*u).frame(maxWidth:.infinity,minHeight:max(44,115*u))
                .modifier(StudioReferencePlate(palette:p,kind:.chrome,selected:false,radius:24*u,line:max(0.55,1.4*u)))
                .contentShape(Rectangle())
        }.accessibilityIdentifier("drawing-brush-preview").accessibilityLabel(currentTool?.name ?? "Brush preview")
    }
    private func brushSeparator(_ u:CGFloat)->some View{Rectangle().fill(p.outline).frame(width:max(0.55,1.3*u),height:72*u).accessibilityHidden(true)}
    private func colourButton(_ u:CGFloat)->some View{
        Button{openColour()}label:{
            Circle().fill(color(engine.brush.color)).overlay(Circle().strokeBorder(p.glyph.opacity(0.75),lineWidth:max(0.7,1.5*u)))
                .padding(4*u).overlay(Circle().strokeBorder(p.glyph,lineWidth:max(1,2.3*u))).frame(width:59*u,height:59*u)
                .frame(minHeight:44).contentShape(Rectangle())
        }.accessibilityLabel("Current pen colour").accessibilityIdentifier("drawing-colour-swatch")
    }
    private func brushSlider(_ title:String,value:Double,range:ClosedRange<Double>,valueLabel:String,id:String,u:CGFloat,logarithmic:Bool=false,onSet:@escaping(Double)->Void)->some View{
        VStack(alignment:.leading,spacing:2*u){
            Text(title).font(.system(size:max(8.2,19*u),design:.serif)).lineLimit(1).minimumScaleFactor(0.82)
            Text(valueLabel).font(.system(size:max(8.3,19*u),design:.serif)).lineLimit(1)
            StudioRatioSlider(palette:p,value:value,bounds:range,title:title,reading:valueLabel,id:id,unit:u,logarithmic:logarithmic,onSet:onSet)
        }.frame(maxWidth:.infinity).accessibilityElement(children:.contain)
    }
    private func familyBar(_ u:CGFloat,dense:Bool)->some View{
        Group{
            if dense{familyRow(u,dense:true)}
            else{ScrollView(.horizontal,showsIndicators:true){familyRow(max(u,0.5),dense:false)}}
        }.padding(7*u).modifier(StudioReferencePlate(palette:p,kind:.shell,selected:false,radius:37*u,line:max(0.55,1.25*u)))
            .padding(.leading,14*u).padding(.trailing,15*u)
            .accessibilityElement(children:.contain).accessibilityIdentifier("drawing-family-rail")
    }

    private func familyRow(_ u:CGFloat,dense:Bool)->some View{
        let widths:[CGFloat]=[165,117,117,119,119,108]
        let families:[String]=DrawingCatalog.families
        let indices:[Int]=Array(families.indices)
        return HStack(spacing:13*u){
            ForEach(indices,id:\.self){index in
                familyButton(families[index],u:u,dense:dense,visualWidth:widths[min(index,widths.count-1)])
            }
            referenceButton(14,label:"Complete tools library",id:"drawing-tools-grid",u:u,visualWidth:56,visualHeight:56,slot:58,large:!dense){library=true;filter = .all;query=""}
        }
    }
    private func familyButton(_ item:String,u:CGFloat,dense:Bool,visualWidth:CGFloat)->some View{
        let selected=family==item
        let size:CGFloat=max(8,19*u)
        let weight:Font.Weight=selected ? .semibold:.regular
        let ink:Color=selected ? p.selectedInk:p.ink
        let hitHeight:CGFloat=dense ? 34:44
        let traits:AccessibilityTraits=selected ? .isSelected:[]
        let plate=StudioReferencePlate(palette:p,kind:.chip,selected:selected,radius:28*u,line:max(0.55,1.35*u),glow:selected)
        return Button{family=item;panel = .brushes}label:{
            HStack(spacing:6*u){
                if item=="Essential"{glyph(13,30*u,selected:selected)}
                Text(item).font(.system(size:size,weight:weight,design:.serif)).lineLimit(1).minimumScaleFactor(0.72)
            }.frame(width:visualWidth*u,height:54*u).foregroundStyle(ink)
                .modifier(plate).frame(minHeight:hitHeight).contentShape(Rectangle())
        }.accessibilityIdentifier("drawing-family-"+item.lowercased()).accessibilityAddTraits(traits)
    }
    // MARK: Complete Tools Library reference geometry
    private func toolsLibrary(_ u:CGFloat,dense:Bool,safeTop:CGFloat)->some View{
        VStack(spacing:0){
            libraryHeader(u,dense:dense).padding(.top,5*u).padding(.bottom,17*u)
            HStack(spacing:14*u){
                glyph(20,30*u)
                TextField("Search tools, brushes, effects, or actions…",text:$query)
                    .font(.system(size:dense ? max(10,21*u):max(14,21*u),design:.serif)).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($librarySearchFocused).accessibilityIdentifier("drawing-search").submitLabel(.search)
                if !query.isEmpty{Button{query=""}label:{Image(systemName:"xmark.circle.fill").foregroundStyle(p.glyph).frame(minHeight:36)}.accessibilityLabel("Clear search")}
                Button{librarySearchFocused=false;panel = .settings}label:{glyph(21,31*u).frame(minWidth:32,minHeight:36)}
                    .accessibilityIdentifier("drawing-search-options").accessibilityLabel("Drawing tool settings")
            }.padding(.horizontal,22*u).frame(minHeight:dense ? max(35,55*u):44)
                .modifier(StudioReferencePlate(palette:p,kind:.chrome,selected:false,radius:29*u,line:max(0.55,1.4*u)))
                .padding(.horizontal,30*u).padding(.bottom,19*u)
            filterBar(u,dense:dense).padding(.bottom,22*u)
            ScrollView{
                VStack(alignment:.leading,spacing:12*u){
                    if !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                        let matches=DrawingCatalog.tools.filter{toolMatches($0)}
                        sectionTitle("Search results",glyphID:20,u:u)
                        if matches.isEmpty{emptyCaption("No matching tools. Try a tool or category name.")}
                        else{toolList(matches)}
                    } else {
                        switch filter{
                        case .all:
                            libraryHighlights(u,dense:dense)
                            sectionTitle("Tool Categories",glyphID:29,u:u).padding(.top,4*u).padding(.horizontal,14*u)
                            categoryGrid(u,dense:dense).padding(.horizontal,14*u)
                        case .recent:
                            sectionTitle("Recent Tools",glyphID:27,u:u)
                            if recentTools.isEmpty{emptyCaption("Use a drawing tool and it will appear here.")}else{toolList(recentTools)}
                        case .favourites:
                            sectionTitle("Favourites",glyphID:28,u:u)
                            if favoriteTools.isEmpty{emptyCaption("Tap a tool's star to make it a favourite.")}else{toolList(favoriteTools)}
                        case .custom:presetRows
                        case .packs:
                            sectionTitle("Brush Packs",glyphID:26,u:u)
                            ForEach(DrawingCatalog.families,id:\.self){group in brushPackRow(group,u:u)}
                        }
                    }
                }.padding(.leading,11*u).padding(.trailing,9*u).padding(.bottom,20*u)
            }.accessibilityIdentifier("drawing-library-scroll")
                .scrollDismissesKeyboard(.interactively)
            libraryFooter(u,dense:dense)
        }
        .background(alignment:.topTrailing){
            Image("drawing_library_canopy").resizable().scaledToFit().frame(width:234*u,height:81*u).offset(x:-249*u,y:-min(safeTop,56*u)).opacity(p.dark ? 0.94:0.65).allowsHitTesting(false).accessibilityHidden(true)
        }
        .background(alignment:.bottomLeading){
            Image("drawing_library_leaves_left").resizable().scaledToFit().frame(width:166*u,height:154*u).offset(x:-3*u,y:-79*u).opacity(p.dark ? 0.86:0.55).allowsHitTesting(false).accessibilityHidden(true)
        }
        .background(alignment:.bottomTrailing){
            Image("drawing_library_leaves_right").resizable().scaledToFit().frame(width:163*u,height:160*u).offset(x:0,y:-79*u).opacity(p.dark ? 0.86:0.55).allowsHitTesting(false).accessibilityHidden(true)
        }.accessibilityIdentifier("drawing-library")
    }

    private func brushPackRow(_ group:String,u:CGFloat)->some View{
        let count=DrawingCatalog.brushTools(group).count
        return Button{family=group;panel = .brushes}label:{
            HStack{
                glyph(13,28*u)
                VStack(alignment:.leading){
                    Text(group).font(.system(.headline,design:.serif))
                    Text("\(count) built-in tools").font(.caption).foregroundStyle(p.secondary)
                }
                Spacer()
                glyph(37,16*u)
            }.padding(11).modifier(StudioSurface(palette:p,selected:family==group,radius:10))
        }.accessibilityIdentifier("drawing-pack-"+group.lowercased())
    }
    private func libraryBrand(_ u:CGFloat,large:Bool=false)->some View{
        HStack(spacing:9*u){
            StudioIllustration(index:21).frame(width:63*u,height:70*u)
            VStack(alignment:.leading,spacing:2*u){
                Text("Grapsee Drawing Studio").font(.system(size:large ? max(17,35*u):35*u,weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.83)
                Text("Complete Tools Library").font(.system(size:large ? max(12,23*u):23*u,design:.serif)).lineLimit(1).minimumScaleFactor(0.84)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.accessibilityElement(children:.combine)
    }
    private func libraryHeader(_ u:CGFloat,dense:Bool)->some View{
        let h=dense ? max(36,72*u):44
        return Group{
            if dense{
                ZStack(alignment:.topLeading){
                    referenceButton(16,label:"Return to canvas",id:"drawing-library-back",u:u,visualWidth:56,visualHeight:55,slot:70){library=false}.position(x:55*u,y:h/2)
                    libraryBrand(u).frame(width:580*u,height:h,alignment:.leading).position(x:390*u,y:h/2)
                    referenceButton(17,label:"Favourites",id:"drawing-library-favourites",u:u,visualWidth:56,visualHeight:55,slot:68,selected:filter == .favourites){filter = .favourites;query="";librarySearchFocused=false}.position(x:732*u,y:h/2)
                    referenceButton(18,label:"Focus drawing canvas",id:"drawing-library-focus",u:u,visualWidth:56,visualHeight:55,slot:68){library=false;focusCanvas=true}.position(x:805*u,y:h/2)
                    referenceButton(19,label:"Drawing settings",id:"drawing-library-settings",u:u,visualWidth:56,visualHeight:55,slot:68){panel = .settings}.position(x:880*u,y:h/2)
                }.frame(width:934*u,height:h)
            }else{
                VStack(spacing:4){
                    HStack{referenceButton(16,label:"Return to canvas",id:"drawing-library-back",u:u,large:true){library=false};libraryBrand(u,large:true)}
                    HStack{Spacer();referenceButton(17,label:"Favourites",id:"drawing-library-favourites",u:u,selected:filter == .favourites,large:true){filter = .favourites;query=""};referenceButton(18,label:"Focus drawing canvas",id:"drawing-library-focus",u:u,large:true){library=false;focusCanvas=true};referenceButton(19,label:"Drawing settings",id:"drawing-library-settings",u:u,large:true){panel = .settings}}
                }.padding(.horizontal,12)
            }
        }
    }
    private func filterBar(_ u:CGFloat,dense:Bool)->some View{
        Group{
            if dense{filterRow(u,dense:true)}
            else{ScrollView(.horizontal,showsIndicators:true){filterRow(max(u,0.52),dense:false)}}
        }.padding(.horizontal,27*u).accessibilityElement(children:.contain).accessibilityIdentifier("drawing-library-filters")
    }

    private func filterRow(_ u:CGFloat,dense:Bool)->some View{
        let widths:[CGFloat]=[173,157,190,158,140]
        let options:[StudioFilter]=StudioFilter.allCases
        let indices:[Int]=Array(options.indices)
        return HStack(spacing:14*u){
            ForEach(indices,id:\.self){index in
                filterButton(options[index],index:index,u:u,dense:dense,visualWidth:widths[index])
            }
        }
    }
    private func filterButton(_ option:StudioFilter,index:Int,u:CGFloat,dense:Bool,visualWidth:CGFloat)->some View{
        let selected=filter==option
        let size:CGFloat=max(8.6,20*u)
        let ink:Color=selected ? p.selectedInk:p.ink
        let traits:AccessibilityTraits=selected ? .isSelected:[]
        let hitHeight:CGFloat=dense ? 34:44
        let plate=StudioReferencePlate(palette:p,kind:.chip,selected:selected,radius:29*u,line:max(0.55,1.35*u),glow:selected)
        return Button{filter=option;query="";librarySearchFocused=false}label:{
            HStack(spacing:9*u){
                glyph(22+index,30*u,selected:selected)
                Text(option.name).font(.system(size:size,design:.serif)).lineLimit(1).minimumScaleFactor(0.82)
            }.frame(width:visualWidth*u,height:54*u).foregroundStyle(ink)
                .modifier(plate).frame(minHeight:hitHeight).contentShape(Rectangle())
        }.accessibilityIdentifier("drawing-filter-"+option.rawValue).accessibilityAddTraits(traits)
    }
    private var recentTools:[DrawingTool]{engine.document.recent.compactMap{DrawingCatalog.find($0)}}
    private var favoriteTools:[DrawingTool]{engine.document.favorites.compactMap{DrawingCatalog.find($0)}}
    private var suggestedTools:[DrawingTool]{
        ["paint.watercolour","layer.manage","select.rect","transform.move","color.pick"].compactMap{DrawingCatalog.find($0)}
    }
    private func libraryHighlights(_ u:CGFloat,dense:Bool)->some View{
        let useSuggestions=recentTools.isEmpty
        let recent=useSuggestions ? suggestedTools:Array(recentTools.prefix(5))
        return Group{
            if dense{
                HStack(alignment:.top,spacing:18*u){
                    highlightGroup("Recent Tools",glyphID:27,tools:recent,destination:.recent,u:u,width:527*u,suggestions:useSuggestions)
                    highlightGroup("Favourites",glyphID:28,tools:Array(favoriteTools.prefix(4)),destination:.favourites,u:u,width:369*u,suggestions:false)
                }
            }else{
                VStack(spacing:8){
                    highlightGroup("Recent Tools",glyphID:27,tools:recent,destination:.recent,u:max(u,0.5),width:nil,suggestions:useSuggestions)
                    highlightGroup("Favourites",glyphID:28,tools:Array(favoriteTools.prefix(4)),destination:.favourites,u:max(u,0.5),width:nil,suggestions:false)
                }
            }
        }
    }
    private func shelfImage(_ tool:DrawingTool,_ u:CGFloat)->some View{
        let assets=["paint.watercolour":"drawing_shelf_watercolour","layer.manage":"drawing_shelf_layers","select.rect":"drawing_shelf_selection","transform.move":"drawing_shelf_transform","color.pick":"drawing_shelf_colour_pick","pencil.sketch":"drawing_shelf_sketch","paint.oil":"drawing_shelf_oil","texture.grain":"drawing_shelf_texture","stamp.flower":"drawing_shelf_stamp"]
        return Group{
            if let name=assets[tool.id]{Image(name).resizable().scaledToFit().accessibilityHidden(true)}
            else{StudioIllustration(index:artIndex(tool.categoryId))}
        }.frame(width:64*u,height:52*u)
    }
    private func shelfLabel(_ tool:DrawingTool)->String{
        ["select.rect":"Selection","transform.move":"Transform","color.pick":"Colour Pick","texture.grain":"Texture","stamp.flower":"Stamp"][tool.id] ?? tool.name
    }

    private func highlightGroup(_ title:String,glyphID:Int,tools:[DrawingTool],destination:StudioFilter,u:CGFloat,width:CGFloat?,suggestions:Bool)->some View{
        let cardWidth:CGFloat=destination == .recent ? 87:76
        let maximumWidth:CGFloat?=width == nil ? .infinity:nil
        let identifier:String=destination == .recent ? "drawing-library-recent-shelf":"drawing-library-favourites-shelf"
        let plate=StudioReferencePlate(palette:p,kind:.shell,selected:false,radius:16*u,line:max(0.5,1.3*u))
        return VStack(alignment:.leading,spacing:9*u){
            highlightHeader(title,glyphID:glyphID,destination:destination,u:u,suggestions:suggestions)
            if tools.isEmpty{
                highlightEmpty(destination,u:u)
            }else{
                highlightTiles(tools,destination:destination,u:u,cardWidth:cardWidth,suggestions:suggestions)
            }
        }.padding(13*u).frame(width:width,alignment:.topLeading)
            .frame(maxWidth:maximumWidth,minHeight:168*u,alignment:.topLeading)
            .modifier(plate).accessibilityElement(children:.contain).accessibilityIdentifier(identifier)
    }
    private func highlightHeader(_ title:String,glyphID:Int,destination:StudioFilter,u:CGFloat,suggestions:Bool)->some View{
        HStack(spacing:7*u){
            glyph(glyphID,29*u)
            Text(title).font(.system(size:max(9.8,23*u),weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.83)
            if suggestions{
                Text("Try these").font(.system(size:max(7,13*u))).foregroundStyle(p.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength:3*u)
            Button{filter=destination;query="";librarySearchFocused=false}label:{
                HStack(spacing:5*u){
                    Text("View All").font(.system(size:max(7,16*u)))
                    glyph(37,13*u)
                }
            }.accessibilityIdentifier("drawing-view-"+destination.rawValue)
        }.frame(minHeight:32*u)
    }
    private func highlightEmpty(_ destination:StudioFilter,u:CGFloat)->some View{
        let text=destination == .recent ? "Use a tool first.":"Star tools to keep them handy."
        return Text(text).font(.system(size:max(8,18*u),design:.serif)).foregroundStyle(p.secondary)
            .frame(maxWidth:.infinity,minHeight:95*u,alignment:.leading)
    }
    private func highlightTiles(_ tools:[DrawingTool],destination:StudioFilter,u:CGFloat,cardWidth:CGFloat,suggestions:Bool)->some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:12*u){
                ForEach(tools,id:\.id){tool in
                    highlightTile(tool,destination:destination,u:u,cardWidth:cardWidth,suggestions:suggestions)
                }
            }
        }
    }
    private func highlightTile(_ tool:DrawingTool,destination:StudioFilter,u:CGFloat,cardWidth:CGFloat,suggestions:Bool)->some View{
        let nominalSize:CGFloat=(tool.id=="paint.watercolour" || tool.id=="pencil.sketch") ? 13.5:14.5
        let size:CGFloat=max(7.2,nominalSize*u)
        let identifier="drawing-"+(suggestions ? "suggested":destination.rawValue)+"-"+tool.id
        let plate=StudioReferencePlate(palette:p,kind:.card,selected:false,radius:16*u,line:max(0.5,1.1*u))
        return Button{activate(tool.id)}label:{
            VStack(spacing:5*u){
                shelfImage(tool,u)
                Text(shelfLabel(tool)).font(.system(size:size,design:.serif))
                    .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.62)
                    .padding(.horizontal,3*u).frame(maxWidth:.infinity)
            }.frame(width:cardWidth*u,height:95*u).modifier(plate).contentShape(Rectangle())
        }.accessibilityIdentifier(identifier).accessibilityLabel(tool.name)
    }
    private func sectionTitle(_ title:String,glyphID:Int,u:CGFloat)->some View{
        HStack(spacing:11*u){glyph(glyphID,27*u);Text(title).font(.system(size:max(12,28*u),weight:.semibold,design:.serif));Spacer()}.padding(.vertical,3*u)
    }

    private func categoryGrid(_ u:CGFloat,dense:Bool)->some View{
        let categories:[DrawingCategory]=DrawingCatalog.categories
        let pairIndices:[Int]=Array(stride(from:0,to:categories.count,by:2))
        return VStack(spacing:8*u){
            if dense{
                ForEach(pairIndices,id:\.self){index in categoryPair(categories,index:index,u:u)}
            }else{
                ForEach(categories,id:\.id){category in categoryCard(category,u,dense:false)}
            }
        }
    }
    private func categoryPair(_ categories:[DrawingCategory],index:Int,u:CGFloat)->some View{
        HStack(spacing:15*u){
            categoryCard(categories[index],u,dense:true)
            if index+1<categories.count{categoryCard(categories[index+1],u,dense:true)}
        }
    }
    private func categoryCard(_ category:DrawingCategory,_ u:CGFloat,dense:Bool)->some View{
        Button{activeCategory=category.id;panel = .category;librarySearchFocused=false}label:{
            HStack(spacing:14*u){
                StudioIllustration(index:artIndex(category.id)).frame(width:78*u,height:60*u)
                VStack(alignment:.leading,spacing:4*u){
                    Text(category.name).font(.system(size:dense ? max(10,25*u):max(14,25*u),weight:.semibold,design:.serif))
                        .lineLimit(dense ? 1:2).minimumScaleFactor(dense ? 0.72:0.9)
                    Text(category.description).font(.system(size:dense ? max(7.2,16.5*u):max(11,16.5*u)))
                        .foregroundStyle(p.dark ? p.ink.opacity(0.92):p.secondary).lineLimit(dense ? 1:3).minimumScaleFactor(dense ? 0.70:0.88)
                }.frame(maxWidth:.infinity,alignment:.leading)
                glyph(30,26*u).frame(width:18*u,height:26*u)
            }.padding(.leading,15*u).padding(.trailing,13*u)
                .frame(maxWidth:.infinity,minHeight:dense ? max(31,75*u):52,maxHeight:dense ? max(31,75*u):nil)
                .modifier(StudioReferencePlate(palette:p,kind:.card,selected:false,radius:13*u,line:max(0.5,1.1*u)))
                .contentShape(Rectangle())
        }.accessibilityIdentifier("drawing-category-"+category.id).accessibilityLabel(category.name).accessibilityHint(category.description)
    }

    private func libraryFooter(_ u:CGFloat,dense:Bool)->some View{
        let tabs:[StudioTab]=StudioTab.allCases
        let indices:[Int]=Array(tabs.indices)
        let plate=StudioReferencePlate(palette:p,kind:.shell,selected:false,radius:40*u,line:max(0.55,1.35*u))
        return HStack(spacing:0){
            ForEach(indices,id:\.self){index in
                footerButton(tabs[index],index:index,u:u,dense:dense)
                if index<tabs.count-1{
                    Rectangle().fill(p.outline.opacity(0.36)).frame(width:0.5,height:65*u)
                }
            }
        }.padding(.horizontal,14*u).padding(.vertical,9*u)
            .modifier(plate).accessibilityElement(children:.contain).accessibilityIdentifier("drawing-library-footer")
    }
    private func footerButton(_ tab:StudioTab,index:Int,u:CGFloat,dense:Bool)->some View{
        let selected=tab == .tools
        let size:CGFloat=dense ? max(9,20*u):max(12,20*u)
        let ink:Color=selected ? p.selectedInk:p.ink
        let traits:AccessibilityTraits=selected ? .isSelected:[]
        return Button{chooseStudioTab(tab)}label:{
            VStack(spacing:6*u){
                glyph(31+index,39*u,selected:selected)
                Text(tab.name).font(.system(size:size,design:.serif)).foregroundStyle(ink)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:max(44,84*u))
                .background{
                    if selected{
                        Color.clear.modifier(StudioReferencePlate(palette:p,kind:.chip,selected:true,radius:20*u,line:max(0.55,1.25*u)))
                    }
                }.contentShape(Rectangle())
        }.accessibilityIdentifier("drawing-tab-"+tab.rawValue).accessibilityAddTraits(traits)
    }
    private func chooseStudioTab(_ tab:StudioTab){
        librarySearchFocused=false
        switch tab{
        case .canvas:library=false
        case .tools:filter = .all;query=""
        case .brushes:panel = .brushes
        case .layers:panel = .layers
        case .colour:openColour()
        case .settings:panel = .settings
        }
    }
    private func artIndex(_ category:String)->Int {
        let ids=["pencils","ink","painting","textured","erasing","colour","shapes","vector","selection","layers","transform","guides","canvas","text","diagrams","effects","materials","stylus","animation","import-export","presets"]
        return ids.firstIndex(of:category) ?? 0
    }
    private func toolMatches(_ tool:DrawingTool)->Bool {
        let text=(tool.name+" "+tool.description+" "+tool.family+" "+(DrawingCatalog.categories.first(where:{$0.id==tool.categoryId})?.name ?? ""))
        return text.localizedCaseInsensitiveContains(query.trimmingCharacters(in:.whitespacesAndNewlines))
    }
    private func toolList(_ tools:[DrawingTool])->some View{
        VStack(spacing:7){ForEach(tools,id:\.id){tool in toolRow(tool)}}
    }
    private func toolRow(_ tool:DrawingTool)->some View {
        HStack(spacing:8){
            Button{activate(tool.id)}label:{
                HStack(spacing:10){
                    StudioIllustration(index:artIndex(tool.categoryId)).frame(width:38,height:38)
                    VStack(alignment:.leading,spacing:3){Text(tool.name).font(.system(.headline,design:.serif));Text(tool.description).font(.caption).foregroundStyle(p.secondary).lineLimit(3)}
                    Spacer(minLength:2)
                    if engine.toolId==tool.id{Image(systemName:"checkmark.circle.fill").foregroundStyle(p.selected)}
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(p.glyph)
                }.contentShape(Rectangle())
            }.accessibilityIdentifier("drawing-tool-"+tool.id)
            Button{engine.toggleFavorite(tool.id)}label:{Image(systemName:engine.document.favorites.contains(tool.id) ? "star.fill":"star").foregroundStyle(p.glyph).frame(width:36,height:44)}.accessibilityIdentifier("drawing-favourite-"+tool.id).accessibilityLabel(engine.document.favorites.contains(tool.id) ? "Remove from favourites":"Add to favourites")
        }.padding(8).modifier(StudioSurface(palette:p,selected:engine.toolId==tool.id,radius:12))
    }

    // MARK: Accessible custom panels
    private func panelOverlay(_ current:StudioPanel)->some View{
        GeometryReader{g in
            ZStack(alignment:.bottom){
                Color.black.opacity(0.47).ignoresSafeArea().onTapGesture{dismissPanel()}.accessibilityHidden(true)
                VStack(alignment:.leading,spacing:11){
                    HStack{
                        Text(panelTitle(current)).font(.system(size:21,weight:.semibold,design:.serif)).foregroundStyle(p.ink)
                        Spacer();Button{dismissPanel()}label:{Image(systemName:"xmark").frame(width:44,height:44).foregroundStyle(p.glyph)}.accessibilityIdentifier("drawing-panel-close").accessibilityLabel("Close panel")
                    }
                    ScrollView { VStack(alignment:.leading,spacing:10){panelContent(current)} }
                        .accessibilityIdentifier("drawing-panel-scroll")
                }.padding(16).frame(maxWidth:620,maxHeight:min(g.size.height*0.84,640),alignment:.topLeading)
                    .modifier(StudioSurface(palette:p,selected:false,radius:23)).padding(8)
                    .accessibilityIdentifier("drawing-panel-"+current.rawValue)
                    .accessibilityAddTraits(.isModal)
            }
        }
    }
    private func panelTitle(_ current:StudioPanel)->String{
        switch current {
        case .more:return "Drawing options"
        case .rename:return "Drawing title"
        case .category:return DrawingCatalog.categories.first(where:{$0.id==activeCategory})?.name ?? "Tools"
        case .brushes:return "\(family) brushes"
        case .shapes:return "Shapes & geometry"
        case .layers:return "Layers & compositing"
        case .groups:return "Layer groups"
        case .colour:return "Colour studio"
        case .guides:return "Rulers & guides"
        case .text:return "Text & typography"
        case .transform:return "Transform & alignment"
        case .anchors:return "Path anchors"
        case .settings:return "Studio settings"
        case .canvas:return "Canvas & paper"
        case .export:return "Import & export"
        case .exportPreview:return "Export preview"
        case .docs:return "Saved drawings"
        case .presets:return "Custom presets"
        case .frames:return "Animation frames"
        case .playback:return "Animation preview"
        case .confirmClose:return "Unsaved drawing"
        case .confirmNew:return "Start a new drawing?"
        case .confirmOpen:return "Open another drawing?"
        case .confirmImport:return "Open imported project?"
        case .confirmDeleteLayer:return "Delete this layer?"
        case .confirmDeleteFrame:return "Delete this frame?"
        }
    }
    @ViewBuilder private func panelContent(_ current:StudioPanel)->some View {
        switch current{
        case .more: moreRows
        case .rename:
            TextField("Drawing title",text:$nameInput).textFieldStyle(.roundedBorder).accessibilityIdentifier("drawing-title-field")
            actionRow("Apply title","checkmark",id:"drawing-title-apply"){let title=nameInput.trimmingCharacters(in:.whitespacesAndNewlines);engine.setTitle(title.isEmpty ? "Untitled Drawing":String(title.prefix(120)));dismissPanel()}
        case .category:
            if let category=DrawingCatalog.categories.first(where:{$0.id==activeCategory}){Text(category.description).font(.subheadline).foregroundStyle(p.secondary)}
            toolList(DrawingCatalog.tools.filter{$0.categoryId==activeCategory})
            if activeCategory=="import-export"{
                Text("PSD opens the flattened RGB/RGBA 8-bit raw or PackBits composite, not editable Photoshop layers. Basic SVG import accepts local shapes, paths, fills and strokes; unsupported SVG constructs are rejected. SVG export may mix vector and raster content.").font(.caption).foregroundStyle(p.secondary)
            }
            if activeCategory=="effects"{emptyCaption("These effects run locally. AI enhancement is not part of the current tools.")}
            if activeCategory=="selection"{emptyCaption("Select by area, lasso or colour; create or remove a clipping mask on the active layer.")}
            if activeCategory=="transform"{emptyCaption("Move, scale, rotate, flip, centre and skew selected artwork. Full mesh deformation is not represented as skew.")}
            if activeCategory=="vector"{emptyCaption("Draw editable paths, move actual anchors and transform selected objects.")}
            if activeCategory=="text"{emptyCaption("Insert serif, sans, bold, italic and curved text; transform it on the canvas.")}
        case .brushes:
            ScrollView(.horizontal,showsIndicators:false){HStack{ForEach(DrawingCatalog.families,id:\.self){item in Button(item){family=item}.padding(8).modifier(StudioSurface(palette:p,selected:item==family,radius:15))}}}
            let actualBrushes=DrawingCatalog.brushTools(family)
            if actualBrushes.isEmpty{emptyCaption("This brush pack has no available tools.")}
            else{toolList(actualBrushes)}
        case .shapes: toolList(DrawingCatalog.tools.filter{$0.categoryId=="shapes" || $0.categoryId=="vector" || $0.categoryId=="diagrams"})
        case .layers: layerRows
        case .groups: groupRows
        case .colour: colourRows
        case .guides: guidesRows
        case .text:
            TextField("Text to place on the canvas",text:$textInput,axis:.vertical).lineLimit(2...5).textFieldStyle(.roundedBorder).accessibilityIdentifier("drawing-text-input")
            Picker("Font",selection:$textStyle){ForEach(["serif","sans","bold","italic","curve"],id:\.self){Text($0.capitalized).tag($0)}}.pickerStyle(.segmented)
            actionRow("Insert text","textformat",id:"drawing-insert-text",disabled:textInput.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty){guard engine.insertText(String(textInput.prefix(4000)),fontStyle:textStyle) else{error="Text could not be inserted. Unlock and show the active layer.";return};library=false;dismissPanel()}
        case .transform: transformRows
        case .anchors: anchorRows
        case .settings: settingRows
        case .canvas: paperRows
        case .export: exportRows
        case .exportPreview: exportPreviewRows
        case .docs:
            if savedItems.isEmpty{emptyCaption("Saved drawings appear here after you save them.")}
            ForEach(savedItems){item in
                actionRow(item.document.title,"doc.richtext",id:"drawing-document-"+item.document.id){pendingOpen=item;if dirty{panel = .confirmOpen}else{openPending()}}
            }
        case .presets: presetRows
        case .frames: frameRows
        case .playback: playbackRows
        case .confirmClose:
            Text("Save your changes before leaving, or discard only the unsaved changes.")
            actionRow("Save and close","square.and.arrow.down",id:"drawing-save-close"){dismissPanel();save(closeAfter:true)}
            actionRow("Discard unsaved changes","trash",id:"drawing-discard-close"){onClose()}
            actionRow("Keep drawing","arrow.uturn.backward",id:"drawing-cancel-close"){dismissPanel()}
        case .confirmNew:
            Text("Save the current drawing or discard its unsaved changes before opening a blank canvas.")
            actionRow("Save and create new","square.and.arrow.down",id:"drawing-save-new"){dismissPanel();save(newAfter:true)}
            actionRow("Discard and create new","plus",id:"drawing-discard-new"){newDocument()}
            actionRow("Cancel","xmark",id:"drawing-cancel-new"){dismissPanel()}
        case .confirmOpen:
            Text("The current drawing has unsaved changes.")
            actionRow("Save and open","square.and.arrow.down",id:"drawing-save-open"){dismissPanel();save(openAfter:true)}
            actionRow("Discard and open","doc",id:"drawing-discard-open"){openPending()}
            actionRow("Cancel","xmark",id:"drawing-cancel-open"){pendingOpen=nil;dismissPanel()}
        case .confirmImport:
            Text("Open the imported project as a separate editable drawing. Its original file will not change.")
            actionRow("Save and open imported drawing","square.and.arrow.down",id:"drawing-save-import"){dismissPanel();save(importAfter:true)}
            actionRow("Discard and open imported drawing","doc",id:"drawing-discard-import"){openImported()}
            actionRow("Cancel","xmark",id:"drawing-cancel-import"){pendingImported=nil;dismissPanel()}
        case .confirmDeleteLayer:
            Text("Only this layer and its contents will be removed from the drawing. Undo is available.")
            actionRow("Delete layer","trash",id:"drawing-delete-layer-confirm"){if let deleteID{check(engine.removeLayer(deleteID),"Unlock the layer before removing it.")};deleteID=nil;panel = .layers}
        case .confirmDeleteFrame:
            Text("Only this animation frame and its contents will be removed. Undo is available.")
            actionRow("Delete frame","trash",id:"drawing-delete-frame-confirm"){if let deleteID{engine.removeFrame(deleteID)};deleteID=nil;panel = .frames}
        }
    }
    private var moreRows:some View{
        VStack(spacing:8){
            actionRow("Saved drawings","folder",id:"drawing-documents"){loadSavedDrawings()}
            actionRow("New blank drawing","plus.square",id:"drawing-new"){if dirty{panel = .confirmNew}else{newDocument()}}
            actionRow("Complete tools library","square.grid.2x2",id:"drawing-open-library"){dismissPanel();library=true;filter = .all}
            actionRow("Rename","pencil.line",id:"drawing-rename"){openRename()}
            actionRow("Import & export","square.and.arrow.up",id:"drawing-export"){panel = .export}
            actionRow("Canvas & paper","doc",id:"drawing-paper"){openPaper()}
            actionRow("Animation frames","film",id:"drawing-animation"){panel = .frames}
            actionRow("Settings","gearshape",id:"drawing-settings"){panel = .settings}
            actionRow("Focus canvas","viewfinder",id:"drawing-focus"){dismissPanel();library=false;focusCanvas=true}
        }
    }
    private var layerRows:some View{
        VStack(alignment:.leading,spacing:8){
            actionRow("Add layer","plus.square",id:"drawing-layer-add",disabled:(activeFrame?.layers.count ?? 0)>=24){check(engine.addLayer("Layer \((activeFrame?.layers.count ?? 0)+1)"),"A new layer could not be created.")}
            actionRow("Duplicate selected layer","plus.square.on.square",id:"drawing-layer-duplicate",disabled:(activeFrame?.layers.count ?? 0)>=24){check(engine.duplicateLayer(),"This layer could not be duplicated.")}
            actionRow("Layer groups","square.stack.3d.up",id:"drawing-layer-groups"){groupInput=activeLayer?.group ?? "";panel = .groups}
            if let frame=activeFrame{
                ForEach(Array(frame.layers.enumerated().reversed()),id:\.element.id){indexed in
                    let index=indexed.offset,layer=indexed.element
                    VStack(alignment:.leading,spacing:7){
                        HStack{
                            Button{engine.selectLayer(layer.id)}label:{HStack{Image(systemName:layer.id==engine.document.activeLayerId ? "checkmark.circle.fill":"square.3.layers.3d");VStack(alignment:.leading,spacing:3){Text(layer.name).font(.headline);if !layer.group.isEmpty{Text(layer.group).font(.caption).foregroundStyle(p.secondary)};if !layer.mask.isEmpty{Text("Masked").font(.caption).foregroundStyle(p.secondary)}};Spacer()}.frame(minHeight:44)}.accessibilityIdentifier("drawing-layer-select-"+layer.id)
                            Button{engine.setLayer(layer.id,visible:!layer.visible)}label:{Image(systemName:layer.visible ? "eye":"eye.slash").frame(width:40,height:44)}.accessibilityLabel(layer.visible ? "Hide layer":"Show layer")
                            Button{engine.setLayer(layer.id,locked:!layer.locked)}label:{Image(systemName:layer.locked ? "lock":"lock.open").frame(width:40,height:44)}.accessibilityLabel(layer.locked ? "Unlock layer":"Lock layer")
                        }
                        if layer.id==engine.document.activeLayerId{
                            TextField("Layer name",text:Binding(get:{activeLayer?.name ?? layer.name},set:{engine.setLayer(layer.id,name:String($0.prefix(80)))})).textFieldStyle(.roundedBorder)
                            Text("Opacity \(Int(layer.opacity*100))%").font(.caption)
                            Slider(value:Binding(get:{activeLayer?.opacity ?? layer.opacity},set:{engine.setLayer(layer.id,opacity:$0)}),in:0...1).accessibilityIdentifier("drawing-layer-opacity")
                            Menu{ForEach(["normal","multiply","screen","overlay","darken","lighten"],id:\.self){mode in Button(mode.capitalized){engine.setLayer(layer.id,blendMode:mode)}}}label:{Label("Blend: "+layer.blendMode.capitalized,systemImage:"circle.lefthalf.filled")}.accessibilityIdentifier("drawing-layer-blend")
                            if !layer.mask.isEmpty{
                                actionRow("Remove clipping mask","circle.dashed",id:"drawing-layer-unmask"){check(engine.clearLayerMask(),"Unlock the layer before removing its mask.")}
                            }
                            HStack{
                                actionRow("Up","arrow.up",id:"drawing-layer-up",disabled:index==frame.layers.count-1){engine.reorderLayer(layer.id,index:index+1)}
                                actionRow("Down","arrow.down",id:"drawing-layer-down",disabled:index==0){engine.reorderLayer(layer.id,index:index-1)}
                                actionRow("Delete","trash",id:"drawing-layer-delete",disabled:frame.layers.count<=1 || layer.locked){deleteID=layer.id;panel = .confirmDeleteLayer}
                            }
                        }
                    }.padding(8).modifier(StudioSurface(palette:p,selected:layer.id==engine.document.activeLayerId,radius:10))
                }
            }
        }
    }
    private var groupRows:some View{
        VStack(alignment:.leading,spacing:10){
            if let layer=activeLayer{
                Text("Assign the active layer to a named group. Reuse a group name to group multiple layers.").font(.caption).foregroundStyle(p.secondary)
                TextField("Group name",text:$groupInput).textFieldStyle(.roundedBorder).accessibilityIdentifier("drawing-layer-group-name")
                actionRow("Apply group","checkmark",id:"drawing-layer-group-apply"){check(engine.setLayerGroup(layer.id,group:groupInput),"The layer group could not be updated.")}
                actionRow("Remove layer from group","xmark.circle",id:"drawing-layer-group-remove",disabled:layer.group.isEmpty){check(engine.setLayerGroup(layer.id,group:""),"The layer could not be ungrouped.");groupInput=""}
            }
            let groups=Set(activeFrame?.layers.map{$0.group}.filter{!$0.isEmpty} ?? []).sorted()
            ForEach(groups,id:\.self){group in
                let visible=activeFrame?.layers.contains(where:{$0.group==group && $0.visible}) ?? false
                actionRow((visible ? "Hide group ":"Show group ")+group,visible ? "eye.slash":"eye",id:"drawing-group-visibility-"+group){
                    check(engine.setGroupVisibility(group,visible:!visible),"The group's visibility could not be changed.")
                }
            }
        }
    }
    private var anchorPaths:[DrawingObject]{activeLayer?.objects.filter{$0.kind=="path"} ?? []}
    private var anchorRows:some View{
        VStack(alignment:.leading,spacing:9){
            if anchorPaths.isEmpty{emptyCaption("Draw a pen path on the active layer first.");actionRow("Draw pen path","pencil.tip",id:"drawing-anchor-create-path"){activate("path.pen")}}
            else{
                ForEach(Array(anchorPaths.enumerated()),id:\.element.id){entry in
                    actionRow("Path \(entry.offset+1) • \(entry.element.points.count) anchors",entry.element.id==anchorObjectID ? "checkmark.circle.fill":"point.topleft.down.curvedto.point.bottomright.up",id:"drawing-anchor-path-"+entry.element.id){chooseAnchorPath(entry.element)}
                }
                if let path=anchorPaths.first(where:{$0.id==anchorObjectID}),!path.points.isEmpty{
                    Stepper("Anchor \(anchorIndex+1) of \(path.points.count)",value:Binding(get:{min(anchorIndex,path.points.count-1)},set:{index in anchorIndex=index;let point=path.points[index];anchorX=point.x;anchorY=point.y}),in:0...max(0,path.points.count-1)).accessibilityIdentifier("drawing-anchor-index")
                    Text("X \(Int(anchorX*100))%").font(.caption);Slider(value:$anchorX,in:0...1).accessibilityIdentifier("drawing-anchor-x")
                    Text("Y \(Int(anchorY*100))%").font(.caption);Slider(value:$anchorY,in:0...1).accessibilityIdentifier("drawing-anchor-y")
                    actionRow("Move anchor","checkmark",id:"drawing-anchor-apply"){
                        guard path.points.indices.contains(anchorIndex) else{return}
                        let old=path.points[anchorIndex]
                        check(engine.moveAnchor(path.id,index:anchorIndex,to:DrawingPoint(x:anchorX,y:anchorY,pressure:old.pressure,tilt:old.tilt)),"The selected anchor could not be moved.")
                    }
                }
            }
        }
    }
    private func chooseAnchorPath(_ path:DrawingObject){guard let point=path.points.first else{return};anchorObjectID=path.id;anchorIndex=0;anchorX=point.x;anchorY=point.y}
    private var colourRows:some View{
        VStack(alignment:.leading,spacing:10){
            ColorPicker("Pen colour",selection:$currentColour,supportsOpacity:false).accessibilityIdentifier("drawing-pen-colour")
                .onChange(of:currentColour){value in engine.setBrush(color:hex(value))}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:6),spacing:8){
                ForEach(["#F5E8C8","#657329","#313C19","#C8A04B","#BB795D","#A9414C","#343A50","#367795","#498B86","#A377B1","#151A14","#FFFFFF"],id:\.self){value in
                    Button{currentColour=color(value);engine.setBrush(color:value)}label:{Circle().fill(color(value)).overlay(Circle().strokeBorder(p.outline,lineWidth:1)).frame(width:34,height:34).frame(minHeight:44)}.accessibilityLabel("Pen colour "+value).accessibilityIdentifier("drawing-swatch-"+String(value.dropFirst()))
                }
            }
            Text("Colour harmony").font(.system(.headline,design:.serif))
            HStack(spacing:8){
                ForEach(Array(harmonyColours.enumerated()),id:\.offset){entry in
                    Button{currentColour=entry.element;engine.setBrush(color:hex(entry.element))}label:{
                        Circle().fill(entry.element).overlay(Circle().strokeBorder(p.outline,lineWidth:1)).frame(width:34,height:34).frame(minHeight:44)
                    }.accessibilityLabel(["Analogous left","Analogous right","Complementary","Triad one","Triad two"][entry.offset]).accessibilityIdentifier("drawing-harmony-"+String(entry.offset))
                }
            }
            ColorPicker("Gradient end colour",selection:$secondaryColour,supportsOpacity:false).onChange(of:secondaryColour){value in engine.setSecondaryColor(hex(value))}
            actionRow("Use gradient","circle.lefthalf.filled",id:"drawing-gradient"){activate("color.gradient")}
            actionRow("Pick colour from artwork","eyedropper",id:"drawing-eyedropper"){activate("color.pick")}
            actionRow("Fill with current colour","paintbrush",id:"drawing-colour-fill"){activate("fill.solid")}
        }
    }
    private var harmonyColours:[Color]{
        var hue:CGFloat=0,sat:CGFloat=0,bri:CGFloat=0,alpha:CGFloat=0
        _=UIColor(color(engine.brush.color)).getHue(&hue,saturation:&sat,brightness:&bri,alpha:&alpha)
        return [-1.0/12,1.0/12,0.5,1.0/3,-1.0/3].map{offset in
            let rotated=(Double(hue)+offset+1).truncatingRemainder(dividingBy:1)
            return Color(hue:rotated,saturation:max(0.22,Double(sat)),brightness:max(0.35,Double(bri)))
        }
    }
    private var guidesRows:some View{
        VStack(alignment:.leading,spacing:9){
            ForEach(["none","grid","ruler","perspective","isometric"],id:\.self){kind in
                actionRow(kind.capitalized,engine.document.guide.kind==kind ? "checkmark.circle.fill":"ruler",id:"drawing-guide-"+kind){engine.setGuide(DrawingGuide(kind:kind,spacing:engine.document.guide.spacing,snap:engine.document.guide.snap))}
            }
            Text("Spacing \(Int(engine.document.guide.spacing*100))%").font(.caption)
            Slider(value:Binding(get:{engine.document.guide.spacing},set:{engine.setGuide(DrawingGuide(kind:engine.document.guide.kind,spacing:$0,snap:engine.document.guide.snap))}),in:0.025...0.25).accessibilityIdentifier("drawing-guide-spacing")
            Toggle("Snap to guides",isOn:Binding(get:{engine.document.guide.snap},set:{engine.setGuide(DrawingGuide(kind:engine.document.guide.kind,spacing:engine.document.guide.spacing,snap:$0))})).accessibilityIdentifier("drawing-guide-snap")
        }
    }
    private var transformRows:some View{
        VStack(alignment:.leading,spacing:9){
            Text(engine.selection.isEmpty ? "Select artwork first, then move, scale or rotate it.":"\(engine.selection.count) selected objects").font(.subheadline).foregroundStyle(p.secondary)
            actionRow("Select rectangle","square.dashed",id:"drawing-select-rectangle"){activate("select.rect")}
            actionRow("Select lasso","lasso",id:"drawing-select-lasso"){activate("select.lasso")}
            actionRow("Move selected","arrow.up.and.down.and.arrow.left.and.right",id:"drawing-transform-move",disabled:engine.selection.isEmpty){activate("transform.move")}
            HStack{actionRow("Smaller","minus.magnifyingglass",disabled:engine.selection.isEmpty){check(engine.transformSelection(scale:0.9),"The selected artwork could not be scaled.")};actionRow("Larger","plus.magnifyingglass",disabled:engine.selection.isEmpty){check(engine.transformSelection(scale:1.1),"The selected artwork could not be scaled.")}}
            HStack{actionRow("Rotate left","rotate.left",disabled:engine.selection.isEmpty){check(engine.transformSelection(rotation:-15),"The selected artwork cannot rotate beyond the canvas.")};actionRow("Rotate right","rotate.right",disabled:engine.selection.isEmpty){check(engine.transformSelection(rotation:15),"The selected artwork cannot rotate beyond the canvas.")}}
            HStack{actionRow("Flip horizontal","arrow.left.and.right.righttriangle.left.righttriangle.right",disabled:engine.selection.isEmpty){check(engine.transformSelection(flipX:true),"The selected artwork could not be transformed.")};actionRow("Flip vertical","arrow.up.and.down",disabled:engine.selection.isEmpty){check(engine.transformSelection(flipY:true),"The selected artwork could not be transformed.")}}
            HStack{actionRow("Left","arrow.left",disabled:engine.selection.isEmpty){check(engine.transformSelection(dx:-0.025),"The selected artwork could not be transformed.")};actionRow("Right","arrow.right",disabled:engine.selection.isEmpty){check(engine.transformSelection(dx:0.025),"The selected artwork could not be transformed.")};actionRow("Up","arrow.up",disabled:engine.selection.isEmpty){check(engine.transformSelection(dy:-0.025),"The selected artwork could not be transformed.")};actionRow("Down","arrow.down",disabled:engine.selection.isEmpty){check(engine.transformSelection(dy:0.025),"The selected artwork could not be transformed.")}}
            actionRow("Delete selection","trash",id:"drawing-selection-delete",disabled:engine.selection.isEmpty){check(engine.deleteSelection(),"Unlock the active layer before editing.")}
            Text("Warp / skew").font(.headline)
            Text("Horizontal \(Int(warpX*100))%").font(.caption);Slider(value:$warpX,in:-0.6...0.6).accessibilityIdentifier("drawing-warp-horizontal")
            Text("Vertical \(Int(warpY*100))%").font(.caption);Slider(value:$warpY,in:-0.6...0.6).accessibilityIdentifier("drawing-warp-vertical")
            actionRow("Apply warp","skew",id:"drawing-transform-warp",disabled:engine.selection.isEmpty){check(engine.warpSelection(horizontal:warpX,vertical:warpY),"The warp would move artwork outside the drawing.")}
            actionRow("Align to centre","align.horizontal.center",id:"drawing-transform-align",disabled:engine.selection.isEmpty){check(engine.alignSelection(),"The selected objects cannot be centred.") }
            actionRow("Mask selection","circle.dashed",id:"drawing-mask-selection"){check(engine.maskSelection(),"Select a bounded region on an unlocked layer first.")}
            actionRow("Remove clipping mask","circle.dashed.inset.filled",id:"drawing-unmask-selection",disabled:activeLayer?.mask.isEmpty ?? true){check(engine.clearLayerMask(),"Unlock the layer before removing the mask.")}
            actionRow("Select all objects","selection.pin.in.out",id:"drawing-selection-all"){engine.selectAll()}
            actionRow("Clear selection","xmark.circle",id:"drawing-selection-clear",disabled:engine.selection.isEmpty){engine.clearSelection()}
        }
    }
    private var settingRows:some View{
        VStack(alignment:.leading,spacing:12){
            actionRow("Canvas size and paper","doc",id:"drawing-settings-paper"){openPaper()}
            actionRow("Rulers and guides","ruler",id:"drawing-settings-guides"){panel = .guides}
            Toggle("Stylus pressure",isOn:Binding(get:{engine.brush.pressure},set:{engine.setBrush(pressure:$0)})).accessibilityIdentifier("drawing-pressure")
            Toggle("Stylus tilt",isOn:Binding(get:{engine.brush.tilt},set:{engine.setBrush(tilt:$0)})).accessibilityIdentifier("drawing-tilt")
            Toggle("Pan instead of drawing",isOn:$pan).accessibilityIdentifier("drawing-pan")
            actionRow("Fit canvas","viewfinder",id:"drawing-settings-fit"){zoom=1;pan=false}
            actionRow("Save brush preset","slider.horizontal.3",id:"drawing-settings-preset"){panel = .presets}
        }
    }
    private var paperRows:some View{
        VStack(alignment:.leading,spacing:12){
            Text("\(engine.document.width) × \(engine.document.height) pixels").font(.subheadline).foregroundStyle(p.secondary)
            Stepper("Width: \(widthInput) px",value:$widthInput,in:128...4096,step:64).accessibilityIdentifier("drawing-canvas-width")
            Stepper("Height: \(heightInput) px",value:$heightInput,in:128...4096,step:64).accessibilityIdentifier("drawing-canvas-height")
            actionRow("Apply canvas size","checkmark",id:"drawing-canvas-size-apply"){check(engine.setCanvasSize(width:widthInput,height:heightInput),"The requested canvas dimensions are invalid.")}
            ColorPicker("Paper colour",selection:Binding(get:{color(engine.document.background)},set:{engine.setBackground(hex($0))}),supportsOpacity:false).accessibilityIdentifier("drawing-paper-colour")
            Toggle("Paper texture",isOn:Binding(get:{engine.document.paperTexture},set:{engine.setPaperTexture($0)})).accessibilityIdentifier("drawing-paper-texture")
        }
    }
    private var presetRows:some View{
        VStack(alignment:.leading,spacing:8){
            Text("Save the selected tool, colour, size, opacity and smoothing as a reusable preset.").font(.caption).foregroundStyle(p.secondary)
            TextField("Preset name",text:$nameInput).textFieldStyle(.roundedBorder).accessibilityIdentifier("drawing-preset-name")
            actionRow("Save brush preset","plus",id:"drawing-preset-save",disabled:nameInput.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty){guard engine.savePreset(String(nameInput.prefix(80))) else{error="The brush preset could not be saved.";return};nameInput="";showFeedback("Preset saved")}
            ForEach(engine.document.presets,id:\.id){preset in
                HStack{Button{engine.applyPreset(preset.id);library=false;dismissPanel()}label:{HStack{Circle().fill(color(preset.color)).frame(width:21,height:21);Text(preset.name);Spacer();Image(systemName:"chevron.right")}}.accessibilityIdentifier("drawing-preset-"+preset.id)
                    Button{engine.deletePreset(preset.id)}label:{Image(systemName:"trash").frame(width:42,height:44)}.accessibilityLabel("Delete preset "+preset.name)
                }.padding(7).modifier(StudioSurface(palette:p,selected:false,radius:9))
            }
        }
    }
    private var frameRows:some View{
        VStack(alignment:.leading,spacing:9){
            Text("Draw each frame, set its duration, and export an actual animation.").font(.caption).foregroundStyle(p.secondary)
            actionRow("Add frame","plus.square",id:"drawing-frame-add",disabled:engine.document.frames.count>=60){check(engine.addFrame("Frame \(engine.document.frames.count+1)"),"The frame could not be added.")}
            actionRow("Duplicate frame","plus.square.on.square",id:"drawing-frame-duplicate",disabled:engine.document.frames.count>=60){check(engine.duplicateFrame(),"The frame could not be duplicated.")}
            Toggle("Onion skin",isOn:Binding(get:{engine.document.onionSkin},set:{engine.setOnionSkin($0)})).accessibilityIdentifier("drawing-onion")
            ForEach(engine.document.frames,id:\.id){frame in
                HStack{
                    Button{engine.selectFrame(frame.id)}label:{Label(frame.name,systemImage:frame.id==engine.document.activeFrameId ? "checkmark.circle.fill":"film").frame(maxWidth:.infinity,alignment:.leading)}.accessibilityIdentifier("drawing-frame-"+frame.id)
                    Text("\(frame.durationMs) ms").font(.caption)
                    Button{deleteID=frame.id;panel = .confirmDeleteFrame}label:{Image(systemName:"trash").frame(width:40,height:44)}.disabled(engine.document.frames.count<=1).accessibilityLabel("Delete frame")
                }.padding(8).modifier(StudioSurface(palette:p,selected:frame.id==engine.document.activeFrameId,radius:9))
            }
            if let frame=activeFrame{
                HStack{
                    actionRow("Move earlier","arrow.up",id:"drawing-frame-up",disabled:engine.document.frames.first?.id==frame.id){
                        if let index=engine.document.frames.firstIndex(where:{$0.id==frame.id}){check(engine.reorderFrame(frame.id,index:index-1),"The frame could not be moved.")}
                    }
                    actionRow("Move later","arrow.down",id:"drawing-frame-down",disabled:engine.document.frames.last?.id==frame.id){
                        if let index=engine.document.frames.firstIndex(where:{$0.id==frame.id}){check(engine.reorderFrame(frame.id,index:index+1),"The frame could not be moved.")}
                    }
                }
                Stepper("Frame duration: \(frame.durationMs) ms",value:Binding(get:{activeFrame?.durationMs ?? frame.durationMs},set:{engine.setFrameDuration($0)}),in:50...5000,step:50).accessibilityIdentifier("drawing-frame-duration")
            }
            actionRow("Play animation","play.fill",id:"drawing-play"){playbackRunning=true;panel = .playback}
            actionRow("Export GIF","square.and.arrow.up",id:"drawing-export-gif"){makeExport("gif")}
        }
    }
    private var playbackRows:some View{
        VStack(alignment:.leading,spacing:10){
            if let playbackImage{Image(uiImage:playbackImage).resizable().scaledToFit().frame(maxHeight:330).accessibilityIdentifier("drawing-playback-image")}
            else{ProgressView("Preparing frame…").frame(maxWidth:.infinity,minHeight:120)}
            actionRow(playbackRunning ? "Pause":"Play",playbackRunning ? "pause.fill":"play.fill",id:"drawing-preview-play"){playbackRunning.toggle()}
        }.task(id:playbackRunning){
            guard playbackRunning else{return}
            let document=engine.document
            while !Task.isCancelled,playbackRunning {
                for frame in document.frames {
                    guard !Task.isCancelled,playbackRunning else{return}
                    do{
                        let data=try await Task.detached(priority:.userInitiated){try DrawingStudioRenderer.pngData(document:document,frameID:frame.id)}.value
                        guard !Task.isCancelled,playbackRunning else{return};playbackImage=UIImage(data:data)
                    }catch{playbackRunning=false;self.error="An animation frame could not be rendered.";return}
                    try? await Task.sleep(nanoseconds:UInt64(max(50,frame.durationMs))*1_000_000)
                }
            }
        }
    }
    private var exportRows:some View{
        VStack(alignment:.leading,spacing:9){
            actionRow("Import image, basic SVG or PSD","photo",id:"drawing-import-image"){beginImport(project:false)}
            actionRow("Open editable drawing project","doc",id:"drawing-import-project"){beginImport(project:true)}
            actionRow("Export PNG","photo",id:"drawing-export-png"){makeExport("png")}
            actionRow("Export SVG (mixed vector & raster)","curlybraces",id:"drawing-export-svg"){makeExport("svg")}
            actionRow("Export animated GIF","film",id:"drawing-export-gif"){makeExport("gif")}
            actionRow("Export flattened PSD","photo.on.rectangle",id:"drawing-export-psd"){makeExport("psd")}
            actionRow("Export editable drawing project","doc",id:"drawing-export-project"){makeExport("gdraw")}
            Text("Choose where to save your local file. No artwork is uploaded.").font(.caption).foregroundStyle(p.secondary)
        }
    }
    private var exportPreviewRows:some View{
        VStack(alignment:.leading,spacing:12){
            if let exportPreviewImage {
                Image(uiImage:exportPreviewImage).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:320)
                    .accessibilityLabel("Rendered drawing preview").accessibilityIdentifier("drawing-export-preview")
            }
            Text(exportName).font(.headline).textSelection(.enabled)
            Text(exportReceipt).font(.subheadline).foregroundStyle(p.secondary).accessibilityIdentifier("drawing-export-receipt")
            actionRow("Save file to Files","square.and.arrow.down",id:"drawing-export-save-file",disabled:exportFile==nil){dismissPanel();exporting=true}
            actionRow("Share rendered file","square.and.arrow.up",id:"drawing-share-file",disabled:exportFile==nil){shareExport()}
        }
    }
    private func actionRow(_ title:String,_ symbol:String,id:String="",disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){HStack(spacing:7){Image(systemName:symbol).foregroundStyle(p.glyph);Text(title).font(.system(.subheadline,design:.serif)).fixedSize(horizontal:false,vertical:true);Spacer(minLength:1);Image(systemName:"chevron.right").font(.caption).foregroundStyle(p.glyph)}.padding(.horizontal,10).frame(minHeight:44).modifier(StudioSurface(palette:p,selected:false,radius:9))}
            .disabled(disabled).opacity(disabled ? 0.38:1).accessibilityIdentifier(id)
    }
    private func emptyCaption(_ title:String)->some View {Text(title).font(.subheadline).foregroundStyle(p.secondary).padding(12).frame(maxWidth:.infinity,alignment:.leading).modifier(StudioSurface(palette:p,selected:false,radius:10))}
    // MARK: Real commands, persistence and file transactions
    private func railAction(_ item:StudioRailItem){
        switch item.id{
        case "shapes":panel = .shapes
        case "layers":panel = .layers
        case "colour":openColour()
        case "guides":panel = .guides
        case "text":textInput="";panel = .text
        case "transform":panel = .transform
        case "import":panel = .export
        default:activate(item.toolID)
        }
    }
    private func activate(_ id:String){
        guard let tool=DrawingCatalog.find(id) else{return}
        engine.selectTool(id);pan=false
        switch id{
        case "layer.manage":panel = .layers
        case "layer.group":groupInput=activeLayer?.group ?? "";panel = .groups
        case "layer.add":engine.addLayer("Layer \((activeFrame?.layers.count ?? 0)+1)");panel = .layers
        case "layer.duplicate":engine.duplicateLayer();panel = .layers
        case "layer.delete":if let layer=activeLayer,(activeFrame?.layers.count ?? 0)>1{deleteID=layer.id;panel = .confirmDeleteLayer}else{panel = .layers}
        case "color.palette","color.harmony":openColour()
        case "guide.grid","guide.ruler","guide.perspective","guide.isometric","guide.none":
            engine.setGuide(DrawingGuide(kind:String(id.dropFirst("guide.".count)),spacing:engine.document.guide.spacing,snap:engine.document.guide.snap));library=false;dismissPanel()
        case "paper.size","paper.background","paper.texture":openPaper()
        case "text.insert","text.serif","text.sans","text.bold","text.italic","text.curve":textStyle=id=="text.insert" ? "serif":String(id.dropFirst(5));textInput="";panel = .text
        case "select.all":engine.selectAll();library=false;dismissPanel()
        case "select.clear":engine.clearSelection();library=false;dismissPanel()
        case "select.delete":check(engine.deleteSelection(),"Unlock the active layer before editing.");library=false;dismissPanel()
        case "select.mask":check(engine.maskSelection(),"Select a bounded region on an unlocked layer first.");library=false;dismissPanel()
        case "select.unmask":check(engine.clearLayerMask(),"Unlock the layer before removing its mask.");library=false;dismissPanel()
        case "path.anchor":
            if let path=anchorPaths.first(where:{engine.selection.contains($0.id)}) ?? anchorPaths.first{chooseAnchorPath(path)}
            panel = .anchors
        case "transform.scale","transform.rotate","transform.flip","transform.warp":panel = .transform
        case "transform.align":check(engine.alignSelection(),"Select the artwork to align first.");library=false;dismissPanel()
        case "effect.grayscale","effect.sepia","effect.brightness","effect.reset":check(engine.applyEffect(id=="effect.reset" ? "none":String(id.dropFirst(7))),"The effect could not be applied. Unlock the active layer.");library=false;dismissPanel()
        case "stylus.pressure","stylus.tilt":panel = .settings
        case "frame.manage":panel = .frames
        case "frame.add":engine.addFrame("Frame \(engine.document.frames.count+1)");panel = .frames
        case "frame.duplicate":engine.duplicateFrame();panel = .frames
        case "frame.onion":engine.setOnionSkin(!engine.document.onionSkin);panel = .frames
        case "frame.play":playbackRunning=true;panel = .playback
        case "import.image","import.psd","import.svg":beginImport(project:false)
        case "import.project":beginImport(project:true)
        case "export.png","share.png":makeExport("png")
        case "export.svg":makeExport("svg")
        case "export.psd":makeExport("psd")
        case "export.gif":makeExport("gif")
        case "export.project":makeExport("gdraw")
        case "preset.save","preset.manage":panel = .presets
        default:
            // All remaining catalog entries are actual point/stroke tools
            // understood by the core engine's begin/append/end.
            if ["stroke","erase","blend","pick","gradient","shape","path","select","transform","stamp","fill"].contains(tool.kind){library=false;dismissPanel()}
            else{error="This action cannot be performed on the current drawing."}
        }
    }
    private func toggleGrid(){engine.setGuide(DrawingGuide(kind:engine.document.guide.kind=="grid" ? "none":"grid",spacing:engine.document.guide.spacing,snap:engine.document.guide.snap))}
    private func openRename(){nameInput=engine.document.title;panel = .rename}
    private func openColour(){currentColour=color(engine.brush.color);panel = .colour}
    private func openPaper(){widthInput=engine.document.width;heightInput=engine.document.height;panel = .canvas}
    private func dismissPanel(){playbackRunning=false;panel=nil}
    private func closeRequest(){if busy{return};if dirty{panel = .confirmClose}else{onClose()}}
    private func newDocument(){
        var doc=onNew()
        if scheme == .light{doc.background="#F4E9D2";doc.brush.color="#3D4922"}
        engine=DrawingEngine(document:doc);opened=engine.document;saved=nil;pendingOpen=nil;zoom=1.0;pan=false;library=false;dismissPanel()
    }
    private func loadSavedDrawings(){
        guard !busy else{return}
        busy=true;dismissPanel()
        Task{@MainActor in
            savedItems=await savedDrawings();busy=false;panel = .docs
        }
    }
    private func openPending(){
        guard !busy else{return}
        busy=true
        Task{@MainActor in await openPendingAsync();busy=false}
    }
    private func openPendingAsync()async{
        guard let pendingOpen else{return}
        do{
            let doc=try await onOpen(pendingOpen);engine=DrawingEngine(document:doc);saved=doc;opened=doc;self.pendingOpen=nil;zoom=1.0;pan=false;library=false;dismissPanel()
        }catch{self.pendingOpen=nil;self.error="This saved drawing is no longer available."}
    }
    private func save(){save(closeAfter:false)}
    private func save(closeAfter:Bool=false,newAfter:Bool=false,openAfter:Bool=false,importAfter:Bool=false){
        guard !busy else{return}
        let snapshot=engine.document
        busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                try await onSave(snapshot)
                saved=snapshot;opened=snapshot
                if closeAfter{onClose()}else if newAfter{newDocument()}else if openAfter{await openPendingAsync()}else if importAfter{openImported()}else{showFeedback("Drawing saved locally")}
            }catch{self.error=(error as? DrawingNotesBridgeError)?.errorDescription ?? "The drawing could not be saved. Your current artwork is unchanged. Try again."}
        }
    }
    private func showFeedback(_ message:String){
        feedback=message
        Task{@MainActor in try? await Task.sleep(nanoseconds:2_800_000_000);if feedback==message{feedback=nil}}
    }
    private func check(_ success:Bool,_ message:String){if !success{error=message}}
    private func beginImport(project:Bool){importProject=project;dismissPanel();importing=true}
    private func openImported(){
        guard var document=pendingImported else{return}
        let fresh=onNew();document.id=fresh.id
        guard document.isValid else{error="The imported drawing is invalid.";return}
        engine=DrawingEngine(document:document);opened=fresh;saved=nil;pendingImported=nil;library=false;zoom=1;pan=false;dismissPanel()
        currentColour=color(document.brush.color);secondaryColour=color(document.secondaryColor)
        showFeedback("Imported as a new editable drawing")
    }
    private func importImage(_ result:Result<[URL],Error>){
        guard !busy else{return}
        guard case .success(let urls)=result,let url=urls.first else{
            if case .failure(let failure)=result,(failure as NSError).code != NSUserCancelledError{error="The selected file could not be opened."}
            return
        }
        let project=importProject
        busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let bytes=try await Task.detached(priority:.userInitiated){()throws->Data in
                    let accessed=url.startAccessingSecurityScopedResource()
                    defer{if accessed{url.stopAccessingSecurityScopedResource()}}
                    let attributes=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
                    let byteLimit=project ? DrawingDocumentCodec.maximumBytes:32*1024*1024
                    guard attributes.isRegularFile==true,let count=attributes.fileSize,count>0,count<=byteLimit else{throw CocoaError(.fileReadTooLarge)}
                    let data=try Data(contentsOf:url,options:.mappedIfSafe)
                    guard data.count<=byteLimit else{throw CocoaError(.fileReadTooLarge)}
                    if project{return data}
                    let imageData:Data
                    if data.prefix(4)==Data("8BPS".utf8){
                        let raster=try DrawingPsdCodec.decode(data)
                        imageData=try DrawingStudioRenderer.pngData(raster:raster)
                    }else if url.pathExtension.lowercased()=="svg" {
                        imageData=try DrawingSVGImport.pngData(data)
                    }else{imageData=data}
                    guard let source=CGImageSourceCreateWithData(imageData as CFData,nil) else{throw CocoaError(.fileReadCorruptFile)}
                    for limit in [1600,1200,900,640,480]{
                        if let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:limit] as CFDictionary),
                           let png=UIImage(cgImage:image).pngData(),png.count<=2*1024*1024{return png}
                    }
                    throw CocoaError(.fileReadTooLarge)
                }.value
                if project{
                    let drawing=try await Task.detached(priority:.userInitiated){try DrawingDocumentCodec.decode(bytes)}.value
                    pendingImported=drawing
                    if dirty{panel = .confirmImport}else{openImported()}
                }else{
                    guard engine.insertImage(bytes.base64EncodedString()) else{error="The image could not be inserted. Unlock and show the active layer, or reduce the drawing size.";return}
                    library=false;dismissPanel();showFeedback("Image imported onto the canvas")
                }
            }catch{self.error=project ? "Choose a valid editable Grapsee drawing project. Your current artwork was not changed.":"Choose a readable image or supported basic SVG / flattened PSD up to 32 MB. The drawing was not changed."}
        }
    }
    private func shareExport(){
        guard let exportFile,!busy else{return}
        let bytes=exportFile.bytes,name=exportName
        busy=true;dismissPanel()
        Task{@MainActor in
            defer{busy=false}
            do{
                let item=try await Task.detached(priority:.userInitiated){()throws->StudioShareItem in
                    let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
                    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
                    let url=directory.appendingPathComponent(name)
                    do{try bytes.write(to:url,options:[.atomic,.completeFileProtection]);return StudioShareItem(url:url,directory:directory)}
                    catch{try? FileManager.default.removeItem(at:directory);throw error}
                }.value
                shareCleanup=item.directory;shareItem=item
            }catch{self.error="The file could not be prepared for sharing."}
        }
    }
    private func makeExport(_ format:String){
        guard !busy else{return}
        let snapshot=engine.document;busy=true;dismissPanel()
        Task{@MainActor in
            defer{busy=false}
            do{
                let data=try await Task.detached(priority:.userInitiated){()throws->Data in
                    switch format{
                    case "gif":return try DrawingStudioRenderer.gifData(document:snapshot)
                    case "gdraw":return try DrawingDocumentCodec.encode(snapshot)
                    case "svg":return try DrawingStudioRenderer.svgData(document:snapshot)
                    case "psd":return try DrawingStudioRenderer.psdData(document:snapshot)
                    default:return try DrawingStudioRenderer.pngData(document:snapshot)
                    }
                }.value
                exportType = format=="gif" ? .gif:format=="svg" ? .svg:format=="gdraw" ? (UTType(filenameExtension:"gdraw") ?? .data):format=="psd" ? (UTType(filenameExtension:"psd") ?? .data):.png
                let stem=String(snapshot.title.trimmingCharacters(in:.whitespacesAndNewlines).map{($0.isLetter || $0.isNumber || $0==" " || $0=="-") ? $0:"_"}.prefix(80))
                exportName=(stem.isEmpty ? "Drawing":stem)+"."+format
                let preview=try await Task.detached(priority:.userInitiated){try DrawingStudioRenderer.pngData(document:snapshot)}.value
                exportPreviewImage=UIImage(data:preview)
                exportReceipt="\(format.uppercased()) • \(snapshot.width) × \(snapshot.height) px • \(data.count) bytes"
                exportFile=StudioExportFile(bytes:data);panel = .exportPreview
            }catch{self.error=(error as? LocalizedError)?.errorDescription ?? "The current drawing could not be rendered or exported."}
        }
    }
    private func color(_ hex:String)->Color{
        let value=UInt32(hex.trimmingCharacters(in:CharacterSet(charactersIn:"#")),radix:16) ?? 0x647629
        return Color(red:Double((value>>16)&255)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255)
    }
    private func hex(_ color:Color)->String{
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a) else{return "#647629"}
        return String(format:"#%02X%02X%02X",Int((r*255).rounded()),Int((g*255).rounded()),Int((b*255).rounded()))
    }
}
