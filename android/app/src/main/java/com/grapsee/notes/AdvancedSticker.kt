package com.grapsee.notes

import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.util.UUID
import kotlin.math.*
import org.json.*

/** Portable selected artwork, not a screenshot or a copy of the user's original note. */
class AdvancedSticker private constructor(val id:String,val name:String,val width:Int,val height:Int,val marks:List<DrawingObject>) {
    val artwork:DrawingDocument by lazy {
        val layer=DrawingLayer(name="Sticker",objects=marks)
        DrawingDocument(title=name,width=width,height=height,frames=listOf(DrawingFrame(layers=listOf(layer))),paperTexture=false,transparentPaper=true)
    }
    /** Frame the selected artwork, not the empty source paper, for a shelf thumbnail. The original marks remain unchanged. */
    val previewArtwork:DrawingDocument by lazy {
        val base=DrawingDocument(title=name,width=256,height=256,paperTexture=false,transparentPaper=true)
        val probe=DrawingEngine(artwork);val rects=marks.mapNotNull{probe.advancedObjectBounds(it.id)}
        if(rects.size!=marks.size||rects.isEmpty())artwork else {
            val w=rects.maxOf{it.x+it.width}-rects.minOf{it.x};val h=rects.maxOf{it.y+it.height}-rects.minOf{it.y}
            val padding=marks.maxOf{maxOf(1.0,it.size,it.advancedVectorStyle?.strokeWidth?:0.0)}
            val fit=minOf(1.0,230.4/max(1.0,w),230.4/max(1.0,h))
            var zoom=(218.0/(max(w,h)+padding*2)/fit).coerceIn(.05,256.0)
            val tmp=DrawingEngine(base);var ok=false
            while(zoom>=.05 && !ok){ok=place(tmp,DrawingPoint(.5,.5),zoom,256.0);zoom*=.5}
            if(ok)tmp.document else artwork
        }
    }
    private fun check(){
        require(runCatching{UUID.fromString(id).toString()==id}.getOrDefault(false)&&name==name.trim()&&name.isNotEmpty()&&name.toByteArray().size<=120&&name.none{it<' '}&&width in 64..4096&&height in 64..4096){"Invalid sticker metadata."}
        require(marks.size in 1..256&&marks.map{it.id}.distinct().size==marks.size&&marks.all(::portable)&&artwork.isValid()){"Invalid or unsupported sticker artwork."}
        val ids=marks.filter{it.kind=="path"}.map{it.id}.toSet();require(marks.all{it.advancedTextPathObjectId==null||it.advancedTextPathObjectId in ids}){"A sticker contains an unresolved text path."}
    }
    fun encode():ByteArray {
        check()
        val out=JSONObject().put("format","grapsee-editable-sticker").put("version",1).put("id",id).put("name",name)
            .put("width",width).put("height",height).put("objects",JSONArray(marks.map(DrawingDocumentCodec::drawing))).toString().toByteArray(Charsets.UTF_8)
        require(out.size<=maximumBytes){"A sticker must be four MiB or smaller."};return out
    }
    /** Copy into the current editable layer in source order. Coordinates use paper pixels, not
     * canvas aspect stretching. Group is selected immediately; inserting is one document Undo. */
    fun insert(engine:DrawingEngine,at:DrawingPoint=DrawingPoint(.5,.5),scale:Double=1.0):Boolean=place(engine,at,scale,8.0)
    private fun place(engine:DrawingEngine,at:DrawingPoint,scale:Double,maxScale:Double):Boolean=runCatching {
        check();require(at.isValid()&&scale.isFinite()&&scale in .05..maxScale){"Invalid sticker placement."}
        val destination=engine.document;val dl=destination.activeLayer
        require(AdvancedLayerTree.visible(dl,destination.activeFrame)&&!AdvancedLayerTree.locked(dl,destination.activeFrame)&&dl.alphaLock!=true){"Choose a visible, unlocked destination layer with Alpha Lock off."}
        val probe=DrawingEngine(artwork);val rects=marks.map{probe.advancedObjectBounds(it.id)?:error("Missing editable sticker bounds.")}
        val left=rects.minOf{it.x};val top=rects.minOf{it.y};val right=rects.maxOf{it.x+it.width};val bottom=rects.maxOf{it.y+it.height}
        val dw=destination.width.toDouble();val dh=destination.height.toDouble()
        val k=minOf(1.0,.9*dw/max(1.0,right-left),.9*dh/max(1.0,bottom-top))*scale
        val map=AdvancedAffine(a=k*width/dw,d=k*height/dh,tx=at.x-k*(left+right)/(2*dw),ty=at.y-k*(top+bottom)/(2*dh))
        val ids=marks.associate{it.id to UUID.randomUUID().toString()}
        fun point(p:GeometryPoint)=GeometryPoint(p.x*map.a+map.tx,p.y*map.d+map.ty)
        fun region(r:GeometryRegion)=GeometryRegion(r.contours.map{path->path.copy(nodes=path.nodes.map{n->n.copy(point=point(n.point),incoming=n.incoming?.let(::point),outgoing=n.outgoing?.let(::point))})})
        val inserted=marks.map{o->
            val vs=o.advancedVectorStyle?.let{it.copy(strokeWidth=it.strokeWidth*k,dash=it.dash.map{v->v*k})}
            val ts=o.advancedText?.let{it.copy(fontSize=it.fontSize*k,tracking=it.tracking*k,strokeWidth=it.strokeWidth*k)}
            val aff=o.advancedAffine?.let{map.after(it).after(map.inverse())}
            o.copy(id=ids.getValue(o.id),points=o.points.map(map::map),size=o.size*k,vectorRegion=o.vectorRegion?.let(::region),advancedTextPath=o.advancedTextPath?.let(::region),
                advancedVectorStyle=vs,advancedText=ts,advancedAffine=aff,advancedTextPathObjectId=ids[o.advancedTextPathObjectId],
                sourceStrokeId=if(o.kind=="stroke")o.sourceStrokeId?:o.id else null,liftOrigin=null)
        }
        require(inserted.all{it.isValid()}){"Sticker crosses the editable paper or style bounds. Move or resize it first."}
        if(!engine.insertObjects(inserted))false else {
            inserted.forEachIndexed{i,o->engine.selectAdvancedObject(o.id,i>0)};true
        }
    }.getOrElse{engine.reportError(it.message?:"Could not insert sticker.");false}

    companion object {
        const val maximumBytes=4*1024*1024
        private fun portable(o:DrawingObject)=o.isValid()&&o.objectVisible!=false&&o.alphaLocked!=true&&o.kind in setOf("stroke","stamp","shape","fill","image","path","text")&&o.shape !in setOf("canvas","region-cut")&&o.opacity>0
        fun capture(engine:DrawingEngine,name:String):AdvancedSticker{
            val doc=engine.document;val l=doc.activeLayer;val selected=engine.selection
            require(selected.size in 1..256){"Select 1 to 256 editable objects on one layer first."}
            require(AdvancedLayerTree.visible(l,doc.activeFrame)&&l.opacity==1.0&&l.blendMode=="normal"&&l.clippingMask!=true&&l.mask.isEmpty()&&l.rasterMaskBase64==null&&l.effect in setOf(null,"none")&&l.advancedMaterial==null&&l.advancedImageEffects?.isIdentity!=false&&AdvancedLayerTree.ancestors(l.folderId,doc.activeFrame.layerFolders.orEmpty()).all{it.opacity==1.0&&it.blendMode=="normal"}){"Layer masks, effects and blending are not part of editable stickers. Use plain source objects."}
            val picked=l.objects.filter{it.id in selected}
            require(picked.size==selected.size&&picked.all(::portable)){"Select visible independent artwork, not cuts, erasers or blended pixels."}
            val first=l.objects.indexOfFirst{it.id in selected}
            require(l.objects.drop(first+1).none{it.objectVisible!=false&&(it.kind in setOf("erase","blend")||it.shape=="region-cut")}){"A later eraser or blend affects this artwork. Place the clean objects on a separate layer first."}
            require(picked.all{it.advancedTextPathObjectId==null||it.advancedTextPathObjectId in selected}){"Include the linked text path in the sticker selection."}
            val marks=picked.map{o->o.copy(liftOrigin=null)}
            return AdvancedSticker(UUID.randomUUID().toString(),name.trim(),doc.width,doc.height,marks).also{it.encode()}
        }
        fun decode(bytes:ByteArray):AdvancedSticker{
            require(bytes.size in 1..maximumBytes){"Invalid sticker file size."}
            val text=StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();PortablePresetJson(text).check()
            val o=JSONObject(text);require(o.keys().asSequence().toSet()==setOf("format","version","id","name","width","height","objects")&&o["format"]=="grapsee-editable-sticker"&&o["version"]==1&&o["width"] is Int&&o["height"] is Int&&o["id"] is String&&o["name"] is String){"Unsupported sticker format."}
            val a=o.getJSONArray("objects");require(a.length() in 1..256){"Invalid sticker object count."}
            return AdvancedSticker(o.getString("id"),o.getString("name"),o.getInt("width"),o.getInt("height"),(0 until a.length()).map{DrawingDocumentCodec.drawing(a.getJSONObject(it))}).also{it.check()}
        }
    }
}
