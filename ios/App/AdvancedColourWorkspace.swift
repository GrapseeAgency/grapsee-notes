import Foundation
import SwiftUI
import UIKit

private enum ColourStudioTab:String,CaseIterable,Identifiable {
    case harmony,palette,library,saved
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
    var icon:String{
        switch self{case .harmony:return "sparkles";case .palette:return "square.grid.2x2";case .library:return "photo.on.rectangle";case .saved:return "heart"}
    }
}
private enum ColourInputMode:String,CaseIterable,Identifiable {
    case rgb,hsb,hex
    var id:String{rawValue}
    var title:String{rawValue.uppercased()}
}
private enum ColourStudioOverlay:String {
    case savePalette,removePalette,help,more,generator
}

@MainActor
struct AdvancedColourWorkspace:View {
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperDetailed=false
    @State private var paperZoom=1.0
    @State private var paperPaletteID="builtin-paper-notebook"
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onSave:()->Void

    @State private var tab:ColourStudioTab = .harmony
    @State private var inputMode:ColourInputMode = .hsb
    @State private var hue=0.0
    @State private var saturation=0.6
    @State private var brightness=0.6
    @State private var hexInput=""
    @State private var lastApplied=""
    @State private var harmonyMode="analogous"
    @State private var harmonyVariant=0
    @State private var generatorStyle="warm-countryside"
    @State private var generatorVariant=0
    @State private var generatorSeed=""
    @State private var fullWheel=false
    @State private var paletteName=""
    @State private var pendingPalette:[String]=[]
    @State private var pendingRemoval:AdvancedPalette?
    @State private var manualColours:[String]=[]
    @State private var overlay:ColourStudioOverlay?
    @State private var message=""
    @State private var started=false
    @State private var extracted:[String]=[]
    @State private var extractionCount=5
    @State private var includePaper=false
    @State private var extractionTask:Task<Void,Never>?

    private enum InputFocus:Hashable{case hex,palette}
    @FocusState private var inputFocus:InputFocus?

    private var foreground:String{engine.brush.color}
    private var background:String{engine.document.secondaryColor}
    private var opacity:Double{engine.brush.opacity}
    private var state:AdvancedColourState{engine.document.advancedColourState ?? AdvancedColourState()}
    private var harmony:[String]{
        AdvancedColourMath.harmony(hex:foreground,mode:harmonyMode,variant:harmonyVariant)
    }
    private var generated:[[String]] {
        let seed=generatorSeed.isEmpty ? foreground:generatorSeed
        return [AdvancedColourMath.generatedPalette(seedHex:seed,style:generatorStyle,variant:generatorVariant),
                AdvancedColourMath.generatedPalette(seedHex:seed,style:generatorStyle,variant:(generatorVariant+1)%5)]
    }

    var body:some View{
        ZStack {
            if paper && !paperDetailed{paperColourPage}
            else{
            VStack(spacing:metrics.gap){
                header
                if fullWheel {
                    wheelPanel.frame(maxWidth:.infinity,maxHeight:.infinity)
                        .padding(.horizontal,metrics.edge)
                }else{
                    HStack(spacing:metrics.gap){
                        if layout.left{AdvancedRail(page:.colourStudio,metrics:metrics,onPage:onPageChange,onClose:onClose,
                                     onEffects:{onPageChange(.effects)},onMore:{overlay = .more},onPalettes:{tab = .palette},selectedOverride:tab == .harmony ? nil:"palettes")
                            .frame(width:metrics.x(155))}
                        if layout.right{wheelPanel.frame(width:metrics.x(635));rightPanel.frame(maxWidth:.infinity)}else{wheelPanel.frame(maxWidth:.infinity)}
                    }.padding(.horizontal,metrics.edge).frame(maxHeight:.infinity)
                }
            }.padding(.bottom,metrics.edge)
            }
            if !message.isEmpty{
                VStack{Spacer();Text(message).font(.system(size:metrics.font(17),design:.serif))
                    .padding(10).modifier(AdvancedPlate(radius:12)).padding(8)
                    .accessibilityIdentifier("advanced-colour-feedback")}
                    .allowsHitTesting(false)
            }
            if let overlay {overlayView(overlay)}
        }
        .onChange(of:overlay){_ in inputFocus=nil}
        .onDisappear{extractionTask?.cancel()}
        .onAppear{
            guard !started else{return};started=true
            synchronize(force:true);generatorSeed=foreground
            if let id=state.activePaletteId{paperPaletteID=id}
        }
        .onChange(of:foreground){_ in synchronize(force:false)}
    }


    // Paper 11.07: true hue/S/V input, exact RGB/HEX and the actual saved
    // palette catalogue. No invented recent colors or saved personal data.
    private var paperColourPage:some View{
        VStack(spacing:0){
            PaperAdvancedHeader(title:"Colour studio",zoom:$paperZoom,focus:$fullWheel,canUndo:engine.canUndo,canRedo:engine.canRedo,
                undo:{_ = engine.undo()},redo:{_ = engine.redo()},onClose:onClose,onLayers:{onPageChange(.layers)},onExport:{onPageChange(.importExport)},
                onMore:{overlay = .more},onSave:onSave)
            if fullWheel{paperColourWheelPanel.padding(.horizontal,25).padding(.vertical,18)}
            else{
                PaperAdvancedColumns(engine:$engine,page:.colourStudio,onPage:onPageChange,onClose:onClose,onMore:{overlay = .more},
                    showLeft:layout.left,showRight:layout.right,preferredInspectorWidth:270,
                    center:{paperColourWheelPanel.padding(.horizontal,25).padding(.vertical,18)},
                    inspector:{paperColourInspector})
            }
        }
    }
    private var paperColourWheelPanel:some View{
        GeometryReader{geometry in
            HStack(spacing:16){
                PaperSquareHSVWheel(hue:hue,saturation:saturation,brightness:brightness,onSet:{h,s,b in setHSB(h,s,b)})
                    .frame(width:max(80,min(geometry.size.height-24,geometry.size.width*0.56)))
                    .scaleEffect(paperZoom).clipped().frame(maxWidth:.infinity,maxHeight:.infinity)
                ScrollView(.vertical,showsIndicators:false){
                    VStack(alignment:.leading,spacing:5){
                        ColorPicker(selection:nativeColour(foreground:true),supportsOpacity:false){
                            RoundedRectangle(cornerRadius:12).fill(AdvancedTheme.colour(foreground)).frame(height:75)
                        }.frame(minHeight:75).accessibilityLabel("Current foreground colour").accessibilityValue(foreground).accessibilityIdentifier("advanced-colour-foreground")
                        HStack{
                            PaperCopy(value:"Hex",size:12.5,color:p.secondary)
                            Spacer(minLength:3)
                            TextField("Hex",text:$hexInput).font(GrapseePaperTypography.font(13,bold:true)).foregroundStyle(p.text)
                                .textInputAutocapitalization(.characters).autocorrectionDisabled().focused($inputFocus,equals:.hex)
                                .submitLabel(.done).onSubmit{applyHexInput()}.multilineTextAlignment(.trailing).frame(minHeight:44)
                                .accessibilityIdentifier("advanced-colour-hex")
                        }.padding(.top,5)
                        Rectangle().fill(p.divider).frame(height:0.7)
                        ForEach(0..<3){channel in
                            HStack{
                                PaperCopy(value:["R","G","B"][channel],size:12.5,color:p.secondary)
                                Spacer(minLength:3)
                                TextField(["Red","Green","Blue"][channel],value:rgbBinding(channel),format:.number.precision(.fractionLength(0)).grouping(.never))
                                    .font(GrapseePaperTypography.font(13,bold:true)).foregroundStyle(p.text).keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing).frame(minHeight:44)
                                    .accessibilityIdentifier("advanced-colour-"+["r","g","b"][channel])
                            }
                        }
                    }.padding(.vertical,12)
                }.scrollDismissesKeyboard(.interactively).frame(width:max(98,min(135,geometry.size.width*0.31)))
            }.padding(.horizontal,20).frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background(p.surface,in:RoundedRectangle(cornerRadius:6)).accessibilityIdentifier("advanced-colour-wheel-panel")
            .toolbar{ToolbarItemGroup(placement:.keyboard){Spacer();Button("Done"){applyHexInput();UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)}}}
    }
    private var paperPaletteChoices:[AdvancedPalette]{
        // The existing engine resolves real saved palettes first. Avoid
        // presenting two different labels for the same valid imported ID.
        let savedIDs=Set(state.savedPalettes.map(\.id))
        return AdvancedColourMath.libraryPalettes.filter{!savedIDs.contains($0.id)}+state.savedPalettes
    }
    private var paperActivePalette:AdvancedPalette?{
        let choices=paperPaletteChoices
        if let active=state.activePaletteId,let saved=choices.first(where:{$0.id==active}){return saved}
        // Built-in selection remains a local display choice until the paired
        // portable model supports durable builtin identity. Never advertise a
        // saved set that the actual engine no longer has selected.
        if !state.savedPalettes.contains(where:{$0.id==paperPaletteID}),
           let selected=choices.first(where:{$0.id==paperPaletteID}){return selected}
        let savedIDs=Set(state.savedPalettes.map(\.id))
        let library=choices.filter{!savedIDs.contains($0.id)}
        return library.first(where:{$0.id=="builtin-paper-notebook"}) ?? library.first
    }
    private var paperColourInspector:some View{
        ScrollView(.vertical,showsIndicators:false){
            VStack(alignment:.leading,spacing:1){
                HStack{
                    PaperCopy(value:"Palette",size:17,bold:true,color:p.text)
                    Spacer()
                    Button{
                        if engine.selectTool("color.pick"){onClose()}else{toast("Colour picker unavailable")}
                    }label:{GrapseePaperIcon(name:"Pipette",size:21,color:p.action).frame(width:44,height:44).contentShape(Rectangle())}
                        .accessibilityLabel("Sample artwork colour").accessibilityIdentifier("advanced-colour-eyedropper")
                }.padding(.horizontal,17)
                if !paperPaletteChoices.isEmpty{
                    PaperAdvancedMenu(title:"Saved sets",items:paperPaletteChoices.map(\.id),selection:paperActivePalette?.id ?? "",
                        label:{id in paperPaletteChoices.first(where:{$0.id==id})?.name ?? "Choose palette"},id:"paper-colour-saved-set",choose:{id in
                            if engine.applyAdvancedPalette(id){paperPaletteID=id;synchronize(force:true)}
                            else{toast("Palette is unavailable")}
                        }).padding(.horizontal,17)
                }
                if let palette=paperActivePalette{
                    ScrollView(.horizontal,showsIndicators:false){
                        LazyVGrid(columns:Array(repeating:GridItem(.fixed(44),spacing:0),count:6),spacing:0){
                            ForEach(palette.colors,id:\.self){value in paperColourTile(value,round:false,id:"paper-colour-swatch-"+String(value.dropFirst()))}
                        }.padding(.horizontal,3)
                    }
                }
                PaperCopy(value:"Recent",size:14,bold:true,color:p.text).padding(.horizontal,17).padding(.top,17).padding(.bottom,6)
                if state.recentColors.isEmpty{PaperCopy(value:"Choose a colour to start your history.",size:12,color:p.secondary).padding(.horizontal,17).padding(.bottom,12)}
                else{
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack(spacing:0){
                            ForEach(state.recentColors,id:\.self){value in paperColourTile(value,round:true,id:"advanced-colour-recent-"+String(value.dropFirst()))}
                        }.padding(.horizontal,3)
                    }
                }
                Button{paperDetailed=true}label:{
                    PaperCopy(value:"More colour tools",size:12,bold:true,color:p.secondary).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }.padding(.horizontal,17).accessibilityIdentifier("paper-colour-more-tools")
            }.padding(.vertical,10)
        }.accessibilityIdentifier("advanced-colour-library-panel")
    }
    private func paperColourTile(_ value:String,round:Bool,id:String)->some View{
        let selected=foreground.uppercased()==value.uppercased()
        return Button{applyForeground(value,opacity:opacity);synchronize(force:true)}label:{
            ZStack{
                if round{
                    Circle().fill(AdvancedTheme.colour(value)).frame(width:29,height:29)
                    if selected{Circle().strokeBorder(p.action,lineWidth:1.5).frame(width:36,height:36)}
                }else{
                    RoundedRectangle(cornerRadius:8).fill(AdvancedTheme.colour(value)).frame(width:30,height:29)
                    if selected{RoundedRectangle(cornerRadius:10).strokeBorder(p.action,lineWidth:1.5).frame(width:36,height:35)}
                }
                if selected{GrapseePaperIcon(name:"Check",size:16,color:Color.white).shadow(color:.black.opacity(0.6),radius:1)}
            }.frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel("Use colour "+value).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }

    private var header:some View {
        AdvancedHeader(title:"Colour Studio",symbol:"paintpalette",metrics:metrics,onClose:onClose){
            HStack(spacing:metrics.gap){
                AdvancedIconButton(symbol:"square.and.arrow.down",label:"Save drawing",id:"advanced-colour-save-drawing",metrics:metrics){onSave()}
                AdvancedIconButton(symbol:"info.circle",label:"Colour help",id:"advanced-colour-help",metrics:metrics){overlay = .help}
                AdvancedIconButton(symbol:"ellipsis",label:"Colour options",id:"advanced-colour-more",metrics:metrics){overlay = .more}
            }
        }.background(alignment:.top){
            HStack{
                Spacer()
                Image("advanced_colour_canopy").resizable().scaledToFit().frame(width:metrics.x(246),height:metrics.x(91))
                Spacer()
                Image("advanced_colour_corner_foliage").resizable().scaledToFit().frame(width:metrics.x(142),height:metrics.x(77))
                Spacer(minLength:metrics.x(110))
            }.offset(y:-metrics.x(22)).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    // Reference 03 left panel: ring/triangle, two live colour chips, four
    // independent parameter sliders, exact RGB/HSB/HEX native fields.
    private var wheelPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-colour-wheel-panel",padding:16){
            ScrollView(.vertical,showsIndicators:true){
                VStack(alignment:.leading,spacing:metrics.gap){
                    HStack(alignment:.top,spacing:metrics.gap){
                        wheelArea.frame(maxWidth:.infinity)
                        swatches.frame(width:max(70,metrics.x(132)))
                    }
                    HStack(alignment:.top,spacing:metrics.gap){
                        colourSliders.frame(maxWidth:.infinity)
                        exactInputs.frame(width:max(115,metrics.x(198)))
                    }
                }.frame(maxWidth:.infinity)
            }.accessibilityIdentifier("advanced-colour-wheel-scroll")
        }
    }
    private var wheelArea:some View{
        VStack(spacing:2){
            HStack{
                AdvancedIconButton(symbol:"eyedropper",label:"Sample artwork colour",id:"advanced-colour-eyedropper",metrics:metrics){
                    if engine.selectTool("color.pick"){onClose()}else{toast("Colour picker is unavailable")}
                }
                Spacer()
                AdvancedIconButton(symbol:fullWheel ? "arrow.down.right.and.arrow.up.left":"viewfinder",
                                   label:fullWheel ? "Return to colour panels":"Focus colour wheel",
                                   id:"advanced-colour-focus",metrics:metrics,selected:fullWheel){fullWheel.toggle()}
            }.padding(.horizontal,4)
            HSVWheel(hue:hue,saturation:saturation,brightness:brightness,onSet:{h,s,b in setHSB(h,s,b)})
                .frame(maxWidth:fullWheel ? metrics.x(670):metrics.x(406))
                .aspectRatio(1,contentMode:.fit)
                .accessibilityIdentifier("advanced-colour-wheel")
        }
    }
    private var swatches:some View{
        VStack(spacing:metrics.gap){
            Text("Foreground").font(.system(size:metrics.font(19,floor:12),design:.serif)).lineLimit(1)
            ColorPicker("Foreground colour",selection:nativeColour(foreground:true),supportsOpacity:false)
                .labelsHidden().scaleEffect(metrics.compact ? 1.35:1.5)
                .frame(width:max(51,metrics.x(83)),height:max(51,metrics.x(83)))
                .background(AdvancedTheme.colour(foreground).opacity(opacity))
                .clipShape(RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(AdvancedTheme.ink,lineWidth:1.2))
                .accessibilityIdentifier("advanced-colour-foreground")
            AdvancedIconButton(symbol:"arrow.left.arrow.right",label:"Swap foreground and background",id:"advanced-colour-swap",metrics:metrics){
                if engine.swapAdvancedColours(){synchronize(force:true)}else{toast("Colours could not be swapped")}
            }
            Text("Background").font(.system(size:metrics.font(19,floor:12),design:.serif)).lineLimit(1)
            ColorPicker("Background colour",selection:nativeColour(foreground:false),supportsOpacity:false)
                .labelsHidden().scaleEffect(metrics.compact ? 1.35:1.5)
                .frame(width:max(51,metrics.x(83)),height:max(51,metrics.x(83)))
                .background(AdvancedTheme.colour(background)).clipShape(RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(AdvancedTheme.ink,lineWidth:1.2))
                .accessibilityIdentifier("advanced-colour-background")
            Spacer(minLength:2)
        }.padding(.top,metrics.x(39))
    }
    private var colourSliders:some View {
        VStack(alignment:.leading,spacing:metrics.x(15)){
            ColourTrack(title:"Hue",value:Binding(get:{hue},set:{setHSB($0,saturation,brightness)}),range:0...360,
                        reading:"\(Int(hue.rounded()))°",gradient:[.red,.yellow,.green,.cyan,.blue,Color(hue:5.0/6,saturation:1,brightness:1),.red],
                        metrics:metrics,id:"advanced-colour-hue",knobColour:Color(hue:hue/360,saturation:1,brightness:1))
            ColourTrack(title:"Saturation",value:Binding(get:{saturation},set:{setHSB(hue,$0,brightness)}),range:0...1,
                        reading:"\(Int((saturation*100).rounded()))%",gradient:[Color(hue:hue/360,saturation:0,brightness:brightness),Color(hue:hue/360,saturation:1,brightness:brightness)],
                        metrics:metrics,id:"advanced-colour-saturation",knobColour:AdvancedTheme.colour(foreground))
            ColourTrack(title:"Brightness",value:Binding(get:{brightness},set:{setHSB(hue,saturation,$0)}),range:0...1,
                        reading:"\(Int((brightness*100).rounded()))%",gradient:[.black,Color(hue:hue/360,saturation:saturation,brightness:1)],
                        metrics:metrics,id:"advanced-colour-brightness",knobColour:AdvancedTheme.colour(foreground))
            ColourTrack(title:"Opacity",value:Binding(get:{opacity},set:{applyForeground(foreground,opacity:$0)}),range:0...1,
                        reading:"\(Int((opacity*100).rounded()))%",gradient:[AdvancedTheme.colour(foreground).opacity(0),AdvancedTheme.colour(foreground)],
                        metrics:metrics,id:"advanced-colour-opacity",checker:true,knobColour:AdvancedTheme.colour(foreground).opacity(opacity))
        }
    }
    private var exactInputs:some View{
        VStack(alignment:.leading,spacing:metrics.gap){
            HStack(spacing:1){
                ForEach(ColourInputMode.allCases){mode in
                    AdvancedChip(title:mode.title,metrics:metrics,selected:inputMode==mode,id:"advanced-colour-mode-"+mode.rawValue,minimum:34){inputFocus=nil;inputMode=mode}
                }
            }
            if inputMode == .hsb{
                numberField("H",value:Binding(get:{hue},set:{setHSB(min(360,max(0,$0)),saturation,brightness)}),bounds:0...360,step:1,id:"advanced-colour-h")
                numberField("S",value:Binding(get:{saturation*100},set:{setHSB(hue,min(1,max(0,$0/100)),brightness)}),bounds:0...100,step:1,id:"advanced-colour-s")
                numberField("B",value:Binding(get:{brightness*100},set:{setHSB(hue,saturation,min(1,max(0,$0/100)))}),bounds:0...100,step:1,id:"advanced-colour-b")
            }else if inputMode == .rgb{
                numberField("R",value:rgbBinding(0),bounds:0...255,step:1,id:"advanced-colour-r")
                numberField("G",value:rgbBinding(1),bounds:0...255,step:1,id:"advanced-colour-g")
                numberField("B",value:rgbBinding(2),bounds:0...255,step:1,id:"advanced-colour-rgb-b")
            }else{
                TextField("#RRGGBB",text:$hexInput).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(.system(size:metrics.font(17),design:.serif)).textFieldStyle(.roundedBorder)
                    .focused($inputFocus,equals:.hex).submitLabel(.done).onSubmit{applyHexInput()}
                    .accessibilityIdentifier("advanced-colour-hex-input")
                AdvancedChip(title:"Apply HEX",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-colour-hex-apply"){
                    applyHexInput()
                }
            }
            HStack(spacing:4){
                Text(foreground).font(.system(size:metrics.font(17,floor:11),design:.monospaced))
                    .lineLimit(1).minimumScaleFactor(0.62)
                Spacer(minLength:2)
                Button{UIPasteboard.general.string=foreground;toast("Colour code copied")}label:{
                    Image(systemName:"doc.on.doc").foregroundStyle(AdvancedTheme.glyph).frame(width:32,height:35)
                }.accessibilityIdentifier("advanced-colour-copy-hex").accessibilityLabel("Copy foreground HEX")
            }.padding(5).modifier(AdvancedPlate(radius:9,subtle:true))
        }.padding(6).modifier(AdvancedPlate(radius:12,subtle:true))
    }
    private func numberField(_ title:String,value:Binding<Double>,bounds:ClosedRange<Double>,step:Double,id:String)->some View{
        HStack(spacing:5){
            Text(title).font(.system(size:metrics.font(17),design:.serif)).frame(width:16)
            HStack(spacing:1){
                TextField(title,value:value,format:.number.precision(.fractionLength(0...1)).grouping(.never))
                    .keyboardType(.decimalPad).multilineTextAlignment(.leading)
                    .font(.system(size:metrics.font(18,floor:11),design:.serif)).accessibilityIdentifier(id+"-input")
                VStack(spacing:0){
                    Button{value.wrappedValue=min(bounds.upperBound,value.wrappedValue+step)}label:{Image(systemName:"chevron.up").frame(width:22,height:18)}
                        .accessibilityLabel("Increase "+title)
                    Button{value.wrappedValue=max(bounds.lowerBound,value.wrappedValue-step)}label:{Image(systemName:"chevron.down").frame(width:22,height:18)}
                        .accessibilityLabel("Decrease "+title)
                }.font(.system(size:10,weight:.medium)).foregroundStyle(AdvancedTheme.glyph)
            }.padding(.horizontal,7).frame(minHeight:metrics.hit(38)).modifier(AdvancedPlate(radius:13,subtle:true))
        }
    }
    private func rgbBinding(_ channel:Int)->Binding<Double>{
        Binding(get:{
            guard let rgb=AdvancedColourMath.fromHex(foreground)else{return 0}
            return Double([rgb.red,rgb.green,rgb.blue][channel])
        },set:{next in
            guard next.isFinite,let rgb=AdvancedColourMath.fromHex(foreground)else{return}
            var channels=[rgb.red,rgb.green,rgb.blue]
            channels[channel]=Int(min(255,max(0,next.rounded())))
            if let value=AdvancedColourMath.fromRGB(red:channels[0],green:channels[1],blue:channels[2]){
                applyForeground(value,opacity:opacity);synchronize(force:true)
            }
        })
    }

    // Reference 03 right panel, all cards act on actual generated or saved
    // palettes. Built-in examples are never counted as personal saved items.
    private var rightPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-colour-library-panel",padding:9){
            VStack(spacing:metrics.gap){
                HStack(spacing:2){
                    ForEach(ColourStudioTab.allCases){item in
                        AdvancedChip(title:item.title,symbol:item.icon,metrics:metrics,selected:tab==item,
                                     id:"advanced-colour-tab-"+item.rawValue,minimum:47){tab=item}
                    }
                }
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:metrics.gap){
                        switch tab{
                        case .harmony:
                            harmonySection
                            generatorSection
                            savedSection(limit:3)
                            recentSection
                        case .palette:
                            manualSection
                            recentSection
                        case .library:librarySection
                        case .saved:savedSection(limit:nil);recentSection
                        }
                    }
                }.accessibilityIdentifier("advanced-colour-library-scroll")
            }
        }
    }

    private var harmonySection:some View {
        VStack(alignment:.leading,spacing:8){
            AdvancedTitle(title:"Harmonious Palettes",symbol:"leaf",metrics:metrics){
                AdvancedIconButton(symbol:"info.circle",label:"Harmony explanation",id:"advanced-colour-harmony-info",metrics:metrics){overlay = .help}
            }
            HStack(spacing:3){
                ForEach(AdvancedColourMath.harmonyModes,id:\.self){mode in
                    AdvancedChip(title:mode.capitalized,metrics:metrics,selected:harmonyMode==mode,id:"advanced-colour-harmony-"+mode,minimum:35){
                        harmonyMode=mode;harmonyVariant=0
                    }
                }
            }
            paletteStrip(harmony,id:"harmony",saveTitle:harmonyMode.capitalized+" Palette",showSave:true)
            HStack(spacing:7){
                Spacer()
                ForEach(0..<5,id:\.self){variant in
                    Button{harmonyVariant=variant}label:{
                        Circle().fill(harmonyVariant==variant ? AdvancedTheme.glyph:AdvancedTheme.border)
                            .frame(width:7,height:7).frame(width:24,height:27)
                    }.accessibilityIdentifier("advanced-colour-harmony-variant-\(variant)")
                        .accessibilityLabel("Harmony variation \(variant+1)").accessibilityAddTraits(harmonyVariant==variant ? .isSelected:[])
                }
                Spacer()
            }
        }
    }
    private var generatorSection:some View{
        VStack(alignment:.leading,spacing:7){
            AdvancedTitle(title:"Palette Generator",symbol:"leaf",metrics:metrics){EmptyView()}
                .background(alignment:.trailing){
                    Image("advanced_palette_generator_landscape").resizable().scaledToFit()
                        .frame(width:metrics.x(260),height:metrics.x(51)).opacity(0.8)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            HStack(spacing:4){
                AdvancedIconButton(symbol:"slider.horizontal.3",label:"Palette generator settings",id:"advanced-colour-generator-settings",metrics:metrics){overlay = .generator}
                AdvancedMenu(title:"",values:AdvancedColourMath.generatorStyles,selected:generatorStyle,label:{pretty($0)},
                             onPick:{generatorStyle=$0;generatorSeed=foreground;generatorVariant=0},metrics:metrics,id:"advanced-colour-generator-style")
                AdvancedChip(title:"Generate",symbol:"sparkles",metrics:metrics,selected:true,id:"advanced-colour-generate"){
                    generatorSeed=foreground;generatorVariant=(generatorVariant+1)%5
                }.frame(width:max(85,metrics.x(154)))
            }
            VStack(spacing:4){
                ForEach(Array(generated.enumerated()),id:\.offset){entry in
                    paletteStrip(entry.element,id:"generated-\(entry.offset)",saveTitle:pretty(generatorStyle)+" "+String(entry.offset+1),showSave:true)
                }
            }
        }.padding(.vertical,5)
    }
    private func paletteStrip(_ colors:[String],id:String,saveTitle:String,showSave:Bool)->some View{
        HStack(spacing:3){
            ForEach(Array(colors.enumerated()),id:\.offset){entry in
                Button{applyForeground(entry.element,opacity:opacity);synchronize(force:true)}label:{
                    RoundedRectangle(cornerRadius:metrics.x(14)).fill(AdvancedTheme.colour(entry.element))
                        .overlay(RoundedRectangle(cornerRadius:metrics.x(14)).strokeBorder(AdvancedTheme.ink.opacity(0.36),lineWidth:0.55))
                        .frame(maxWidth:.infinity,minHeight:max(36,metrics.x(62)))
                }.accessibilityIdentifier("advanced-colour-"+id+"-swatch-\(entry.offset)")
                    .accessibilityLabel("Use colour "+entry.element)
            }
            if showSave{
                AdvancedIconButton(symbol:"heart",label:"Save \(saveTitle)",id:"advanced-colour-"+id+"-save",metrics:metrics){
                    beginSave(name:saveTitle,colors:colors)
                }
            }
        }.padding(5).modifier(AdvancedPlate(radius:metrics.x(15),subtle:true))
    }
    private func savedSection(limit:Int?)->some View{
        VStack(alignment:.leading,spacing:7){
            AdvancedRule()
            HStack{
                Image(systemName:"folder").foregroundStyle(AdvancedTheme.glyph).font(.system(size:metrics.font(23,floor:16)))
                Text("Saved Palettes").font(.system(size:metrics.font(23,floor:14),weight:.semibold,design:.serif))
                Text(String(state.savedPalettes.count)).font(.caption).padding(5).modifier(AdvancedPlate(radius:11,subtle:true))
                Spacer()
                if limit != nil {
                    Button{tab = .saved}label:{Label("View All",systemImage:"chevron.right").font(.system(size:metrics.font(17),design:.serif))}
                        .accessibilityIdentifier("advanced-colour-view-all-saved")
                }
            }
            if state.savedPalettes.isEmpty{
                Text("Save a generated or custom palette to use it again in this drawing.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                    .padding(10).frame(maxWidth:.infinity,alignment:.leading)
            }else{
                let palettes=limit.map{Array(state.savedPalettes.prefix($0))} ?? state.savedPalettes
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:3),spacing:6){
                    ForEach(palettes){paletteCard($0,saved:true)}
                }
            }
        }
    }
    private var librarySection:some View{
        VStack(alignment:.leading,spacing:8){
            Text("Built-in palette library").font(.system(size:metrics.font(23,floor:14),weight:.semibold,design:.serif))
            Text("Offline curated colour sets. Nothing is marked saved until you choose it.")
                .font(.caption).foregroundStyle(AdvancedTheme.secondary)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:2),spacing:6){
                ForEach(AdvancedColourMath.libraryPalettes){paletteCard($0,saved:false)}
            }
        }
    }
    private func paletteCard(_ palette:AdvancedPalette,saved:Bool)->some View {
        VStack(alignment:.leading,spacing:5){
            HStack(spacing:1){
                ForEach(Array(palette.colors.enumerated()),id:\.offset){entry in
                    Button{applyForeground(entry.element,opacity:opacity);synchronize(force:true)}label:{
                        RoundedRectangle(cornerRadius:4).fill(AdvancedTheme.colour(entry.element))
                            .frame(maxWidth:.infinity,minHeight:max(30,metrics.x(47)))
                    }.accessibilityLabel("Use "+entry.element).accessibilityIdentifier("advanced-colour-palette-"+palette.id+"-"+String(entry.offset))
                }
            }
            HStack{
                Text(palette.name).font(.system(size:metrics.font(16,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.56)
                Spacer(minLength:1)
                Menu{
                    if saved{
                        Button("Use palette"){if engine.applyAdvancedPalette(palette.id){if paper{paperPaletteID=palette.id};synchronize(force:true);toast("Palette applied")}else{toast("Palette is unavailable")}}
                        Button("Remove palette",role:.destructive){pendingRemoval=palette;overlay = .removePalette}
                    }else{
                        Button("Save palette"){beginSave(name:palette.name,colors:palette.colors)}
                    }
                    Button("Copy HEX colours"){UIPasteboard.general.string=palette.colors.joined(separator:", ");toast("Palette colours copied")}
                }label:{Image(systemName:"ellipsis").frame(width:25,height:30).foregroundStyle(AdvancedTheme.glyph)}
                    .accessibilityIdentifier("advanced-colour-palette-menu-"+palette.id)
            }
        }.padding(6).modifier(AdvancedPlate(selected:saved && state.activePaletteId==palette.id,radius:10,subtle:true))
            .accessibilityIdentifier("advanced-colour-palette-card-"+palette.id)
    }
    private var recentSection:some View{
        VStack(alignment:.leading,spacing:7){
            AdvancedRule()
            HStack{
                Image(systemName:"clock").foregroundStyle(AdvancedTheme.glyph).font(.system(size:metrics.font(23,floor:16)))
                Text("Recent Colours").font(.system(size:metrics.font(23,floor:14),weight:.semibold,design:.serif))
                Spacer()
                Button("Clear"){engine.clearAdvancedRecentColours();toast("Recent colours cleared")}
                    .font(.system(size:metrics.font(17),design:.serif)).disabled(state.recentColors.isEmpty)
                    .accessibilityIdentifier("advanced-colour-recent-clear")
            }
            if state.recentColors.isEmpty{
                Text("Colours you choose will appear here.").font(.caption).foregroundStyle(AdvancedTheme.secondary).padding(6)
            }else{
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:4){
                        ForEach(state.recentColors,id:\.self){value in
                            Button{applyForeground(value,opacity:opacity);synchronize(force:true)}label:{
                                RoundedRectangle(cornerRadius:10).fill(AdvancedTheme.colour(value))
                                    .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(AdvancedTheme.ink.opacity(0.4),lineWidth:0.6))
                                    .frame(width:max(38,metrics.x(49)),height:max(38,metrics.x(49)))
                            }.accessibilityIdentifier("advanced-colour-recent-"+String(value.dropFirst())).accessibilityLabel("Use recent colour "+value)
                        }
                    }
                }
            }
        }
    }
    private var manualSection:some View{
        VStack(alignment:.leading,spacing:8){
            Text("Custom palette").font(.system(size:metrics.font(23,floor:14),weight:.semibold,design:.serif))
            Text("Collect up to 18 exact colours. Save it in this drawing or copy its HEX values.")
                .font(.caption).foregroundStyle(AdvancedTheme.secondary)
            AdvancedChip(title:"Add foreground colour",symbol:"plus",metrics:metrics,id:"advanced-colour-manual-add"){
                guard manualColours.count<18,!manualColours.contains(foreground)else{toast("This colour is present or the palette is full");return}
                manualColours.append(foreground)
            }
            ForEach(manualColours,id:\.self){value in
                HStack{
                    Button {applyForeground(value,opacity:opacity);synchronize(force:true)}label:{
                        HStack{RoundedRectangle(cornerRadius:4).fill(AdvancedTheme.colour(value)).frame(width:35,height:30);Text(value);Spacer()}
                    }
                    Button{manualColours.removeAll{$0==value}}label:{Image(systemName:"trash").frame(width:38,height:38)}
                        .accessibilityIdentifier("advanced-colour-manual-remove-"+String(value.dropFirst()))
                }
            }
            AdvancedChip(title:"Save custom palette",symbol:"heart",metrics:metrics,selected:manualColours.count>=2,id:"advanced-colour-manual-save"){
                beginSave(name:"",colors:manualColours)
            }
            Divider()
            Text("From artwork").font(.system(size:metrics.font(23,floor:14),weight:.semibold,design:.serif))
            Text("Extract real visible colors from a 512px preview of this frame. Original artwork stays unchanged.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            HStack{
                ForEach([5,8,12],id:\.self){amount in AdvancedChip(title:"\(amount)",symbol:"paintpalette",metrics:metrics,selected:extractionCount==amount,id:"advanced-colour-extraction-count-\(amount)"){extractionCount=amount;extracted=[]}}
            }
            AdvancedToggle(title:"Include paper",value:Binding(get:{includePaper},set:{includePaper=$0;extracted=[]}),metrics:metrics,id:"advanced-colour-extraction-paper")
            AdvancedChip(title:extractionTask==nil ? "Extract artwork palette":"Extracting…",symbol:"eyedropper",metrics:metrics,selected:extractionTask==nil,id:"advanced-colour-extract-artwork"){extractArtwork()}
                .disabled(extractionTask != nil)
            ForEach(Array(stride(from:0,to:extracted.count,by:6)),id:\.self){start in
                paletteStrip(Array(extracted[start..<min(start+6,extracted.count)]),id:"extracted-\(start/6)",saveTitle:"Artwork",showSave:false)
            }
            if !extracted.isEmpty{AdvancedChip(title:"Save extracted palette",symbol:"heart",metrics:metrics,selected:extracted.count>=2,id:"advanced-colour-extracted-save"){beginSave(name:"Artwork",colors:extracted)}.disabled(extracted.count<2)}
        }
    }

    private func extractArtwork(){
        guard extractionTask==nil else{return}
        let original=engine.document,wanted=extractionCount,paper=includePaper;var render=original
        if !paper{render.transparentPaper=true}
        extracted=[]
        let snapshot=render
        extractionTask=Task{
            defer{extractionTask=nil}
            do{
                let colors=try await Task.detached(priority:.userInitiated){try Self.extractColors(snapshot,count:wanted)}.value
                guard !Task.isCancelled else{return}
                let current=engine.document
                guard current.id==original.id,current.width==original.width,current.height==original.height,current.activeFrame==original.activeFrame,current.background==original.background,current.transparentPaper==original.transparentPaper,current.paperTexture==original.paperTexture,current.advancedPaperSurface==original.advancedPaperSurface,extractionCount==wanted,includePaper==paper else{toast("Artwork or extraction settings changed; extract again.");return}
                extracted=colors;toast(colors.isEmpty ? "No visible artwork colors. Draw something or include paper.":"Extracted \(colors.count) actual colors from the current artwork preview.")
            }catch{if !Task.isCancelled{toast(error.localizedDescription)}}
        }
    }
    private nonisolated static func extractColors(_ snapshot:DrawingDocument,count:Int)throws->[String]{
        let png=try DrawingStudioRenderer.framePreviewData(document:snapshot,frameId:snapshot.activeFrameId,maximumSide:512)
        guard let cg=UIImage(data:png)?.cgImage,(1...512).contains(cg.width),(1...512).contains(cg.height)else{throw DrawingGeometryError.invalid("Could not rasterize the current artwork preview.")}
        let w=cg.width,h=cg.height;var bytes=[UInt8](repeating:0,count:w*h*4)
        let ok=bytes.withUnsafeMutableBytes{raw -> Bool in
            guard let base=raw.baseAddress,let context=CGContext(data:base,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
            context.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
        }
        guard ok else{throw DrawingGeometryError.invalid("Could not decode artwork colors.")}
        let pixels=(0..<w*h).map{i->UInt32 in let j=i*4,a=UInt32(bytes[j+3]);guard a>0 else{return 0};func straight(_ v:UInt8)->UInt32{min(255,(UInt32(v)*255+a/2)/a)};return (a<<24)|(straight(bytes[j])<<16)|(straight(bytes[j+1])<<8)|straight(bytes[j+2])}
        return try AdvancedArtworkPalette.extract(pixels,width:w,height:h,count:count)
    }

    private func overlayView(_ item:ColourStudioOverlay)->some View{
        ZStack{
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{inputFocus=nil;overlay=nil}
            VStack(alignment:.leading,spacing:8){
                HStack{
                    Text(overlayTitle(item)).font(.system(size:22,weight:.semibold,design:.serif))
                    Spacer()
                    AdvancedIconButton(symbol:"xmark",label:"Close colour panel",id:"advanced-colour-overlay-close",metrics:metrics){inputFocus=nil;overlay=nil}
                }
                AdvancedRule()
                ScrollView{VStack(alignment:.leading,spacing:8){overlayContent(item)}}
            }.padding(16).frame(width:min(490,metrics.width*0.72),height:min(400,metrics.height*0.79))
                .modifier(AdvancedPlate(radius:22)).accessibilityIdentifier("advanced-colour-overlay-"+item.rawValue).accessibilityAddTraits(.isModal)
        }
    }
    private func overlayTitle(_ item:ColourStudioOverlay)->String{
        switch item{case .savePalette:return "Save palette";case .removePalette:return "Remove palette?";case .help:return "Colour Studio";case .more:return "Workspace tools";case .generator:return "Palette Generator"}
    }
    @ViewBuilder private func overlayContent(_ item:ColourStudioOverlay)->some View{
        switch item{
        case .savePalette:
            TextField("Palette name",text:$paletteName).textFieldStyle(.roundedBorder)
                .focused($inputFocus,equals:.palette).submitLabel(.done).onSubmit{savePendingPalette()}
                .accessibilityIdentifier("advanced-colour-palette-name")
            paletteStrip(pendingPalette,id:"pending",saveTitle:"",showSave:false)
            AdvancedChip(title:"Save Palette",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-colour-palette-save-confirm"){
                savePendingPalette()
            }
        case .removePalette:
            Text("Remove \(pendingRemoval?.name ?? "this palette") from this drawing? Existing artwork will not change.")
            AdvancedChip(title:"Remove Palette",symbol:"trash",metrics:metrics,id:"advanced-colour-palette-remove-confirm"){
                if let pendingRemoval,engine.removeAdvancedPalette(pendingRemoval.id){overlay=nil;self.pendingRemoval=nil;toast("Palette removed")}
                else{toast("Palette could not be removed")}
            }
            AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-colour-palette-remove-cancel"){overlay=nil}
        case .generator:
            Text("Generate deterministic offline palettes from the current foreground colour. Each style offers five variations.")
                .font(.caption).foregroundStyle(AdvancedTheme.secondary)
            AdvancedMenu(title:"Style",values:AdvancedColourMath.generatorStyles,selected:generatorStyle,label:{pretty($0)},
                         onPick:{generatorStyle=$0;generatorVariant=0},metrics:metrics,id:"advanced-colour-generator-overlay-style")
            AdvancedChip(title:"Use current colour as seed",symbol:"eyedropper",metrics:metrics,id:"advanced-colour-generator-seed"){
                generatorSeed=foreground;overlay=nil
            }
        case .help:
            Text("Hue chooses the colour family. The triangle mixes the pure hue with white and black; each control changes the actual foreground pen colour.")
            Text("Harmony and generator palettes are computed locally from your foreground. Built-in palettes are separate from your saved palettes. The opacity control changes the actual brush opacity.")
        case .more:
            if paper{AdvancedChip(title:paperDetailed ? "Return to Paper workspace":"Detailed colour tools",symbol:"slider.horizontal.3",metrics:metrics,id:"paper-colour-detail-toggle"){paperDetailed.toggle();overlay=nil}}
            ForEach(AdvancedDrawingWorkspace.availablePages,id:\.rawValue){page in
                AdvancedChip(title:page.title,metrics:metrics,id:"advanced-colour-route-"+page.rawValue){overlay=nil;onPageChange(page)}
            }
            AdvancedChip(title:"Save drawing",symbol:"checkmark",metrics:metrics,id:"advanced-colour-more-save"){overlay=nil;onSave()}
        }
    }

    private func synchronize(force:Bool){
        if !force,foreground==lastApplied{return}
        guard let hsb=AdvancedColourMath.toHSB(foreground)else{return}
        if hsb.saturation>0.0001 && hsb.brightness>0.0001{hue=hsb.hue}
        else if force{hue=hsb.hue}
        saturation=hsb.saturation;brightness=hsb.brightness
        hexInput=foreground;lastApplied=foreground
    }
    private func setHSB(_ h:Double,_ s:Double,_ b:Double){
        guard h.isFinite,s.isFinite,b.isFinite else{return}
        let nh=min(360,max(0,h)),ns=min(1,max(0,s)),nb=min(1,max(0,b))
        guard let value=AdvancedColourMath.fromHSB(hue:nh,saturation:ns,brightness:nb)else{return}
        hue=nh;saturation=ns;brightness=nb
        applyForeground(value,opacity:opacity)
    }
    private func applyForeground(_ value:String,opacity:Double){
        guard let canonical=AdvancedColourMath.canonical(value)else{toast("Invalid RGB colour");return}
        if engine.setAdvancedForeground(canonical,opacity:min(1,max(0,opacity))){
            lastApplied=canonical;hexInput=canonical
        }else{toast("The selected colour could not be applied")}
    }
    private func nativeColour(foreground isForeground:Bool)->Binding<Color>{
        Binding(get:{AdvancedTheme.colour(isForeground ? foreground:background)},set:{new in
            guard let value=canonical(new)else{return}
            if isForeground{applyForeground(value,opacity:opacity);synchronize(force:true)}
            else if !engine.setAdvancedBackgroundColor(value){toast("Background colour could not be changed")}
        })
    }
    private func canonical(_ colour:Color)->String? {
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        guard UIColor(colour).getRed(&r,green:&g,blue:&b,alpha:&a),r.isFinite,g.isFinite,b.isFinite else{return nil}
        func byte(_ x:CGFloat)->Int{Int((min(1,max(0,x))*255).rounded())}
        return AdvancedColourMath.fromRGB(red:byte(r),green:byte(g),blue:byte(b))
    }
    private func applyHexInput(){
        guard let value=AdvancedColourMath.canonical(hexInput) else{toast("Use a six-digit hexadecimal RGB colour");return}
        inputFocus=nil;applyForeground(value,opacity:opacity);synchronize(force:true)
    }
    private func savePendingPalette(){
        guard engine.saveAdvancedPalette(paletteName,colors:pendingPalette) else{toast("Enter a name and 2–18 distinct valid colours");return}
        inputFocus=nil;overlay=nil;toast("Palette added. Save drawing to keep it.")
    }
    private func beginSave(name:String,colors:[String]){
        inputFocus=nil
        var seen=Set<String>()
        pendingPalette=colors.filter{seen.insert($0).inserted}
        guard (2...18).contains(pendingPalette.count)else{toast("Choose at least two distinct colours");return}
        paletteName=name;overlay = .savePalette
    }
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func toast(_ text:String){
        message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}
    }
}

/// Native hue ring and exact barycentric HSV triangle; pointer and keyboard
/// accessibility use the same normalized colour maths as numeric fields.

/// Genuine square saturation/value editing and hue ring. Coordinate math
/// updates the same real foreground brush as RGB/HEX and native ColorPicker.
private struct PaperSquareHSVWheel:View{
    let hue:Double
    let saturation:Double
    let brightness:Double
    let onSet:(Double,Double,Double)->Void
    @State private var ringDrag:Bool?
    var body:some View{
        GeometryReader{geo in
            let side=min(geo.size.width,geo.size.height)
            let center=CGPoint(x:side/2,y:side/2)
            let ring=side*0.092,radius=(side-ring)/2
            let rect=CGRect(x:side*0.225,y:side*0.225,width:side*0.55,height:side*0.55)
            let angle=CGFloat(hue*Double.pi/180)
            let huePoint=CGPoint(x:center.x+radius*cos(angle),y:center.y+radius*sin(angle))
            let sv=CGPoint(x:rect.minX+rect.width*CGFloat(saturation),y:rect.minY+rect.height*CGFloat(1-brightness))
            ZStack(alignment:.topLeading){
                Circle().strokeBorder(AngularGradient(colors:(0...6).map{ringPigment(Double($0)*60)},center:.center),lineWidth:ring)
                    .frame(width:side,height:side)
                ZStack{
                    LinearGradient(colors:[.white,Color(hue:hue/360,saturation:1,brightness:1)],startPoint:.leading,endPoint:.trailing)
                    LinearGradient(colors:[.clear,.black],startPoint:.top,endPoint:.bottom)
                }.frame(width:rect.width,height:rect.height).clipShape(RoundedRectangle(cornerRadius:6)).position(x:rect.midX,y:rect.midY)
                marker(ringPigment(hue)).position(huePoint)
                marker(Color(hue:hue/360,saturation:saturation,brightness:brightness)).position(sv)
            }.frame(width:side,height:side).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged{value in
                    let point=value.location,dx=point.x-center.x,dy=point.y-center.y
                    if ringDrag==nil{ringDrag = !rect.contains(point)}
                    if ringDrag==true{
                        let degrees=atan2(Double(dy),Double(dx))*180/Double.pi
                        onSet((degrees+360).truncatingRemainder(dividingBy:360),saturation,brightness)
                    }else{
                        let s=max(0,min(1,Double((point.x-rect.minX)/max(1,rect.width))))
                        let v=max(0,min(1,1-Double((point.y-rect.minY)/max(1,rect.height))))
                        onSet(hue,s,v)
                    }
                }.onEnded{_ in ringDrag=nil})
                .position(x:geo.size.width/2,y:geo.size.height/2)
        }.aspectRatio(1,contentMode:.fit)
            .accessibilityElement(children:.ignore).accessibilityLabel("Hue and saturation brightness wheel")
            .accessibilityValue("Hue \(Int(hue.rounded())) degrees, Saturation \(Int(saturation*100)) percent, Brightness \(Int(brightness*100)) percent")
            .accessibilityAdjustableAction{direction in
                switch direction{
                case .increment:onSet((hue+1).truncatingRemainder(dividingBy:360),saturation,brightness)
                case .decrement:onSet((hue+359).truncatingRemainder(dividingBy:360),saturation,brightness)
                @unknown default:break
                }
            }.accessibilityIdentifier("advanced-colour-wheel")
    }
    /// Measured hue-only pigment has fixed saturation/value; actual ink
    /// and the full SV square keep the user's independent exact HSV choice.
    private func ringPigment(_ value:Double)->Color{
        Color(hue:value/360,saturation:167.0/241.0,brightness:241.0/255.0)
    }
    private func marker(_ color:Color)->some View{
        Circle().fill(color).overlay(Circle().strokeBorder(Color.white,lineWidth:2))
            .overlay(Circle().strokeBorder(.black.opacity(0.5),lineWidth:0.6)).frame(width:16,height:16).allowsHitTesting(false)
    }
}
private struct HSVWheel:View {
    let hue:Double,saturation:Double,brightness:Double
    let onSet:(Double,Double,Double)->Void
    @State private var ringGesture:Bool?
    var body:some View{
        GeometryReader{g in
            let side=min(g.size.width,g.size.height)
            let center=CGPoint(x:side/2,y:side/2)
            let ringWidth=side*0.128
            let radius=side/2-ringWidth/2
            let markerAngle = -hue*Double.pi/180
            let ringMarker=CGPoint(x:center.x+radius*CGFloat(cos(markerAngle)),y:center.y+radius*CGFloat(sin(markerAngle)))
            let triangle=HSVTriangle(side:side)
            let active=triangle.point(s:saturation,v:brightness)
            ZStack(alignment:.topLeading){
                Circle().strokeBorder(AngularGradient(colors:[.red,Color(hue:5.0/6,saturation:1,brightness:1),.blue,.cyan,.green,.yellow,.red],center:.center),lineWidth:ringWidth)
                    .frame(width:side,height:side)
                Canvas{context,_ in triangle.draw(context:context,hue:hue)}
                    .frame(width:side,height:side)
                marker(colour:Color(hue:hue/360,saturation:1,brightness:1),size:side*0.086).position(ringMarker)
                marker(colour:Color(hue:hue/360,saturation:saturation,brightness:brightness),size:side*0.068).position(active)
            }.frame(width:side,height:side)
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{drag in
                    let p=drag.location,dx=p.x-center.x,dy=p.y-center.y
                    if ringGesture==nil{ringGesture=(hypot(dx,dy)>=side*0.36)}
                    if ringGesture == true {
                        let degrees = -atan2(Double(dy),Double(dx))*180/Double.pi
                        let h=(degrees+360).truncatingRemainder(dividingBy:360)
                        onSet(h,saturation,brightness)
                    }else{
                        let hsb=triangle.sv(p)
                        onSet(hue,hsb.0,hsb.1)
                    }
                }.onEnded{_ in ringGesture=nil})
                .position(x:g.size.width/2,y:g.size.height/2)
        }.aspectRatio(1,contentMode:.fit)
            .accessibilityElement(children:.ignore).accessibilityLabel("Hue and saturation brightness wheel")
            .accessibilityValue("Hue \(Int(hue.rounded())) degrees, Saturation \(Int(saturation*100)) percent, Brightness \(Int(brightness*100)) percent")
            .accessibilityAdjustableAction{direction in
                switch direction{
                case .increment:onSet((hue+1).truncatingRemainder(dividingBy:360),saturation,brightness)
                case .decrement:onSet((hue+359).truncatingRemainder(dividingBy:360),saturation,brightness)
                @unknown default:break
                }
            }
    }
    private func marker(colour:Color,size:CGFloat)->some View{
        Circle().fill(colour).overlay(Circle().strokeBorder(.white,lineWidth:max(2,size*0.12)))
            .shadow(color:.black.opacity(0.7),radius:2).frame(width:size,height:size).allowsHitTesting(false)
    }
}
private struct HSVTriangle {
    let side:CGFloat
    var white:CGPoint{CGPoint(x:side*0.43,y:side*0.18)}
    var pure:CGPoint{CGPoint(x:side*0.84,y:side*0.60)}
    var black:CGPoint{CGPoint(x:side*0.23,y:side*0.76)}
    func point(s:Double,v:Double)->CGPoint {
        let a=CGFloat(v*(1-s)),b=CGFloat(v*s),c=CGFloat(1-v)
        return CGPoint(x:white.x*a+pure.x*b+black.x*c,y:white.y*a+pure.y*b+black.y*c)
    }
    private func weights(_ p:CGPoint)->(CGFloat,CGFloat,CGFloat){
        let d=(pure.y-black.y)*(white.x-black.x)+(black.x-pure.x)*(white.y-black.y)
        guard abs(d)>0.000001 else{return (0,0,1)}
        let x=((pure.y-black.y)*(p.x-black.x)+(black.x-pure.x)*(p.y-black.y))/d
        let y=((black.y-white.y)*(p.x-black.x)+(white.x-black.x)*(p.y-black.y))/d
        return (x,y,1-x-y)
    }
    func sv(_ p:CGPoint)->(Double,Double){
        let raw=weights(p)
        let a=max(0,raw.0),b=max(0,raw.1),c=max(0,raw.2)
        let total=max(0.000001,a+b+c),v=(a+b)/total
        return (Double(v>0.000001 ? b/(a+b):0),Double(v))
    }
    private func shade(_ p:CGPoint,hue:Double)->Color{
        let x=sv(p);return Color(hue:hue/360,saturation:x.0,brightness:x.1)
    }
    func draw(context:GraphicsContext,hue:Double){
        var path=Path();path.move(to:white);path.addLine(to:pure);path.addLine(to:black);path.closeSubpath()
        var c=context;c.clip(to:path)
        let low=min(white.y,pure.y,black.y),high=max(white.y,pure.y,black.y)
        let step=max(0.5,(high-low)/160)
        let edges=[(white,pure),(pure,black),(black,white)]
        let columns=Int(ceil((high-low)/step))
        for row in 0...columns{
            let y=min(high-0.0001,low+(CGFloat(row)+0.5)*step)
            var intersections:[CGFloat]=[]
            for (a,b) in edges where abs(a.y-b.y)>0.00001 {
                if y>=min(a.y,b.y) && y<=max(a.y,b.y) {
                    let t=(y-a.y)/(b.y-a.y);intersections.append(a.x+(b.x-a.x)*t)
                }
            }
            guard let left=intersections.min(),let right=intersections.max(),right-left>0.0001 else{continue}
            let start=CGPoint(x:left,y:y),end=CGPoint(x:right,y:y)
            let colors=[shade(start,hue:hue),shade(end,hue:hue)]
            let band=Path(CGRect(x:left-1,y:y-step/2,width:right-left+2,height:step+0.8))
            c.fill(band,with:.linearGradient(Gradient(colors:colors),startPoint:start,endPoint:end))
        }
    }
}

private struct ColourTrack:View {
    let title:String
    @Binding var value:Double
    let range:ClosedRange<Double>
    let reading:String
    let gradient:[Color]
    let metrics:AdvancedMetrics
    let id:String
    var checker=false
    var knobColour:Color?=nil

    var body:some View{
        VStack(spacing:4){
            HStack {
                Text(title).font(.system(size:metrics.font(19,floor:12),design:.serif))
                Spacer()
                Text(reading).font(.system(size:metrics.font(17,floor:11),design:.serif))
            }
            GeometryReader{g in
                let knob=max(17,metrics.x(25)),available=max(1,g.size.width-knob)
                let fraction=min(1,max(0,(value-range.lowerBound)/(range.upperBound-range.lowerBound)))
                ZStack(alignment:.leading){
                    if checker{CheckerPattern().clipShape(Capsule()).frame(height:max(8,metrics.x(18)))}
                    Capsule().fill(LinearGradient(colors:gradient,startPoint:.leading,endPoint:.trailing))
                        .frame(height:max(8,metrics.x(18)))
                    Circle().fill(knobColour ?? gradient.last ?? AdvancedTheme.glyph)
                        .overlay(Circle().strokeBorder(.white,lineWidth:1.8))
                        .frame(width:knob,height:knob).offset(x:CGFloat(fraction)*available)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0).onChanged{drag in
                        let f=min(1,max(0,(drag.location.x-knob/2)/available))
                        value=range.lowerBound+Double(f)*(range.upperBound-range.lowerBound)
                    })
            }.frame(height:max(27,metrics.x(32)))
        }.accessibilityElement(children:.ignore).accessibilityLabel(title).accessibilityValue(reading).accessibilityIdentifier(id)
            .accessibilityAdjustableAction{direction in
                let delta=(range.upperBound-range.lowerBound)/100
                switch direction{
                case .increment:value=min(range.upperBound,value+delta)
                case .decrement:value=max(range.lowerBound,value-delta)
                @unknown default:break
                }
            }
    }
}
private struct CheckerPattern:View {
    var body:some View{
        Canvas{context,size in
            let cell:CGFloat=6
            for x in stride(from:CGFloat.zero,to:size.width,by:cell){
                for y in stride(from:CGFloat.zero,to:size.height,by:cell){
                    let dark=(Int(x/cell)+Int(y/cell))%2==0
                    context.fill(Path(CGRect(x:x,y:y,width:cell,height:cell)),with:.color(dark ? .gray:.white.opacity(0.8)))
                }
            }
        }.accessibilityHidden(true)
    }
}
