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
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void

    @State private var tab:LayerPanelTab = .layers
    @State private var collapsed:Set<String>=[]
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
            HStack(spacing:metrics.gap){
                if layout.left{CanvasWorkspaceRail(metrics:metrics,items:railItems,onMore:onMore).frame(width:metrics.x(81))}
                VStack(spacing:metrics.gap){
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                    CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange){footerActions}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                if layout.right{inspector.frame(width:metrics.x(436));actionsRail.frame(width:metrics.x(178))}
            }.padding(.horizontal,metrics.edge)
            if let modal{modalView(modal)}
            if !message.isEmpty{
                VStack{Spacer();Text(message).padding(10).modifier(AdvancedPlate(radius:12)).padding(8)
                    .accessibilityIdentifier("advanced-layers-feedback")}
                    .allowsHitTesting(false)
            }
            if busy{
                Color.black.opacity(0.27).ignoresSafeArea()
                ProgressView("Preparing real layer merge…").padding(16).modifier(AdvancedPlate(radius:15))
                    .accessibilityIdentifier("advanced-layer-merge-busy")
            }
        }
        .onChange(of:modal){_ in layerNameFocused=false}
        .onChange(of:frame.id){_ in selectedFolder=nil;collapsed=[]}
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
            let opacityBinding=Binding<Double>(get:{folder?.opacity ?? activeLayer.opacity},set:{value in
                if let folder{apply(engine.setLayerFolder(folder.id,opacity:value),"Group opacity could not be changed")}
                else{apply(engine.setLayer(activeLayer.id,opacity:value),"Layer opacity could not be changed")}
            })
            AdvancedValueSlider(title:"Opacity",value:opacityBinding,bounds:0...1,step:0.01,
                                metrics:metrics,id:"advanced-layer-opacity",displayScale:100)
            AdvancedMenu(title:"Blend Mode",values:blendModes,selected:folder?.blendMode ?? activeLayer.blendMode,
                         label:{$0.capitalized},onPick:{mode in
                if let folder{apply(engine.setLayerFolder(folder.id,blendMode:mode),"Group blend could not be changed")}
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
                if !collapsed.contains(item.id) {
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
                if !collapsed.insert(item.id).inserted{collapsed.remove(item.id)}
            }label:{
                Image(systemName:collapsed.contains(item.id) ? "chevron.right":"chevron.down").frame(width:20,height:34)
            }.accessibilityIdentifier("advanced-folder-expand-"+item.id)
            Button{selectedFolder=item.id}label:{
                HStack(spacing:5){
                    Image(systemName:"folder").font(.system(size:metrics.font(29,floor:18))).foregroundStyle(AdvancedTheme.glyph)
                    VStack(alignment:.leading,spacing:2){
                        Text(item.name).font(.system(size:metrics.font(18,floor:12),design:.serif)).lineLimit(1)
                        Text("\(count) layers").font(.system(size:metrics.font(14,floor:10))).foregroundStyle(AdvancedTheme.secondary)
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
                        Text("\(engine.document.width) × \(engine.document.height)").font(.system(size:metrics.font(14,floor:9))).foregroundStyle(AdvancedTheme.secondary)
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
                    Text("Select a layer inside this group for individual effects, clipping and alpha lock.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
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
                    .font(.caption).foregroundStyle(AdvancedTheme.secondary)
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
                    action("Add Group","folder.badge.plus",id:"group"){nameInput="";moveActiveIntoGroup=true;modal = .addGroup}
                    action("Duplicate","square.on.square",id:"duplicate",disabled:layerCount>=24 || folder != nil){apply(engine.duplicateLayer(),"The layer could not be duplicated")}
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
                    action("Rename","pencil",id:"rename"){nameInput=folder?.name ?? activeLayer.name;modal = .rename}
                    action("Reorder","arrow.up.arrow.down",id:"reorder"){modal = .reorder}
                    action(folder != nil ? "Remove Group":"Delete","trash",id:"delete",danger:true,disabled:folder==nil && (layerCount<=1 || activeLayer.locked)){modal = .delete}
                }
            }
        }
    }
    private func action(_ title:String,_ icon:String,id:String,selected:Bool=false,danger:Bool=false,disabled:Bool=false,handler:@escaping()->Void)->some View {
        Button(action:handler){
            HStack(spacing:5){
                Image(systemName:icon).font(.system(size:metrics.font(24,floor:14)))
                    .foregroundStyle(danger ? Color(red:1,green:0.48,blue:0.36):AdvancedTheme.glyph)
                Text(title).font(.system(size:metrics.font(17,floor:11),design:.serif))
                    .foregroundStyle(danger ? Color(red:1,green:0.55,blue:0.42):AdvancedTheme.ink)
                    .lineLimit(1).minimumScaleFactor(0.60)
                Spacer(minLength:1)
            }.padding(5).frame(minHeight:metrics.hit(52))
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
    private func beginMerge(_ operation:String){mergeOperation=operation;modal = .merge}
    private func performMerge(){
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
            Color.black.opacity(0.47).ignoresSafeArea().onTapGesture{layerNameFocused=false;modal=nil}
            VStack(alignment:.leading,spacing:8){
                HStack{
                    Text(modalTitle(item)).font(.system(size:22,weight:.semibold,design:.serif))
                    Spacer()
                    AdvancedIconButton(symbol:"xmark",label:"Close layer action",id:"advanced-layer-modal-close",metrics:metrics){layerNameFocused=false;modal=nil}
                }
                AdvancedRule()
                ScrollView{VStack(alignment:.leading,spacing:9){modalContent(item)}}
            }.padding(16).frame(width:min(480,metrics.width*0.62),height:min(400,metrics.height*0.76))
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
            if let folder{Text("Nested inside "+folder.name).font(.caption).foregroundStyle(AdvancedTheme.secondary)}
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
                if engine.moveLayerToFolder(activeLayer.id,folderId:nil){modal=nil}else{toast("Layer could not be moved")}
            }
            ForEach(folders){folder in
                AdvancedChip(title:folder.name,symbol:"folder",metrics:metrics,id:"advanced-layer-move-to-"+folder.id){
                    if engine.moveLayerToFolder(activeLayer.id,folderId:folder.id){modal=nil}else{toast("Layer could not be moved to this group")}
                }
            }
        }
    }
    private func createGroup(){
        if engine.createLayerFolder(nameInput,parentId:folder?.id,moveActiveLayer:moveActiveIntoGroup){layerNameFocused=false;selectedFolder=nil;modal=nil;toast("Group created")}
        else{toast(engine.lastError ?? "Enter a valid name; group limit or hierarchy could be reached")}
    }
    private func applyRename(){
        let changed:Bool
        if let folder{changed=engine.setLayerFolder(folder.id,name:nameInput)}else{changed=engine.setLayer(activeLayer.id,name:nameInput)}
        if changed{layerNameFocused=false;modal=nil}else{toast(engine.lastError ?? "Use a nonempty layer or group name")}
    }
    private func reorder(delta:Int){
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
