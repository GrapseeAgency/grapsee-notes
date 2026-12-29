import Foundation
import SwiftUI
import UIKit

private enum LayerPanelTab:String,CaseIterable{
    case layers,compositing
    var title:String{rawValue.capitalized}
}
private enum LayerWorkspaceModal:String{
    case addGroup,rename,reorder,delete,merge,moveToGroup
}

@MainActor
struct AdvancedLayersWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    private var paperPalette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperOperations=false
    private typealias PaperTarget=DrawingLayerPropertyTarget
    @State private var paperModalTarget:PaperTarget?
    @State private var paperOpacityTarget:PaperTarget?
    @State private var paperOpacityToken:UUID?
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void

    @State private var tab:LayerPanelTab = .layers
    @State private var selectedFolder:String?
    @State private var modal:LayerWorkspaceModal?
    @State private var nameInput=""
    @State private var moveActiveIntoGroup=true
    @State private var mergeOperation="down"
    @State private var busy=false
    @State private var message=""
    @FocusState private var layerNameFocused:Bool

    private var frame:DrawingFrame{engine.document.activeFrame}
    private var activeLayer:DrawingLayer{engine.document.activeLayer}
    private var folders:[AdvancedLayerFolder]{frame.layerFolders ?? []}
    private var folder:AdvancedLayerFolder?{folders.first{$0.id==selectedFolder}}
    private var layerCount:Int{frame.layers.count}
    private var visibleCount:Int{frame.layers.filter{AdvancedLayerTree.visible($0,frame:frame)}.count}
    private var blendModes:[String]{["normal","multiply","screen","overlay","darken","lighten"]}

    var body: some View{
        ZStack{
            if paper {
                paperWorkspace
            }else{
            HStack(spacing:metrics.gap){
                if layout.left{CanvasWorkspaceRail(metrics:metrics,items:railItems,onMore:onMore).frame(width:metrics.x(81))}
                VStack(spacing:metrics.gap){
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                    CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange){footerActions}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                if layout.right{inspector.frame(width:metrics.x(436));actionsRail.frame(width:metrics.x(178))}
            }.padding(.horizontal,metrics.edge)
            }
            if let modal{
                modalView(modal)
                    .foregroundStyle(paper ? paperPalette.text:AdvancedTheme.ink)
                    .environment(\.colorScheme,paper ? scheme:.dark)
                    .environment(\.advancedPaperLayerOverlay,paper)
            }
            if !message.isEmpty{
                VStack{Spacer();Text(message).padding(10).modifier(AdvancedPlate(radius:12)).padding(8)
                    .accessibilityIdentifier("advanced-layers-feedback")}
                    .environment(\.advancedPaperLayerOverlay,paper)
                    .allowsHitTesting(false)
            }
            if busy{
                Color.black.opacity(0.27).ignoresSafeArea()
                ProgressView("Preparing real layer merge…").padding(16).modifier(AdvancedPlate(radius:15))
                    .accessibilityIdentifier("advanced-layer-merge-busy")
                    .environment(\.advancedPaperLayerOverlay,paper)
            }
        }
        .sheet(isPresented:$paperOperations){
            VStack(spacing:8){
                HStack{
                    Text("Layer operations").font(GrapseePaperTypography.font(19,bold:true))
                    Spacer()
                    Button("Done"){paperOperations=false}.frame(minHeight:44)
                }.padding(.horizontal,15)
                HStack{
                    Button("Layer actions"){tab = .layers}.frame(minHeight:44)
                    Button("Compositing"){tab = .compositing}.frame(minHeight:44)
                }
                if tab == .layers{actionsRail}else{compositingRows.padding(12)}
            }.padding(8).environment(\.colorScheme,paper ? scheme:.dark)
              .background(paper ? paperPalette.background:AdvancedTheme.background)
              .foregroundStyle(paper ? paperPalette.text:AdvancedTheme.ink)
              .tint(paper ? paperPalette.action:AdvancedTheme.olive)
              .environment(\.advancedPaperLayerOverlay,paper)
        }
        .onChange(of:modal){value in
            layerNameFocused=false
            if value != nil{
                paperOperations=false
                if paper && paperModalTarget==nil{paperModalTarget=currentPaperTarget()}
            }else{paperModalTarget=nil}
        }
        .onChange(of:currentPaperTarget()){target in
            if paperOpacityTarget != target{finishPaperOpacity(target:paperOpacityTarget)}
        }
        .onChange(of:frame.id){_ in selectedFolder=nil}
        .onChange(of:engine.document.activeLayerId){_ in
            if selectedFolder != nil && !folders.contains(where:{$0.id==selectedFolder}){selectedFolder=nil}
        }
    }

    private var railItems:[CanvasRailAction]{[
        tool("brush","Brush","paintbrush.pointed","paint.watercolour"),
        tool("eraser","Eraser","eraser","erase.hard"),
        tool("blend","Blend","drop","blend.smudge"),
        route("select","Select","square.dashed",.selection),
        route("shapes","Shapes","square.on.circle",.shapes),
        route("text","Text","textformat",.typography),
        tool("fill","Fill","paintbucket","fill.solid"),
        route("transform","Transform","arrow.up.and.down.and.arrow.left.and.right",.transform),
        route("guides","Guides","ruler",.guides),
        route("import","Import","photo",.importExport)
    ]}
    private func tool(_ id:String,_ title:String,_ icon:String,_ toolId:String)->CanvasRailAction{
        CanvasRailAction(id:id,title:title,icon:icon,selected:engine.toolId==toolId || (id=="brush" && engine.toolId.hasPrefix("paint."))){
            if !engine.selectTool(toolId){toast("Tool unavailable")}
        }
    }
    private func route(_ id:String,_ title:String,_ icon:String,_ page:AdvancedDrawingPage)->CanvasRailAction{
        CanvasRailAction(id:id,title:title,icon:icon,action:{onPageChange(page)})
    }

    private var inspector:some View {
        AdvancedPanel(metrics:metrics,id:"advanced-layers-inspector",padding:12){
            VStack(spacing:metrics.gap){
                AdvancedTitle(title:"Layers & Compositing",symbol:"square.3.layers.3d",metrics:metrics){
                    AdvancedIconButton(symbol:"xmark",label:"Back to Drawing Studio",id:"advanced-layers-close",metrics:metrics){onClose()}
                }
                HStack(spacing:2){
                    ForEach(LayerPanelTab.allCases,id:\.self){item in
                        AdvancedChip(title:item.title,symbol:item == .layers ? "square.3.layers.3d":"circle.lefthalf.filled",
                                     metrics:metrics,selected:tab==item,id:"advanced-layers-tab-"+item.rawValue){tab=item}
                    }
                }
                if tab == .layers{
                    layerProperties
                    AdvancedRule()
                    layerTree
                }else{
                    compositingRows
                }
            }
        }
    }

    private var layerProperties:some View{
        VStack(alignment:.leading,spacing:4){
            let target=currentPaperTarget()
            let opacityBinding=paper ? paperOpacityBinding(target):Binding<Double>(get:{folder?.opacity ?? activeLayer.opacity},set:{value in
                if let folder{apply(engine.setLayerFolder(folder.id,opacity:value),"Group opacity could not be changed")}
                else{apply(engine.setLayer(activeLayer.id,opacity:value),"Layer opacity could not be changed")}
            })
            AdvancedValueSlider(title:"Opacity",value:opacityBinding,bounds:0...1,step:0.01,
                                metrics:metrics,id:"advanced-layer-opacity",displayScale:100,
                                onEditingChanged:{editing in if paper{paperOpacityChanged(editing,target:target)}})
                .onDisappear{if paper{finishPaperOpacity(target:target)}}
            AdvancedMenu(title:"Blend Mode",values:blendModes,selected:folder?.blendMode ?? activeLayer.blendMode,
                         label:{$0.capitalized},onPick:{mode in
                if paper{
                    guard let target,target==currentPaperTarget() else{toast("Selection changed. Choose the layer again.");return}
                    apply(engine.setLayerBlendMode(target:target,blendMode:mode),"Blend mode could not be changed")
                }else if let folder{apply(engine.setLayerFolder(folder.id,blendMode:mode),"Group blend could not be changed")}
                else{apply(engine.setLayer(activeLayer.id,blendMode:mode),"Layer blend could not be changed")}
            },metrics:metrics,id:"advanced-layer-blend")
        }
    }

    private var layerTree:some View {
        ScrollView(.vertical,showsIndicators:true){
            LazyVStack(spacing:3){
                ForEach(Array(AdvancedLayerTree.nodes(frame).reversed()),id:\.id){node in
                    treeNode(node,depth:0)
                }
            }
        }.accessibilityIdentifier("advanced-layer-tree")
    }
    private func treeNode(_ node:AdvancedLayerNode,depth:Int)->AnyView {
        if let folderId=node.folderId,let item=folders.first(where:{$0.id==folderId}){
            return AnyView(VStack(spacing:3){
                folderRow(item,count:countLayers(node),depth:depth)
                if item.collapsed != true {
                    ForEach(Array(node.children.reversed()),id:\.id){child in treeNode(child,depth:depth+1)}
                }
            })
        }
        if let layerId=node.layerId,let layer=frame.layers.first(where:{$0.id==layerId}){
            return AnyView(layerRow(layer,depth:depth))
        }
        return AnyView(EmptyView())
    }
    private func countLayers(_ node:AdvancedLayerNode)->Int{
        if node.layerId != nil{return 1}
        return node.children.reduce(0){$0+countLayers($1)}
    }
    private func folderRow(_ item:AdvancedLayerFolder,count:Int,depth:Int)->some View{
        let active=selectedFolder==item.id
        return HStack(spacing:4){
            Button{apply(engine.setLayerFolder(item.id,visible:!item.visible),"Group visibility could not be changed")}label:{
                Image(systemName:item.visible ? "eye":"eye.slash").foregroundStyle(AdvancedTheme.glyph).frame(width:26,height:34)
            }.accessibilityIdentifier("advanced-folder-visibility-"+item.id)
            Button{
                apply(engine.setLayerFolderExpanded(item.id,expanded:item.collapsed==true),"Group display could not be changed")
            }label:{
                Image(systemName:item.collapsed==true ? "chevron.right":"chevron.down").frame(width:20,height:34)
            }.accessibilityIdentifier("advanced-folder-expand-"+item.id)
            Button{selectedFolder=item.id}label:{
                HStack(spacing:5){
                    Image(systemName:"folder").font(.system(size:metrics.font(29,floor:18))).foregroundStyle(AdvancedTheme.glyph)
                    VStack(alignment:.leading,spacing:2){
                        Text(item.name).font(.system(size:metrics.font(18,floor:12),design:.serif)).lineLimit(1)
                        Text("\(count) layers").font(.system(size:metrics.font(14,floor:10))).foregroundStyle(paper ? paperPalette.secondary:AdvancedTheme.secondary)
                    }
                    Spacer(minLength:1)
                }.contentShape(Rectangle())
            }.accessibilityIdentifier("advanced-folder-select-"+item.id).accessibilityAddTraits(active ? .isSelected:[])
            if item.locked{Image(systemName:"lock.fill").foregroundStyle(AdvancedTheme.glyph)}
            folderMenu(item)
        }.padding(.leading,CGFloat(min(depth,5))*max(5,metrics.x(13))).padding(4)
            .frame(minHeight:metrics.hit(54)).modifier(AdvancedPlate(selected:active,radius:9,subtle:true))
    }
    private func folderMenu(_ item:AdvancedLayerFolder)->some View{
        Menu{
            Button("Rename group"){selectedFolder=item.id;nameInput=item.name;modal = .rename}
            Button("Add nested group"){selectedFolder=item.id;nameInput="";moveActiveIntoGroup=false;modal = .addGroup}
            Button(item.locked ? "Unlock group":"Lock group"){apply(engine.setLayerFolder(item.id,locked:!item.locked),"Group lock could not be changed")}
            Button("Reorder group"){selectedFolder=item.id;modal = .reorder}
            Button("Remove group, keep artwork",role:.destructive){selectedFolder=item.id;modal = .delete}
        }label:{Image(systemName:"ellipsis").foregroundStyle(AdvancedTheme.glyph).frame(width:25,height:34)}
            .accessibilityIdentifier("advanced-folder-menu-"+item.id)
    }
    private func layerRow(_ layer:DrawingLayer,depth:Int)->some View{
        let active=selectedFolder==nil && activeLayer.id==layer.id
        return HStack(spacing:5){
            Button{apply(engine.setLayer(layer.id,visible:!layer.visible),"Layer visibility could not be changed")}label:{
                Image(systemName:layer.visible ? "eye":"eye.slash").foregroundStyle(AdvancedTheme.glyph).frame(width:27,height:34)
            }.accessibilityIdentifier("advanced-layer-visible-"+layer.id)
            Button{
                if engine.selectLayer(layer.id){selectedFolder=nil}
                else{toast("Layer is no longer available")}
            }label:{
                HStack(spacing:6){
                    AdvancedLayerThumbnail(document:engine.document,layer:layer)
                        .frame(width:max(37,metrics.x(77)),height:max(30,metrics.x(48)))
                    VStack(alignment:.leading,spacing:2){
                        Text(layer.name).font(.system(size:metrics.font(18,floor:11),design:.serif)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(engine.document.width) × \(engine.document.height)").font(.system(size:metrics.font(14,floor:9))).foregroundStyle(paper ? paperPalette.secondary:AdvancedTheme.secondary)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.accessibilityIdentifier("advanced-layer-select-"+layer.id).accessibilityAddTraits(active ? .isSelected:[])
            if layer.locked{Image(systemName:"lock.fill").foregroundStyle(AdvancedTheme.glyph)}
            if layer.clippingMask==true{Image(systemName:"arrow.turn.down.right").foregroundStyle(AdvancedTheme.glyph)}
            if layer.alphaLock==true{Image(systemName:"square.lefthalf.filled").foregroundStyle(AdvancedTheme.glyph)}
            layerMenu(layer)
        }.padding(.leading,CGFloat(min(depth,5))*max(5,metrics.x(13))).padding(4)
            .frame(minHeight:metrics.hit(54)).modifier(AdvancedPlate(selected:active,radius:8,subtle:true))
    }
    private func layerMenu(_ layer:DrawingLayer)->some View{
        Menu{
            Button("Rename"){selectLayer(layer);nameInput=layer.name;modal = .rename}
            Button("Move to group"){selectLayer(layer);modal = .moveToGroup}
            Button("Duplicate"){selectLayer(layer);apply(engine.duplicateLayer(),"The layer could not be duplicated")}
            Button(layer.locked ? "Unlock":"Lock"){apply(engine.setLayer(layer.id,locked:!layer.locked),"The layer lock could not be changed")}
            Button("Delete",role:.destructive){selectLayer(layer);modal = .delete}
        }label:{Image(systemName:"ellipsis").foregroundStyle(AdvancedTheme.glyph).frame(width:24,height:34)}
            .accessibilityIdentifier("advanced-layer-menu-"+layer.id)
    }
    private func selectLayer(_ layer:DrawingLayer){
        if engine.selectLayer(layer.id){selectedFolder=nil}
    }

    private var compositingRows:some View{
        ScrollView(.vertical,showsIndicators:true){
            VStack(alignment:.leading,spacing:metrics.gap){
                layerProperties
                AdvancedRule()
                if let folder{
                    Text("Group: "+folder.name).font(.headline)
                    Text("Select a layer inside this group for individual effects, clipping and alpha lock.").font(.caption).foregroundStyle(paper ? paperPalette.secondary:AdvancedTheme.secondary)
                }else{
                Text("Layer effects").font(.system(size:metrics.font(21,floor:14),weight:.semibold,design:.serif))
                let effect=activeLayer.effect ?? "none"
                AdvancedMenu(title:"Effect",values:["none","grayscale","sepia","brightness","contrast","autoTone","learned-denoise"],selected:effect,
                             label:{effectTitle($0)},onPick:{value in
                    apply(engine.setLayerEffect(value,amount:activeLayer.effectAmount ?? 1),"Layer effect could not be changed")
                },metrics:metrics,id:"advanced-layer-effect")
                if effect != "none"{
                    AdvancedValueSlider(title:"Amount",value:Binding(get:{activeLayer.effectAmount ?? 1},set:{value in
                        apply(engine.setLayerEffect(effect,amount:value),"Effect amount could not be changed")
                    }),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-layer-effect-amount",displayScale:100)
                }
                AdvancedToggle(title:"Clipping mask",value:Binding(get:{activeLayer.clippingMask==true},set:{enabled in
                    apply(engine.setLayerClipping(activeLayer.id,enabled:enabled),"Clipping mask requires a visible layer below")
                }),metrics:metrics,id:"advanced-compositing-clipping")
                AdvancedToggle(title:"Alpha lock",value:Binding(get:{activeLayer.alphaLock==true},set:{enabled in
                    apply(engine.setLayerAlphaLock(activeLayer.id,enabled:enabled),"Alpha lock could not be changed")
                }),metrics:metrics,id:"advanced-compositing-alpha-lock")
                Text("Clipping limits the layer to its underlying alpha; alpha lock preserves the existing pixels' alpha when drawing.")
                    .font(.caption).foregroundStyle(paper ? paperPalette.secondary:AdvancedTheme.secondary)
                AdvancedChip(title:"Image Editing & Effects",symbol:"sparkles",metrics:metrics,id:"advanced-compositing-effects"){onPageChange(.effects)}
                }
            }
        }
    }
    private func effectTitle(_ value:String)->String{
        switch value{case "none":return "None";case "autoTone":return "Smart Auto Tone";case "learned-denoise":return "Learned Denoise";default:return value.capitalized}
    }
    private var actionsRail:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-layer-actions",padding:7){
            ScrollView(.vertical,showsIndicators:true){
                VStack(spacing:5){
                    action("Add Layer","plus",id:"add",selected:true,disabled:layerCount>=24){
                        let destination=folder?.id ?? activeLayer.folderId
                        if engine.addAdvancedLayer(folderId:destination){selectedFolder=nil}else{toast(engine.lastError ?? "Layer limit reached")}
                    }
                    action("Add Group","folder.badge.plus",id:"group"){nameInput="";moveActiveIntoGroup=true;startLayerModal(.addGroup)}
                    action("Duplicate","square.on.square",id:"duplicate",disabled:layerCount>=24 || folder != nil || (paper && AdvancedLayerTree.locked(activeLayer,frame:frame))){
                        guard !paper || !AdvancedLayerTree.locked(activeLayer,frame:frame) else{toast("Unlock the layer or its group first");return}
                        apply(engine.duplicateLayer(),"The layer could not be duplicated")
                    }
                    action("Merge Down","arrow.down",id:"merge-down",disabled:layerCount<2 || folder != nil){beginMerge("down")}
                    action("Merge Visible","square.3.layers.3d",id:"merge-visible",disabled:visibleCount<2){beginMerge("visible")}
                    action("Flatten","square.stack",id:"flatten",disabled:layerCount<2){beginMerge("flatten")}
                    AdvancedRule()
                    action("Clipping Mask","arrow.turn.down.right",id:"clipping",selected:activeLayer.clippingMask==true,disabled:folder != nil){apply(engine.setLayerClipping(activeLayer.id,enabled:activeLayer.clippingMask != true),"The layer needs a clipping base below")}
                    action("Alpha Lock","lock.square",id:"alpha-lock",selected:activeLayer.alphaLock==true,disabled:folder != nil){apply(engine.setLayerAlphaLock(activeLayer.id,enabled:activeLayer.alphaLock != true),"Alpha lock could not be changed")}
                    action((folder?.locked ?? activeLayer.locked) ? "Unlock":"Lock Layer","lock",id:"lock",selected:folder?.locked ?? activeLayer.locked){
                        if let folder{apply(engine.setLayerFolder(folder.id,locked:!folder.locked),"Group lock could not be changed")}
                        else{apply(engine.setLayer(activeLayer.id,locked:!activeLayer.locked),"Layer lock could not be changed")}
                    }
                    action("Rename","pencil",id:"rename"){nameInput=folder?.name ?? activeLayer.name;startLayerModal(.rename)}
                    action("Reorder","arrow.up.arrow.down",id:"reorder"){startLayerModal(.reorder)}
                    action(folder != nil ? "Remove Group":"Delete","trash",id:"delete",danger:true,disabled:folder==nil && (layerCount<=1 || activeLayer.locked)){startLayerModal(.delete)}
                }
            }
        }
    }
    private func action(_ title:String,_ icon:String,id:String,selected:Bool=false,danger:Bool=false,disabled:Bool=false,handler:@escaping()->Void)->some View {
        Button(action:handler){
            HStack(spacing:5){
                Image(systemName:icon).font(.system(size:metrics.font(24,floor:14)))
                    .foregroundStyle(paper ? (danger ? paperPalette.destructive:paperPalette.action):(danger ? Color(red:1,green:0.48,blue:0.36):AdvancedTheme.glyph))
                Text(title).font(.system(size:metrics.font(17,floor:11),design:.serif))
                    .foregroundStyle(paper ? (danger ? paperPalette.destructive:paperPalette.text):(danger ? Color(red:1,green:0.55,blue:0.42):AdvancedTheme.ink))
                    .lineLimit(1).minimumScaleFactor(0.60)
                Spacer(minLength:1)
            }.padding(5).frame(minHeight:paper ? max(44,metrics.hit(52)):metrics.hit(52))
                .modifier(AdvancedPlate(selected:selected,radius:9,subtle:true)).contentShape(Rectangle())
        }.disabled(disabled).opacity(disabled ? 0.48:1).accessibilityIdentifier("advanced-layer-action-"+id)
            .accessibilityAddTraits(selected ? .isSelected:[])
    }
    private var footerActions:some View{
        HStack(spacing:4){
            CanvasFooterAction(title:"Layer Opacity",icon:"drop",id:"advanced-layer-footer-opacity",metrics:metrics){tab = .layers}
            CanvasFooterAction(title:"Blend Mode",icon:"square.3.layers.3d",id:"advanced-layer-footer-blend",metrics:metrics){tab = .layers}
            CanvasFooterAction(title:"Mask",icon:"circle.dashed",id:"advanced-layer-footer-mask",metrics:metrics){onPageChange(.selection)}
            CanvasFooterAction(title:"Effects",icon:"sparkles",id:"advanced-layer-footer-effects",metrics:metrics){tab = .compositing}
            CanvasFooterAction(title:"Adjust",icon:"slider.horizontal.3",id:"advanced-layer-footer-adjust",metrics:metrics){tab = .compositing}
            CanvasFooterAction(title:"Colour Balance",icon:"circle.grid.cross",id:"advanced-layer-footer-colour-balance",metrics:metrics){onPageChange(.effects)}
            CanvasFooterAction(title:"Filters",icon:"circle.hexagongrid",id:"advanced-layer-footer-filters",metrics:metrics){onPageChange(.effects)}
        }
    }

    // Explicit destructive merge/delete confirmations. Rendering runs off main,
    // then commits only if the exact document and selected layer are unchanged.
    private func beginMerge(_ operation:String){mergeOperation=operation;startLayerModal(.merge)}
    private func performMerge(){
        guard paperModalStillTargetsItem(editable:false) else{return}
        let snapshot=engine.document,operation=mergeOperation
        modal=nil;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){
                    try DrawingStudioRenderer.prepareLayerMerge(document:snapshot,operation:operation)
                }.value
                guard engine.document==snapshot else{toast("Layers changed before merge completed. Try again.");return}
                if engine.mergeLayers(operation:result.operation,layerIds:result.layerIds,pngBase64:result.pngBase64){
                    selectedFolder=nil;toast("Layers merged. Undo is available.")
                }else{toast("The requested merge could not be committed")}
            }catch{toast((error as? LocalizedError)?.errorDescription ?? "Merge exceeds the supported size or contains locked layers. Nothing changed.")}
        }
    }
    private func modalView(_ item:LayerWorkspaceModal)->some View{
        ZStack{
            Color.black.opacity(paper && scheme == .light ? 0.28:0.47).ignoresSafeArea().onTapGesture{layerNameFocused=false;modal=nil}
            VStack(alignment:.leading,spacing:8){
                HStack{
                    Text(modalTitle(item)).font(.system(size:22,weight:.semibold,design:.serif))
                    Spacer()
                    AdvancedIconButton(symbol:"xmark",label:"Close layer action",id:"advanced-layer-modal-close",metrics:metrics){layerNameFocused=false;modal=nil}
                }
                AdvancedRule()
                ScrollView{VStack(alignment:.leading,spacing:9){modalContent(item)}}
            }.padding(16).frame(width:min(480,paper ? max(0,metrics.width-32):metrics.width*0.62),height:min(400,metrics.height*0.76))
                .modifier(AdvancedPlate(radius:20)).accessibilityIdentifier("advanced-layer-modal-"+item.rawValue).accessibilityAddTraits(.isModal)
        }
    }
    private func modalTitle(_ item:LayerWorkspaceModal)->String{
        switch item{case .addGroup:return "Add Group";case .rename:return "Rename";case .reorder:return "Reorder";case .delete:return "Confirm removal";case .merge:return "Merge layers?";case .moveToGroup:return "Move layer to group"}
    }
    @ViewBuilder private func modalContent(_ item:LayerWorkspaceModal)->some View{
        switch item{
        case .addGroup:
            TextField("Group name",text:$nameInput).textFieldStyle(.roundedBorder).focused($layerNameFocused).submitLabel(.done).onSubmit{createGroup()}.accessibilityIdentifier("advanced-layer-group-name")
            if let folder{Text("Nested inside "+folder.name).font(.caption).foregroundStyle(paper ? paperPalette.secondary:AdvancedTheme.secondary)}
            AdvancedToggle(title:"Move active layer into group",value:$moveActiveIntoGroup,metrics:metrics,id:"advanced-layer-group-move-active")
            AdvancedChip(title:"Create Group",symbol:"plus",metrics:metrics,selected:true,id:"advanced-layer-group-create"){
                createGroup()
            }
        case .rename:
            TextField("Name",text:$nameInput).textFieldStyle(.roundedBorder).focused($layerNameFocused).submitLabel(.done).onSubmit{applyRename()}.accessibilityIdentifier("advanced-layer-rename-input")
            AdvancedChip(title:"Apply Name",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-layer-rename-apply"){
                applyRename()
            }
        case .reorder:
            AdvancedChip(title:"Move up",symbol:"arrow.up",metrics:metrics,id:"advanced-layer-reorder-up"){reorder(delta:1)}
            AdvancedChip(title:"Move down",symbol:"arrow.down",metrics:metrics,id:"advanced-layer-reorder-down"){reorder(delta:-1)}
        case .delete:
            Text(folder != nil ? "Remove the group but keep all its layers and artwork.":"Remove the selected layer and its artwork? You can undo this change.")
            AdvancedChip(title:folder != nil ? "Remove Group":"Delete Layer",symbol:"trash",metrics:metrics,id:"advanced-layer-delete-confirm"){
                guard paperModalStillTargetsItem(editable:true) else{return}
                let changed=folder.map{engine.removeLayerFolder($0.id)} ?? engine.removeLayer(activeLayer.id)
                if changed{selectedFolder=nil;modal=nil;toast("Removed. Undo is available.")}else{toast("The selected item could not be removed")}
            }
            AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-layer-delete-cancel"){modal=nil}
        case .merge:
            Text(mergeOperation=="flatten" ? "Flatten the frame into one actual raster layer? This replaces editable layer objects in this frame. Undo is available.":
                 "Combine the requested layers into an actual raster layer. Unrelated layers are preserved. Undo is available.")
            AdvancedChip(title:"Confirm Merge",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-layer-merge-confirm"){performMerge()}
            AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-layer-merge-cancel"){modal=nil}
        case .moveToGroup:
            AdvancedChip(title:"Outside all groups",symbol:"folder",metrics:metrics,id:"advanced-layer-group-root"){
                guard paperModalStillTargetsItem(editable:true) else{return}
                if engine.moveLayerToFolder(activeLayer.id,folderId:nil){modal=nil}else{toast("Layer could not be moved")}
            }
            ForEach(folders){folder in
                AdvancedChip(title:folder.name,symbol:"folder",metrics:metrics,id:"advanced-layer-move-to-"+folder.id){
                    guard paperModalStillTargetsItem(editable:true) else{return}
                    if engine.moveLayerToFolder(activeLayer.id,folderId:folder.id){modal=nil}else{toast("Layer could not be moved to this group")}
                }
            }
        }
    }
    private func createGroup(){
        guard paperModalStillTargetsItem(editable:true) else{return}
        if engine.createLayerFolder(nameInput,parentId:folder?.id,moveActiveLayer:moveActiveIntoGroup){layerNameFocused=false;selectedFolder=nil;modal=nil;toast("Group created")}
        else{toast(engine.lastError ?? "Enter a valid name; group limit or hierarchy could be reached")}
    }
    private func applyRename(){
        guard paperModalStillTargetsItem(editable:true) else{return}
        let changed:Bool
        if let folder{changed=engine.setLayerFolder(folder.id,name:nameInput)}else{changed=engine.setLayer(activeLayer.id,name:nameInput)}
        if changed{layerNameFocused=false;modal=nil}else{toast(engine.lastError ?? "Use a nonempty layer or group name")}
    }
    private func reorder(delta:Int){
        guard paperModalStillTargetsItem(editable:true) else{return}
        if let folder{
            let members=AdvancedLayerTree.descendants(folder.id,folders:folders)
            let indices=frame.layers.indices.filter{index in frame.layers[index].folderId.map{members.contains($0)} ?? false}
            let start=indices.first ?? min(frame.layers.count,folder.order)
            // The engine's target is the actual insertion index after removing
            // the group's members. Move one level within the parent hierarchy.
            let remaining=frame.layers.filter{layer in !(layer.folderId.map{members.contains($0)} ?? false)}
            let destination=start+delta
            guard (0...remaining.count).contains(destination)else{toast("Group already at the edge");return}
            apply(engine.reorderLayerFolder(folder.id,index:destination),"Group could not be reordered")
        }else{
            guard let i=frame.layers.firstIndex(where:{$0.id==activeLayer.id}),frame.layers.indices.contains(i+delta)else{toast("Layer already at the edge");return}
            apply(engine.reorderLayer(activeLayer.id,index:i+delta),"Layer could not be reordered")
        }
    }
    private func apply(_ success:Bool,_ failure:String){if !success{toast(engine.lastError ?? failure)}}
    private func toast(_ text:String){
        message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}
    }
}

// Grapsee Paper 11.06 uses live native document rendering. Never insert the
// example reference artwork into a new or existing user document.
extension AdvancedLayersWorkspace{
    private func currentPaperTarget()->PaperTarget?{
        if let selectedFolder{
            guard folders.contains(where:{$0.id==selectedFolder})else{return nil}
            return .init(documentID:engine.document.id,frameID:frame.id,itemID:selectedFolder,isGroup:true)
        }
        return .init(documentID:engine.document.id,frameID:frame.id,itemID:activeLayer.id,isGroup:false)
    }
    private func paperModalStillTargetsItem(editable:Bool)->Bool{
        guard paper else{return true}
        guard let target=paperModalTarget,target==currentPaperTarget() else{
            modal=nil;toast("Selection changed. Choose the requested layer again.");return false
        }
        if editable{
            let locked:Bool
            if target.isGroup{locked=AdvancedLayerTree.ancestors(target.itemID,folders:folders).contains{$0.locked}}
            else{locked=AdvancedLayerTree.locked(activeLayer,frame:frame)}
            guard !locked else{modal=nil;toast("Unlock the layer or group first");return false}
        }
        return true
    }
    @discardableResult private func paperSelectLayer(_ layer:DrawingLayer,editable:Bool=false)->Bool{
        guard let current=frame.layers.first(where:{$0.id==layer.id})else{toast("Layer is no longer available");return false}
        guard !editable || !AdvancedLayerTree.locked(current,frame:frame) else{toast("Unlock the layer or its group first");return false}
        guard engine.selectLayer(current.id),engine.document.activeLayerId==current.id else{toast("Layer is no longer available");return false}
        selectedFolder=nil
        return true
    }
    @discardableResult private func paperSelectGroup(_ item:AdvancedLayerFolder,editable:Bool=false)->Bool{
        guard folders.contains(where:{$0.id==item.id}) else{toast("Group is no longer available");return false}
        guard !editable || !AdvancedLayerTree.ancestors(item.id,folders:folders).contains(where:{$0.locked}) else{toast("Unlock the group first");return false}
        selectedFolder=item.id
        return true
    }
    private func startLayerModal(_ next:LayerWorkspaceModal){
        if paper{paperStartModal(next)}else{modal=next}
    }
    private func paperStartModal(_ next:LayerWorkspaceModal){
        paperModalTarget=currentPaperTarget()
        guard paperModalTarget != nil else{toast("Selection is no longer available");return}
        modal=next
    }

    private func paperLayerText(_ text:String,_ size:CGFloat,bold:Bool=false,color:Color)->some View{
        Text(text).font(GrapseePaperTypography.font(size,bold:bold))
            .tracking(GrapseePaperTypography.tracking(size,bold:bold)).foregroundStyle(color)
    }
    private var paperWorkspace:some View{
        let p=paperPalette
        return GeometryReader{viewport in
            let bodyHeight=viewport.size.height
            let verticalCanvasInset=max(4,min(18,(bodyHeight-280)/2))
            let horizontalCanvasInset:CGFloat=viewport.size.width<790 ? 16:24
            let leftHanded=engine.document.advancedInputSettings?.drawingHand=="left"
            HStack(spacing:0){
                if leftHanded && layout.right{
                    paperLayerInspector(availableHeight:bodyHeight).frame(width:max(238,viewport.size.width*0.305))
                        .advancedCompactPane("Inspector")
                    Rectangle().fill(p.divider).frame(width:0.7)
                }else if !leftHanded && layout.left{
                    paperLayerRail(availableHeight:bodyHeight).frame(width:57)
                        .advancedCompactPane("Tools")
                    Rectangle().fill(p.divider).frame(width:0.7)
                }
                DrawingCanvas(engine:$engine,zoom:$zoom,pan:pan,showAdvancedGuides:layout.guides)
                    .background(AdvancedTheme.colour(engine.document.background))
                    .clipShape(RoundedRectangle(cornerRadius:5))
                    .padding(.horizontal,horizontalCanvasInset).padding(.vertical,verticalCanvasInset)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(p.fill)
                    .accessibilityIdentifier("advanced-native-drawing-canvas")
                    .advancedCompactPane("Canvas")
                if leftHanded && layout.left{
                    Rectangle().fill(p.divider).frame(width:0.7)
                    paperLayerRail(availableHeight:bodyHeight).frame(width:57)
                        .advancedCompactPane("Tools")
                }else if !leftHanded && layout.right{
                    Rectangle().fill(p.divider).frame(width:0.7)
                    paperLayerInspector(availableHeight:bodyHeight).frame(width:max(238,viewport.size.width*0.305))
                        .advancedCompactPane("Inspector")
                }
            }
        }.background(p.background)
    }
    private func paperRailButton(_ icon:String,_ title:String,_ id:String,selected:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:icon,size:20,color:selected ? paperPalette.action:paperPalette.text)
                .frame(width:36,height:36).background(selected ? paperPalette.tint:.clear,in:RoundedRectangle(cornerRadius:12))
                .frame(width:45,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityIdentifier("advanced-tool-"+id)
            .accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func paperLayerRail(availableHeight:CGFloat)->some View{
        let inset=max(0,min(5,(availableHeight-7*44)/2))
        return ScrollView(.vertical,showsIndicators:false){
            VStack(spacing:0){
                paperRailButton("MousePointer2","Transform","transform"){onPageChange(.transform)}
                paperRailButton("Brush","Brush","brush",selected:engine.toolId.hasPrefix("paint.")){if !engine.selectTool("paint.watercolour"){toast("Tool unavailable")}}
                paperRailButton("Eraser","Eraser","eraser",selected:engine.toolId.hasPrefix("erase.")){if !engine.selectTool("erase.hard"){toast("Tool unavailable")}}
                paperRailButton("Lasso","Selection","select"){onPageChange(.selection)}
                paperRailButton("PenTool","Vector paths","vector"){onPageChange(.vectorPaths)}
                paperRailButton("Type","Text","text"){onPageChange(.typography)}
                paperRailButton("LayoutGrid","All workspace tools","more",selected:true,action:onMore)
            }.frame(maxWidth:.infinity).padding(.vertical,inset)
        }.accessibilityIdentifier("advanced-workspace-tool-rail")
    }
    private func paperAddLayer(){
        guard let target=currentPaperTarget() else{toast("Selection is no longer available");return}
        let destination=target.isGroup ? target.itemID:activeLayer.folderId
        if engine.addAdvancedLayer(folderId:destination){selectedFolder=nil}else{toast(engine.lastError ?? "Layer limit reached")}
    }
    private func paperLayerInspector(availableHeight:CGFloat)->some View{
        let p=paperPalette
        let target=currentPaperTarget()
        // Seven 44pt interactions fit the genuine shorter landscape body
        // when the noninteractive opacity label and value sit beside the
        // real native adjustable slider, not on a second row.
        let compactOpacity=availableHeight<342
        return VStack(alignment:.leading,spacing:0){
            HStack{
                paperLayerText("Layers",16.5,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action:paperAddLayer){
                    GrapseePaperIcon(name:"Plus",size:20,color:p.action).frame(width:44,height:44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(layerCount>=24)
                    .accessibilityLabel("Add layer").accessibilityIdentifier("advanced-layer-action-add")
                    .contextMenu{
                        Button("Add group"){nameInput="";moveActiveIntoGroup=true;paperStartModal(.addGroup)}
                        Button("Layer operations"){tab = .layers;paperOperations=true}
                        Button("Compositing"){tab = .compositing;paperOperations=true}
                    }
            }
            HStack(spacing:2){
                paperLayerText("Blend mode",13,color:p.text)
                Spacer(minLength:0)
                Menu{
                    ForEach(blendModes,id:\.self){mode in
                        Button(mode.capitalized){
                            guard let target,target==currentPaperTarget() else{toast("Selection changed. Choose the layer again.");return}
                            apply(engine.setLayerBlendMode(target:target,blendMode:mode),"Blend mode could not be changed")
                        }
                    }
                }label:{
                    HStack(spacing:6){
                        paperLayerText((folder?.blendMode ?? activeLayer.blendMode).capitalized,12.5,bold:true,color:p.secondary)
                        GrapseePaperIcon(name:"ChevronDown",size:13,color:p.secondary)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("advanced-layer-blend").accessibilityLabel("Blend mode")
                    .accessibilityValue((folder?.blendMode ?? activeLayer.blendMode).capitalized)
            }
            let opacity=paperOpacityBinding(target)
            if compactOpacity{
                HStack(spacing:6){
                    paperLayerText("Opacity",13,color:p.text)
                    paperOpacitySlider(opacity,p,target:target)
                    paperLayerText("\(Int((opacity.wrappedValue*100).rounded()))%",12.2,bold:true,color:p.action)
                }
            }else{
                HStack{
                    paperLayerText("Opacity",13,color:p.text)
                    Spacer()
                    paperLayerText("\(Int((opacity.wrappedValue*100).rounded()))%",12.2,bold:true,color:p.action)
                }
                paperOpacitySlider(opacity,p,target:target)
            }
            ScrollView(.vertical,showsIndicators:false){
                LazyVStack(spacing:0){
                    ForEach(Array(AdvancedLayerTree.nodes(frame).reversed()),id:\.id){node in paperTreeNode(node,depth:0)}
                }
            }.accessibilityIdentifier("advanced-layer-tree")
        }.padding(.horizontal,12).padding(.vertical,compactOpacity ? 3:7)
            .frame(maxHeight:.infinity,alignment:.topLeading)
            .accessibilityElement(children:.contain).accessibilityIdentifier("advanced-layers-inspector")
    }
    private func finishPaperOpacity(target:PaperTarget?){
        guard paperOpacityTarget==target else{return}
        if let token=paperOpacityToken{_ = engine.finishLayerOpacityGesture(token)}
        paperOpacityToken=nil;paperOpacityTarget=nil
    }
    private func paperOpacityBinding(_ target:PaperTarget?)->Binding<Double>{
        Binding(get:{folder?.opacity ?? activeLayer.opacity},set:{value in
            guard let target,target==currentPaperTarget() else{return}
            if let token=paperOpacityToken{
                guard paperOpacityTarget==target else{return}
                _ = engine.updateLayerOpacityGesture(token,opacity:value)
            }else{
                apply(engine.setLayerOpacity(target:target,opacity:value),"Opacity could not be changed")
            }
        })
    }
    private func paperOpacityChanged(_ editing:Bool,target:PaperTarget?){
        if editing{
            guard let target,target==currentPaperTarget() else{return}
            finishPaperOpacity(target:paperOpacityTarget)
            paperOpacityToken=engine.beginLayerOpacityGesture(target:target)
            paperOpacityTarget=paperOpacityToken==nil ? nil:target
        }else{finishPaperOpacity(target:target)}
    }
    private func paperOpacitySlider(_ opacity:Binding<Double>,_ p:GrapseePaperPalette,target:PaperTarget?)->some View{
        Slider(value:opacity,in:0...1,step:0.01,onEditingChanged:{paperOpacityChanged($0,target:target)}).tint(p.primaryFill)
            .disabled(target==nil)
            .frame(minHeight:44).contentShape(Rectangle())
            .accessibilityLabel("Opacity").accessibilityIdentifier("advanced-layer-opacity")
            .id(target).onDisappear{finishPaperOpacity(target:target)}
    }
    private func paperTreeNode(_ node:AdvancedLayerNode,depth:Int)->AnyView{
        if let folderId=node.folderId,let item=folders.first(where:{$0.id==folderId}){
            // Group semantics and all original group controls stay intact.
            return AnyView(VStack(spacing:3){
                paperGroupRow(item,count:countLayers(node),depth:depth)
                if item.collapsed != true {
                    ForEach(Array(node.children.reversed()),id:\.id){child in paperTreeNode(child,depth:depth+1)}
                }
            })
        }
        if let layerId=node.layerId,let layer=frame.layers.first(where:{$0.id==layerId}){return AnyView(paperLayerRow(layer,depth:depth))}
        return AnyView(EmptyView())
    }
    private func paperGroupRow(_ item:AdvancedLayerFolder,count:Int,depth:Int)->some View{
        let p=paperPalette,selected=selectedFolder==item.id
        let color=selected ? p.action:p.secondary
        return HStack(spacing:0){
            Button{apply(engine.setLayerFolder(item.id,visible:!item.visible),"Group visibility could not be changed")}label:{
                GrapseePaperIcon(name:item.visible ? "Eye":"EyeOff",size:16,color:color)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(item.visible ? "Hide group":"Show group")
                .accessibilityIdentifier("advanced-folder-visibility-"+item.id)
            Button{apply(engine.setLayerFolderExpanded(item.id,expanded:item.collapsed==true),"Group display could not be changed")}label:{
                GrapseePaperIcon(name:item.collapsed==true ? "ChevronRight":"ChevronDown",size:15,color:color)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(item.collapsed==true ? "Expand group":"Collapse group")
                .accessibilityIdentifier("advanced-folder-expand-"+item.id)
            Button{paperSelectGroup(item)}label:{
                HStack(spacing:6){
                    GrapseePaperIcon(name:"Folder",size:18,color:color)
                    VStack(alignment:.leading,spacing:1){
                        paperLayerText(item.name,12.6,bold:true,color:selected ? p.action:p.text).lineLimit(2)
                        paperLayerText("\(count) layers",10,color:p.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("advanced-folder-select-"+item.id)
                .accessibilityAddTraits(selected ? .isSelected:[])
            Menu{
                Button("Rename group"){if paperSelectGroup(item,editable:true){nameInput=folder?.name ?? item.name;paperStartModal(.rename)}}
                Button("Add nested group"){if paperSelectGroup(item,editable:true){nameInput="";moveActiveIntoGroup=false;paperStartModal(.addGroup)}}
                Button(item.locked ? "Unlock group":"Lock group"){apply(engine.setLayerFolder(item.id,locked:!item.locked),"Group lock could not be changed")}
                Button("Reorder group"){if paperSelectGroup(item,editable:true){paperStartModal(.reorder)}}
                Button("Layer operations"){if paperSelectGroup(item){tab = .layers;paperOperations=true}}
                Button("Remove group, keep artwork",role:.destructive){if paperSelectGroup(item,editable:true){paperStartModal(.delete)}}
            }label:{
                GrapseePaperIcon(name:item.locked ? "Lock":"GripVertical",size:16,color:color)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Group options").accessibilityIdentifier("advanced-folder-menu-"+item.id)
        }.padding(.leading,CGFloat(min(depth,4))*5)
            .background(selected ? p.tint:.clear,in:RoundedRectangle(cornerRadius:10))
    }
    private func paperLayerRow(_ layer:DrawingLayer,depth:Int)->some View{
        let p=paperPalette
        let selected=selectedFolder==nil && activeLayer.id==layer.id
        let color=selected ? p.action:p.secondary
        return HStack(spacing:1){
            Button{apply(engine.setLayer(layer.id,visible:!layer.visible),"Layer visibility could not be changed")}label:{
                GrapseePaperIcon(name:layer.visible ? "Eye":"EyeOff",size:16,color:color)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(layer.visible ? "Hide "+layer.name:"Show "+layer.name)
                .accessibilityIdentifier("advanced-layer-visible-"+layer.id)
            Button{paperSelectLayer(layer)}label:{
                HStack(spacing:12){
                    AdvancedLayerThumbnail(document:engine.document,layer:layer)
                        .frame(width:33,height:26).clipShape(RoundedRectangle(cornerRadius:5))
                    paperLayerText(layer.name,12.6,bold:true,color:selected ? p.action:p.text)
                        .lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("advanced-layer-select-"+layer.id)
                .accessibilityAddTraits(selected ? .isSelected:[])
            if layer.clippingMask==true{Image(systemName:"arrow.turn.down.right").font(.caption).foregroundStyle(color)}
            if layer.alphaLock==true{Image(systemName:"square.lefthalf.filled").font(.caption).foregroundStyle(color)}
            Menu{
                Button("Rename"){if paperSelectLayer(layer,editable:true){nameInput=activeLayer.name;paperStartModal(.rename)}}
                Button("Reorder"){if paperSelectLayer(layer,editable:true){paperStartModal(.reorder)}}
                Button("Move to group"){if paperSelectLayer(layer,editable:true){paperStartModal(.moveToGroup)}}
                Button("Duplicate"){if paperSelectLayer(layer,editable:true){apply(engine.duplicateLayer(),"The layer could not be duplicated")}}.disabled(layerCount>=24 || AdvancedLayerTree.locked(layer,frame:frame))
                Button(layer.locked ? "Unlock":"Lock"){apply(engine.setLayer(layer.id,locked:!layer.locked),"The layer lock could not be changed")}
                Button("Layer operations"){if paperSelectLayer(layer){tab = .layers;paperOperations=true}}
                Button("Compositing"){if paperSelectLayer(layer){tab = .compositing;paperOperations=true}}
                Button("Delete",role:.destructive){if paperSelectLayer(layer,editable:true){paperStartModal(.delete)}}.disabled(layerCount<=1 || AdvancedLayerTree.locked(layer,frame:frame))
            }label:{
                GrapseePaperIcon(name:layer.locked ? "Lock":"GripVertical",size:16,color:color).frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Options for "+layer.name).accessibilityIdentifier("advanced-layer-menu-"+layer.id)
        }.padding(.leading,CGFloat(min(depth,4))*5)
            .background(selected ? p.tint:.clear,in:RoundedRectangle(cornerRadius:10))
    }
}
