package com.grapsee.notes

import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.IOException
import kotlin.math.abs

/** Original editable PSD rectangle when the current full-canvas alpha still
 * agrees outside it. No saved source pixel can override an edited mask. */
data class DrawingPsdMaskExtent(val canvasWidth:Int,val canvasHeight:Int,val left:Int,val top:Int,val width:Int,val height:Int,val outside:Int){
    fun valid()=DrawingLayeredPsdCodec.validCanvas(canvasWidth,canvasHeight) && width in 1..canvasWidth && height in 1..canvasHeight && left in 0..canvasWidth-width && top in 0..canvasHeight-height && outside in setOf(0,255)
    internal fun json()=org.json.JSONObject().put("canvasWidth",canvasWidth).put("canvasHeight",canvasHeight).put("left",left).put("top",top).put("width",width).put("height",height).put("outside",outside)
    internal companion object{
        fun read(o:org.json.JSONObject):DrawingPsdMaskExtent{
            fun n(k:String)=(o.get(k) as? Number)?.toDouble()?.takeIf{it in 0.0..4096.0 && it==it.toInt().toDouble()}?.toInt()?:error("Invalid PSD mask extent")
            return DrawingPsdMaskExtent(n("canvasWidth"),n("canvasHeight"),n("left"),n("top"),n("width"),n("height"),n("outside")).also{require(it.valid())}
        }
    }
}
/** PSD v1 RGB8 pixel-layer subset, based on Adobe's file format specification.
 * Layer records are bottom-to-top; the group divider records surround their
 * child pixel layers. Real user masks, alpha, layer names and supported blend
 * modes stay separate. Unsupported proprietary descriptors fail explicitly. */
internal data class DrawingPsdMask(val left:Int,val top:Int,val width:Int,val height:Int,
    val values:ByteArray,val outside:Int=255)
internal data class DrawingPsdLayer(val name:String,val left:Int=0,val top:Int=0,
    val raster:DrawingRgbaRaster?=null,val visible:Boolean=true,val locked:Boolean=false,
    val opacity:Int=255,val blendMode:String="normal",val groups:List<String> = emptyList(),
    val mask:DrawingPsdMask?=null,val clipping:Boolean=false,val alphaLock:Boolean=false)
internal data class DrawingPsdGroup(val id:Long,val name:String,val visible:Boolean=true,val locked:Boolean=false,val opacity:Int=255,val blendMode:String="normal",val expanded:Boolean=true)
internal data class DrawingPsdNode(val layer:Int?=null,val folder:DrawingPsdGroup?=null,val children:List<DrawingPsdNode> = emptyList())
internal data class DrawingLayeredPsd(val width:Int,val height:Int,val layers:List<DrawingPsdLayer>,
    val composite:DrawingRgbaRaster?=null,val tree:List<DrawingPsdNode>?=null)

internal object DrawingLayeredPsdCodec {
    const val MAX_BYTES=32*1024*1024
    const val MAX_SIDE=4096
    const val MAX_PIXELS=6*1024*1024
    fun validCanvas(w:Int,h:Int)=w in 1..MAX_SIDE&&h in 1..MAX_SIDE&&w.toLong()*h<=MAX_PIXELS
    /** Reuse authored crop+default only if they still describe every live
     * pixel outside the rectangle. Otherwise choose a truthful compact 0/255
     * exterior; emit a valid 1×1 mask for a uniform field. */
    fun positionedMask(w:Int,h:Int,alpha:ByteArray,origin:DrawingPsdMaskExtent?):DrawingPsdMask{
        require(validCanvas(w,h) && alpha.size==w*h)
        fun extract(l:Int,t:Int,r:Int,b:Int,fill:Int):DrawingPsdMask{
            if(r<l || b<t)return DrawingPsdMask(0,0,1,1,byteArrayOf(fill.toByte()),fill)
            val cw=r-l+1;val ch=b-t+1
            val bytes=ByteArray(cw*ch)
            for(y in 0 until ch)alpha.copyInto(bytes,y*cw,(t+y)*w+l,(t+y)*w+l+cw)
            return DrawingPsdMask(l,t,cw,ch,bytes,fill)
        }
        if(origin!=null && origin.valid() && origin.canvasWidth==w && origin.canvasHeight==h){
            val right=origin.left+origin.width;val bottom=origin.top+origin.height;var match=true
            outer@for(y in 0 until h)for(x in 0 until w){
                if((x<origin.left||x>=right||y<origin.top||y>=bottom) && (alpha[y*w+x].toInt() and 255)!=origin.outside){match=false;break@outer}
            }
            if(match)return extract(origin.left,origin.top,right-1,bottom-1,origin.outside)
        }
        val xs=intArrayOf(w,w);val ys=intArrayOf(h,h);val rs=intArrayOf(-1,-1);val bs=intArrayOf(-1,-1)
        for(y in 0 until h)for(x in 0 until w){val v=alpha[y*w+x].toInt() and 255
            for(i in 0..1)if(v!=255*i){xs[i]=minOf(xs[i],x);ys[i]=minOf(ys[i],y);rs[i]=maxOf(rs[i],x);bs[i]=y}}
        fun cost(i:Int)=if(rs[i]<0)1 else (rs[i]-xs[i]+1)*(bs[i]-ys[i]+1)
        val k=if(cost(0)<cost(1))0 else 1
        return extract(xs[k],ys[k],rs[k],bs[k],255*k)
    }
    private val blendKeys=mapOf("normal" to "norm","multiply" to "mul ","screen" to "scrn",
        "overlay" to "over","darken" to "dark","lighten" to "lite")
    private val byKey=blendKeys.entries.associate { it.value to it.key }
    private fun check(ok:Boolean,msg:String="Malformed PSD layer data."){if(!ok)throw IOException(msg)}
    private class Reader(private val bytes:ByteArray,private val start:Int=0,private val end:Int=bytes.size){
        private var pos=start
        val remaining:Int get()=end-pos
        fun byte():Int{check(remaining>0);return bytes[pos++].toInt() and 255}
        fun u16():Int=(byte() shl 8) or byte()
        fun i16():Int=u16().toShort().toInt()
        fun i32():Int=(byte() shl 24) or (byte() shl 16) or (byte() shl 8) or byte()
        fun size():Int=i32().also{check(it>=0,"PSD section length exceeds supported limits.")}
        fun read(n:Int):ByteArray{check(n>=0&&n<=remaining);return bytes.copyOfRange(pos,pos+n).also{pos+=n}}
        fun skip(n:Int){check(n>=0&&n<=remaining);pos+=n}
        fun section(n:Int):Reader{check(n>=0&&n<=remaining);return Reader(bytes,pos,pos+n).also{pos+=n}}
        fun text(n:Int)=String(read(n),Charsets.ISO_8859_1)
    }
    private data class Bounds(val left:Int,val top:Int,val right:Int,val bottom:Int){
        val width get()=right-left
        val height get()=bottom-top
        val pixels get()=width*height
        fun valid(w:Int,h:Int)=left in 0..w&&right in left..w&&top in 0..h&&bottom in top..h
    }
    private fun Reader.bounds()=i32().let{top->i32().let{left->i32().let{bottom->Bounds(left,top,i32(),bottom)}}}
    private data class MaskMeta(val bounds:Bounds,val outside:Int)
    private data class Channel(val id:Int,val length:Int)
    private data class Record(val bounds:Bounds,val channels:List<Channel>,val name:String,
        val blend:String,val opacity:Int,val visible:Boolean,val locked:Boolean,val divider:Int,val groupBlend:String,
        val mask:MaskMeta?,val transparencyProtected:Boolean,val clipping:Boolean,val layerId:Long?)

    private fun decodePlane(r:Reader,w:Int,h:Int):ByteArray {
        check(w in 0..MAX_SIDE&&h in 0..MAX_SIDE)
        val n=w*h
        val compression=r.u16()
        if(compression==0){check(r.remaining==n);return r.read(n)}
        if(compression==2||compression==3)return DrawingPsdCodec.inflatePlane(r.read(r.remaining),w,h,compression==3)
        check(compression==1,"Unsupported PSD layer channel compression.")
        val counts=IntArray(h){r.u16()}
        val out=ByteArray(n)
        for(y in 0 until h){
            val row=r.section(counts[y]);var x=0
            while(row.remaining>0){
                val code=row.byte().toByte().toInt()
                when{
                    code>=0->{val k=code+1;check(x+k<=w&&k<=row.remaining);row.read(k).copyInto(out,y*w+x);x+=k}
                    code>=-127->{val k=1-code;check(x+k<=w);val b=row.byte().toByte()
                        out.fill(b,y*w+x,y*w+x+k);x+=k}
                }
            }
            check(x==w,"PSD PackBits layer scanline is incomplete.")
        }
        check(r.remaining==0)
        return out
    }
    private fun readMask(r:Reader,layer:Bounds,w:Int,h:Int):MaskMeta?{
        val section=r.section(r.size())
        if(section.remaining==0)return null
        check(section.remaining==20,"Unsupported PSD vector/real/parameterized layer mask.")
        val b=section.bounds();val outside=section.byte();val flags=section.byte();section.skip(2)
        check(outside==0||outside==255,"Unsupported PSD mask default.")
        check(flags and 0xfe==0,"Disabled, inverted or parameterized PSD masks need Photoshop; no mask was discarded.")
        val absolute=if(flags and 1!=0)Bounds(b.left+layer.left,b.top+layer.top,b.right+layer.left,b.bottom+layer.top)else b
        check(absolute.valid(w,h)&&absolute.width>0&&absolute.height>0,"PSD layer mask extends beyond the supported canvas.")
        return MaskMeta(absolute,outside)
    }
    private fun readRecord(r:Reader,w:Int,h:Int):Record{
        val b=r.bounds();check(b.valid(w,h),"An off-canvas PSD layer is not supported without losing pixels.")
        val count=r.u16();check(count in 0..5,"Unsupported PSD layer channels.")
        val channels=List(count){Channel(r.i16(),r.size())}
        check(channels.map{it.id}.distinct().size==count&&channels.all{it.id in setOf(-2,-1,0,1,2)&&it.length>=2})
        check(r.text(4)=="8BIM")
        val rawBlend=r.text(4);val opacity=r.byte();val clipping=r.byte();check(clipping in 0..1,"Unknown PSD clipping flag.")
        val flags=r.byte();r.skip(1)
        val extra=r.section(r.size())
        val mask=readMask(extra,b,w,h)
        val ranges=extra.read(extra.size())
        check(ranges.size%4==0&&ranges.indices.all{i->(ranges[i].toInt() and 255)==if(i%4<2)0 else 255},
            "Custom PSD Blend If ranges cannot be preserved.")
        val n=extra.byte();var name=extra.text(n);extra.skip((4-(n+1)%4)%4)
        var layerId:Long?=null;var divider=0;var groupBlend=rawBlend;var lock=false;var alphaLock=false
        while(extra.remaining>=12){
            check(extra.text(4)=="8BIM","Invalid PSD additional layer information.")
            val key=extra.text(4);val len=extra.size();val part=extra.section(len)
            if(len%2!=0)extra.skip(1)
            when(key){
                "luni"->{val chars=part.size();check(chars<=120&&chars*2<=part.remaining,"PSD layer name is too long.")
                    name=String(part.read(chars*2),Charsets.UTF_16BE).trimEnd('\u0000')}
                "lsct","lsdk"->{divider=part.i32();check(divider in 0..3)
                    if(part.remaining>=8){check(part.text(4)=="8BIM");groupBlend=part.text(4)}
                    if(part.remaining>=4)check(part.i32()==0,"PSD scene groups are unsupported.")}
                "lspf"->{val protection=part.i32();val complete=protection==7||(protection and -8)==Int.MIN_VALUE;check(protection in 0..1||complete,"Other partial PSD layer locking cannot be preserved.");lock=complete;alphaLock=protection==1}
                "iOpa"->{check(part.byte()==255,"PSD fill opacity differing from layer opacity is unsupported.")}
                "lyid"->{check(part.remaining==4&&layerId==null,"Invalid PSD layer ID.");layerId=part.i32().toLong() and 0xffffffffL}
                "lclr","lnsr","fxrp","shmd","lyvr","clbl","infx","knko","lmgm","vmgm","tsly","lspc"->Unit
                else->throw IOException("PSD layer feature '$key' is unsupported; the original file remains unchanged.")
            }
        }
        check(extra.read(extra.remaining).all{it==0.toByte()})
        check(name.length<=120,"PSD layer name is too long.")
        val blend=byKey[rawBlend] ?: if(divider!=0&&rawBlend=="pass")"normal" else throw IOException("Unsupported PSD blend mode '$rawBlend'.")
        return Record(b,channels,name.ifBlank{"Layer"},blend,opacity,flags and 2==0,lock,divider,groupBlend,mask,alphaLock||flags and 1!=0,clipping==1,layerId)
    }
    fun decode(bytes:ByteArray):DrawingLayeredPsd {
        check(bytes.size in 26..MAX_BYTES,"PSD file exceeds the bounded 32 MB limit.")
        val r=Reader(bytes)
        check(r.text(4)=="8BPS","Not a Photoshop PSD file.")
        check(r.u16()==1,"Only PSD version 1 is supported.")
        check(r.read(6).all{it==0.toByte()})
        val channels=r.u16();val h=r.size();val w=r.size();val depth=r.u16();val mode=r.u16()
        check(channels in 3..4&&depth==8&&mode==3,"Layered PSD requires 8-bit RGB/RGBA.")
        check(validCanvas(w,h),"PSD canvas exceeds 4096 pixels per side or six megapixels.")
        r.skip(r.size());r.skip(r.size())
        val outer=r.section(r.size())
        if(outer.remaining==0)return flattened(bytes,w,h)
        val sectionLength=outer.size();val layers=outer.section(sectionLength)
        if(layers.remaining==0)return flattened(bytes,w,h)
        // An embedded raw composite, if present, must have the declared
        // dimensions. Guard against accepting a falsified header solely
        // because all of the separately positioned layer records fit inside.
        if(r.remaining>0){val mergedCompression=r.u16();if(mergedCompression==0&&r.remaining>0)check(r.remaining.toLong()==w.toLong()*h*channels,"PSD raw composite dimensions are inconsistent.")}
        val count=abs(layers.i16());check(count in 1..72,"PSD layer/group count exceeds supported limits.")
        val records=List(count){readRecord(layers,w,h)}
        var pixelBudget=0L
        val decoded=records.map { record->
            pixelBudget+=record.bounds.pixels.toLong()+(record.mask?.bounds?.pixels?:0)
            check(pixelBudget<=MAX_PIXELS,"PSD layers exceed the bounded pixel budget.")
            val plane=HashMap<Int,ByteArray>()
            for(c in record.channels){
                val box=if(c.id==-2)record.mask?.bounds ?: throw IOException("PSD mask channel has no mask bounds.") else record.bounds
                plane[c.id]=decodePlane(layers.section(c.length),box.width,box.height)
            }
            val raster=if(record.divider!=0||record.bounds.pixels==0)null else{
                check(listOf(0,1,2).all{plane.containsKey(it)},"PSD layer has missing RGB channels.")
                val n=record.bounds.pixels;val rgba=ByteArray(n*4)
                for(i in 0 until n){rgba[i*4]=plane.getValue(0)[i];rgba[i*4+1]=plane.getValue(1)[i];rgba[i*4+2]=plane.getValue(2)[i];rgba[i*4+3]=plane[-1]?.get(i)?:255.toByte()}
                DrawingRgbaRaster(record.bounds.width,record.bounds.height,rgba)
            }
            val mask=record.mask?.let{m->
                val data=plane[-2] ?: throw IOException("PSD user mask data is missing.")
                DrawingPsdMask(m.bounds.left,m.bounds.top,m.bounds.width,m.bounds.height,data,m.outside)
            }
            Pair(raster,mask)
        }
        // Some real writers round layer info to four bytes, others to two.
        check((layers.remaining==0||(layers.remaining<=1&&sectionLength%2==0)||(layers.remaining<=3&&sectionLength%4==0))&&layers.read(layers.remaining).all{it==0.toByte()},"Nonzero or oversized PSD layer-section padding.")
        if(outer.remaining>=4)check(outer.size()==0,"PSD global layer masks are not supported.")
        check(outer.read(outer.remaining).all{it==0.toByte()},"Unsupported PSD global layer information.")
        val countPixels=records.count{it.divider==0};check(countPixels in 1..24)
        val reserved=records.mapNotNull{it.layerId?.takeIf{v->v!=0L}}.toSet();var next=1L
        fun synthetic():Long{while(next in reserved)next++;return next++}
        val stack=mutableListOf<Pair<DrawingPsdGroup,MutableList<DrawingPsdNode>>>();val root=mutableListOf<DrawingPsdNode>();val output=ArrayList<DrawingPsdLayer>()
        fun put(n:DrawingPsdNode){(stack.lastOrNull()?.second?:root).add(n)}
        for(i in records.indices.reversed()){
            val rec=records[i];val(raster,mask)=decoded[i]
            when(rec.divider){
                1,2->{check(stack.size<12&&!rec.clipping&&(!rec.transparencyProtected||rec.locked)&&mask==null&&rec.mask==null&&rec.bounds.pixels==0,
                    "PSD group masks, clipping, partial locks and painted folders cannot be represented.")
                    val blend=if(rec.groupBlend=="pass")"pass" else byKey[rec.groupBlend]?:throw IOException("Unsupported PSD group blend.")
                    val id=rec.layerId?.takeIf{it!=0L}?:synthetic()
                    stack.add(DrawingPsdGroup(id,rec.name,rec.visible,rec.locked,rec.opacity,blend,rec.divider==1) to mutableListOf())}
                3->{check(stack.isNotEmpty()&&mask==null&&rec.mask==null&&rec.bounds.pixels==0,"Unmatched or masked PSD section divider.")
                    val(g,items)=stack.removeAt(stack.lastIndex);put(DrawingPsdNode(folder=g,children=items.asReversed().toList()))}
                else->{put(DrawingPsdNode(layer=countPixels-1-output.size))
                    output.add(DrawingPsdLayer(rec.name,rec.bounds.left,rec.bounds.top,raster,rec.visible,rec.locked,rec.opacity,rec.blend,stack.map{it.first.name},mask,rec.clipping,rec.transparencyProtected&&!rec.locked))}
            }
        }
        check(stack.isEmpty(),"Unbalanced PSD groups.");val bottom=output.asReversed().toList();val tree=root.asReversed().toList()
        validateTree(tree,bottom);return DrawingLayeredPsd(w,h,bottom,tree=tree)
    }
    private fun validateTree(nodes:List<DrawingPsdNode>,layers:List<DrawingPsdLayer>){
        var index=0;val ids=hashSetOf<Long>()
        fun visit(items:List<DrawingPsdNode>,depth:Int){check(depth<=12);var base=false
            for(node in items){val g=node.folder;if(g!=null){
                check(node.layer==null&&ids.add(g.id)&&g.id in 1..0xffffffffL&&g.name.length in 1..120&&g.name.isNotBlank()&&g.opacity in 0..255&&(g.blendMode=="pass"||g.blendMode in blendKeys),"Invalid/duplicate PSD group identity or paint.")
                visit(node.children,depth+1);base=true
            }else{check(node.children.isEmpty()&&node.layer==index&&index<layers.size,"PSD tree must use each pixel layer once, in stacking order.")
                val l=layers[index++];check(!l.locked||!l.alphaLock);check(!l.clipping||base,"PSD clipping crosses a folder boundary or lacks its own sibling base.");if(!l.clipping)base=true}}
        };visit(nodes,0);check(index==layers.size)
    }
    /** Preflight the real editable source hierarchy BEFORE adding optional synthetic PSD paper.
     * Otherwise an orphan clip after deleting/reordering the base could silently bind to paper. */
    fun validatedSourceLayers(document:DrawingDocument):List<DrawingLayer>{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty()
        fun flatten(nodes:List<AdvancedLayerNode>):List<DrawingLayer> = nodes.flatMap{node->node.layerId?.let{id->listOf(frame.layers.first{it.id==id})}?:flatten(node.children)}
        val ordered=flatten(AdvancedLayerTree.nodes(frame));check(ordered.size==frame.layers.size,"The drawing's layer hierarchy is invalid.")
        if(folders.isNotEmpty()){sourceTree(document,ordered,0);return ordered}
        validateClips(ordered.map{l->DrawingPsdLayer(l.name,groups=if(l.folderId!=null)AdvancedLayerTree.ancestors(l.folderId,folders).asReversed().map{it.name}else if(l.group.isBlank())emptyList()else l.group.split(" / "),locked=l.locked,clipping=l.clippingMask==true,alphaLock=l.alphaLock==true)})
        return ordered
    }
    private const val ID_PREFIX="00000000-0000-4000-8000-0000"
    private fun nativeId(id:Long)=ID_PREFIX+id.toString(16).padStart(8,'0')
    /** Preserve standard Photoshop lyid where available. Arbitrary native UUIDs map
     * deterministically to unique nonzero 32-bit PSD IDs; never merge by title. */
    fun sourceTree(document:DrawingDocument,ordered:List<DrawingLayer>,paper:Int):List<DrawingPsdNode>?{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty();if(folders.isEmpty())return null
        check(paper in 0..1);val taken=hashSetOf<Long>();val idMap=hashMapOf<String,Long>()
        for(f in folders.sortedBy{it.id}){if(f.id.startsWith(ID_PREFIX)){val k=f.id.takeLast(8).toLong(16);if(k!=0L&&taken.add(k))idMap[f.id]=k}}
        for(f in folders.sortedBy{it.id})if(f.id !in idMap){var v=2166136261L;for(c in f.id)v=((v xor c.code.toLong())*16777619L) and 0xffffffffL
            while(v==0L||!taken.add(v))v=(v+1) and 0xffffffffL;idMap[f.id]=v}
        val by=folders.associateBy{it.id};val pos=ordered.mapIndexed{i,l->l.id to i+paper}.toMap()
        fun visit(nodes:List<AdvancedLayerNode>):List<DrawingPsdNode> = nodes.map{n->
            n.layerId?.let{id->val l=ordered[pos.getValue(id)-paper];check(l.folderId!=null||l.group.isEmpty(),"Mixed legacy path-only groups and native folders need conversion before PSD export.");DrawingPsdNode(layer=pos.getValue(id))}
            ?:by.getValue(n.folderId!!).let{f->DrawingPsdNode(folder=DrawingPsdGroup(idMap.getValue(f.id),f.name,f.visible,f.locked,kotlin.math.floor(f.opacity*255+.5).toInt(),f.blendMode,f.collapsed!=true),children=visit(n.children))}}
        val tree=(if(paper==1)listOf(DrawingPsdNode(layer=0))else emptyList())+visit(AdvancedLayerTree.nodes(frame))
        val meta=(if(paper==1)listOf(DrawingPsdLayer("Canvas paper"))else emptyList())+ordered.map{l->DrawingPsdLayer(l.name,locked=l.locked,alphaLock=l.alphaLock==true,clipping=l.clippingMask==true)}
        validateTree(tree,meta);return tree
    }
    data class ImportedFolderPlan(val folders:List<AdvancedLayerFolder>,val parents:List<String?>)
    fun importFolders(doc:DrawingLayeredPsd):ImportedFolderPlan{
        val roots=doc.tree.orEmpty();val folders=mutableListOf<AdvancedLayerFolder>();val parents=MutableList<String?>(doc.layers.size){null};var leaves=0
        val all=mutableListOf<DrawingPsdGroup>();var legacy=false;var ambiguous=false;val paths=hashSetOf<List<String>>()
        fun normalChildren(items:List<DrawingPsdNode>):Boolean=items.all{n->val f=n.folder;if(f==null)doc.layers[n.layer!!].blendMode=="normal" else f.blendMode=="normal"||(f.blendMode=="pass"&&normalChildren(n.children))}
        fun visit(items:List<DrawingPsdNode>,parent:String?,names:List<String>){for(n in items){val f=n.folder;if(f==null){parents[n.layer!!]=parent;leaves++;continue}
            all+=f;val path=names+f.name;val id=nativeId(f.id);if(!paths.add(path)||n.children.isEmpty())ambiguous=true
            check(path.size<=8&&'/' !in f.name&&folders.size<24,"PSD group hierarchy exceeds editable folder limits.")
            if(f.blendMode=="pass"&&(!normalChildren(n.children)||f.opacity!=255))legacy=true
            folders+=AdvancedLayerFolder(id=id,name=f.name,parentId=parent,visible=f.visible,locked=f.locked,opacity=f.opacity/255.0,blendMode=if(f.blendMode=="pass")"normal"else f.blendMode,order=leaves,collapsed=if(f.expanded)null else true)
            visit(n.children,id,path)}}
        visit(roots,null,emptyList())
        if(legacy){check(!ambiguous&&all.all{it.expanded&&it.blendMode=="pass"&&it.visible&&!it.locked&&it.opacity==255},"Backdrop-dependent pass-through groups with isolated peers, metadata or duplicate names cannot be preserved. Use GDRAW or flatten in the source editor.")
            return ImportedFolderPlan(emptyList(),List(doc.layers.size){null})}
        return ImportedFolderPlan(folders,parents)
    }
    private fun validateClips(layers:List<DrawingPsdLayer>){
        val seen=HashSet<List<String>>();var open=emptyList<String>()
        for(l in layers){var common=0;while(common<minOf(open.size,l.groups.size)&&open[common]==l.groups[common])common++;for(n in common+1..l.groups.size)check(seen.add(l.groups.take(n)),"Non-contiguous duplicate PSD group paths cannot be preserved.");open=l.groups}
        for(i in layers.indices){val l=layers[i];check(!l.locked||!l.alphaLock,"PSD full-lock already includes transparency protection.");if(!l.clipping)continue
            var base=i-1;while(base>=0&&layers[base].clipping&&layers[base].groups==l.groups)base--
            check(base>=0&&!layers[base].clipping&&layers[base].groups==l.groups,"PSD clipping crosses a group boundary or has no base layer.")}
    }
    private fun flattened(bytes:ByteArray,w:Int,h:Int):DrawingLayeredPsd{
        val raster=DrawingPsdCodec.decode(bytes)
        check(raster.width==w&&raster.height==h)
        return DrawingLayeredPsd(w,h,listOf(DrawingPsdLayer("Background",raster=raster)),raster)
    }
    private data class EncRecord(val layer:DrawingPsdLayer,val divider:Int=0,val folder:DrawingPsdGroup?=null)
    private fun records(layers:List<DrawingPsdLayer>,tree:List<DrawingPsdNode>?):List<EncRecord>{
        if(tree!=null){validateTree(tree,layers);val rows=mutableListOf<EncRecord>();fun visit(items:List<DrawingPsdNode>){for(n in items){val g=n.folder
            if(g==null)rows.add(EncRecord(layers[n.layer!!]))else{rows.add(EncRecord(DrawingPsdLayer("</Layer group>"),3));visit(n.children)
                rows.add(EncRecord(DrawingPsdLayer(g.name,visible=g.visible,locked=g.locked,opacity=g.opacity,blendMode=if(g.blendMode=="pass")"normal"else g.blendMode),if(g.expanded)1 else 2,g))}}}
            visit(tree);return rows}
        validateClips(layers);var serial=0L
        fun close(name:String)=EncRecord(DrawingPsdLayer(name),1,DrawingPsdGroup(++serial,name,blendMode="pass"))

        val result=ArrayList<EncRecord>();var current=emptyList<String>()
        for(l in layers){
            var same=0;while(same<minOf(current.size,l.groups.size)&&current[same]==l.groups[same])same++
            for(i in current.lastIndex downTo same)result.add(close(current[i]))
            for(i in same until l.groups.size)result.add(EncRecord(DrawingPsdLayer("</Layer group>"),3))
            current=l.groups;result.add(EncRecord(l))
        }
        for(i in current.indices.reversed())result.add(close(current[i]))
        return result
    }
    private fun build(block:DataOutputStream.()->Unit):ByteArray=ByteArrayOutputStream().also{out->DataOutputStream(out).use{it.block()}}.toByteArray()
    private fun DataOutputStream.box(b:Bounds){writeInt(b.top);writeInt(b.left);writeInt(b.bottom);writeInt(b.right)}
    private fun DataOutputStream.block(bytes:ByteArray){writeInt(bytes.size);write(bytes)}
    private fun DataOutputStream.tag(key:String,payload:ByteArray){writeBytes("8BIM");writeBytes(key);block(payload);if(payload.size%2!=0)writeByte(0)}
    private fun DataOutputStream.name(value:String){
        val ascii=value.map{if(it.code in 32..126)it else '?'}.joinToString("").toByteArray(Charsets.US_ASCII)
        writeByte(ascii.size);write(ascii);repeat((4-(ascii.size+1)%4)%4){writeByte(0)}
    }
    fun encode(doc:DrawingLayeredPsd):ByteArray{
        val w=doc.width;val h=doc.height
        check(validCanvas(w,h)&&doc.layers.size in 1..24,"PSD scope needs 1–24 layers, up to 4096 pixels per side and six megapixels.")
        val merged=doc.composite ?: throw IOException("Actual merged artwork is required for PSD export.")
        check(merged.isValid&&merged.width==w&&merged.height==h)
        var pixels=0L
        for(l in doc.layers){
            check(l.name.length in 1..120&&l.groups.size<=12&&l.groups.all{it.length in 1..120}&&l.opacity in 0..255&&blendKeys.containsKey(l.blendMode))
            l.raster?.let{r->check(r.isValid&&Bounds(l.left,l.top,l.left+r.width,l.top+r.height).valid(w,h));pixels+=r.width.toLong()*r.height}
            l.mask?.let{m->check(m.width>0&&m.height>0&&Bounds(m.left,m.top,m.left+m.width,m.top+m.height).valid(w,h)&&m.values.size==m.width*m.height&&(m.outside==0||m.outside==255));pixels+=m.width.toLong()*m.height}
        }
        check(pixels<=MAX_PIXELS,"Layered PSD exceeds the bounded pixel budget; reduce layers or canvas size.")
        val flat=records(doc.layers,doc.tree);check(flat.size<=72,"PSD has too many group boundaries.")
        // PSD's merged alpha is signalled by the negative layer count.
        val rgba=merged.rgba;val transparent=(3 until rgba.size step 4).any{(rgba[it].toInt() and 255)<255}
        val count=if(transparent)4 else 3
        val layerInfo=build{
            writeShort(if(transparent)-flat.size else flat.size)
            for(rec in flat){
                val l=rec.layer;val r=l.raster
                val b=Bounds(l.left,l.top,l.left+(r?.width?:0),l.top+(r?.height?:0))
                box(b);val planeSize=b.pixels
                writeShort(if(l.mask==null)4 else 5)
                for(id in listOf(-1,0,1,2)){writeShort(id);writeInt(2+planeSize)}
                l.mask?.let{m->writeShort(-2);writeInt(2+m.values.size)}
                writeBytes("8BIM");writeBytes(blendKeys.getValue(l.blendMode));writeByte(l.opacity);writeByte(if(l.clipping)1 else 0)
                writeByte((if(l.visible)0 else 2) or (if(l.locked||l.alphaLock)1 else 0));writeByte(0)
                val extra=build{
                    if(l.mask==null)writeInt(0)else{
                        val m=l.mask;writeInt(20);box(Bounds(m.left,m.top,m.left+m.width,m.top+m.height));writeByte(m.outside);writeByte(0);writeShort(0)
                    }
                    writeInt(0);name(l.name)
                    tag("luni",build{writeInt(l.name.length);write(l.name.toByteArray(Charsets.UTF_16BE))})
                    if(l.locked||l.alphaLock)tag("lspf",build{writeInt(if(l.locked&&rec.folder!=null)Int.MIN_VALUE else if(l.locked)7 else 1)})
                    rec.folder?.let{g->tag("lyid",build{writeInt(g.id.toInt())})}
                    if(rec.divider!=0)tag("lsct",build{writeInt(rec.divider);rec.folder?.let{g->writeBytes("8BIM");writeBytes(if(g.blendMode=="pass")"pass"else blendKeys.getValue(g.blendMode));writeInt(0)}})
                }
                block(extra)
            }
            for(rec in flat){
                val l=rec.layer;val r=l.raster;val n=(r?.width?:0)*(r?.height?:0)
                for(channel in listOf(3,0,1,2)){writeShort(0)
                    if(r!=null){val plane=ByteArray(n){i->r.rgba[i*4+channel]};write(plane)}}
                l.mask?.let{writeShort(0);write(it.values)}
            }
        }.let{if(it.size%2==0)it else it+byteArrayOf(0)}
        val output=build{
            writeBytes("8BPS");writeShort(1);write(ByteArray(6));writeShort(count);writeInt(h);writeInt(w);writeShort(8);writeShort(3)
            writeInt(0);writeInt(0)
            block(build{block(layerInfo);writeInt(0)})
            writeShort(0)
            for(c in 0 until count){
                val plane=ByteArray(w*h){i->
                    val a=rgba[i*4+3].toInt() and 255
                    if(c==3) a.toByte() else{
                        val v=rgba[i*4+c].toInt() and 255
                        (if(transparent)(v*a+255*(255-a)+127)/255 else v).toByte()
                    }
                };write(plane)
            }
        }
        check(output.size<=MAX_BYTES,"Layered PSD output exceeds 32 MB; reduce layer pixels.")
        return output
    }
}
