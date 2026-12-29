package com.grapsee.notes

import kotlin.math.*

/** Deterministic document-space brush dabs. Native adapters paint these real
 * tips into the layer. The same geometry/kernel is used by every preview,
 * saved stroke and raster export. No platform RNG or external tip assets. */
data class AdvancedBrushDab(
    val x:Double,val y:Double,val diameter:Double,val roundness:Double,val angle:Double,
    val alpha:Double,val variant:Int
)
data class AdvancedBrushPreviewSample(val points:List<DrawingPoint>,val sizeMultiplier:Double=1.0)
object AdvancedBrushRaster{
    const val tipSide=96
    const val variants=8
    const val maximumDabs=8192
    private fun clamp(v:Double,lo:Double=0.0,hi:Double=1.0)=v.coerceIn(lo,hi)
    private fun seed(value:String):Long{
        var h=2166136261L
        for(b in value.toByteArray(Charsets.UTF_8))h=((h xor (b.toLong() and 255))*16777619L) and 0xffffffffL
        return h
    }
    private class Random(seed:Long){
        private var state=seed and 0xffffffffL
        fun next():Double{state=(state*1664525L+1013904223L) and 0xffffffffL;return state/4294967296.0}
    }
    private fun pressure(p:Double,curve:List<Double>):Double {
        val t=clamp(p)*3;val i=min(2,floor(t).toInt());val q=t-i
        return curve[i]+(curve[i+1]-curve[i])*q
    }
    fun dabs(points:List<DrawingPoint>,paperWidth:Double,paperHeight:Double,size:Double,settings:AdvancedBrushSettings,strokeId:String):List<AdvancedBrushDab>{
        if(points.isEmpty()||points.size>20000||!settings.isValid()||!paperWidth.isFinite()||!paperHeight.isFinite()||
            paperWidth<=0||paperHeight<=0||paperWidth>8192||paperHeight>8192||!size.isFinite()||size !in .5..512.0||
            points.any{!it.isValid()})return emptyList()
        // Stabilization independently averages raw positional jitter over a causal window;
        // pressure/tilt/timing remain actual samples and the endpoint remains exact.
        val count=(1+(settings.stabilization?:0.0)*7).toInt().coerceIn(1,8)
        val samples=if(count==1||points.size<3)points else points.mapIndexed{i,p->
            if(i==0||i==points.lastIndex)p else{
                val start=max(0,i-count+1);var sx=0.0;var sy=0.0
                for(j in start..i){sx+=points[j].x;sy+=points[j].y}
                p.copy(x=sx/(i-start+1),y=sy/(i-start+1))
            }}
        fun x(p:DrawingPoint)=p.x*paperWidth
        fun y(p:DrawingPoint)=p.y*paperHeight
        val total=samples.zipWithNext().sumOf{(a,b)->hypot(x(b)-x(a),y(b)-y(a))}
        // All user positions are retained in the editable object. Extremely
        // long strokes use a bounded deterministic dab budget, not a fake mark.
        val nominal=max(.45,size*settings.spacing)
        val step=max(nominal,total/(maximumDabs-2))
        val rng=Random(seed(strokeId));val result=ArrayList<AdvancedBrushDab>(min(maximumDabs,(total/step).toInt()+2))
        fun segmentSpeed(a:DrawingPoint,b:DrawingPoint,distance:Double):Double{
            val start=a.elapsedMs;val end=b.elapsedMs
            if(start==null||end==null||end<=start)return 0.0
            return clamp(distance/(end-start)/1.5).pow(settings.speedCurve)
        }
        fun taperFactor(distance:Double):Double{
            val strength=settings.taper?:0.0
            if(strength<=0||total<=1e-8)return 1.0
            val window=min(total*.5,max(size*2,total*.2))
            val q=(min(distance,total-distance)/window).coerceIn(0.0,1.0)
            return max(.08,1-strength*(1-q*q*(3-2*q)))
        }
        fun dab(x:Double,y:Double,p:Double,t:Double,speed:Double,direction:Double,travel:Double){
            if(result.size>=maximumDabs)return
            val response=if(settings.pressureEnabled==false)1.0 else pressure(p,settings.pressureCurve)
            val widthFactor=(1-settings.pressureSize)+settings.pressureSize*(.12+.88*response)
            val tiltFactor=1+settings.tiltSize*clamp(t)*.85
            val speedFactor=1-settings.speedSize*speed*.72
            val randomSize=1+(rng.next()*2-1)*settings.jitter*.48
            val diameter=(size*widthFactor*tiltFactor*speedFactor*randomSize*taperFactor(travel)).coerceIn(.4,1024.0)
            val scatterAngle=rng.next()*2*PI
            val scatterRadius=sqrt(rng.next())*diameter*settings.scatter*.72
            val angle=settings.angle+(if(settings.rotateWithStroke)direction else 0.0)+settings.tiltAngle*clamp(t)+(rng.next()*2-1)*settings.jitter*130
            val force=(1-settings.pressureOpacity)+settings.pressureOpacity*(.06+.94*response)
            val alpha=clamp(settings.flow*force*(1-settings.speedOpacity*speed*.83)*(1-settings.tiltOpacity*clamp(t)*.72))
            val variant=(rng.next()*variants).toInt().coerceIn(0,variants-1)
            result.add(AdvancedBrushDab(x+cos(scatterAngle)*scatterRadius,y+sin(scatterAngle)*scatterRadius,diameter,settings.roundness,angle,alpha,variant))
        }
        val first=samples.first()
        val firstDirection=samples.getOrNull(1)?.let{atan2(y(it)-y(first),x(it)-x(first))*180/PI}?:0.0
        val firstSpeed=samples.getOrNull(1)?.let{segmentSpeed(first,it,hypot(x(it)-x(first),y(it)-y(first)))}?:0.0
        dab(x(first),y(first),first.pressure,first.tilt,firstSpeed,firstDirection,0.0)
        var remaining=step;var travelled=0.0
        for(i in 1 until samples.size){
            val a=samples[i-1];val b=samples[i];val dx=x(b)-x(a);val dy=y(b)-y(a);val distance=hypot(dx,dy)
            if(distance<1e-8)continue
            val direction=atan2(dy,dx)*180/PI;val speed=segmentSpeed(a,b,distance)
            while(remaining<=distance&&result.size<maximumDabs-1){
                val u=remaining/distance
                dab(x(a)+dx*u,y(a)+dy*u,a.pressure+(b.pressure-a.pressure)*u,a.tilt+(b.tilt-a.tilt)*u,speed,direction,travelled+remaining)
                remaining+=step
            }
            remaining-=distance;travelled+=distance
            if(result.size>=maximumDabs-1)break
        }
        if(samples.size>1&&remaining<step-.01){
            val a=samples[samples.lastIndex-1];val b=samples.last();val distance=hypot(x(b)-x(a),y(b)-y(a))
            if(distance>1e-8)dab(x(b),y(b),b.pressure,b.tilt,segmentSpeed(a,b,distance),atan2(y(b)-y(a),x(b)-x(a))*180/PI,total)
        }
        return result
    }

    private fun noise(x:Int,y:Int,variant:Int):Double{
        var h=(x.toLong()*374761393L+y.toLong()*668265263L+variant.toLong()*2246822519L) and 0xffffffffL
        h=((h xor (h ushr 13))*1274126177L) and 0xffffffffL
        h=h xor (h ushr 16)
        return (h and 0xffff)/65535.0
    }
    /** Real alpha tip; transparent edges remain transparent for every blend.
     * Grain and texture are seeded procedural material, with fixed variants
     * to avoid allocating a new 96x96 bitmap for each dab. */
    fun tipMask(settings:AdvancedBrushSettings,variant:Int=0,side:Int=tipSide):IntArray{
        if(!settings.isValid()||variant !in 0 until variants||side !in 16..128)return IntArray(0)
        val result=IntArray(side*side)
        fun edge(d:Double,hard:Double):Double{
            val inner=hard.coerceIn(0.0,1-.9/side)
            if(d>=1)return 0.0
            if(d<=inner)return 1.0
            val q=clamp((1-d)/(1-inner));return q*q*(3-2*q)
        }
        for(y in 0 until side)for(x in 0 until side){
            val px=(2*(x+.5)/side-1)*(if(settings.flipX)-1 else 1)
            val py=(2*(y+.5)/side-1)*(if(settings.flipY)-1 else 1)
            val radius=hypot(px,py);val theta=atan2(py,px)
            val d=when(settings.shape){
                "square"->max(abs(px),abs(py))
                "diamond"->abs(px)+abs(py)
                "star"->{val arc=abs(((theta+PI/2+4*PI)%(2*PI/5)) / (PI/5)-1);radius/(.49+.51*arc)}
                "cloud"->radius/(.78+.13*sin(theta*5+.4)+.07*cos(theta*9+variant*.3))
                "ring"->abs(radius-.68)/.29
                "leaf"->hypot(px,py/(.50*(1-.66*abs(px)).coerceAtLeast(.18)))
                "flower"->radius/(.70+.28*cos(theta*5-PI/2))
                "cross"->min(max(abs(px)/.24,abs(py)),max(abs(px),abs(py)/.24))
                else->radius
            }
            val hardness=if(settings.tipSource==null && settings.shape=="round-soft")settings.hardness*.83 else settings.hardness
            var a=settings.tipSource?.sample((px+1)*.5,(py+1)*.5,false)?:edge(d,hardness)
            if(a<=0)continue
            if(settings.tipSource!=null && a<1)a=a.pow(2.0.pow(1.0-2.0*settings.hardness))
            val tx=floor((px+1)*side*.5/settings.textureScale).toInt()
            val ty=floor((py+1)*side*.5/settings.textureScale).toInt()
            val n=noise(tx,ty,variant)
            if(settings.tipSource==null && settings.shape=="grain")a*=.10+.90*n*n
            if(settings.tipSource==null && settings.shape=="speckle")a*=if(n>.74) .66+.34*n else 0.0
            if(settings.tipSource==null && settings.shape=="bristle"){
                val strand=noise(0,ty/2,variant)
                a*=if(strand<.18).12 else .27+.73*strand
            }
            if(settings.tipSource==null && settings.shape=="leaf")a*=if(abs(py)<.035).58 else .82+.18*n
            if(settings.grainStrength>0){
                val grain=.11+.89*noise(tx*3+1,ty*3+2,variant)
                a*=1-settings.grainStrength+settings.grainStrength*grain
            }
            if(settings.textureEnabled){
                val texture=settings.textureSource?.sample((px+1)*.5/settings.textureScale,(py+1)*.5/settings.textureScale,true)?:when(settings.textureKind){
                    "canvas"->.22+.78*(.5+.5*sin(tx*PI/2))*(.5+.5*sin(ty*PI/2))
                    "fabric"->.27+.73*(.55+.45*cos((tx+ty)*PI/3))*(.55+.45*cos((tx-ty)*PI/3))
                    "grain"->.12+.88*noise(tx/3,ty/3,variant+17)
                    "chalk"->if(noise(tx/2,ty/2,variant+31)>.45).88 else .18
                    else->.45+.38*noise(tx,ty,variant+11)+.17*noise(tx/4,ty/4,variant+5)
                }
                val f=when(settings.textureBlend){
                    "screen"->.72+.28*texture
                    "overlay"->if(texture<.5).24+texture*.92 else .70+(texture-.5)*.60
                    else->.20+.80*texture
                }
                a*=clamp(f)
            }
            result[y*side+x]=(clamp(a)*255).roundToInt()
        }
        return result
    }
    /** Demonstration marks, never injected into a real drawing. All modes
     * exercise the same live renderer with stated sample sensor inputs. */
    fun previewSamples(mode:String):List<AdvancedBrushPreviewSample>{
        fun point(x:Double,y:Double,p:Double=1.0,t:Double=0.0,ms:Double=0.0)=DrawingPoint(x,y,p,t,ms)
        if(mode=="tip")return listOf(AdvancedBrushPreviewSample(listOf(point(.5,.5)),1.0))
        if(mode=="library"){
            val thick=(0..36).map{i->val u=i/36.0;point(.10+.78*u,.22-.13*sin(u*PI*2),.30+.70*sin(u*PI),.15+u*.55,i*16.0)}
            val fine=(0..24).map{i->val u=i/24.0;point(.12+.76*u,.48+.04*sin(u*PI*3),.65,.08,i*15.0)}
            val shade=(0..28).map{i->val u=i/28.0;point(.10+.79*u,.67-.07*sin(u*PI),.67,.83,i*18.0)}
            val hatches=(0..6).map{i->AdvancedBrushPreviewSample(listOf(point(.19+i*.09,.87,.85,.1,0.0),point(.28+i*.09,.79,.85,.1,130.0)),.18)}
            return listOf(AdvancedBrushPreviewSample(thick,1.1),AdvancedBrushPreviewSample(fine,.19),AdvancedBrushPreviewSample(shade,.94))+hatches
        }
        val points=(0..44).map{i->
            val u=i/44.0;val pressure=when(mode){"tilt","speed"->.78;else->.14+.86*sin(u*PI).pow(.7)}
            val tilt=if(mode=="tilt")u else .21
            val time=if(mode=="speed")2200*u*u*u else 16.0*i
            point(.08+.84*u,.61-.23*sin(u*PI*2),pressure,tilt,time)
        }
        return listOf(AdvancedBrushPreviewSample(points))
    }
}
