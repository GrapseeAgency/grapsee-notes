import Foundation
import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers

private enum MaterialShelfTab:String,CaseIterable,Identifiable{
    case materials,textures,stamps
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}
private enum MaterialInspectorTab:String,CaseIterable,Identifiable{
    case properties,layers,effects
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}

/// Reference 12. Material profiles are genuine procedural resources. Material
/// application is an undoable per-layer edit; blank paintings remain blank.
@MainActor
struct AdvancedMaterialsWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperSet="Grapsee cats"
    @State private var paperStamp=6
    @State private var paperSize=148.0
    @State private var paperOpacity=0.97
    @State private var paperRotate=false
    @State private var paperAccessibleAngle=0.0
    @State private var paperSearch=false
    @State private var paperPlacement=false
    @State private var paperPlacementTarget:DrawingDocument?
    @State private var paperMore=false
    private let paperStamps=[0,1,2,3,6,7,5,8]
    @Environment(\.advancedLayoutVisibility) private var layout
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var shelf:MaterialShelfTab = .materials
    @State private var inspectorTab:MaterialInspectorTab = .properties
    @State private var category="all"
    @State private var favoritesOnly=false
    @State private var draft:AdvancedMaterialOverlay?
    @State private var search=""
    @State private var message=""
    @State private var showingStickers=false
    @State private var showingPacks=false
    @State private var importingTexture=false
    @State private var textureBusy=false
    private var activeLayer:DrawingLayer{engine.document.activeLayer}
    private var profiles:[AdvancedMaterialProfile]{AdvancedMaterialCatalog.profiles}
    private var favorites:[String]{engine.document.advancedMaterialFavorites ?? []}
    private var filtered:[AdvancedMaterialProfile]{profiles.filter{item in (category=="all" || item.category==category) && (!favoritesOnly || favorites.contains(item.id)) && (search.isEmpty || item.name.localizedCaseInsensitiveContains(search) || item.category.localizedCaseInsensitiveContains(search))}}
    private var selectedProfile:AdvancedMaterialProfile?{draft.flatMap{AdvancedMaterialCatalog.profile($0.materialId)}}
    private var stampTools:[DrawingTool]{DrawingCatalog.tools.filter{$0.kind=="stamp"}}
    var body:some View{
        ZStack{
            if paper{paperMaterialsPage}else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(82));libraryPanel.frame(width:metrics.x(318))}
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics).frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(470))}
                }.frame(maxHeight:.infinity)
                if layout.bottom{footer}
            }.padding(.horizontal,metrics.edge)
            }
            if showingPacks{packsOverlay}
            if showingStickers {AdvancedStickerShelfView(engine:$engine,metrics:metrics,close:{showingStickers=false})}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(9).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-material-feedback")}.allowsHitTesting(false)}
            if textureBusy{Color.black.opacity(0.25).ignoresSafeArea();ProgressView("Preparing selected texture…").padding(12).modifier(AdvancedPlate(radius:12))}
        }.fileImporter(isPresented:$importingTexture,allowedContentTypes:[.image]){readTexture($0)}
            .onAppear{if paper{shelf = .stamps};draft=activeLayer.advancedMaterial ?? profiles.first.map{AdvancedMaterialOverlay(materialId:$0.id)}}
            .onChange(of:activeLayer.id){_ in paperPlacement=false;paperPlacementTarget=nil;draft=activeLayer.advancedMaterial ?? profiles.first.map{AdvancedMaterialOverlay(materialId:$0.id)}}
            .onChange(of:activeLayer.advancedMaterial){value in if let value{draft=value}}
    }
    private func paperStampName(_ value:Int)->String{
        ["Reading kitten","Curious kitten","Creative kitten","Study kitten","Resting kitten","Playful kitten","Stationery kitten","Reminder kitten","Notebook kitten"][min(8,max(0,value))]
    }
    private var paperMaterialsPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.materials,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            if shelf == .stamps && paperSet=="Grapsee cats"{
                if paperPlacement{paperStampPlacement}else{paperStampGallery}
            }else{
                VStack(spacing:0){
                    if shelf == .stamps{stampList}else{libraryPanel}
                    PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides)
                }.padding(8)
            }
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:2){
                    PaperAdvancedSegments(items:[MaterialShelfTab.materials,.stamps],selection:shelf == .textures ? .materials:shelf,
                        title:{$0.title},id:{"advanced-material-tab-"+$0.rawValue},choose:{value in shelf=value;paperPlacement=false;paperPlacementTarget=nil})
                    if shelf == .stamps{
                        PaperAdvancedMenu(title:"Set",items:["Grapsee cats","Drawing stamps"],selection:paperSet,label:{$0},id:"paper-material-stamp-set",choose:{value in paperSet=value;paperPlacement=false;paperPlacementTarget=nil})
                        if paperSet=="Grapsee cats"{
                            PaperAdvancedSlider(title:"Size",value:$paperSize,range:8...512,step:1,scale:1,suffix:" px",id:"paper-material-stamp-size")
                            PaperAdvancedSlider(title:"Opacity",value:$paperOpacity,range:0...1,step:0.01,id:"paper-material-stamp-opacity")
                            Toggle("Rotate to stroke",isOn:$paperRotate).font(GrapseePaperTypography.font(13)).tint(p.primaryFill).frame(minHeight:44)
                                .accessibilityIdentifier("paper-material-rotate-stroke")
                            PaperAdvancedPrimary(title:paperPlacement ? "Back to stamps":"Place stamp",id:"paper-material-place-stamp",disabled:!paperPlacement && activeLayer.locked){
                                if paperPlacement{paperPlacement=false;paperPlacementTarget=nil}
                                else{paperPlacementTarget=engine.document;paperPlacement=true}
                            }
                            if paperPlacement{
                                if paperRotate{PaperAdvancedSlider(title:"Placement angle",value:$paperAccessibleAngle,range:-180...180,step:1,scale:1,suffix:"°",id:"paper-material-placement-angle")}
                                Button("Place at canvas centre"){
                                    placePaperStamp(at:.init(x:Double(engine.document.width)/2,y:Double(engine.document.height)/2),angle:paperRotate ? paperAccessibleAngle:0)
                                }.frame(minHeight:44).accessibilityIdentifier("paper-stamp-place-centre")
                            }
                            Button("My stickers"){showingStickers=true}.frame(minHeight:44).accessibilityIdentifier("paper-material-my-stickers")
                        }else{inspector.frame(minHeight:260)}
                    }else{
                        inspector.frame(minHeight:250)
                    }
                    DisclosureGroup(isExpanded:$paperMore){
                        libraryPanel.frame(minHeight:260)
                        inspector.frame(minHeight:270)
                        if layout.bottom{footer}
                    }label:{PaperCopy(value:"More materials & textures",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                    .accessibilityIdentifier("paper-material-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-material-inspector")
        })
    }
    private var paperStampGallery:some View{
        GeometryReader{geo in
            let columns=Array(repeating:GridItem(.flexible(),spacing:8),count:geo.size.width>=320 ? 4:2)
            let cellHeight=max(82,min(106,(geo.size.height-54)/2))
            VStack(alignment:.leading,spacing:0){
                HStack{
                    if paperSearch{
                        TextField("Find a stamp",text:$search).font(GrapseePaperTypography.font(14)).submitLabel(.search).accessibilityIdentifier("paper-material-search")
                    }else{PaperCopy(value:"Notebook stickers",size:17,bold:true,color:p.text)}
                    Spacer(minLength:4)
                    Button{paperSearch.toggle();if !paperSearch{search=""}}label:{
                        GrapseePaperIcon(name:paperSearch ? "X":"Search",size:17,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel(paperSearch ? "Close search":"Search stamps").accessibilityIdentifier("paper-stamp-search-toggle")
                }
                ScrollView(.vertical,showsIndicators:false){
                    LazyVGrid(columns:columns,spacing:9){
                        ForEach(paperStamps.filter{search.isEmpty || paperStampName($0).localizedCaseInsensitiveContains(search)},id:\.self){value in
                            Button{paperStamp=value}label:{
                                Image("paper_k\(value)").resizable().scaledToFit().padding(6)
                                    .frame(maxWidth:.infinity).frame(height:cellHeight)
                                    .background(value==paperStamp ? p.tint:Color.clear,in:RoundedRectangle(cornerRadius:13))
                                    .contentShape(Rectangle())
                            }.accessibilityLabel(paperStampName(value)).accessibilityIdentifier("paper-material-stamp-\(value)")
                                .accessibilityAddTraits(value==paperStamp ? .isSelected:[])
                        }
                    }
                }
            }.padding(.horizontal,16).padding(.vertical,6).background(p.surface,in:RoundedRectangle(cornerRadius:5))
                .padding(.horizontal,14).padding(.vertical,12)
        }.accessibilityIdentifier("paper-material-stamp-gallery")
    }
    private var paperStampPlacement:some View{
        ZStack(alignment:.top){
            PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides,overlayContent:{projection in
                AnyView(GeometryReader{geo in
                    Rectangle().fill(Color.clear).contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onEnded{gesture in
                        guard let projection else{return}
                        let origin=projection.paperDocument(gesture.startLocation),end=projection.paperDocument(gesture.location)
                        let dx=end.x-origin.x,dy=end.y-origin.y
                        if paperRotate && hypot(dx,dy)<2{toast("Drag in the direction of the stroke to place a rotated stamp.");return}
                        placePaperStamp(at:origin,angle:paperRotate ? atan2(dy,dx)*180/Double.pi:0)
                    }).accessibilityLabel("Place selected stamp")
                    .accessibilityHint(paperRotate ? "Drag to set the direction of the stamp":"Tap a position on the canvas")
                    .accessibilityAddTraits(.isButton).accessibilityAction{
                        placePaperStamp(at:.init(x:Double(engine.document.width)/2,y:Double(engine.document.height)/2),angle:paperRotate ? paperAccessibleAngle:0)
                    }.accessibilityIdentifier("paper-stamp-placement-canvas")
                })
            })
            PaperCopy(value:paperRotate ? "Drag to place and rotate the stamp":"Tap the artwork to place the stamp",size:12,bold:true,color:p.text)
                .padding(8).background(p.surface,in:RoundedRectangle(cornerRadius:8)).allowsHitTesting(false)
        }
    }
    private func placePaperStamp(at point:GeometryPoint,angle:Double){
        guard paperPlacement,let expected=paperPlacementTarget,engine.document==expected,!activeLayer.locked,
            let source=UIImage(named:"paper_k\(paperStamp)"),let cg=source.cgImage else{paperPlacement=false;paperPlacementTarget=nil;toast("The artwork changed or the stamp is unavailable. Choose Place again.");return}
        let doc=engine.document,w=Double(doc.width),h=Double(doc.height)
        guard point.x>=0,point.y>=0,point.x<=w,point.y<=h else{toast("Choose a point within the artwork");return}
        let ratio=Double(cg.width)/Double(cg.height)
        let displayW=min(w,min(paperSize,paperSize*ratio)),displayH=min(h,displayW/ratio)
        let x=max(0,min(w-displayW,point.x-displayW/2)),y=max(0,min(h-displayH,point.y-displayH/2))
        let longest=Double(max(cg.width,cg.height)),scale=min(1,512/max(1,longest))
        let pixelSize=CGSize(width:max(1,Double(cg.width)*scale),height:max(1,Double(cg.height)*scale))
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
        let png=UIGraphicsImageRenderer(size:pixelSize,format:format).pngData{_ in source.draw(in:CGRect(origin:.zero,size:pixelSize))}
        let object=DrawingObject(kind:"image",toolId:"import.image",points:[.init(x:x/w,y:y/h),.init(x:(x+displayW)/w,y:(y+displayH)/h)],
            opacity:paperOpacity,imageBase64:png.base64EncodedString(),rotation:angle,advancedAssetName:paperStampName(paperStamp),advancedAssetKind:"png")
        guard engine.insertObjects([object])else{toast(engine.lastError ?? "Stamp could not be added");return}
        _ = engine.selectAdvancedObject(object.id)
        paperPlacementTarget=engine.document
        toast("Stamp placed on the artwork. Undo is available.")
    }
    private var rail:[CanvasRailAction]{[
        .init(id:"select",title:"Select",icon:"square.dashed",action:{onPageChange(.selection)}),.init(id:"brush",title:"Brush",icon:"paintbrush",action:{onPageChange(.brushLibrary)}),.init(id:"eraser",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),.init(id:"blend",title:"Blend",icon:"drop",action:{_ = engine.selectTool("blend.smudge")}),.init(id:"fill",title:"Fill",icon:"paintbucket",action:{_ = engine.selectTool("fill.solid")}),.init(id:"shapes",title:"Shape",icon:"square.on.circle",action:{onPageChange(.shapes)}),.init(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)}),.init(id:"materials",title:"Material",icon:"square.3.layers.3d",selected:true,action:{shelf = .materials}),.init(id:"import",title:"Import",icon:"photo",action:{onPageChange(.importExport)})
    ]}
    private var libraryPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-material-library",padding:10){
            VStack(spacing:6){
                HStack(spacing:2){ForEach(MaterialShelfTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:shelf==item,id:"advanced-material-tab-"+item.rawValue){shelf=item}}}
                AdvancedRule()
                if shelf == .materials{categoryList;featuredCollection}
                else if shelf == .textures{textureList}
                else{stampList}
            }
        }
    }
    private var categoryList:some View{
        ScrollView(.vertical,showsIndicators:true){VStack(spacing:4){
            categoryRow("all",title:"All Materials",symbol:"leaf",count:profiles.count)
            ForEach(AdvancedMaterialCatalog.categories,id:\.self){item in categoryRow(item,title:pretty(item),symbol:categoryIcon(item),count:profiles.filter{$0.category==item}.count)}
        }}
    }
    private func categoryRow(_ id:String,title:String,symbol:String,count:Int)->some View{
        Button{category=id;search=""}label:{HStack(spacing:6){Image(systemName:symbol).foregroundStyle(AdvancedTheme.glyph);Text(title).font(.system(size:metrics.font(19,floor:12),design:.serif)).lineLimit(1).minimumScaleFactor(0.7);Spacer(minLength:2);Text("\(count)").font(.system(size:metrics.font(17,floor:11),design:.monospaced));Image(systemName:"chevron.right").font(.caption)}.padding(6).frame(minHeight:metrics.hit(48)).modifier(AdvancedPlate(selected:category==id,radius:9,subtle:true)).contentShape(Rectangle())}.accessibilityIdentifier("advanced-material-category-"+id)
    }
    private var featuredCollection:some View{
        VStack(alignment:.leading,spacing:5){Text("Material Collection").font(.system(size:metrics.font(22,floor:14),weight:.semibold,design:.serif));Button{category="all";shelf = .textures;favoritesOnly=false}label:{HStack(spacing:7){if let profile=profiles.first{MaterialTilePreview(overlay:AdvancedMaterialOverlay(materialId:profile.id),colour:profile.baseColor).frame(width:max(48,metrics.x(85)),height:max(46,metrics.x(72)))};VStack(alignment:.leading){Text("Countryside Materials").font(.system(size:metrics.font(18,floor:12),design:.serif));Text("\(profiles.count) actual profiles").font(.caption2).foregroundStyle(AdvancedTheme.secondary)};Spacer();Image(systemName:"chevron.right")}}.accessibilityIdentifier("advanced-material-featured")}.padding(6).modifier(AdvancedPlate(radius:10,subtle:true))
    }
    private var textureList:some View{
        VStack(spacing:5){TextField("Search textures",text:$search).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-material-search");AdvancedToggle(title:"Favourites only",value:$favoritesOnly,metrics:metrics,id:"advanced-material-favorites-filter");ScrollView(.vertical,showsIndicators:true){LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:4){ForEach(filtered,id:\.id){item in materialTile(item)}}};if filtered.isEmpty{Text("No matching textures").font(.caption).foregroundStyle(AdvancedTheme.secondary)}}
    }
    private var stampList:some View{
        ScrollView(.vertical,showsIndicators:true){LazyVStack(spacing:5){AdvancedChip(title:"My Stickers",symbol:"square.on.square.dashed",metrics:metrics,id:"advanced-material-sticker-shelf"){showingStickers=true};ForEach(stampTools,id:\.id){item in AdvancedChip(title:item.name,symbol:stampIcon(item.id),metrics:metrics,selected:engine.toolId==item.id,id:"advanced-material-stamp-"+item.id){if engine.selectTool(item.id){toast("\(item.name) selected; tap or draw on the canvas")}}};AdvancedChip(title:"Import your own image stamp",symbol:"photo",metrics:metrics,id:"advanced-material-stamp-import"){onPageChange(.importExport)}}}
    }
    private func materialTile(_ item:AdvancedMaterialProfile)->some View{
        Button{selectMaterial(item.id)}label:{VStack(spacing:3){MaterialTilePreview(overlay:AdvancedMaterialOverlay(materialId:item.id),colour:item.baseColor).frame(height:max(43,metrics.x(66))).modifier(AdvancedPlate(selected:draft?.materialId==item.id,radius:8,glow:draft?.materialId==item.id));Text(item.name).font(.system(size:metrics.font(15,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.65)}.padding(3)}.accessibilityIdentifier("advanced-material-profile-"+item.id).accessibilityAddTraits(draft?.materialId==item.id ? .isSelected:[])
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-material-inspector",padding:12){
            VStack(spacing:5){
                HStack(spacing:3){ForEach(MaterialInspectorTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:inspectorTab==item,id:"advanced-material-inspector-"+item.rawValue){inspectorTab=item}}}
                AdvancedRule()
                ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:metrics.gap){switch inspectorTab{case .properties:materialSettings;surfaceAdjustment;overlayStrip;case .layers:layerSettings;case .effects:effectSettings}}}
            }
        }
    }
    private var materialSettings:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedTitle(title:"Material Settings",metrics:metrics){EmptyView()}
            if let draft{
                HStack(spacing:6){MaterialTilePreview(overlay:draft,colour:selectedProfile?.baseColor ?? "#E2C8A0").frame(width:max(55,metrics.x(96)),height:max(40,metrics.x(66))).modifier(AdvancedPlate(radius:8));VStack(alignment:.leading,spacing:3){Text(selectedProfile?.name ?? draft.customImage?.name ?? "Custom Texture").font(.system(size:metrics.font(20,floor:13),weight:.semibold,design:.serif));Text(selectedProfile.map{pretty($0.category)+" · procedural"} ?? "Local imported texture").font(.caption).foregroundStyle(AdvancedTheme.secondary)};Spacer(minLength:1);if let selectedProfile{AdvancedIconButton(symbol:favorites.contains(selectedProfile.id) ? "heart.fill":"heart",label:"Toggle material favourite",id:"advanced-material-favorite",metrics:metrics,selected:favorites.contains(selectedProfile.id)){if !engine.toggleAdvancedMaterialFavorite(selectedProfile.id){toast("Favourite could not be saved")}}}}
                    .padding(5).modifier(AdvancedPlate(radius:10,subtle:true))
                AdvancedValueSlider(title:"Texture strength",value:binding(\.strength),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-material-strength",displayScale:100)
                AdvancedValueSlider(title:"Scale",value:binding(\.scale),bounds:0.25...4,step:0.05,metrics:metrics,id:"advanced-material-scale",displayScale:100)
                AdvancedMenu(title:"Blend Mode",values:AdvancedMaterialCatalog.blendModes,selected:draft.blendMode,label:{$0.capitalized},onPick:{value in setDraft{$0.blendMode=value}},metrics:metrics,id:"advanced-material-blend")
                AdvancedChip(title:"Apply Material",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-material-apply"){commitMaterial()}
                Text(activeLayer.advancedMaterial==draft ? "Applied to \(activeLayer.name)":"Preview changes · Apply to active layer").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
            }else{Text("Select a material profile").font(.caption).foregroundStyle(AdvancedTheme.secondary)}
        }
    }
    private var surfaceAdjustment:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedRule();AdvancedTitle(title:"Surface Adjustment",metrics:metrics){EmptyView()}
            AdvancedValueSlider(title:"Grain",value:binding(\.grain),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-material-grain",displayScale:100)
            AdvancedValueSlider(title:"Roughness",value:binding(\.roughness),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-material-roughness",displayScale:100)
            AdvancedValueSlider(title:"Height",value:binding(\.height),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-material-height",displayScale:100)
            AdvancedValueSlider(title:"Detail",value:binding(\.detail),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-material-detail",displayScale:100)
            AdvancedChip(title:"Apply Surface",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-material-surface-apply"){commitMaterial()}
        }.disabled(draft==nil)
    }
    private var overlayStrip:some View{
        VStack(alignment:.leading,spacing:6){AdvancedRule();AdvancedTitle(title:"Material Overlay",metrics:metrics){EmptyView()};ScrollView(.horizontal,showsIndicators:false){HStack(spacing:4){ForEach(filtered.prefix(8),id:\.id){item in materialTile(item).frame(width:max(46,metrics.x(80)))};AdvancedIconButton(symbol:"plus",label:"Import custom material image",id:"advanced-material-overlay-more",metrics:metrics){importingTexture=true}}};AdvancedChip(title:"Remove overlay",symbol:"xmark",metrics:metrics,id:"advanced-material-remove"){if engine.setAdvancedMaterial(nil){toast("Material removed; underlying artwork remains")}else{toast(engine.lastError ?? "Material could not be removed")}}.disabled(activeLayer.advancedMaterial==nil)}
    }
    private var layerSettings:some View{
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:"Layers · \(engine.document.activeFrame.layers.count)",metrics:metrics){AdvancedIconButton(symbol:"plus",label:"Add layer",id:"advanced-material-add-layer",metrics:metrics){if !engine.addLayer(){toast(engine.lastError ?? "Layer limit reached")}}};ForEach(Array(engine.document.activeFrame.layers.reversed())){layer in Button{if !engine.selectLayer(layer.id){toast("Layer unavailable")}}label:{HStack(spacing:5){AdvancedLayerThumbnail(document:engine.document,layer:layer).frame(width:43,height:36);Text(layer.name).font(.caption);Spacer();if layer.advancedMaterial != nil{Image(systemName:"leaf")};if layer.locked{Image(systemName:"lock.fill")}}.padding(5).modifier(AdvancedPlate(selected:activeLayer.id==layer.id,radius:9))}.accessibilityIdentifier("advanced-material-layer-"+layer.id)};AdvancedChip(title:"Layer Properties",symbol:"square.3.layers.3d",metrics:metrics,id:"advanced-material-open-layers"){onPageChange(.layers)}}
    }
    private var effectSettings:some View{VStack(alignment:.leading,spacing:6){Text("Effects on \(activeLayer.name)").font(.headline);Text("Material overlay is independent of image adjustment effects. Preserve both as editable layer properties.").font(.caption);AdvancedChip(title:"Image Editing & Effects",symbol:"sparkles",metrics:metrics,id:"advanced-material-open-effects"){onPageChange(.effects)}}}
    private var footer:some View{
        HStack(spacing:5){AdvancedChip(title:"Preset Packs",symbol:"square.3.layers.3d",metrics:metrics,selected:true,id:"advanced-material-packs"){showingPacks=true}.frame(width:max(125,metrics.x(220)));AdvancedIconButton(symbol:favoritesOnly ? "star.fill":"star",label:"Favourites",id:"advanced-material-footer-favorites",metrics:metrics,selected:favoritesOnly){favoritesOnly.toggle();shelf = .textures};Rectangle().fill(AdvancedTheme.border).frame(width:0.6,height:metrics.x(58));ScrollView(.horizontal,showsIndicators:false){HStack(spacing:5){ForEach((category=="all" && !favoritesOnly && search.isEmpty ? AdvancedMaterialCatalog.featuredIds.compactMap{AdvancedMaterialCatalog.profile($0)}:filtered),id:\.id){item in materialTile(item).frame(width:max(61,metrics.x(95)))}}};AdvancedIconButton(symbol:"chevron.right",label:"Open all textures",id:"advanced-material-footer-more",metrics:metrics){shelf = .textures}}
            .padding(5).frame(height:max(62,metrics.x(104))).modifier(AdvancedPlate(radius:metrics.x(26),subtle:true)).accessibilityIdentifier("advanced-material-footer")
    }
    private var packsOverlay:some View{ZStack{Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{showingPacks=false};VStack(alignment:.leading,spacing:8){HStack{Text("Material Preset Packs").font(.headline);Spacer();AdvancedIconButton(symbol:"xmark",label:"Close packs",id:"advanced-material-packs-close",metrics:metrics){showingPacks=false}};AdvancedRule();ScrollView{VStack{categoryRow("all",title:"All Profiles",symbol:"leaf",count:profiles.count);ForEach(AdvancedMaterialCatalog.categories,id:\.self){item in AdvancedChip(title:pretty(item)+" · \(profiles.filter{$0.category==item}.count)",symbol:categoryIcon(item),metrics:metrics,id:"advanced-material-pack-"+item){category=item;shelf = .textures;showingPacks=false}}}}}.padding(15).frame(width:min(440,metrics.width*0.58),height:min(380,metrics.height*0.75)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private func readTexture(_ result:Result<URL,Error>){
        guard case .success(let url)=result else{return};let layerId=activeLayer.id;textureBusy=true
        Task{@MainActor in
            defer{textureBusy=false}
            do{
                let image=try await Task.detached(priority:.userInitiated){
                    let permitted=url.startAccessingSecurityScopedResource();defer{if permitted{url.stopAccessingSecurityScopedResource()}}
                    let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0;guard (1...20*1024*1024).contains(size)else{throw CocoaError(.fileReadTooLarge)}
                    guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:768,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary),let bytes=UIImage(cgImage:cg).pngData(),bytes.count<=2*1024*1024 else{throw CocoaError(.fileReadCorruptFile)}
                    return AdvancedMaterialImage(name:String(url.deletingPathExtension().lastPathComponent.prefix(100)),width:cg.width,height:cg.height,pngBase64:bytes.base64EncodedString())
                }.value
                guard activeLayer.id==layerId else{toast("Layer changed before the texture was prepared. Try again.");return}
                draft=AdvancedMaterialOverlay(materialId:"custom",customImage:image);inspectorTab = .properties;toast("Custom texture prepared. Apply to keep it.")
            }catch{toast("Choose a supported image no larger than 20 MB; normalized texture must fit 2 MiB")}
        }
    }
    private func selectMaterial(_ id:String){guard AdvancedMaterialCatalog.profile(id) != nil else{return};draft=AdvancedMaterialOverlay(materialId:id);inspectorTab = .properties}
    private func binding(_ path:WritableKeyPath<AdvancedMaterialOverlay,Double>)->Binding<Double>{Binding(get:{draft?[keyPath:path] ?? 0},set:{value in setDraft{$0[keyPath:path]=value}})}
    private func setDraft(_ change:(inout AdvancedMaterialOverlay)->Void){guard var value=draft else{return};change(&value);draft=value}
    private func commitMaterial(){guard let draft else{return};if engine.setAdvancedMaterial(draft){toast("Material applied to active layer. Undo is available.")}else{toast(engine.lastError ?? "Material could not be applied")}}
    private func categoryIcon(_ id:String)->String{let name=id.lowercased();if name.contains("paper") || name.contains("canvas"){return "doc"};if name.contains("natural"){return "leaf"};if name.contains("fabric"){return "square.grid.3x3"};if name.contains("stone"){return "mountain.2"};if name.contains("metal"){return "gearshape"};if name.contains("wood"){return "circle.circle"};if name.contains("water"){return "waveform.path"};return "paintpalette"}
    private func stampIcon(_ id:String)->String{id.contains("flower") ? "camera.macro":id.contains("leaf") ? "leaf":id.contains("star") ? "star":"square.grid.3x3"}
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func toast(_ value:String){message=value;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==value{message=""}}}
}

/// True isolated texture swatch from the exact drawing renderer. The swatch
/// document does not reference or modify the user's drawing.
@MainActor private struct MaterialTilePreview:View{
    let overlay:AdvancedMaterialOverlay
    let colour:String
    @State private var image:UIImage?
    private static let cache:NSCache<NSString,UIImage>={let c=NSCache<NSString,UIImage>();c.countLimit=96;return c}()
    private var key:String{let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];return ((try? encoder.encode(overlay))?.base64EncodedString() ?? "")+colour}
    var body:some View{
        ZStack{AdvancedTheme.colour(colour);if let image{Image(uiImage:image).resizable().scaledToFill()}}.clipped().clipShape(RoundedRectangle(cornerRadius:6)).task(id:key){
            if let cached=Self.cache.object(forKey:key as NSString){image=cached;return};let value=overlay,base=colour,cacheKey=key
            let data=try? await Task.detached(priority:.utility){
                var doc=DrawingDocument(width:240,height:150,background:base,paperTexture:false);doc.transparentPaper=false
                var engine=DrawingEngine(document:doc)
                let fill=DrawingObject(kind:"fill",toolId:"fill.solid",points:[DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:1)],color:base,size:1,shape:"canvas")
                guard engine.insertObjects([fill]),engine.setAdvancedMaterial(value)else{return nil as Data?}
                return try DrawingStudioRenderer.framePreviewData(document:engine.document,frameId:engine.document.activeFrameId,maximumSide:240)
            }.value
            guard !Task.isCancelled else{return};if let rendered=data.flatMap{UIImage(data:$0)}{Self.cache.setObject(rendered,forKey:cacheKey as NSString);image=rendered}else{image=nil}
        }.accessibilityHidden(true)
    }
}
