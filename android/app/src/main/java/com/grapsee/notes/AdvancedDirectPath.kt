package com.grapsee.notes

/** A vector pen gesture is a construction gesture, not sampled ink. Size and hit-slop
 * arrive in paper pixels after the view has inverted every display transform. */
class AdvancedDirectPath {
    enum class Mode { PEN, NODE }
    data class Cursor(val id:String,val contour:Int,val node:Int,val part:String="anchor")
    private data class Target(val id:String,val frame:String,val layer:String,val w:Int,val h:Int)
    private data class Gesture(val start:GeometryPoint,val tolerance:Double,val closing:Boolean=false,val anchor:GeometryPoint?=null,
        val cursor:Cursor?=null,val source:DrawingObject?=null,val region:GeometryRegion?=null)
    private var target:Target?=null
    private var gesture:Gesture?=null
    private var point:GeometryPoint?=null
    // Never re-convert a 2,048-node compound twice for one pointer sample.
    private var memoSource:DrawingDocument?=null
    private var memoRegion:GeometryRegion?=null
    private var memoPreview:DrawingDocument?=null
    private fun invalidatePreview(){memoSource=null;memoRegion=null;memoPreview=null}
    private var capturedStyle:AdvancedVectorStyle?=null
    private val vertices=mutableListOf<GeometryNode>()
    var mode=Mode.NODE;private set
    var cursor:Cursor?=null;private set
    val count get()=vertices.size
    val pending get()=vertices.isNotEmpty()
    fun use(value:Mode):Boolean {
        if(value!=mode&&pending)return false
        cancelPointer();mode=value;return true
    }
    fun inspect(id:String,c:Int,n:Int){if(gesture==null&&mode==Mode.NODE)cursor=Cursor(id,c,n)}
    fun cancelPointer(){gesture=null;point=null;invalidatePreview()}
    fun discard(){cancelPointer();vertices.clear();capturedStyle=null;target=null}
    fun undoAnchor():Boolean {cancelPointer();if(vertices.isEmpty())return false;vertices.removeAt(vertices.lastIndex);if(vertices.isEmpty())discard();return true}
    private fun context(d:DrawingDocument)=Target(d.id,d.activeFrameId,d.activeLayer.id,d.width,d.height)
    private fun allowed(d:DrawingDocument)=AdvancedLayerTree.visible(d.activeLayer,d.activeFrame)&&!AdvancedLayerTree.locked(d.activeLayer,d.activeFrame)&&d.activeLayer.alphaLock!=true
    private fun physical(d:DrawingDocument,p:DrawingPoint)=GeometryPoint(p.x*d.width,p.y*d.height)
    private fun editable(o:DrawingObject)=o.objectVisible!=false&&o.advancedAffine==null&&o.rotation==0.0&&o.scaleX==1.0&&o.scaleY==1.0&&o.skewX==0.0&&o.skewY==0.0
    fun begin(e:DrawingEngine,p:DrawingPoint,radius:Double):Boolean{
        cancelPointer();e.clearReportedError()
        val d=e.document
        if(!p.x.isFinite()||!p.y.isFinite()||!radius.isFinite()||radius<=0)return false
        if(!allowed(d)){e.reportError("Show and unlock the active layer and disable Alpha Lock to edit paths.");return false}
        val xy=physical(d,p);val here=context(d)
        if(pending&&target!=here){e.reportError("Return to the original layer to finish the draft, or cancel it.");return false}
        target=here;point=xy
        if(mode==Mode.PEN){
            val closing=count>=3&&(vertices.first().point-xy).length()<=radius
            if(count>=2048&&!closing){e.reportError("A path can contain up to 2,048 anchors. Finish this path first.");return false}
            if(capturedStyle==null)capturedStyle=AdvancedVectorStyle(strokeColor=e.brush.color,strokeWidth=e.brush.size,strokeOpacity=e.brush.opacity,shapeLabel="Pen path")
            val snapped=d.advancedGuideState?.let{guide->runCatching{guide.snap(xy,d.width,d.height,radius*.5)}.getOrNull()}?:xy
            gesture=Gesture(xy,radius,closing,snapped);return true
        }
        val selected=d.activeLayer.objects.lastOrNull{it.id in e.selection&&editable(it)&&it.kind=="path"}
        if(selected!=null){
            val r=e.advancedVectorRegion(selected.id)
            if(r!=null){
                var best:Cursor?=null;var delta=radius
                fun test(c:Cursor,v:GeometryPoint?){if(v!=null){val hit=(v-xy).length();if(hit<=delta){best=c;delta=hit}}}
                r.contours.forEachIndexed{ci,path->path.nodes.forEachIndexed{ni,n->test(Cursor(selected.id,ci,ni),n.point)}}
                // Prefer the anchor when a zero-length handle coincides with it.
                cursor?.takeIf{it.id==selected.id}?.let{cur->r.contours.getOrNull(cur.contour)?.nodes?.getOrNull(cur.node)?.let{n->
                    if(n.incoming!=n.point)test(cur.copy(part="in"),n.incoming)
                    if(n.outgoing!=n.point)test(cur.copy(part="out"),n.outgoing)
                }}
                best?.let{c->cursor=c;gesture=Gesture(xy,radius,cursor=c,source=selected,region=r);return true}
            }
        }
        val picked=d.activeLayer.objects.asReversed().firstOrNull{o->
            val r=o.vectorRegion;val style=o.advancedVectorStyle
            editable(o)&&r!=null&&style!=null&&AdvancedVector.hit(r,style.copy(strokeWidth=maxOf(style.strokeWidth,2*radius).coerceAtMost(512.0)),p,d.width,d.height)
        }
        if(picked!=null&&e.selectAdvancedVector(picked.id))cursor=Cursor(picked.id,0,0)
        else {e.clearSelection();cursor=null}
        return true
    }
    fun move(e:DrawingEngine,p:DrawingPoint){
        if(gesture==null||target!=context(e.document))return
        val next=physical(e.document,p);if(next!=point){point=next;invalidatePreview()}
    }
    private fun currentNode(g:Gesture):GeometryNode{
        val a=g.anchor?:g.start;val v=(point?:g.start)-g.start
        return if(v.length()<g.tolerance*.28)GeometryNode(a) else GeometryNode(a,a-v,a+v,"symmetric")
    }
    fun draft(d:DrawingDocument):List<GeometryNode>{
        if(target!=context(d)||mode!=Mode.PEN)return emptyList()
        val g=gesture
        return if(g!=null&&!g.closing)vertices+currentNode(g) else vertices.toList()
    }
    fun edited(d:DrawingDocument):GeometryRegion?{
        if(memoSource===d)return memoRegion
        val g=gesture?:return null;val c=g.cursor?:return null;val region=g.region?:return null
        val delta=(point?:return null)-g.start
        if(target!=context(d)||delta.length()<g.tolerance*.2)return null
        val path=region.contours[c.contour];val n=path.nodes[c.node]
        val next=when(c.part){"in"->DrawingGeometry.setHandle(path,c.node,true,(n.incoming?:n.point)+delta,n.mode)
            "out"->DrawingGeometry.setHandle(path,c.node,false,(n.outgoing?:n.point)+delta,n.mode)
            else->DrawingGeometry.moveNode(path,c.node,n.point+delta)}
        return GeometryRegion(region.contours.mapIndexed{i,old->if(i==c.contour)next else old}).also{memoSource=d;memoRegion=it;memoPreview=null}
    }
    /** Rasterize the draft object in its real layer, clipping, blend and z-order;
     * never replace the document model or persist intermediary drag samples. */
    fun preview(d:DrawingDocument):DrawingDocument{
        if(memoSource===d)memoPreview?.let{return it}
        val g=gesture?:return d;val original=g.source?:return d;val changed=edited(d)?:return d
        if(original.vectorRegion==null||d.activeLayer.objects.none{it==original})return d
        val normalized=runCatching{AdvancedVector.normalized(changed,d.width,d.height)}.getOrNull()?:return d
        val style=original.advancedVectorStyle?:return d
        val replacement=AdvancedVector.change(original,normalized,style)
        val layer=d.activeLayer.copy(objects=d.activeLayer.objects.map{if(it.id==original.id)replacement else it})
        val frame=d.activeFrame.copy(layers=d.activeFrame.layers.map{if(it.id==layer.id)layer else it})
        return d.copy(frames=d.frames.map{if(it.id==frame.id)frame else it}).also{memoPreview=it}
    }
    fun end(e:DrawingEngine,p:DrawingPoint):Boolean{
        val g=gesture?:return false
        if(target!=context(e.document)||!allowed(e.document)){cancelPointer();return false}
        move(e,p)
        if(mode==Mode.PEN){
            if(g.closing){val close=((point?:g.start)-g.start).length()<g.tolerance;cancelPointer();return close&&finish(e,true)}
            val n=currentNode(g);cancelPointer()
            if(vertices.lastOrNull()?.point==n.point)return false
            vertices+=n;return true
        }
        val next=edited(e.document);val c=g.cursor;cancelPointer()
        if(c==null||next==null||c.id !in e.selection||e.document.activeLayer.objects.find{it.id==c.id}!=g.source)return false
        return e.updateAdvancedVector(c.id,next)
    }
    fun finish(e:DrawingEngine,closed:Boolean):Boolean{
        cancelPointer();if(target!=context(e.document)||!allowed(e.document)||count<(if(closed)3 else 2))return false
        val r=GeometryRegion(listOf(GeometryPath(vertices.toList(),closed)))
        if(!e.insertAdvancedVector(r,capturedStyle?:return false))return false
        cursor=e.selection.singleOrNull()?.let{Cursor(it,0,0)};discard();mode=Mode.NODE;return true
    }
    companion object{
        private val sessions=java.util.WeakHashMap<DrawingEngine,AdvancedDirectPath>()
        @Synchronized fun forEngine(e:DrawingEngine)=sessions.getOrPut(e){AdvancedDirectPath()}
    }
}
