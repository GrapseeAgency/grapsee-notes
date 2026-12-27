package com.grapsee.notes
import kotlin.math.*
/** Real bounded straight ARGB inverse sampling with premultiplied-alpha-correct interpolation. */
object AdvancedRasterWarp{
    private const val EPS=1e-8
    private fun bounds(p:IntArray,w:Int,h:Int,ow:Int,oh:Int){require(w in 1..2048&&h in 1..2048&&ow in 1..2048&&oh in 1..2048&&p.size==w*h){"Warp requires a raster no larger than 2048 px per side"}}
    private fun target(p:GeometryPoint)=p.valid()&&abs(p.x)<=8192&&abs(p.y)<=8192
    private fun sample(p:IntArray,w:Int,h:Int,x:Double,y:Double):Int{
        if(!x.isFinite()||!y.isFinite()||x<-.5000001||y<-.5000001||x>w-.4999999||y>h-.4999999)return 0
        val px=x.coerceIn(0.0,w-1.0);val py=y.coerceIn(0.0,h-1.0);val ix=floor(px).toInt();val iy=floor(py).toInt();val jx=min(w-1,ix+1);val jy=min(h-1,iy+1)
        if(abs(px-round(px))<1e-7&&abs(py-round(py))<1e-7)return p[round(py).toInt()*w+round(px).toInt()]
        val tx=px-ix;val ty=py-iy;val a=p[iy*w+ix];val b=p[iy*w+jx];val c=p[jy*w+ix];val d=p[jy*w+jx]
        fun channel(v:Int,s:Int)=(v ushr s and 255).toDouble()
        val aa=channel(a,24)*(1-tx)*(1-ty);val ab=channel(b,24)*tx*(1-ty);val ac=channel(c,24)*(1-tx)*ty;val ad=channel(d,24)*tx*ty;val alpha=aa+ab+ac+ad
        if(alpha<=EPS)return 0
        fun color(s:Int)=((channel(a,s)*aa+channel(b,s)*ab+channel(c,s)*ac+channel(d,s)*ad)/alpha).roundToInt().coerceIn(0,255)
        return (alpha.roundToInt().coerceIn(0,255) shl 24) or (color(16) shl 16) or (color(8) shl 8) or color(0)
    }
    private fun convex(q:List<GeometryPoint>)=q.size==4&&q.all(::target)&&q.indices.all{i->(q[(i+1)%4]-q[i]).cross(q[(i+2)%4]-q[(i+1)%4])>EPS}
    private fun inverseHomography(q:List<GeometryPoint>):DoubleArray{
        val uv=listOf(0.0 to 0.0,1.0 to 0.0,1.0 to 1.0,0.0 to 1.0);val a=Array(8){DoubleArray(9)}
        for(i in 0..3){val x=q[i].x;val y=q[i].y;val(u,v)=uv[i];a[i*2]=doubleArrayOf(u,v,1.0,0.0,0.0,0.0,-x*u,-x*v,x);a[i*2+1]=doubleArrayOf(0.0,0.0,0.0,u,v,1.0,-y*u,-y*v,y)}
        for(col in 0..7){val pivot=(col..7).maxBy{abs(a[it][col])};require(abs(a[pivot][col])>1e-10){"Projective quadrilateral is singular"}
            val swap=a[pivot];a[pivot]=a[col];a[col]=swap;val f=a[col][col];for(j in col..8)a[col][j]/=f;for(i in 0..7)if(i!=col){val z=a[i][col];for(j in col..8)a[i][j]-=z*a[col][j]}}
        val f=DoubleArray(8){a[it][8]};val inv=doubleArrayOf(f[4]-f[5]*f[7],f[2]*f[7]-f[1],f[1]*f[5]-f[2]*f[4],f[5]*f[6]-f[3],f[0]-f[2]*f[6],f[2]*f[3]-f[0]*f[5],f[3]*f[7]-f[4]*f[6],f[1]*f[6]-f[0]*f[7],f[0]*f[4]-f[1]*f[3])
        val det=f[0]*inv[0]+f[1]*inv[3]+f[2]*inv[6];val norm=inv.maxOf{abs(it)}
        require(det.isFinite()&&abs(det)>1e-10&&norm.isFinite()&&norm>0){"Projective coefficients overflow or singular"};return DoubleArray(9){inv[it]/norm}
    }
    fun perspective(pixels:IntArray,width:Int,height:Int,quad:List<GeometryPoint>,outputWidth:Int=width,outputHeight:Int=height):IntArray{
        bounds(pixels,width,height,outputWidth,outputHeight);require(convex(quad)){"Use four ordered convex corners TL, TR, BR, BL without crossing"}
        val h=inverseHomography(quad);val result=IntArray(outputWidth*outputHeight)
        val minX=floor(quad.minOf{it.x}).toInt().coerceIn(0,outputWidth);val maxX=ceil(quad.maxOf{it.x}).toInt().coerceIn(0,outputWidth)
        val minY=floor(quad.minOf{it.y}).toInt().coerceIn(0,outputHeight);val maxY=ceil(quad.maxOf{it.y}).toInt().coerceIn(0,outputHeight)
        for(y in minY until maxY)for(x in minX until maxX){val px=x+.5;val py=y+.5;val den=h[6]*px+h[7]*py+h[8];if(abs(den)<1e-12)continue
            val u=(h[0]*px+h[1]*py+h[2])/den;val v=(h[3]*px+h[4]*py+h[5])/den
            if(u in -EPS..1+EPS&&v in -EPS..1+EPS)result[y*outputWidth+x]=sample(pixels,width,height,u*width-.5,v*height-.5)}
        return result
    }
    private fun intersect(a:GeometryPoint,b:GeometryPoint,c:GeometryPoint,d:GeometryPoint):Boolean{
        val u=b-a;val v=d-c;val q=c-a;val den=u.cross(v)
        if(abs(den)>EPS){val t=q.cross(v)/den;val s=q.cross(u)/den;return t in -EPS..1+EPS&&s in -EPS..1+EPS}
        if(abs(q.cross(u))>EPS)return false;val len=u.dot(u);if(len<EPS)return true
        val s=q.dot(u)/len;val t=(d-a).dot(u)/len;return max(min(s,t),0.0)<=min(max(s,t),1.0)+EPS
    }
    fun mesh(pixels:IntArray,width:Int,height:Int,columns:Int,rows:Int,points:List<GeometryPoint>,outputWidth:Int=width,outputHeight:Int=height):IntArray{
        bounds(pixels,width,height,outputWidth,outputHeight);require(columns in 2..8&&rows in 2..8&&points.size==columns*rows&&points.all(::target)){"Mesh requires 2..8 by 2..8 control grid"}
        fun pt(c:Int,r:Int)=points[r*columns+c]
        val outer=(0 until columns).map{pt(it,0)}+(1 until rows).map{pt(columns-1,it)}+(columns-2 downTo 0).map{pt(it,rows-1)}+(rows-2 downTo 1).map{pt(0,it)}
        for(i in outer.indices)for(j in i+2 until outer.size){if(i==0&&j==outer.lastIndex)continue;require(!intersect(outer[i],outer[(i+1)%outer.size],outer[j],outer[(j+1)%outer.size])){"Mesh perimeter crosses itself"}}
        val result=IntArray(outputWidth*outputHeight);var work=0L
        for(row in 0 until rows-1)for(col in 0 until columns-1){
            val a=pt(col,row);val tr=pt(col+1,row);val br=pt(col+1,row+1);val bl=pt(col,row+1);val q=listOf(a,tr,br,bl);require(convex(q)){"Mesh cell folded or degenerate"}
            val b=tr-a;val c=bl-a;val d=br-tr-bl+a
            val minX=floor(q.minOf{it.x}).toInt().coerceIn(0,outputWidth);val maxX=ceil(q.maxOf{it.x}).toInt().coerceIn(0,outputWidth);val minY=floor(q.minOf{it.y}).toInt().coerceIn(0,outputHeight);val maxY=ceil(q.maxOf{it.y}).toInt().coerceIn(0,outputHeight)
            work+=(maxX-minX).toLong()*(maxY-minY);require(work<=16L*1024*1024){"Mesh inverse-sampling work exceeds bound"}
            for(y in minY until maxY)for(x in minX until maxX){val p=GeometryPoint(x+.5,y+.5);if(q.indices.any{i->(q[(i+1)%4]-q[i]).cross(p-q[i]) < -EPS})continue
                val z=p-a;val det=b.cross(c);var s=z.cross(c)/det;var t=b.cross(z)/det
                for(k in 0..11){val f=a+b*s+c*t+d*(s*t)-p;if(f.length()<1e-7)break;val du=b+d*t;val dv=c+d*s;val den=du.cross(dv);if(abs(den)<EPS)break;s-=f.cross(dv)/den;t-=du.cross(f)/den}
                val err=(a+b*s+c*t+d*(s*t)-p).length()
                if(err<=1e-4&&s in -EPS..1+EPS&&t in -EPS..1+EPS){val u=(col+s)/(columns-1);val v=(row+t)/(rows-1);result[y*outputWidth+x]=sample(pixels,width,height,u*width-.5,v*height-.5)}
                else throw IllegalArgumentException("Mesh inverse did not converge; reduce distortion")}
        };return result
    }
    fun liquify(pixels:IntArray,width:Int,height:Int,center:GeometryPoint,delta:GeometryPoint,radius:Double,strength:Double):IntArray{
        bounds(pixels,width,height,width,height);require(target(center)&&target(delta)&&radius.isFinite()&&radius in 1.0..4096.0&&strength.isFinite()&&strength in 0.0..1.0&&delta.length()<=radius){"Liquify requires bounded radius, strength and drag distance"}
        if(strength==0.0||delta.length()<EPS)return pixels.copyOf();val result=pixels.copyOf()
        val minX=floor(center.x-radius).toInt().coerceIn(0,width);val maxX=ceil(center.x+radius).toInt().coerceIn(0,width);val minY=floor(center.y-radius).toInt().coerceIn(0,height);val maxY=ceil(center.y+radius).toInt().coerceIn(0,height)
        for(y in minY until maxY)for(x in minX until maxX){val p=GeometryPoint(x+.5,y+.5);val t=(p-center).length()/radius;if(t>=1)continue;val falloff=(1-t*t).pow(2)*strength;val source=p-delta*falloff;result[y*width+x]=sample(pixels,width,height,source.x-.5,source.y-.5)}
        return result
    }
}
