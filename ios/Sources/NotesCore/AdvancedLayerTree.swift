import Foundation
public struct AdvancedLayerFolder:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var parentId:String?;public var visible:Bool;public var locked:Bool;public var opacity:Double;public var blendMode:String;public var order:Int;public var collapsed:Bool?
    public init(id:String=UUID().uuidString.lowercased(),name:String,parentId:String?=nil,visible:Bool=true,locked:Bool=false,opacity:Double=1,blendMode:String="normal",order:Int=0,collapsed:Bool?=nil){self.collapsed=collapsed;self.id=id;self.name=name;self.parentId=parentId;self.visible=visible;self.locked=locked;self.opacity=opacity;self.blendMode=blendMode;self.order=order}
    public var isValid:Bool{UUID(uuidString:id)?.uuidString.lowercased()==id && !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count<=120 && !name.contains("/") && opacity.isFinite && (0...1).contains(opacity) && ["normal","multiply","screen","overlay","darken","lighten"].contains(blendMode) && (0...64).contains(order)}
}
public struct AdvancedLayerNode:Equatable,Sendable,Identifiable{
    public var layerId:String?;public var folderId:String?;public var children:[AdvancedLayerNode];public var id:String{layerId ?? folderId ?? ""}
    public init(layerId:String?=nil,folderId:String?=nil,children:[AdvancedLayerNode]=[]){self.layerId=layerId;self.folderId=folderId;self.children=children}
}
public struct AdvancedLayerMergeResult:Sendable{public let operation:String;public let layerIds:[String];public let pngBase64:String;public init(operation:String,layerIds:[String],pngBase64:String){self.operation=operation;self.layerIds=layerIds;self.pngBase64=pngBase64}}
public struct AdvancedLayerMergePlan:Equatable,Sendable{public let operation:String;public let layerIds:[String];public let name:String;public let retainedFolderId:String?;public init(operation:String,layerIds:[String],name:String,retainedFolderId:String?=nil){self.operation=operation;self.layerIds=layerIds;self.name=name;self.retainedFolderId=retainedFolderId}}
public enum AdvancedLayerTree{
    public static let maximumFolders=24
    public enum MergeError:LocalizedError{case failure(String);public var errorDescription:String?{if case .failure(let message)=self{return message};return nil}}
    public static func ancestors(_ id:String?,folders:[AdvancedLayerFolder])->[AdvancedLayerFolder]{var out:[AdvancedLayerFolder]=[],seen=Set<String>(),current=id;while let value=current,seen.insert(value).inserted,out.count<9{guard let item=folders.first(where:{$0.id==value})else{break};out.append(item);current=item.parentId};return out}
    public static func valid(folders:[AdvancedLayerFolder],layers:[DrawingLayer])->Bool{
        guard folders.count<=maximumFolders,Set(folders.map{$0.id}).count==folders.count,folders.allSatisfy({$0.isValid})else{return false};let ids=Set(folders.map{$0.id});guard layers.allSatisfy({$0.folderId.map{ids.contains($0)} ?? true})else{return false}
        for f in folders{if let parent=f.parentId,!ids.contains(parent){return false};let lineage=ancestors(f.id,folders:folders);if lineage.count>8||lineage.last?.parentId != nil{return false}};return true
    }
    public static func path(_ id:String?,folders:[AdvancedLayerFolder])->String{String(ancestors(id,folders:folders).reversed().map{$0.name}.joined(separator:" / ").prefix(120))}
    public static func visible(_ layer:DrawingLayer,frame:DrawingFrame)->Bool{layer.visible && ancestors(layer.folderId,folders:frame.layerFolders ?? []).allSatisfy{$0.visible}}
    public static func locked(_ layer:DrawingLayer,frame:DrawingFrame)->Bool{layer.locked || ancestors(layer.folderId,folders:frame.layerFolders ?? []).contains{$0.locked}}
    public static func descendants(_ id:String,folders:[AdvancedLayerFolder])->Set<String>{Set(folders.filter{ancestors($0.id,folders:folders).contains{$0.id==id}}.map{$0.id})}
    public static func nodes(_ frame:DrawingFrame)->[AdvancedLayerNode]{let folders=frame.layerFolders ?? [];guard valid(folders:folders,layers:frame.layers)else{return []}
        func anchor(_ folder:AdvancedLayerFolder)->Int{let members=descendants(folder.id,folders:folders);return frame.layers.firstIndex{l in l.folderId.map{members.contains($0)} ?? false} ?? min(frame.layers.count,max(0,folder.order))}
        func children(_ parent:String?)->[AdvancedLayerNode]{var rows:[(Int,Int,AdvancedLayerNode)]=[];for (i,l) in frame.layers.enumerated() where l.folderId==parent{rows.append((i,1,AdvancedLayerNode(layerId:l.id)))};for f in folders where f.parentId==parent{rows.append((anchor(f),0,AdvancedLayerNode(folderId:f.id,children:children(f.id))))};return rows.sorted{$0.0==$1.0 ? $0.1<$1.1:$0.0<$1.0}.map{$0.2}}
        return children(nil)
    }
    public static func rewritePaths(_ layers:[DrawingLayer],folders:[AdvancedLayerFolder])->[DrawingLayer]{layers.map{item in var l=item;if l.folderId != nil{l.group=path(l.folderId,folders:folders)};return l}}
    public static func canLiftPixels(_ layer:DrawingLayer,frame:DrawingFrame)->Bool{
        visible(layer,frame:frame) && !locked(layer,frame:frame) && layer.opacity>0 && layer.alphaLock != true && layer.clippingMask != true && ancestors(layer.folderId,folders:frame.layerFolders ?? []).allSatisfy{$0.opacity>0}
    }
    public static func mergePlan(_ document:DrawingDocument,operation:String)throws->AdvancedLayerMergePlan{
        guard document.isValid,DrawingEditRaster.fits(document.width,document.height)else{throw MergeError.failure("Layer merges require at most 4,194,304 original paper pixels.")}
        let frame=document.activeFrame,layers=frame.layers
        func available(_ layer:DrawingLayer)->Bool{!locked(layer,frame:frame)&&visible(layer,frame:frame)}
        func siblingNodes(_ parent:String?)->[AdvancedLayerNode]{
            func search(_ rows:[AdvancedLayerNode])->[AdvancedLayerNode]?{for node in rows{if node.folderId==parent{return node.children};if let nested=search(node.children){return nested}};return nil}
            return parent==nil ? nodes(frame):(search(nodes(frame)) ?? [])
        }
        let result:AdvancedLayerMergePlan
        switch operation{
        case "down":
            guard let i=layers.firstIndex(where:{$0.id==document.activeLayerId}),i>0 else{throw MergeError.failure("Choose a layer with another layer directly below it.")}
            let lower=layers[i-1],upper=layers[i]
            guard lower.folderId==upper.folderId else{throw MergeError.failure("Move both layers into the same group before merging down.")}
            guard available(lower),available(upper)else{throw MergeError.failure("Unlock and show both layers first.")}
            guard lower.blendMode=="normal",upper.blendMode=="normal",lower.clippingMask != true else{throw MergeError.failure("Use Normal blend modes, or flatten visible artwork for backdrop-dependent compositing.")}
            let siblings=siblingNodes(lower.folderId)
            guard let at=siblings.firstIndex(where:{$0.layerId==lower.id}),at+1<siblings.count,siblings[at+1].layerId==upper.id else{throw MergeError.failure("A layer group lies between those layers. Merge adjacent siblings instead.")}
            if at+2<siblings.count,let id=siblings[at+2].layerId,layers.first(where:{$0.id==id})?.clippingMask==true{throw MergeError.failure("Merge would change an unmerged clipping base. Release its clipping mask or merge the visible stack.")}
            result=AdvancedLayerMergePlan(operation:operation,layerIds:[lower.id,upper.id],name:lower.name+" + "+upper.name,retainedFolderId:lower.folderId)
        case "visible":
            let shown=layers.filter{visible($0,frame:frame)}
            guard !shown.isEmpty,!shown.contains(where:{locked($0,frame:frame)})else{throw MergeError.failure("Unlock the visible layers first.")}
            let involved=shown.flatMap{ancestors($0.folderId,folders:frame.layerFolders ?? [])}
            guard shown.allSatisfy({$0.blendMode=="normal"}),involved.allSatisfy({$0.blendMode=="normal"})else{throw MergeError.failure("Use Flatten for artwork with backdrop-dependent blend modes.")}
            guard !layers.contains(where:{!shown.contains($0) && $0.clippingMask==true})else{throw MergeError.failure("Hidden clipping dependencies must be resolved before merging visible layers.")}
            result=AdvancedLayerMergePlan(operation:operation,layerIds:shown.map{$0.id},name:"Merged visible")
        case "flatten":
            guard !layers.contains(where:{locked($0,frame:frame)})else{throw MergeError.failure("Unlock all layers before flattening.")}
            guard layers.contains(where:{visible($0,frame:frame)})||document.transparentPaper != true else{throw MergeError.failure("There is no visible artwork to flatten.")}
            result=AdvancedLayerMergePlan(operation:operation,layerIds:layers.map{$0.id},name:"Flattened drawing")
        default:throw MergeError.failure("Unknown layer merge operation.")
        }
        let targets=Set(result.layerIds+layers.filter{result.layerIds.contains($0.id)}.flatMap{$0.objects.map{$0.id}})
        guard document.advancedAnimationState?.scenes.contains(where:{scene in scene.tracks.contains{targets.contains($0.targetId)} || scene.motionPaths.contains{targets.contains($0.targetId)}}) != true else{throw MergeError.failure("Merge would delete animated objects or layers. Remove their motion tracks explicitly first.")}
        return result
    }
    public static func mergeDocument(_ document:DrawingDocument,plan:AdvancedLayerMergePlan)->DrawingDocument{if plan.operation=="flatten"{return document};var d=document;d.transparentPaper=true;if plan.operation=="visible"{return d};var f=document.activeFrame;f.layers=f.layers.filter{plan.layerIds.contains($0.id)}.map{item in var l=item;l.folderId=nil;l.group="";return l};f.layerFolders=nil;d.frames=[f];d.activeFrameId=f.id;d.activeLayerId=f.layers.last!.id;d.onionSkin=false;d.advancedAnimationState=nil;return d}
}
