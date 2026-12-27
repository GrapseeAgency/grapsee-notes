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
    var canvas:Color { dark ? Color(red:0.082,green:0.105,blue:0.088) : Color(red:0.98,green:0.95,blue:0.85) }
    var background:Color { dark ? Color(red:0.025,green:0.050,blue:0.038) : Color(red:0.97,green:0.94,blue:0.85) }
    var top:Color { dark ? Color(red:0.125,green:0.145,blue:0.105) : Color(red:1,green:0.98,blue:0.92) }
    var surface:Color { dark ? Color(red:0.050,green:0.075,blue:0.047) : Color(red:0.94,green:0.90,blue:0.77) }
    var ink:Color { dark ? Color(red:0.99,green:0.95,blue:0.84) : Color(red:0.18,green:0.19,blue:0.09) }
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
private enum StudioPanel:String {case more,rename,category,brushes,shapes,layers,groups,colour,guides,text,transform,anchors,settings,canvas,export,exportPreview,docs,presets,frames,playback,confirmClose,confirmNew,confirmOpen,confirmImport,confirmDeleteLayer,confirmDeleteFrame}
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
            let compact=geometry.size.width<450
            let scale=min(1.3,max(0.82,geometry.size.width/410))
            ZStack{
                p.background.ignoresSafeArea()
                LinearGradient(colors:[p.top.opacity(0.38),p.background,p.surface.opacity(0.24)],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
                if library { toolsLibrary(scale:scale,compact:compact) }
                else { canvasPage(scale:scale,compact:compact) }
            }
            .accessibilityHidden(panel != nil || busy)
            .overlay {if let panel{panelOverlay(panel)}}
            .overlay(alignment:.bottom){if let feedback{Text(feedback).font(.system(size:12,weight:.medium)).foregroundStyle(p.ink).padding(10).modifier(StudioSurface(palette:p,selected:false,radius:15)).padding(.bottom,15).accessibilityIdentifier("drawing-feedback")}}
            .overlay {if busy{ZStack{Color.black.opacity(0.18).ignoresSafeArea();ProgressView("Working…").padding(18).foregroundStyle(p.ink).modifier(StudioSurface(palette:p,selected:false,radius:16))}.accessibilityIdentifier("drawing-busy")}}
        }
        .foregroundStyle(p.ink).tint(p.selected)
        .buttonStyle(StudioPress())
        .accessibilityIdentifier("drawing-studio")
        .interactiveDismissDisabled()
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

    // MARK: Canvas, exact reference structure
    private func canvasPage(scale:CGFloat,compact:Bool)->some View{
        VStack(spacing:5*scale){
            if !focusCanvas{
                canvasHeader(scale)
                canvasTitle(scale)
            } else {
                HStack {Button{focusCanvas=false}label:{Label("Return to tools",systemImage:"arrow.down.right.and.arrow.up.left")}.accessibilityIdentifier("drawing-focus-exit");Spacer()
                    studioIcon("square.and.arrow.down",label:"Save drawing",id:"drawing-save",selected:true,scale:scale,action:save)
                }.padding(.horizontal,12)
            }
            HStack(spacing:5*scale){
                if !focusCanvas{rail(scale)}
                ZStack{
                    p.canvas
                    DrawingCanvas(engine:$engine,zoom:$zoom,pan:pan)
                    // Renderer owns empty paper and artwork, never a scene overlay.
                }
                .clipShape(RoundedRectangle(cornerRadius:12*scale))
                .overlay(RoundedRectangle(cornerRadius:12*scale).strokeBorder(p.ink.opacity(0.65),lineWidth:0.65))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            .padding(.horizontal,6*scale)
            if !focusCanvas{
                brushControls(scale)
                familyBar(scale)
            }
        }.padding(.top,4*scale).padding(.bottom,4*scale)
    }
    private func canvasHeader(_ s:CGFloat)->some View{
        HStack(spacing:4*s){
            studioIcon("arrow.left",label:"Back",id:"drawing-back",scale:s,action:closeRequest)
            HStack(spacing:3*s){
                StudioIllustration(index:21).frame(width:27*s,height:30*s)
                VStack(alignment:.leading,spacing:1){
                    Text("Grapsee Notes").font(.system(size:12*s,weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.7)
                    Text("Drawing & Sketch Canvas").font(.system(size:8*s,design:.serif)).lineLimit(1).minimumScaleFactor(0.55)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.accessibilityElement(children:.combine)
            Rectangle().fill(p.outline).frame(width:0.5,height:23*s)
            studioIcon("arrow.uturn.backward",label:"Undo",id:"drawing-undo",scale:s,disabled:!engine.canUndo){engine.undo()}
            studioIcon("arrow.uturn.forward",label:"Redo",id:"drawing-redo",scale:s,disabled:!engine.canRedo){engine.redo()}
            zoomMenu(s)
            studioIcon("square.and.arrow.down",label:"Save drawing",id:"drawing-save",selected:true,scale:s,disabled:busy,action:save)
            studioIcon("ellipsis",label:"Drawing options",id:"drawing-more",scale:s){panel = .more}
        }.padding(.horizontal,8*s)
    }
    private func canvasTitle(_ s:CGFloat)->some View{
        HStack(spacing:6*s){
            Button{openRename()}label:{HStack(spacing:5){Text(engine.document.title).font(.system(size:17*s,weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.7);Image(systemName:"pencil.line").font(.system(size:12*s))}}.accessibilityIdentifier("drawing-title")
            HStack(spacing:4){Circle().fill(p.selected).frame(width:4,height:4);Text(status).font(.system(size:9*s,design:.serif))}
                .padding(.horizontal,7).padding(.vertical,5).modifier(StudioSurface(palette:p,selected:false,radius:18)).accessibilityElement(children:.combine).accessibilityLabel(status).accessibilityIdentifier("drawing-status")
            Spacer(minLength:2)
            HStack(spacing:5*s){
                miniIcon("viewfinder",label:"Fit canvas",id:"drawing-fit"){zoom=1;pan=false}
                Rectangle().fill(p.outline).frame(width:0.5,height:16*s)
                miniIcon("grid",label:"Toggle drawing grid",id:"drawing-grid",selected:engine.document.guide.kind=="grid"){toggleGrid()}
                Rectangle().fill(p.outline).frame(width:0.5,height:16*s)
                miniIcon("square.3.layers.3d",label:"Layers",id:"drawing-layers"){panel = .layers}
            }.padding(.horizontal,3*s).modifier(StudioSurface(palette:p,selected:false,radius:18))
        }.padding(.horizontal,16*s)
    }
    private func zoomMenu(_ s:CGFloat)->some View{
        Menu{
            ForEach([0.25,0.5,0.75,1.0,1.28,1.5,2,3,4],id:\.self){factor in Button("\(Int((factor*100).rounded()))%"){zoom=factor}}
            Button("Fit canvas"){zoom=1;pan=false}
            Button(pan ? "Return to drawing":"Pan canvas"){pan.toggle()}
            Button(focusCanvas ? "Show controls":"Focus canvas"){focusCanvas.toggle()}
        }label:{
            HStack(spacing:3){Image(systemName:"magnifyingglass").font(.system(size:12*s));Text("\(Int((zoom*100).rounded()))%").font(.system(size:9*s,weight:.medium));Image(systemName:"chevron.down").font(.system(size:7*s))}
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,7*s).frame(height:max(44,25*s)).modifier(StudioSurface(palette:p,selected:pan,radius:20))
        }.accessibilityIdentifier("drawing-zoom").accessibilityLabel("Zoom \(Int((zoom*100).rounded())) percent")
    }
    private func rail(_ s:CGFloat)->some View{
        GeometryReader{g in
            let count=CGFloat(StudioRailItem.items.count+1)
            let row=max(44,(g.size.height-12*s)/count)
            ScrollView(.vertical,showsIndicators:false){
                VStack(spacing:0){
                    ForEach(StudioRailItem.items){item in
                        Button {railAction(item)}label:{
                            VStack(spacing:2*s){
                                StudioIllustration(index:22+(StudioRailItem.items.firstIndex(where:{$0.id==item.id}) ?? 0))
                                    .frame(width:16*s,height:16*s).colorMultiply(p.dark ? .white:p.glyph)
                                Text(item.title).font(.system(size:8.4*s,design:.serif)).foregroundStyle(selectedRail==item.id ? p.selectedInk:p.ink).lineLimit(1).minimumScaleFactor(0.7)
                            }.frame(maxWidth:.infinity,minHeight:row).contentShape(Rectangle())
                                .modifier(StudioSurface(palette:p,selected:selectedRail==item.id,radius:10*s))
                        }.accessibilityIdentifier("drawing-toolbar-"+item.id)
                            .accessibilityAddTraits(selectedRail==item.id ? .isSelected:[])
                    }
                    Button{library=true;filter = .all;query=""}label:{Image(systemName:"ellipsis").font(.system(size:15*s)).frame(maxWidth:.infinity,minHeight:row).contentShape(Rectangle())}.accessibilityLabel("Complete tools library").accessibilityIdentifier("drawing-toolbar-more")
                }.padding(3*s)
            }.accessibilityIdentifier("drawing-rail-scroll").modifier(StudioSurface(palette:p,selected:false,radius:14*s))
        }.frame(width:max(45,49*s))
    }
    private func brushControls(_ s:CGFloat)->some View{
        VStack(spacing:2){
            Capsule().fill(p.outline).frame(width:28*s,height:2).accessibilityHidden(true)
            HStack(spacing:5*s){
                Button{panel = .brushes}label:{
                    VStack(spacing:0){
                        Image(systemName:"chevron.up").font(.system(size:9*s)).foregroundStyle(p.glyph)
                        Canvas{ctx,size in
                            var path=Path();path.move(to:CGPoint(x:4,y:size.height*0.77));path.addCurve(to:CGPoint(x:size.width-4,y:7),control1:CGPoint(x:size.width*0.23,y:3),control2:CGPoint(x:size.width*0.65,y:size.height*0.55))
                            ctx.stroke(path,with:.color(color(engine.brush.color)),style:StrokeStyle(lineWidth:min(9,max(2,CGFloat(engine.brush.size)*0.26)),lineCap:.round,lineJoin:.round))
                        }.frame(height:28*s)
                    }.padding(4*s).frame(width:65*s,height:45*s).modifier(StudioSurface(palette:p,selected:false,radius:11))
                }.accessibilityIdentifier("drawing-brush-preview").accessibilityLabel(currentTool?.name ?? "Brush preview")
                Rectangle().fill(p.outline).frame(width:0.5,height:36*s)
                brushSlider("Size",value:engine.brush.size,range:0.5...512,valueLabel:"\(Int(engine.brush.size.rounded())) px",id:"drawing-brush-size",s:s){engine.setBrush(size:$0)}
                brushSlider("Opacity",value:engine.brush.opacity,range:0...1,valueLabel:"\(Int(engine.brush.opacity*100))%",id:"drawing-brush-opacity",s:s){engine.setBrush(opacity:$0)}
                brushSlider("Smoothing",value:engine.brush.smoothing,range:0...1,valueLabel:"\(Int(engine.brush.smoothing*100))%",id:"drawing-brush-smoothing",s:s){engine.setBrush(smoothing:$0)}
                Rectangle().fill(p.outline).frame(width:0.5,height:36*s)
                Button{openColour()}label:{Circle().fill(color(engine.brush.color)).overlay(Circle().strokeBorder(p.glyph,lineWidth:1.4)).padding(2).overlay(Circle().strokeBorder(p.outline,lineWidth:1)).frame(width:29*s,height:29*s).frame(minWidth:34,minHeight:40)}.accessibilityLabel("Current pen colour").accessibilityIdentifier("drawing-colour-swatch")
                studioIcon("plus",label:"Save current brush preset",id:"drawing-add-preset",scale:s){nameInput="";panel = .presets}
                studioIcon("eyedropper",label:"Colour pick",id:"drawing-colour-pick",selected:engine.toolId=="color.pick",scale:s){activate("color.pick")}
            }
        }.padding(6*s).modifier(StudioSurface(palette:p,selected:false,radius:18*s)).padding(.horizontal,6*s)
    }
    private func brushSlider(_ title:String,value:Double,range:ClosedRange<Double>,valueLabel:String,id:String,s:CGFloat,onSet:@escaping(Double)->Void)->some View{
        VStack(alignment:.leading,spacing:1){
            Text(title).font(.system(size:8.2*s,design:.serif)).lineLimit(1).minimumScaleFactor(0.6)
            Text(valueLabel).font(.system(size:9*s,design:.serif)).lineLimit(1)
            Slider(value:Binding(get:{value},set:onSet),in:range).tint(p.selected).frame(height:15*s).accessibilityIdentifier(id).accessibilityLabel(title)
        }.frame(maxWidth:.infinity)
    }
    private func familyBar(_ s:CGFloat)->some View{
        HStack(spacing:3*s){
            ForEach(DrawingCatalog.families,id:\.self){item in
                Button{family=item;panel = .brushes}label:{HStack(spacing:2){if item=="Essential"{Image(systemName:"paintbrush").font(.system(size:9*s))};Text(item).font(.system(size:9*s,weight:.medium,design:.serif)).lineLimit(1).minimumScaleFactor(0.62)}
                    .frame(maxWidth:.infinity,minHeight:max(44,30*s)).padding(.horizontal,2).foregroundStyle(family==item ? p.selectedInk:p.ink).modifier(StudioSurface(palette:p,selected:family==item,radius:18))}
                    .accessibilityIdentifier("drawing-family-"+item.lowercased()).accessibilityAddTraits(family==item ? .isSelected:[])
            }
            studioIcon("square.grid.2x2",label:"Complete tools library",id:"drawing-tools-grid",scale:s){library=true;filter = .all;query=""}
        }.padding(4*s).modifier(StudioSurface(palette:p,selected:false,radius:18*s)).padding(.horizontal,6*s)
    }
    private func studioIcon(_ symbol:String,label:String,id:String,selected:Bool=false,scale:CGFloat=1,disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){Image(systemName:symbol).font(.system(size:14*scale,weight:.medium)).foregroundStyle(selected ? p.selectedInk:p.glyph)
                .frame(width:27*scale,height:27*scale).modifier(StudioSurface(palette:p,selected:selected,radius:18*scale))
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())}
        .disabled(disabled).opacity(disabled ? 0.38:1).accessibilityIdentifier(id).accessibilityLabel(label)
    }
    private func miniIcon(_ symbol:String,label:String,id:String,selected:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){Image(systemName:symbol).font(.system(size:14)).foregroundStyle(selected ? p.selected:p.glyph).frame(minWidth:32,minHeight:44)}
            .accessibilityIdentifier(id).accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected:[])
    }

    // MARK: Complete tools library (native, real filters and actual actions)
    private func toolsLibrary(scale s:CGFloat,compact:Bool)->some View{
        VStack(spacing:7*s){
            libraryHeader(s)
            HStack(spacing:7*s){
                Image(systemName:"magnifyingglass").font(.system(size:14*s)).foregroundStyle(p.glyph)
                TextField("Search tools, brushes, effects, or actions…",text:$query).font(.system(size:12*s,design:.serif)).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("drawing-search")
                if !query.isEmpty{Button{query=""}label:{Image(systemName:"xmark.circle.fill")}.accessibilityLabel("Clear search")}
                Button{panel = .settings}label:{Image(systemName:"slider.horizontal.3").font(.system(size:15*s)).foregroundStyle(p.glyph).frame(minWidth:30,minHeight:32)}.accessibilityIdentifier("drawing-search-options").accessibilityLabel("Drawing tool settings")
            }.padding(.horizontal,10*s).frame(minHeight:36).modifier(StudioSurface(palette:p,selected:false,radius:20*s)).padding(.horizontal,12*s)
            filterBar(s)
            ScrollView{
                VStack(alignment:.leading,spacing:7*s){
                    if !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                        let matches=DrawingCatalog.tools.filter{toolMatches($0)}
                        sectionTitle("Search results","magnifyingglass",s)
                        if matches.isEmpty{emptyCaption("No matching tools. Try a tool or category name.")}
                        else{toolList(matches)}
                    }else{
                        switch filter{
                        case .all:
                            libraryHighlights(s,compact:compact)
                            sectionTitle("Tool Categories","square.grid.2x2",s)
                            categoryGrid(s)
                        case .recent:
                            sectionTitle("Recent Tools","clock",s)
                            if recentTools.isEmpty{emptyCaption("Use a drawing tool and it will appear here.")}else{toolList(recentTools)}
                        case .favourites:
                            sectionTitle("Favourites","star",s)
                            if favoriteTools.isEmpty{emptyCaption("Tap a tool's star to make it a favourite.")}else{toolList(favoriteTools)}
                        case .custom: presetRows
                        case .packs:
                            sectionTitle("Brush Packs","square.3.layers.3d",s)
                            ForEach(DrawingCatalog.families,id:\.self){group in
                                Button{family=group;panel = .brushes}label:{
                                    HStack{Image(systemName:"paintbrush").foregroundStyle(p.glyph);VStack(alignment:.leading){Text(group).font(.system(.headline,design:.serif));Text("\(DrawingCatalog.tools.filter{$0.family==group}.count) built-in tools").font(.caption).foregroundStyle(p.secondary)};Spacer();Image(systemName:"chevron.right")}
                                        .padding(11).modifier(StudioSurface(palette:p,selected:family==group,radius:10))
                                }.accessibilityIdentifier("drawing-pack-"+group.lowercased())
                            }
                        }
                    }
                }.padding(.horizontal,8*s).padding(.bottom,4*s)
            }.accessibilityIdentifier("drawing-library-scroll")
            libraryFooter(s)
        }.padding(.top,3*s).padding(.bottom,3*s)
        .background(alignment:.topTrailing){
            HStack(spacing:-10){StudioIllustration(index:16).frame(width:37,height:35).rotationEffect(.degrees(-36));StudioIllustration(index:16).frame(width:31,height:34).rotationEffect(.degrees(45))}
                .opacity(0.30).offset(x:-78,y:-10).allowsHitTesting(false).accessibilityHidden(true)
        }
        .accessibilityIdentifier("drawing-library")
    }
    private func libraryHeader(_ s:CGFloat)->some View{
        HStack(spacing:4*s){
            studioIcon("arrow.left",label:"Return to canvas",id:"drawing-library-back",scale:s){library=false}
            StudioIllustration(index:21).frame(width:30*s,height:33*s)
            VStack(alignment:.leading,spacing:1){
                Text("Grapsee Drawing Studio").font(.system(size:17*s,weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.59)
                Text("Complete Tools Library").font(.system(size:11*s,design:.serif)).lineLimit(1).minimumScaleFactor(0.65)
            }.frame(maxWidth:.infinity,alignment:.leading)
            studioIcon("star",label:"Favourites",id:"drawing-library-favourites",selected:filter == .favourites,scale:s){filter = .favourites;query=""}
            studioIcon("viewfinder",label:"Focus drawing canvas",id:"drawing-library-focus",scale:s){library=false;focusCanvas=true}
            studioIcon("gearshape",label:"Drawing settings",id:"drawing-library-settings",scale:s){panel = .settings}
        }.padding(.horizontal,8*s)
    }
    private func filterBar(_ s:CGFloat)->some View{
        HStack(spacing:5*s){
            ForEach(StudioFilter.allCases,id:\.rawValue){option in
                Button{filter=option;query=""}label:{
                    HStack(spacing:3*s){Image(systemName:option.symbol).font(.system(size:11*s));Text(option.name).font(.system(size:9.5*s,design:.serif)).lineLimit(1).minimumScaleFactor(0.65)}
                        .frame(maxWidth:.infinity,minHeight:34*s).foregroundStyle(filter==option ? p.selectedInk:p.ink).modifier(StudioSurface(palette:p,selected:filter==option,radius:15*s))
                }.accessibilityIdentifier("drawing-filter-"+option.rawValue).accessibilityAddTraits(filter==option ? .isSelected:[])
            }
        }.padding(.horizontal,10*s)
    }
    private var recentTools:[DrawingTool]{engine.document.recent.compactMap{DrawingCatalog.find($0)}}
    private var favoriteTools:[DrawingTool]{engine.document.favorites.compactMap{DrawingCatalog.find($0)}}
    private func libraryHighlights(_ s:CGFloat,compact:Bool)->some View{
        HStack(alignment:.top,spacing:7*s){
            highlightGroup("Recent Tools",symbol:"clock",tools:Array(recentTools.prefix(5)),destination:.recent,s:s)
            highlightGroup("Favourites",symbol:"star",tools:Array(favoriteTools.prefix(4)),destination:.favourites,s:s)
        }
    }
    private func highlightGroup(_ title:String,symbol:String,tools:[DrawingTool],destination:StudioFilter,s:CGFloat)->some View{
        VStack(alignment:.leading,spacing:5*s){
            HStack(spacing:3*s){Image(systemName:symbol).font(.system(size:12*s)).foregroundStyle(p.glyph);Text(title).font(.system(size:11*s,weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.65);Spacer(minLength:1)
                Button{filter=destination}label:{HStack(spacing:2){Text("View All").font(.system(size:7.8*s));Image(systemName:"chevron.right").font(.system(size:7*s))}}.accessibilityIdentifier("drawing-view-"+destination.rawValue)
            }
            if tools.isEmpty {Text(destination == .recent ? "Your used tools appear here.":"Star tools to keep them handy.").font(.system(size:9*s)).foregroundStyle(p.secondary).frame(maxWidth:.infinity,minHeight:44*s,alignment:.leading)}
            else{ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:4*s){
                    ForEach(tools,id:\.id){tool in
                        Button{activate(tool.id)}label:{
                            VStack(spacing:2*s){StudioIllustration(index:artIndex(tool.categoryId)).frame(width:31*s,height:24*s);Text(tool.name).font(.system(size:7.5*s,design:.serif)).lineLimit(1).minimumScaleFactor(0.6)}
                                .frame(width:41*s,height:45*s).modifier(StudioSurface(palette:p,selected:false,radius:7*s))
                        }.accessibilityIdentifier("drawing-"+destination.rawValue+"-"+tool.id)
                    }
                }
            }}
        }.padding(6*s).frame(maxWidth:.infinity,minHeight:67*s,alignment:.topLeading).modifier(StudioSurface(palette:p,selected:false,radius:10*s))
    }
    private func sectionTitle(_ title:String,_ symbol:String,_ s:CGFloat)->some View{
        HStack(spacing:5*s){Image(systemName:symbol).foregroundStyle(p.glyph).font(.system(size:12*s));Text(title).font(.system(size:15*s,weight:.semibold,design:.serif));Spacer()}.padding(.vertical,2*s)
    }
    private func categoryGrid(_ s:CGFloat)->some View{
        let categories=DrawingCatalog.categories
        return VStack(spacing:4*s){
            ForEach(Array(stride(from:0,to:categories.count,by:2)),id:\.self){index in
                HStack(spacing:6*s){
                    categoryCard(categories[index],s)
                    if index+1<categories.count{categoryCard(categories[index+1],s)}
                }
            }
        }
    }
    private func categoryCard(_ category:DrawingCategory,_ s:CGFloat)->some View{
        Button{activeCategory=category.id;panel = .category}label:{
            HStack(spacing:5*s){
                StudioIllustration(index:artIndex(category.id)).frame(width:35*s,height:30*s)
                VStack(alignment:.leading,spacing:2*s){
                    Text(category.name).font(.system(size:11.5*s,weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(category.description).font(.system(size:7.2*s,weight:.regular)).foregroundStyle(p.secondary).lineLimit(1).minimumScaleFactor(0.58)
                }.frame(maxWidth:.infinity,alignment:.leading)
                Image(systemName:"chevron.right").font(.system(size:9*s,weight:.medium)).foregroundStyle(p.glyph)
            }.padding(.horizontal,5*s).frame(minHeight:max(44,39*s)).modifier(StudioSurface(palette:p,selected:false,radius:7*s))
        }.accessibilityIdentifier("drawing-category-"+category.id).accessibilityLabel(category.name).accessibilityHint(category.description)
    }
    private func libraryFooter(_ s:CGFloat)->some View{
        HStack(spacing:0){
            ForEach(StudioTab.allCases,id:\.rawValue){tab in
                Button{switch tab{case .canvas:library=false;case .tools:filter = .all;query="";case .brushes:panel = .brushes;case .layers:panel = .layers;case .colour:openColour();case .settings:panel = .settings}}label:{
                    VStack(spacing:3*s){Image(systemName:tab.symbol).font(.system(size:18*s)).foregroundStyle(tab == .tools ? p.selectedInk:p.glyph);Text(tab.name).font(.system(size:10*s,design:.serif)).foregroundStyle(tab == .tools ? p.selectedInk:p.ink)}
                        .frame(maxWidth:.infinity,minHeight:max(44,42*s)).modifier(StudioSurface(palette:p,selected:tab == .tools,radius:10*s))
                }.accessibilityIdentifier("drawing-tab-"+tab.rawValue).accessibilityAddTraits(tab == .tools ? .isSelected:[])
            }
        }.padding(5*s).modifier(StudioSurface(palette:p,selected:false,radius:19*s))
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
            let basic=["pencil.graphite","pencil.mechanical","ink.fine","paint.watercolour","erase.hard","blend.smudge","stamp.leaf"]
            toolList(family=="Essential" ? basic.compactMap{DrawingCatalog.find($0)}:DrawingCatalog.tools.filter{$0.family==family && ["stroke","erase","blend","stamp"].contains($0.kind)})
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
                    }catch{playbackRunning=false;error="An animation frame could not be rendered.";return}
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
        }catch{self.pendingOpen=nil;error="This saved drawing is no longer available."}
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
            }catch{error="The file could not be prepared for sharing."}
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
