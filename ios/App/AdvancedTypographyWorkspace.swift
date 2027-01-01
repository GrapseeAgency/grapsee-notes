import Foundation
import SwiftUI
import UIKit

private enum TypographyTab:String,CaseIterable,Identifiable{
    case text,style,effects,arrange
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}
private enum TypographyOverlay:String,Identifiable{
    case library,path,ornaments,swashes,templates,lettering
    var id:String{rawValue}
}

/// Reference 11: actual editable native typography and the real drawing canvas.
/// Samples are clearly marked previews; they are never inserted without user action.
@MainActor
struct AdvancedTypographyWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var paperCalligraphy=false
    @State private var paperNativeTextActive=false
    @State private var paperNativeTextIncarnation=UUID()
    @State private var paperMore=false
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @Environment(\.advancedLayoutVisibility) private var layout
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var tab:TypographyTab = .text
    @State private var overlay:TypographyOverlay?
    @State private var content=""
    @State private var style=AdvancedTextStyle()
    @State private var x=240.0
    @State private var y=360.0
    @State private var selectedID:String?
    @State private var message=""
    @FocusState private var inputFocused:Bool

    private let families=["caveat","cormorant-garamond","fraunces","noto-serif-bengali","system-serif","system-sans","system-mono"]
    private var textObjects:[DrawingObject]{engine.document.activeLayer.objects.filter{$0.kind=="text" && $0.shape != "diagram-note"}}
    private var selectedObject:DrawingObject?{textObjects.first{$0.id==selectedID}}
    private struct PaperNativeTextScope:Equatable{
        let documentID:String
        let frameID:String
        let layerID:String
        let selection:Set<String>
        let selectedID:String?
        let original:DrawingObject?
    }
    private var paperNativeTextScope:PaperNativeTextScope{
        .init(documentID:engine.document.id,frameID:engine.document.activeFrameId,layerID:engine.document.activeLayerId,
              selection:engine.selection,selectedID:selectedID,original:selectedObject)
    }
    private var paperNativeTextAvailable:Bool{
        let actualTextID=textObjects.last(where:{engine.selection.contains($0.id)})?.id
        return paper && paperNativeTextActive && !paperCalligraphy && layout.right && overlay==nil &&
            actualTextID==selectedID && (selectedID==nil || selectedObject != nil)
    }
    private func invalidatePaperNativeText(){paperNativeTextIncarnation=UUID()}
    private func paperNativeTextPageChange(_ target:AdvancedDrawingPage){invalidatePaperNativeText();onPageChange(target)}
    private func paperNativeTextClose(){invalidatePaperNativeText();onClose()}
    private func paperNativeTextMore(){invalidatePaperNativeText();onMore()}
    private var vectorObjects:[DrawingObject]{engine.document.activeLayer.objects.filter{$0.vectorRegion != nil}}
    private var recentStyles:[AdvancedTextStyle]{
        var result:[AdvancedTextStyle]=[]
        for obj in textObjects.reversed(){if let style=obj.advancedText,!result.contains(style){result.append(style)};if result.count==3{break}}
        return result
    }
    var body:some View{
        ZStack{
            if paper{paperTypographyPage}else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(90));toolPanel.frame(width:metrics.x(270))}
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics).frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(467))}
                }.frame(maxHeight:.infinity)
                footer
            }.padding(.horizontal,metrics.edge)
            }
            if let overlay{overlayView(overlay)}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(9).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-typography-feedback")}.allowsHitTesting(false)}
        }.onAppear{
            if paper{paperNativeTextActive=true;invalidatePaperNativeText()}
            style.fillColor=engine.brush.color;x=Double(engine.document.width)*0.23;y=Double(engine.document.height)*0.32
            // A real Paper Text workspace picks existing objects, never
            // paints with the previously active ink before the first touch.
            if paper && !paperCalligraphy && engine.toolId != "select.rect"{_ = engine.selectTool("select.rect")}
            if let item=textObjects.last(where:{engine.selection.contains($0.id)}){select(item)}
            else if paper,engine.selection.isEmpty,textObjects.count==1,let item=textObjects.first{select(item)}
        }.onDisappear{
            if paperNativeTextActive{paperNativeTextActive=false;invalidatePaperNativeText()}
        }.onChange(of:paper){enabled in
            paperNativeTextActive=enabled;invalidatePaperNativeText()
        }.onChange(of:paperNativeTextScope){_ in if paper{invalidatePaperNativeText()}}
            .onChange(of:engine.selection){_ in syncCanvasTextSelection()}
            .onChange(of:engine.document.activeLayerId){_ in
                if paper{invalidatePaperNativeText()};selectedID=nil;content=""
            }
            .onChange(of:selectedObject){item in if let item,!paper || engine.selection.contains(item.id){select(item)}}
    }
    private var paperTypographyPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.typography,onPage:paperNativeTextPageChange,onClose:paperNativeTextClose,onMore:paperNativeTextMore,showLeft:layout.left,showRight:layout.right,center:{
            PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides,textSelectionContour:!paperCalligraphy)
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:1){
                    PaperAdvancedSegments(items:[false,true],selection:paperCalligraphy,title:{$0 ? "Calligraphy":"Text"},
                        id:{$0 ? "paper-typography-calligraphy":"paper-typography-text"},choose:{value in
                            if paperCalligraphy != value{invalidatePaperNativeText()};paperCalligraphy=value;inputFocused=false
                            if value{calligraphy()}else{_ = engine.selectTool("select.rect");syncCanvasTextSelection()}
                        })
                    if paperCalligraphy{
                        PaperCopy(value:"Draw lettering directly on the canvas.",size:13,color:p.secondary).padding(.vertical,5)
                        Button("Choose calligraphy pen"){calligraphy()}.frame(minHeight:44).accessibilityIdentifier("paper-calligraphy-pen")
                        Button("Brush settings"){paperNativeTextPageChange(.brushEditor)}.frame(minHeight:44)
                    }else{
                        paperTextProperties
                    }
                    DisclosureGroup(isExpanded:$paperMore){
                        toolPanel.frame(minHeight:240)
                        inspector.frame(minHeight:280)
                    }label:{PaperCopy(value:"More text tools",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                        .accessibilityIdentifier("paper-typography-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-typography-inspector")
        })
    }
    private var paperTextProperties:some View{
        VStack(alignment:.leading,spacing:0){
            PaperAdvancedMenu(title:"Typeface",items:families,selection:style.family,label:familyName,id:"advanced-typography-font",choose:setFamily)
            let weights=style.family=="caveat" ? [400,700]:style.family=="cormorant-garamond" ? [300,400,500,600,700]:Array(stride(from:100,to:900,by:100))+[900]
            PaperAdvancedMenu(title:"Style",items:weights,selection:style.weight,
                label:{value in switch value{case 100:return "Thin";case 200:return "Extra light";case 300:return "Light";case 400:return "Regular";case 500:return "Medium";case 600:return "Semibold";case 700:return "Bold";case 800:return "Extra bold";default:return "Black"}},
                id:"paper-typography-style",choose:{style.weight=$0})
            paperNativeTextSize
            ScrollView(.horizontal,showsIndicators:false){HStack(spacing:0){
                paperTextToggle("AlignLeft","Align left","advanced-typography-align-left",selected:style.alignment=="left"){style.alignment="left"}
                paperTextToggle("AlignCenter","Align center","advanced-typography-align-center",selected:style.alignment=="center"){style.alignment="center"}
                paperTextToggle("AlignRight","Align right","advanced-typography-align-right",selected:style.alignment=="right"){style.alignment="right"}
                paperTextToggle("Bold","Bold","advanced-typography-bold",selected:style.weight>=600){style.weight=style.weight>=600 ? 400:700}
                paperTextToggle("Italic","Italic","advanced-typography-italic",selected:style.italic){style.italic.toggle()}
            }}.frame(maxWidth:.infinity)
                // Five actual 44pt controls need 220pt; the measured
                // ordinary short row has 189.3pt. Borrow sixteen from each
                // existing 18pt inset for this scroll strip only, retaining
                // two points and the real horizontal scroll on tighter screens.
                .padding(.horizontal,metrics.height < 410 && dynamicTypeSize <= .large ? -16:0)
            if selectedObject==nil{paperTextInput}
            PaperAdvancedPrimary(title:"Apply text",id:"advanced-typography-apply",disabled:engine.document.activeLayer.locked || content.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty){applyText()}
            if selectedObject != nil{
                paperTextInput
                Button("New text"){newText();inputFocused=true}.frame(minHeight:44).accessibilityIdentifier("paper-typography-new")
            }
        }
    }
    private var paperNativeTextSize:some View{
        let lease=PaperMeasuredSliderLease(incarnation:paperNativeTextIncarnation,scope:paperNativeTextScope)
        let rendered=style.fontSize
        func current()->Bool{
            lease.permits(paperNativeTextScope,incarnation:paperNativeTextIncarnation,active:paperNativeTextAvailable)
        }
        let binding=Binding<Double>(get:{current() ? style.fontSize:rendered},set:{value in
            guard current() else{return};style.fontSize=value
        })
        return PaperAdvancedSlider(title:"Size",value:binding,range:1...512,step:1,scale:1,suffix:" px",id:"advanced-typography-size",
                                   renderedNativeOwner:lease.incarnation).disabled(!paperNativeTextAvailable)
    }
    private var paperTextInput:some View{
        TextField("Type your text",text:$content,axis:.vertical).font(GrapseePaperTypography.font(13))
            .focused($inputFocused).lineLimit(1...4).submitLabel(.done).onSubmit{inputFocused=false}
            .padding(6).frame(minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:10))
            .accessibilityIdentifier("advanced-typography-text-input")
    }
    private func paperTextToggle(_ icon:String,_ title:String,_ id:String,selected:Bool,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:icon,size:17,color:selected ? p.action:p.text).frame(width:34,height:33)
                .background(selected ? p.tint:Color.clear,in:RoundedRectangle(cornerRadius:9))
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private var rail:[CanvasRailAction]{[
        CanvasRailAction(id:"select",title:"Select",icon:"square.dashed",action:{_ = engine.selectTool("select.rect")}),
        CanvasRailAction(id:"brush",title:"Brush",icon:"paintbrush",action:{onPageChange(.brushLibrary)}),
        CanvasRailAction(id:"pencil",title:"Pencil",icon:"pencil",action:{_ = engine.selectTool("pencil.graphite")}),
        CanvasRailAction(id:"eraser",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),
        CanvasRailAction(id:"text",title:"Text",icon:"textformat",selected:true,action:{tab = .text}),
        CanvasRailAction(id:"calligraphy",title:"Calligraphy",icon:"pencil.tip",action:{calligraphy()}),
        CanvasRailAction(id:"shapes",title:"Shape",icon:"square.on.circle",action:{onPageChange(.shapes)}),
        CanvasRailAction(id:"fill",title:"Fill",icon:"paintbucket",action:{_ = engine.selectTool("fill.solid")}),
        CanvasRailAction(id:"colour",title:"Colour",icon:"paintpalette",action:{onPageChange(.colourStudio)}),
        CanvasRailAction(id:"layers",title:"Layer",icon:"square.3.layers.3d",action:{onPageChange(.layers)})
    ]}
    private var toolPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-typography-tools",padding:10){
            VStack(spacing:5){
                AdvancedTitle(title:"Text & Calligraphy",metrics:metrics){EmptyView()}
                AdvancedRule()
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:5){
                        toolRow("Add Text","textformat",id:"add",selected:tab == .text){newText()}
                        toolRow("Calligraphy Pen","pencil.tip",id:"calligraphy"){calligraphy()}
                        toolRow("Text on Path","point.topleft.down.curvedto.point.bottomright.up",id:"path"){inputFocused=false;overlay = .path}
                        toolRow("Warp Text","waveform.path",id:"warp"){tab = .style;style.warp="arc"}
                        toolRow("Text Effects","sparkles",id:"effects",selected:tab == .effects){tab = .effects}
                        toolRow("Typography","textformat.size",id:"typography"){tab = .style}
                        toolRow("Lettering Guide","textformat.alt",id:"lettering"){overlay = .lettering}
                        AdvancedRule()
                        Text("Recent Text Styles").font(.system(size:metrics.font(22,floor:13),weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.7)
                        if recentStyles.isEmpty{
                            Text("No styles used yet").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
                        }else{
                            HStack(spacing:3){
                                ForEach(recentStyles.indices,id:\.self){index in
                                    Button{style=recentStyles[index];tab = .style}label:{TypographySample(style:recentStyles[index],text:"Aa").frame(height:metrics.hit(52)).modifier(AdvancedPlate(radius:8,subtle:true))}
                                        .accessibilityIdentifier("advanced-typography-recent-\(index)")
                                }
                            }
                        }
                        Image("advanced_typography_book_foliage").resizable().scaledToFit().accessibilityHidden(true).allowsHitTesting(false)
                    }
                }
            }
        }
    }
    private func toolRow(_ title:String,_ icon:String,id:String,selected:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){HStack(spacing:7){Image(systemName:icon).foregroundStyle(AdvancedTheme.glyph);Text(title).font(.system(size:metrics.font(19,floor:12),design:.serif)).lineLimit(1).minimumScaleFactor(0.65);Spacer(minLength:2)}.padding(7).frame(minHeight:metrics.hit(48)).background{if selected{Color.clear.modifier(AdvancedPlate(selected:true,radius:10,glow:true))}}.contentShape(Rectangle())}
            .accessibilityIdentifier("advanced-typography-tool-"+id)
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-typography-inspector",padding:10){
            VStack(spacing:4){
                HStack(spacing:2){ForEach(TypographyTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-typography-tab-"+item.rawValue){inputFocused=false;tab=item}}}
                AdvancedRule()
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:metrics.gap){
                        switch tab{
                        case .text:textProperties;fillStroke;effectsButtons;textLayers
                        case .style:styleProperties;fillStroke;applyRow
                        case .effects:effectsButtons;effectProperties;applyRow
                        case .arrange:arrangeProperties;textLayers
                        }
                    }.padding(.vertical,4)
                }
            }
        }
    }
    private var textProperties:some View{
        VStack(alignment:.leading,spacing:5){
            AdvancedTitle(title:"Text Properties",metrics:metrics){EmptyView()}
            TextField("Type your text",text:$content,axis:.vertical).textFieldStyle(.roundedBorder).lineLimit(1...4).focused($inputFocused).submitLabel(.done)
                .accessibilityIdentifier("advanced-typography-text-input")
            HStack(spacing:3){
                AdvancedMenu(title:"",values:families,selected:style.family,label:familyName,onPick:setFamily,metrics:metrics,id:"advanced-typography-font")
                AdvancedIconButton(symbol:"textformat.size",label:"Font library",id:"advanced-typography-library",metrics:metrics){inputFocused=false;overlay = .library}
                number("Size",$style.fontSize,suffix:"px",id:"advanced-typography-size")
            }
            formattingRow
            metricsRow
            applyRow
        }
    }
    private var formattingRow:some View{
        HStack(spacing:3){
            AdvancedChip(title:"B",metrics:metrics,selected:style.weight>=600,id:"advanced-typography-bold"){style.weight=style.weight>=600 ? 400:700}
            AdvancedChip(title:"I",metrics:metrics,selected:style.italic,id:"advanced-typography-italic"){style.italic.toggle()}
            AdvancedChip(title:"U",metrics:metrics,selected:style.underline,id:"advanced-typography-underline"){style.underline.toggle()}
            AdvancedChip(title:"S",metrics:metrics,selected:style.strike,id:"advanced-typography-strike"){style.strike.toggle()}
            Rectangle().fill(AdvancedTheme.border).frame(width:0.7,height:30)
            ForEach(["left","center","right"],id:\.self){item in
                AdvancedIconButton(symbol:"text.align"+(item=="center" ? "center":item),label:"Align "+item,id:"advanced-typography-align-"+item,metrics:metrics,selected:style.alignment==item){style.alignment=item}
            }
        }
    }
    private var metricsRow:some View{
        HStack(spacing:3){
            number("Line",$style.lineHeight,suffix:"×",id:"advanced-typography-line-height")
            number("Track",$style.tracking,suffix:"px",id:"advanced-typography-tracking")
            AdvancedMenu(title:"",values:["original","upper","lower","title"],selected:style.letterCase,label:{$0.capitalized},onPick:{style.letterCase=$0},metrics:metrics,id:"advanced-typography-case")
        }
    }
    private var styleProperties:some View{
        VStack(alignment:.leading,spacing:7){
            AdvancedTitle(title:"Typography",metrics:metrics){EmptyView()}
            AdvancedMenu(title:"Family",values:families,selected:style.family,label:familyName,onPick:setFamily,metrics:metrics,id:"advanced-typography-style-family")
            let minWeight=style.family=="caveat" ? 400:style.family=="cormorant-garamond" ? 300:100,maxWeight=(style.family=="caveat" || style.family=="cormorant-garamond") ? 700:900
            AdvancedValueSlider(title:"Weight",value:Binding(get:{Double(style.weight)},set:{style.weight=Int($0)}),bounds:Double(minWeight)...Double(maxWeight),step:style.family=="caveat" ? 300:100,metrics:metrics,id:"advanced-typography-weight",suffix:"")
            AdvancedValueSlider(title:"Size",value:$style.fontSize,bounds:1...512,step:1,metrics:metrics,id:"advanced-typography-style-size",suffix:"px")
            formattingRow
            metricsRow
            AdvancedRule()
            Text("Warp Text").font(.headline)
            AdvancedMenu(title:"Warp",values:["none","arc","wave"],selected:style.warp,label:{$0.capitalized},onPick:{style.warp=$0},metrics:metrics,id:"advanced-typography-warp")
            AdvancedValueSlider(title:"Amount",value:$style.warpAmount,bounds:-1...1,step:0.02,metrics:metrics,id:"advanced-typography-warp-amount",displayScale:100)
            AdvancedChip(title:"Text on Editable Path",symbol:"point.topleft.down.curvedto.point.bottomright.up",metrics:metrics,id:"advanced-typography-path-open"){overlay = .path}
            TypographySample(style:style,text:content.isEmpty ? "Aa":String(content.prefix(70))).frame(height:max(62,metrics.x(118))).modifier(AdvancedPlate(radius:9,subtle:true)).accessibilityLabel("Actual text style preview")
        }
    }
    private var fillStroke:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedRule()
            AdvancedTitle(title:"Fill & Stroke",metrics:metrics){EmptyView()}
            HStack(spacing:5){
                ColorPicker("Fill",selection:colourBinding($style.fillColor),supportsOpacity:false).accessibilityIdentifier("advanced-typography-fill")
                ColorPicker("Stroke",selection:Binding(get:{AdvancedTheme.colour(style.strokeColor ?? style.fillColor)},set:{color in if let hex=hex(color){style.strokeColor=hex}}),supportsOpacity:false).accessibilityIdentifier("advanced-typography-stroke")
            }
            AdvancedToggle(title:"Stroke enabled",value:Binding(get:{style.strokeColor != nil},set:{enabled in style.strokeColor=enabled ? style.fillColor:nil;if enabled,style.strokeWidth==0{style.strokeWidth=2}}),metrics:metrics,id:"advanced-typography-stroke-enabled")
            if style.strokeColor != nil{AdvancedValueSlider(title:"Stroke Width",value:$style.strokeWidth,bounds:0...100,step:0.5,metrics:metrics,id:"advanced-typography-stroke-width",suffix:"px")}
            AdvancedValueSlider(title:"Fill Opacity",value:$style.fillOpacity,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-typography-fill-opacity",displayScale:100)
        }
    }
    private var effectsButtons:some View{
        VStack(alignment:.leading,spacing:5){
            AdvancedRule()
            AdvancedTitle(title:"Text Effects",metrics:metrics){AdvancedIconButton(symbol:"xmark",label:"Remove text effect",id:"advanced-typography-effect-clear",metrics:metrics){style.effect="none";style.effectAmount=0}}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:5),spacing:3){
                ForEach(["shadow","glow","outline","emboss","texture"],id:\.self){value in
                    Button{style.effect=value;if style.effectAmount==0{style.effectAmount=0.5};tab = .effects}label:{
                        VStack(spacing:3){Image(systemName:value=="texture" ? "square.grid.3x3":"textformat").foregroundStyle(AdvancedTheme.glyph);Text(value.capitalized).font(.system(size:metrics.font(15,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.65)}.frame(maxWidth:.infinity,minHeight:metrics.hit(54)).modifier(AdvancedPlate(selected:style.effect==value,radius:9,glow:style.effect==value))
                    }.accessibilityIdentifier("advanced-typography-effect-"+value)
                }
            }
        }
    }
    private var effectProperties:some View{
        VStack(alignment:.leading,spacing:6){
            ColorPicker("Effect Colour",selection:colourBinding($style.effectColor),supportsOpacity:false).accessibilityIdentifier("advanced-typography-effect-colour")
            AdvancedValueSlider(title:"Intensity",value:$style.effectAmount,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-typography-effect-amount",displayScale:100)
            TypographySample(style:style,text:content.isEmpty ? "Aa":String(content.prefix(70))).frame(height:max(62,metrics.x(118))).modifier(AdvancedPlate(radius:9,subtle:true)).accessibilityLabel("Actual text effect preview")
        }
    }
    private var arrangeProperties:some View{
        VStack(alignment:.leading,spacing:6){
            Text("Position (document pixels)").font(.headline)
            HStack(spacing:4){number("X",$x,suffix:"px",id:"advanced-typography-x");number("Y",$y,suffix:"px",id:"advanced-typography-y")}
            applyRow
            AdvancedChip(title:"Transform Selected Artwork",symbol:"arrow.up.and.down.and.arrow.left.and.right",metrics:metrics,id:"advanced-typography-transform"){onPageChange(.transform)}
            AdvancedChip(title:"Layer order & visibility",symbol:"square.3.layers.3d",metrics:metrics,id:"advanced-typography-open-layers"){onPageChange(.layers)}
        }
    }
    private var applyRow:some View{
        HStack(spacing:4){
            AdvancedChip(title:selectedObject == nil ? "Add Text":"Apply Changes",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-typography-apply"){applyText()}
            if selectedObject != nil{AdvancedChip(title:"New Text",symbol:"plus",metrics:metrics,id:"advanced-typography-new"){newText()}}
        }
    }
    private var textLayers:some View{
        VStack(alignment:.leading,spacing:5){
            AdvancedRule()
            AdvancedTitle(title:"Text Objects · \(textObjects.count)",metrics:metrics){AdvancedIconButton(symbol:"plus",label:"Add text",id:"advanced-typography-add-object",metrics:metrics){newText()}}
            ForEach(Array(textObjects.reversed())){item in
                Button{select(item);tab = .text}label:{
                    HStack(spacing:5){Image(systemName:"textformat").foregroundStyle(AdvancedTheme.glyph);Text(item.text).font(.system(size:metrics.font(19,floor:12),design:.serif)).lineLimit(1);Spacer();if selectedID==item.id{Image(systemName:"checkmark.circle.fill")}}
                        .padding(6).frame(minHeight:metrics.hit(42)).modifier(AdvancedPlate(selected:selectedID==item.id,radius:8,subtle:true))
                }.accessibilityIdentifier("advanced-typography-object-"+item.id)
                    .accessibilityAddTraits(paper && engine.selection.contains(item.id) ? .isSelected:[])
            }
            AdvancedTitle(title:"Layers",metrics:metrics){Text("\(engine.document.activeFrame.layers.count)").font(.caption)}
            ForEach(Array(engine.document.activeFrame.layers.reversed())){layer in
                HStack(spacing:5){
                    Button{if !engine.setLayer(layer.id,visible:!layer.visible){toast("Layer visibility unavailable")}}label:{Image(systemName:layer.visible ? "eye":"eye.slash").foregroundStyle(AdvancedTheme.glyph).frame(width:24,height:32)}
                        .accessibilityIdentifier("advanced-typography-layer-visible-"+layer.id)
                    Button{if !engine.selectLayer(layer.id){toast("Layer unavailable")}}label:{HStack{Text(layer.name).font(.caption).lineLimit(1);Spacer();if layer.locked{Image(systemName:"lock.fill")}}.contentShape(Rectangle())}
                        .accessibilityIdentifier("advanced-typography-layer-"+layer.id)
                }.padding(4).modifier(AdvancedPlate(selected:engine.document.activeLayerId==layer.id,radius:8,subtle:true))
            }
        }
    }
    private var footer:some View{
        CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange){
            HStack(spacing:3){
                CanvasFooterAction(title:"Font Library",icon:"textformat.size",id:"advanced-typography-footer-fonts",metrics:metrics){overlay = .library}
                CanvasFooterAction(title:"Calligraphy Set",icon:"pencil.tip",id:"advanced-typography-footer-calligraphy",metrics:metrics){calligraphy()}
                CanvasFooterAction(title:"Text Effects",icon:"sparkles",id:"advanced-typography-footer-effects",metrics:metrics){tab = .effects}
                CanvasFooterAction(title:"Decorative",icon:"scribble.variable",id:"advanced-typography-footer-decorative",metrics:metrics){overlay = .ornaments}
                CanvasFooterAction(title:"Ornaments",icon:"leaf",id:"advanced-typography-footer-ornaments",metrics:metrics){overlay = .ornaments}
                CanvasFooterAction(title:"Letters & Swashes",icon:"textformat.alt",id:"advanced-typography-footer-swashes",metrics:metrics){overlay = .swashes}
                CanvasFooterAction(title:"Templates",icon:"rectangle.split.3x1",id:"advanced-typography-footer-templates",metrics:metrics){overlay = .templates}
                CanvasFooterAction(title:"Typography",icon:"textformat",id:"advanced-typography-footer-typography",metrics:metrics){tab = .style}
                CanvasFooterAction(title:"Presets",icon:"star",id:"advanced-typography-footer-presets",metrics:metrics){onPageChange(.presets)}
            }
        }
    }
    private func overlayView(_ item:TypographyOverlay)->some View{
        ZStack{
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{overlay=nil;inputFocused=false}
            VStack(alignment:.leading,spacing:7){
                HStack{Text(overlayTitle(item)).font(.system(size:22,weight:.semibold,design:.serif));Spacer();AdvancedIconButton(symbol:"xmark",label:"Close text tools",id:"advanced-typography-overlay-close",metrics:metrics){overlay=nil;inputFocused=false}}
                AdvancedRule()
                ScrollView{VStack(alignment:.leading,spacing:6){overlayBody(item)}}
            }.padding(16).frame(width:min(540,metrics.width*0.66),height:min(450,metrics.height*0.82)).modifier(AdvancedPlate(radius:20)).accessibilityIdentifier("advanced-typography-overlay-"+item.rawValue).accessibilityAddTraits(.isModal)
        }
    }
    private func overlayTitle(_ item:TypographyOverlay)->String{
        switch item{case .library:return "Font Library";case .path:return "Text on Path";case .ornaments:return "Decorative Ornaments";case .swashes:return "Letters & Swashes";case .templates:return "Text Templates";case .lettering:return "Lettering Guide"}
    }
    @ViewBuilder private func overlayBody(_ item:TypographyOverlay)->some View{
        switch item{
        case .library:
            Text("Cormorant Garamond, Fraunces and Noto Serif Bengali are bundled offline under the SIL Open Font License. Bengali uses a variable Roman face; Italic applies a synthetic slant.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            ForEach(families,id:\.self){family in
                Button{setFamily(family);tab = .style;overlay=nil}label:{
                    HStack(spacing:7){TypographySample(style:sampleStyle(family),text:family=="noto-serif-bengali" ? "বাংলা":"Aa").frame(width:78,height:49).modifier(AdvancedPlate(radius:8));Text(familyName(family));Spacer();if style.family==family{Image(systemName:"checkmark")}}
                        .padding(4).modifier(AdvancedPlate(selected:style.family==family,radius:8,subtle:true))
                }.accessibilityIdentifier("advanced-typography-font-"+family)
            }
        case .path:
            Text("Select an existing editable path in this layer. The text stores real path geometry and remains editable.").font(.caption)
            if let selectedObject{
                ForEach(vectorObjects){item in
                    AdvancedChip(title:item.advancedVectorStyle?.shapeLabel ?? "Path",symbol:"point.topleft.down.curvedto.point.bottomright.up",metrics:metrics,id:"advanced-typography-path-"+item.id){
                        if engine.setAdvancedTextPath(selectedObject.id,pathObjectId:item.id){overlay=nil;toast("Text attached to editable path")}else{toast(engine.lastError ?? "Text could not be attached to path")}
                    }
                }
                AdvancedChip(title:"Remove Text Path",symbol:"xmark",metrics:metrics,id:"advanced-typography-path-clear"){
                    if engine.setAdvancedTextPath(selectedObject.id,pathObjectId:nil){overlay=nil}else{toast(engine.lastError ?? "Text path could not be removed")}
                }
            }else{Text("Add your text first, then choose a path.").font(.caption).foregroundStyle(AdvancedTheme.secondary)}
            if vectorObjects.isEmpty{AdvancedChip(title:"Create a Path",symbol:"plus",metrics:metrics,id:"advanced-typography-path-create"){overlay=nil;onPageChange(.vectorPaths)}}
        case .ornaments:
            Text("Add these editable Unicode ornaments into your text. They use the selected actual font.").font(.caption)
            glyphGrid(["❦","❧","✿","✦","✧","･","—","·","❀","✽","⁂","❖"],prefix:"ornament")
        case .swashes:
            Text("Add an editable letter or decorative glyph; unsupported glyph appearance follows the platform font.").font(.caption)
            glyphGrid(["Æ","Œ","æ","œ","Å","É","Á","Ç","ß","Ł","ﬀ","ﬁ"],prefix:"letter")
        case .templates:
            Text("Choose an editable starter phrase or structure. It stays a draft until you tap Add Text.").font(.caption)
            ForEach(["Title & subtitle","Chapter heading","Quote","Letter greeting"],id:\.self){name in
                AdvancedChip(title:name,metrics:metrics,id:"advanced-typography-template-"+name.lowercased().replacingOccurrences(of:" ",with:"-")){
                    newText();switch name{case "Title & subtitle":content="Title\nSubtitle";style.alignment="center";style.fontSize=72;case "Chapter heading":content="Chapter One";style.fontSize=64;case "Quote":content="Your words here";style.italic=true;default:content="Dear …";style.fontSize=48};overlay=nil
                }
            }
        case .lettering:
            Text("Use paper guides for a baseline, grid, and measurements. The visible guide is part of the actual document configuration.").font(.caption)
            AdvancedChip(title:"Open Rulers & Grid",symbol:"ruler",metrics:metrics,id:"advanced-typography-lettering-guide"){overlay=nil;onPageChange(.guides)}
            AdvancedChip(title:"Use Calligraphy Pen",symbol:"pencil.tip",metrics:metrics,id:"advanced-typography-lettering-pen"){overlay=nil;calligraphy()}
        }
    }
    private func glyphGrid(_ values:[String],prefix:String)->some View{
        LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4),spacing:5){ForEach(values.indices,id:\.self){index in
            Button{content.append(values[index]);tab = .text;overlay=nil}label:{TypographySample(style:style,text:values[index]).frame(height:58).modifier(AdvancedPlate(radius:8,subtle:true))}.accessibilityLabel(values[index]).accessibilityIdentifier("advanced-typography-"+prefix+"-\(index)")
        }}
    }
    private func calligraphy(){if engine.selectTool("ink.calligraphy"){toast("Calligraphy pen selected. Draw on the canvas.")}else{toast("Calligraphy pen unavailable")}}
    private func newText(){if paper{invalidatePaperNativeText()};selectedID=nil;content="";tab = .text;inputFocused=false;if paper{engine.clearSelection()}}
    private func syncCanvasTextSelection(){
        if let item=textObjects.last(where:{engine.selection.contains($0.id)}){select(item)}
        else if paper,!paperCalligraphy,selectedID != nil{
            // An explicit selection moved away from the old text. Drop
            // that hidden target rather than applying edits to its UUID.
            invalidatePaperNativeText();selectedID=nil;content="";inputFocused=false
        }
    }
    private func select(_ item:DrawingObject){
        if paper{invalidatePaperNativeText()}
        selectedID=item.id;content=item.text
        if !engine.selection.contains(item.id){_ = engine.selectAdvancedObject(item.id)}
        if let actual=item.advancedText{style=actual}else{style=AdvancedTextStyle(family:item.fontStyle=="mono" ? "system-mono":item.fontStyle=="sans" ? "system-sans":"system-serif",fontSize:item.size,weight:item.fontStyle=="bold" ? 700:400,italic:item.fontStyle=="italic",fillColor:item.color,fillOpacity:item.opacity)}
        if let point=item.points.first{x=point.x*Double(engine.document.width);y=point.y*Double(engine.document.height)}
    }
    private func applyText(){
        let text=content.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty,text.utf16.count<=2000,x.isFinite,y.isFinite else{toast("Enter text and valid position");return}
        if paper{invalidatePaperNativeText()}
        inputFocused=false
        let point=GeometryPoint(x:x,y:y)
        if let selectedID{
            guard selectedObject != nil,!paper || engine.selection.contains(selectedID) else{
                if paper{syncCanvasTextSelection();toast("The selected text is no longer active. Select it again.")}
                else{toast("The selected text no longer exists. Select it again.")}
                return
            }
            if engine.updateAdvancedText(selectedID,text:text,at:point,style:style){toast("Text updated. Undo is available.")}else{toast(engine.lastError ?? "Text properties could not be applied")}
        }else if engine.insertAdvancedText(text,at:point,style:style){
            if let added=engine.document.activeLayer.objects.last(where:{$0.kind=="text"}){select(added)}
            toast("Editable text added")
        }else{toast(engine.lastError ?? "Text could not be inserted")}
    }
    private func setFamily(_ value:String){style.family=value;if value=="caveat"{style.weight=style.weight>=600 ? 700:400}else if value=="cormorant-garamond"{style.weight=min(700,max(300,style.weight))}}
    private func familyName(_ value:String)->String{switch value{case "caveat":return "Caveat";case "cormorant-garamond":return "Cormorant Garamond";case "fraunces":return "Fraunces";case "noto-serif-bengali":return "Noto Serif Bengali";case "system-serif":return "System Serif";case "system-sans":return "System Sans";default:return "System Mono"}}
    private func sampleStyle(_ family:String)->AdvancedTextStyle{var value=style;value.family=family;value.fontSize=72;value.weight=400;return value}
    private func number(_ title:String,_ value:Binding<Double>,suffix:String,id:String)->some View{
        HStack(spacing:3){Text(title).font(.caption2);TextField(title,value:value,format:.number.precision(.fractionLength(0...2)).grouping(.never)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id);Text(suffix).font(.caption2)}.padding(5).modifier(AdvancedPlate(radius:8,subtle:true))
    }
    private func colourBinding(_ value:Binding<String>)->Binding<Color>{Binding(get:{AdvancedTheme.colour(value.wrappedValue)},set:{new in if let hex=hex(new){value.wrappedValue=hex}})}
    private func hex(_ color:Color)->String?{
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a),r.isFinite,g.isFinite,b.isFinite else{return nil}
        return String(format:"#%02X%02X%02X",Int((min(1,max(0,r))*255).rounded()),Int((min(1,max(0,g))*255).rounded()),Int((min(1,max(0,b))*255).rounded()))
    }
    private func toast(_ text:String){message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}}
}

/// Actual font renderer preview in an isolated temporary document. The renderer
/// and bundled font bytes are the same as the canvas and exported work.
private struct TypographySample:View{
    let style:AdvancedTextStyle
    let text:String
    @State private var image:UIImage?
    private var key:Data{let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];return (try? encoder.encode(style)) ?? Data()}
    var body:some View{
        ZStack{
            AdvancedTheme.paper
            if let image{Image(uiImage:image).resizable().scaledToFit()}
        }.clipped().clipShape(RoundedRectangle(cornerRadius:6))
            .task(id:PreviewKey(style:key,text:text)){
                let source=style,previewText=String(text.prefix(70));let data=try? await Task.detached(priority:.utility){
                    var doc=DrawingDocument(width:420,height:180,background:"#111C16",paperTexture:false)
                    doc.transparentPaper=false
                    var engine=DrawingEngine(document:doc);var value=source;value.fontSize=min(72,max(16,source.fontSize))
                    guard engine.insertAdvancedText(previewText,at:GeometryPoint(x:source.alignment=="center" ? 210:source.alignment=="right" ? 400:18,y:83),style:value)else{return nil as Data?}
                    return try DrawingStudioRenderer.framePreviewData(document:engine.document,frameId:engine.document.activeFrameId,maximumSide:320)
                }.value
                guard !Task.isCancelled else{return};image=data.flatMap{UIImage(data:$0)}
            }.accessibilityHidden(true)
    }
    private struct PreviewKey:Equatable{let style:Data;let text:String}
}
