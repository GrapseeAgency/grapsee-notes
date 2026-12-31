package com.grapsee.notes
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
private fun folderId()=UUID.randomUUID().toString()
data class AdvancedLayerFolder(val id:String=folderId(),val name:String,val parentId:String?=null,val visible:Boolean=true,val locked:Boolean=false,val opacity:Double=1.0,val blendMode:String="normal",val order:Int=0,val collapsed:Boolean?=null){
    fun isValid()=runCatching{UUID.fromString(id).toString()==id}.getOrDefault(false)&&name.trim().isNotEmpty()&&name.length<=120&&!name.contains('/')&&opacity.isFinite()&&opacity in 0.0..1.0&&blendMode in setOf("normal","multiply","screen","overlay","darken","lighten")&&order in 0..64
}
data class AdvancedLayerNode(val layerId:String?=null,val folderId:String?=null,val children:List<AdvancedLayerNode> = emptyList())
data class AdvancedLayerMergeResult(val operation:String,val layerIds:List<String>,val pngBase64:String)
data class AdvancedLayerMergePlan(val operation:String,val layerIds:List<String>,val name:String,val retainedFolderId:String?=null)
object AdvancedLayerTree{
    const val maximumFolders=24
    fun ancestors(id:String?,folders:List<AdvancedLayerFolder>):List<AdvancedLayerFolder>{
        val out=ArrayList<AdvancedLayerFolder>();val seen=HashSet<String>();var current=id
        while(current!=null&&seen.add(current)&&out.size<9){val item=folders.find{it.id==current}?:break;out.add(item);current=item.parentId};return out
    }
    fun valid(folders:List<AdvancedLayerFolder>,layers:List<DrawingLayer>):Boolean{
        if(folders.size>maximumFolders||folders.map{it.id}.distinct().size!=folders.size||folders.any{!it.isValid()})return false
        val ids=folders.map{it.id}.toSet();if(layers.any{it.folderId!=null&&it.folderId !in ids})return false
        for(folder in folders){if(folder.parentId!=null&&folder.parentId !in ids)return false;val lineage=ancestors(folder.id,folders);if(lineage.size>8||lineage.lastOrNull()?.parentId!=null)return false};return true
    }
    fun path(id:String?,folders:List<AdvancedLayerFolder>):String=ancestors(id,folders).asReversed().joinToString(" / "){it.name}.takeCompleteGraphemes(120)
    fun visible(layer:DrawingLayer,frame:DrawingFrame):Boolean=layer.visible&&ancestors(layer.folderId,frame.layerFolders.orEmpty()).all{it.visible}
    fun locked(layer:DrawingLayer,frame:DrawingFrame):Boolean=layer.locked||ancestors(layer.folderId,frame.layerFolders.orEmpty()).any{it.locked}
    fun descendants(id:String,folders:List<AdvancedLayerFolder>):Set<String> = folders.filter{ancestors(it.id,folders).any{a->a.id==id}}.map{it.id}.toSet()
    /** Bottom-to-top hierarchy; group anchors follow the actual first child. */
    fun nodes(frame:DrawingFrame):List<AdvancedLayerNode>{
        val folders=frame.layerFolders.orEmpty();if(!valid(folders,frame.layers))return emptyList()
        fun anchor(folder:AdvancedLayerFolder):Int{val members=descendants(folder.id,folders);return frame.layers.indexOfFirst{it.folderId in members}.takeIf{it>=0}?:folder.order.coerceIn(0,frame.layers.size)}
        fun children(parent:String?):List<AdvancedLayerNode>{val rows=ArrayList<Triple<Int,Int,AdvancedLayerNode>>();frame.layers.forEachIndexed{index,l->if(l.folderId==parent)rows.add(Triple(index,1,AdvancedLayerNode(layerId=l.id)))};folders.filter{it.parentId==parent}.forEach{f->rows.add(Triple(anchor(f),0,AdvancedLayerNode(folderId=f.id,children=children(f.id))))};return rows.sortedWith(compareBy<Triple<Int,Int,AdvancedLayerNode>>{it.first}.thenBy{it.second}).map{it.third}}
        return children(null)
    }
    fun rewritePaths(layers:List<DrawingLayer>,folders:List<AdvancedLayerFolder>):List<DrawingLayer> = layers.map{l->if(l.folderId!=null)l.copy(group=path(l.folderId,folders))else l}
    fun canLiftPixels(layer:DrawingLayer,frame:DrawingFrame):Boolean=
        visible(layer,frame)&&!locked(layer,frame)&&layer.opacity>0&&layer.alphaLock!=true&&layer.clippingMask!=true&&ancestors(layer.folderId,frame.layerFolders.orEmpty()).all{it.opacity>0}
    fun mergePlan(document:DrawingDocument,operation:String):AdvancedLayerMergePlan{
        require(document.isValid()&&DrawingEditRaster.fits(document.width,document.height)){"Layer merges require at most 4,194,304 original paper pixels."}
        val frame=document.activeFrame;val layers=frame.layers
        fun available(layer:DrawingLayer)=!locked(layer,frame)&&visible(layer,frame)
        fun siblingNodes(parent:String?):List<AdvancedLayerNode>{
            fun search(nodes:List<AdvancedLayerNode>):List<AdvancedLayerNode>?{
                for(node in nodes){if(node.folderId==parent)return node.children;search(node.children)?.let{return it}}
                return null
            }
            return if(parent==null)nodes(frame)else search(nodes(frame))?:emptyList()
        }
        val result=when(operation){
            "down"->{
                val i=layers.indexOfFirst{it.id==document.activeLayerId};require(i>0){"Choose a layer with another layer directly below it."}
                val lower=layers[i-1];val upper=layers[i]
                require(lower.folderId==upper.folderId){"Move both layers into the same group before merging down."}
                require(available(lower)&&available(upper)){"Unlock and show both layers first."}
                require(lower.blendMode=="normal"&&upper.blendMode=="normal"&&lower.clippingMask!=true){"Use Normal blend modes, or flatten visible artwork for backdrop-dependent compositing."}
                val siblings=siblingNodes(lower.folderId);val at=siblings.indexOfFirst{it.layerId==lower.id}
                require(at>=0&&siblings.getOrNull(at+1)?.layerId==upper.id){"A layer group lies between those layers. Merge adjacent siblings instead."}
                val above=siblings.getOrNull(at+2)?.layerId?.let{id->layers.firstOrNull{it.id==id}}
                require(above?.clippingMask!=true){"Merge would change an unmerged clipping base. Release its clipping mask or merge the visible stack."}
                AdvancedLayerMergePlan(operation,listOf(lower.id,upper.id),lower.name+" + "+upper.name,lower.folderId)
            }
            "visible"->{
                val shown=layers.filter{visible(it,frame)};require(shown.isNotEmpty()&&shown.none{locked(it,frame)}){"Unlock the visible layers first."}
                val groupIds=shown.flatMap{ancestors(it.folderId,frame.layerFolders.orEmpty())}.distinctBy{it.id}
                require(shown.all{it.blendMode=="normal"}&&groupIds.all{it.blendMode=="normal"}){"Use Flatten for artwork with backdrop-dependent blend modes."}
                require(layers.none{it !in shown && it.clippingMask==true}){"Hidden clipping dependencies must be resolved before merging visible layers."}
                AdvancedLayerMergePlan(operation,shown.map{it.id},"Merged visible")
            }
            "flatten"->{require(layers.none{locked(it,frame)}){"Unlock all layers before flattening."};require(layers.any{visible(it,frame)}||document.transparentPaper!=true){"There is no visible artwork to flatten."};AdvancedLayerMergePlan(operation,layers.map{it.id},"Flattened drawing")}
            else->error("Unknown layer merge operation.")
        }
        val targets=result.layerIds.toSet()+layers.filter{it.id in result.layerIds}.flatMap{it.objects.map{mark->mark.id}}
        require(document.advancedAnimationState?.scenes?.none{scene->scene.tracks.any{it.targetId in targets}||scene.motionPaths.any{it.targetId in targets}}!=false){"Merge would delete animated objects or layers. Remove their motion tracks explicitly first."}
        return result
    }
    fun mergeDocument(document:DrawingDocument,plan:AdvancedLayerMergePlan):DrawingDocument{
        if(plan.operation=="flatten")return document;if(plan.operation=="visible")return document.copy(transparentPaper=true)
        val subset=document.activeFrame.layers.filter{it.id in plan.layerIds}.map{it.copy(folderId=null,group="")};val f=document.activeFrame.copy(layers=subset,layerFolders=null)
        return document.copy(frames=listOf(f),activeFrameId=f.id,activeLayerId=subset.last().id,transparentPaper=true,onionSkin=false,advancedAnimationState=null)
    }
}
object AdvancedLayerFolderCodec{
    fun encode(folder:AdvancedLayerFolder)=JSONObject().put("id",folder.id).put("name",folder.name).put("parentId",folder.parentId?:JSONObject.NULL).put("visible",folder.visible).put("locked",folder.locked).put("opacity",folder.opacity).put("blendMode",folder.blendMode).put("order",folder.order).apply{folder.collapsed?.let{put("collapsed",it)}}
    fun decode(o:JSONObject)=AdvancedLayerFolder(o.getString("id"),o.getString("name"),if(o.isNull("parentId"))null else o.getString("parentId"),o.getBoolean("visible"),o.getBoolean("locked"),o.getDouble("opacity"),o.getString("blendMode"),o.getInt("order"),if(o.isNull("collapsed"))null else o.get("collapsed") as? Boolean ?:error("Invalid group disclosure flag")).also{require(it.isValid())}
    fun decodeList(a:JSONArray):List<AdvancedLayerFolder>{require(a.length()<=AdvancedLayerTree.maximumFolders);return (0 until a.length()).map{decode(a.getJSONObject(it))}}
}
