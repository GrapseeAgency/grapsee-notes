package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Color
import kotlin.math.*

/** Bounded local OBJ geometry rendered to a real 2D image, not an editable
 * scene or external material/texture loader. */
internal object AdvancedObjPreview{
    private data class V(val x:Double,val y:Double,val z:Double){
        operator fun minus(b:V)=V(x-b.x,y-b.y,z-b.z)
        fun cross(b:V)=V(y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x)
    }
    fun decode(bytes:ByteArray,side:Int=1024):Bitmap{
        require(bytes.size in 1..2*1024*1024&&side in 64..1536)
        val text=Charsets.UTF_8.newDecoder().onMalformedInput(java.nio.charset.CodingErrorAction.REPORT).decode(java.nio.ByteBuffer.wrap(bytes)).toString()
        val vertices=ArrayList<V>();val triangles=ArrayList<IntArray>()
        for(line in text.lineSequence()){
            val clean=line.substringBefore('#').trim();if(clean.isEmpty())continue;val p=clean.split(Regex("\\s+"))
            when(p[0]){
                "v"->{require(p.size==4&&vertices.size<15000){"OBJ vertex limit or unsupported vertex data."};val n=p.drop(1).map{it.toDouble()};require(n.all{it.isFinite()&&abs(it)<=1e9});vertices.add(V(n[0],n[1],n[2]))}
                "f"->{require(p.size in 4..33){"OBJ supports faces of 3–32 vertices."}
                    val ids=p.drop(1).map{val id=it.substringBefore('/').toInt();require(id!=0);(if(id>0)id-1 else vertices.size+id).also{idx->require(idx in vertices.indices)}}
                    for(i in 1 until ids.lastIndex){require(triangles.size<30000){"OBJ triangle limit."};triangles.add(intArrayOf(ids[0],ids[i],ids[i+1]))}}
                "o","g","s","vn","vt"->Unit
                else->error("Unsupported OBJ directive: ${p[0].take(32)}. External materials and texture files are not loaded.")
            }
        }
        require(vertices.size>=3&&triangles.isNotEmpty()){"OBJ has no polygon faces."}
        val yaw=35*PI/180;val pitch=25*PI/180
        val rotated=vertices.map{v->val x=v.x*cos(yaw)+v.z*sin(yaw);val z=-v.x*sin(yaw)+v.z*cos(yaw);V(x,v.y*cos(pitch)-z*sin(pitch),v.y*sin(pitch)+z*cos(pitch))}
        val loX=rotated.minOf{it.x};val loY=rotated.minOf{it.y};val hiX=rotated.maxOf{it.x};val hiY=rotated.maxOf{it.y}
        val scale=side*.86/max(hiX-loX,hiY-loY).also{require(it>1e-9)}
        val result=Bitmap.createBitmap(side,side,Bitmap.Config.ARGB_8888);val c=Canvas(result);val paint=Paint(Paint.ANTI_ALIAS_FLAG)
        try{for(t in triangles.sortedBy{ids->ids.sumOf{rotated[it].z}/3}){
            val a=rotated[t[0]];val b=rotated[t[1]];val d=rotated[t[2]];val normal=(b-a).cross(d-a)
            val len=sqrt(normal.x*normal.x+normal.y*normal.y+normal.z*normal.z);if(len<1e-12)continue
            val light=(.35+.65*abs((normal.x*.32+normal.y*.53+normal.z*.78)/len).coerceIn(0.0,1.0))
            paint.color=Color.rgb((185*light).toInt(),(190*light).toInt(),(201*light).toInt())
            val path=Path().apply{moveTo(((a.x-(loX+hiX)/2)*scale+side/2).toFloat(),((-(a.y-(loY+hiY)/2))*scale+side/2).toFloat())
                for(v in listOf(b,d))lineTo(((v.x-(loX+hiX)/2)*scale+side/2).toFloat(),((-(v.y-(loY+hiY)/2))*scale+side/2).toFloat());close()}
            c.drawPath(path,paint)
        };return result}catch(t:Throwable){result.recycle();throw t}
    }
}
