package com.grapsee.notes

import java.util.Base64
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.PI
import kotlin.math.hypot

/** Disposable reference-state data through genuine drawing model APIs.
 * No existing notebook, screenshot, UI backplate, canned renderer or hidden
 * app fixture hooks. Art is the authorized separate original illustration. */
internal object PaperDrawingNativeFixture {
    val ids=(1..20).filter{it!=6}.map{"11.%02d".format(java.util.Locale.ROOT,it)}
    private fun image(bytes:ByteArray,left:Double=0.0,top:Double=0.0,right:Double=1.0,bottom:Double=1.0)=DrawingObject(
        kind="image",toolId="import.image",points=listOf(DrawingPoint(left,top),DrawingPoint(right,bottom)),
        imageBase64=Base64.getEncoder().encodeToString(bytes))
    private fun point(x:Double,y:Double)=GeometryPoint((x-83)*2,(y-74)*2)
    private fun path(e:DrawingEngine,d:String,fill:String?,stroke:String?,width:Double,m:DoubleArray=doubleArrayOf(1.0,0.0,0.0,1.0,0.0,0.0)){
        fun map(v:GeometryPoint)=point(m[0]*v.x+m[2]*v.y+m[4],m[1]*v.x+m[3]*v.y+m[5])
        val parsed=EditableSvgCurves.parse(d)
        val actual=GeometryRegion(parsed.contours.map{c->c.copy(nodes=c.nodes.map{n->n.copy(point=map(n.point),incoming=n.incoming?.let(::map),outgoing=n.outgoing?.let(::map))})})
        check(e.insertAdvancedVector(actual,AdvancedVectorStyle(fillColor=fill,strokeColor=stroke,strokeWidth=(width*2*hypot(m[0],m[1])).coerceAtLeast(.5))))
    }
    // Exact source cubic geometry of the approved petal, split into three
    // equivalent editable segments instead of a reconstructed raster.
    private data class C(val a:GeometryPoint,val b:GeometryPoint,val c:GeometryPoint,val d:GeometryPoint){
        fun split(t:Double):Pair<C,C>{fun lerp(p:GeometryPoint,q:GeometryPoint)=p+(q-p)*t
            val p=lerp(a,b);val q=lerp(b,c);val r=lerp(c,d);val s=lerp(p,q);val u=lerp(q,r);val v=lerp(s,u)
            return C(a,p,s,v) to C(v,u,r,d)}
    }
    private fun flower(e:DrawingEngine,dark:Boolean){
        val mat=doubleArrayOf(1.19,0.0,0.0,1.19,331.0,200.0)
        path(e,"M0 12Q-12 57 -4 118",null,"#477B59",4.7,mat)
        // Both leaf contours retain genuine editable curved boundaries.
        path(e,"M-8 99Q-67 84 -76 41Q-29 44 -8 99Z M-6 90 Q8 41 69 52 Q51 85 -6 90Z","#71AF78","#34684D",1.5,mat)
        path(e,"M-8 99L-64 53 M-6 90Q19 67 56 56",null,"#35745A",1.5,mat)
        val cubic=C(GeometryPoint(0.0,0.0),GeometryPoint(-64.0,-99.0),GeometryPoint(64.0,-99.0),GeometryPoint(0.0,0.0))
        val (a,rest)=cubic.split(1.0/3);val (b,c)=rest.split(.5);val seg=listOf(a,b,c)
        for(i in 0..7){val angle=i*PI/4;val co=cos(angle)*1.19;val si=sin(angle)*1.19
            fun map(p:GeometryPoint)=point(co*p.x-si*p.y+331,si*p.x+co*p.y+200)
            val nodes=seg.mapIndexed{j,s->GeometryNode(map(s.a),incoming=map(seg[(j+2)%3].c),outgoing=map(s.b),mode="smooth")}
            check(e.insertAdvancedVector(GeometryRegion(listOf(GeometryPath(nodes,true))),AdvancedVectorStyle(fillColor="#FFF4CE",strokeColor="#DC9344",strokeWidth=3.094)))
            path(e,"M0 -20 L0 -59",null,"#E8BE75",1.0,doubleArrayOf(co,si,-si,co,331.0,200.0))
        }
        val centre=point(331.0,200.0);val radius=20.0*1.19*2
        check(e.insertAdvancedVector(GeometryRegion(listOf(DrawingGeometry.shape("ellipse",GeometryRect(centre.x-radius,centre.y-radius,radius*2,radius*2)))),
            AdvancedVectorStyle(fillColor="#FFBA2D",strokeColor="#DC8737",strokeWidth=1.6*1.19*2)))
        // The measured upper petal has a genuine separate open editable
        // outline. The actual split midpoint owns mirrored tangent handles;
        // all eight underlying filled petals remain editable actual art.
        val (left,right)=cubic.split(.5)
        fun top(v:GeometryPoint)=point(v.x*1.19+331,v.y*1.19+200)
        val overlay=GeometryPath(listOf(
            GeometryNode(top(left.a),outgoing=top(left.b)),
            GeometryNode(top(right.a),incoming=top(left.c),outgoing=top(right.b),mode="symmetric"),
            GeometryNode(top(right.d),incoming=top(right.c))),false)
        check(e.insertAdvancedVector(GeometryRegion(listOf(overlay)),AdvancedVectorStyle(
            fillColor=null,strokeColor=if(dark)"#7639E6"else"#6A23DA",strokeWidth=2.0*1.19*2)))
        check(e.setAdvancedGuideState(AdvancedGuideState(mode="none",snapObjects=false)))
    }
    private fun graph(e:DrawingEngine){
        fun n(id:String,title:String,x:Double,y:Double,w:Double,h:Double,colour:String,root:Boolean=false):GeometryDiagramNode{
            val p=point(x,y)
            return GeometryDiagramNode(id,title,GeometryRect(p.x,p.y,w*2,h*2),paint=AdvancedDiagramNodePaint(
                fillColor=if(root)colour else "#FFFFFF",strokeColor=colour,textColor=if(root)"#FFFFFF" else "#181434",cornerRadius=26.0,bold=true))
        }
        val nodes=listOf(n("root","My notebook",260.0,185.0,148.0,50.0,"#6923DA",true),
            n("folders","Folders",111.0,112.0,114.0,42.0,"#507BBB"),n("checklists","Checklists",111.0,266.0,114.0,42.0,"#348A78"),
            n("templates","Templates",441.0,112.0,114.0,42.0,"#BE6D44"),n("sketches","Sketches",441.0,266.0,114.0,42.0,"#AC5894"))
        val colours=listOf("#507BBB","#348A78","#BE6D44","#AC5894")
        val edges=nodes.drop(1).mapIndexed{i,node->GeometryDiagramEdge("edge-$i","root",node.id,"curve","none",AdvancedDiagramEdgePaint(color=colours[i]))}
        check(e.setAdvancedDiagramGraph(GeometryDiagramGraph(nodes,edges,"concept-map","root"),AdvancedDiagramStyle(fontFamily="sans",fontSize=23.0,strokeWidth=2.8,cornerRadius=26.0)))
    }
    private fun artwork(e:DrawingEngine,asset:(String)->ByteArray,file:String){check(e.insertObjects(listOf(image(asset(file)))))}
    fun document(id:String,dark:Boolean,asset:(String)->ByteArray):DrawingDocument {
        require(id in ids)
        val blank=paperDrawingDocument(dark)
        val artPaper=blank.copy(width=1004,height=564,background=if(dark&&id in setOf("11.08","11.09","11.11"))"#1C1B30"else if(dark)"#19192A"else "#FFFFFF")
        val doc=when(id){
            "11.01","11.02","11.03","11.04","11.07","11.17","11.20"->blank
            "11.12"->artPaper.copy(width=2400,height=1600,background="#FFF7E2",resolutionDpi=300,transparentPaper=false,
                paperTexture=true,advancedPaperSurface=AdvancedPaperSurface.Textured.id)
            "11.18","11.19"->artPaper.copy(title="A river in bloom",width=1920,height=1080,background="#FFFFFF")
            else->artPaper
        }
        val e=DrawingEngine(doc)
        when(id){
            "11.03","11.04"->{check(e.selectAdvancedBrush("advanced.paper-studio-pen"));if(id=="11.03"&&"advanced.paper-studio-pen" !in e.advancedBrushState.favorites)check(e.toggleAdvancedBrushFavorite("advanced.paper-studio-pen"))}
            "11.05"->artwork(e,asset,"paper-drawing-qa-bird.png")
            "11.07"->listOf("#C7B9D5","#243A61","#F78579","#F2AF35","#46B4AF","#6923DA").forEach{check(e.setAdvancedForeground(it))}
            "11.08"->{
                val ink=if(dark)"#BA9CFF"else"#6923DA"
                path(e,"M335 110 L425 162 L425 267 L335 319 L245 267 L245 162Z",if(dark)"#342554"else"#EEE6FF",ink,2.0)
                path(e,"M245 162L335 215L425 162 M335 215V319",null,ink,2.0)
                path(e,"M335 110V215 M245 267L425 162 M245 162L425 267",null,ink,.65)
                check(e.setAdvancedGuideState(AdvancedGuideState(mode="square",spacingX=42.0,spacingY=42.0,color=if(dark)"#36344C"else"#DFD9DF",opacity=1.0,gridSnap=true)))
            }
            "11.09"->flower(e,dark)
            "11.10"->{check(e.insertObjects(listOf(image(asset("paper-drawing-qa-cat.png"),.247,.18,.753,.826))))}
            "11.11"->{
                val ink=if(dark)"#BA9CFF"else"#6923DA"
                path(e,"M341 99L221 147.83116883116884 L221 255.46753246753246 L341 323Z",if(dark)"#342554"else"#EEE6FF",ink,2.0)
                path(e,"M341 99L469 154.96279069767442 L469 245.6046511627907 L341 323Z",if(dark)"#563894"else"#D8C8FF",ink,2.0)
                path(e,"M221 255.46753246753246 L359.7459554000875 229.59554000874505 L469 245.6046511627907",null,ink,1.0)
                check(e.setAdvancedGuideState(AdvancedGuideState(mode="perspective",spacingX=50.0,spacingY=50.0,color=if(dark)"#646492"else"#B6B6E4",opacity=.4,guideSnap=true,perspectiveKind="two",vanishingPoints=listOf(GeometryPoint(27.0/502,119.0/282),GeometryPoint(473.0/502,119.0/282)),horizon=true)))
            }
            "11.13"->{
                artwork(e,asset,"paper-drawing-qa-text-scene.png")
                // Actual editable centered Caveat text on the genuine supplied
                // illustration. Match the measured baseline and affine type
                // scale, never substitute a flattened reference raster.
                val anchor=GeometryPoint(486.081856,237.5354544)
                check(e.insertAdvancedText("A river in bloom",anchor,
                    AdvancedTextStyle(family="caveat",weight=700,fontSize=51.0,alignment="center",tracking=-1.785,fillColor="#FFFDF4")))
                check(e.transformAdvancedSelection(scaleX=2.0,scaleY=2.0,rotation=-3.55,pivot=anchor))
            }
            "11.15"->artwork(e,asset,"paper-drawing-qa-bird.png")
            "11.16"->graph(e)
            "11.17"->check(e.setAdvancedInputSettings(AdvancedInputSettings(pressureCurve=listOf(0.0,.68,.87,1.0),tiltEnabled=true,palmRejection=true,pressureEnabled=true,pencilDoubleTap="eraser",drawingHand="right")))
            "11.18","11.19"->{
                val bytes=asset(if(id=="11.18")"paper-drawing-qa-animation-scene.jpg" else "paper-drawing-qa-transfer-scene.jpg")
                repeat(8){index->if(index>0)check(e.addFrame("Frame ${index+1}"));check(e.insertObjects(listOf(image(bytes))))}
                check(e.selectFrame(e.document.frames[3].id))
                check(e.setAdvancedAnimationState(paperTimelineFromFrames(e.document)))
            }
            "11.20"->{
                fun save(name:String,profile:String,ink:String,size:Double,opacity:Double){
                    check(e.selectAdvancedBrush(profile,includeColor=true))
                    check(e.updateAdvancedBrushSettings(e.advancedBrushState.selectedProfile.settings.copy(size=size,opacity=opacity)))
                    e.setBrush(color=ink);check(e.saveAdvancedBrush(name,true,includeColor=true))
                }
                save("Botanical ink","advanced.paper-studio-pen","#1A8976",5.0,.9)
                save("Pencil study","advanced.studio-pencil","#4A4658",4.0,1.0)
                save("Felt lettering","advanced.paper-felt-pen","#6923DA",7.0,.9)
                save("Dry charcoal","advanced.charcoal-stick","#181434",12.0,.8)
                val botanical=e.advancedBrushState.custom.single{it.name=="Botanical ink"}
                check(botanical.presetColor=="#1A8976"&&botanical.sourceBrushId=="advanced.paper-studio-pen")
                check(e.selectAdvancedBrush(botanical.id,includeColor=true))
            }
        }
        check(e.document.isValid())
        check(DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document))==e.document)
        return e.document
    }
}
