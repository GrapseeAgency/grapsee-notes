package com.grapsee.notes

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** The Studio's icon set is independently drawn, not extracted from buttons in the reference.
 * The same identifiable glyph follows each real tool wherever it appears. */
internal enum class StudioGlyph {
    Back, Undo, Redo, Zoom, Save, More, Edit, Fit, Grid, Layers, Pencil, Brush, Ink, Eraser, Blend, Shapes,
    Select, Colour, Guides, Text, Transform, Import, Fill, Plus, Dropper, Chevron, Up, Down, Star, Clock,
    Sliders, Home, Settings, Leaf, Texture, Vector, Diagram, Effects, Animation, Export, Paper, Stamp,
    Play, Pause, Eye, EyeOff, Lock, Unlock, Trash, Duplicate, Check, Close, Minus, Search, Flip, Rotate
}

@Composable internal fun StudioGlyphView(glyph: StudioGlyph, tint: Color, modifier: Modifier=Modifier,ornament:Boolean=false) {
    val paper = LocalGrapseePaper.current
    Canvas(modifier) {
        scale(size.width/48f,size.height/48f,pivot=Offset.Zero) {
            val s=Stroke(if(ornament)2.7f else 3f,cap=StrokeCap.Round,join=StrokeJoin.Round)
            val gold=if(ornament && !paper) Color(0xffc79b51) else tint
            val deep=if(ornament && !paper) Color(0xff85662e) else tint
            fun p(vararg xy:Pair<Float,Float>,close:Boolean=false,filled:Boolean=false) {
                val path=Path().apply {
                    xy.firstOrNull()?.let{moveTo(it.first,it.second)}
                    xy.drop(1).forEach{lineTo(it.first,it.second)}
                    if(close)this.close()
                }
                if(filled)drawPath(path,Brush.linearGradient(listOf(tint,gold,deep),start=Offset.Zero,end=Offset(48f,48f)))
                drawPath(path,tint,style=s)
            }
            fun l(a:Float,b:Float,c:Float,d:Float) = drawLine(tint,Offset(a,b),Offset(c,d),s.width,StrokeCap.Round)
            fun rect(x:Float,y:Float,w:Float,h:Float,r:Float=3f)=drawRoundRect(tint,Offset(x,y),Size(w,h),CornerRadius(r),style=s)
            fun circle(x:Float,y:Float,r:Float=3f,fill:Boolean=false) {
                if(fill)drawCircle(tint,r,Offset(x,y))else drawCircle(tint,r,Offset(x,y),style=s)
            }
            fun diamond(y:Float) = p(24f to y,43f to (y+11),24f to (y+22),5f to (y+11),close=true)
            fun corner(x:Float,y:Float,dx:Float,dy:Float) {l(x,y,x+dx,y);l(x,y,x,y+dy)}
            fun star(cx:Float,cy:Float,r:Float,inner:Float) {
                val path=Path();repeat(10){i->val a=(-PI/2+i*PI/5);val d=if(i%2==0)r else inner
                    val x=cx+cos(a).toFloat()*d;val y=cy+sin(a).toFloat()*d
                    if(i==0)path.moveTo(x,y)else path.lineTo(x,y)
                };path.close();if(ornament)drawPath(path,gold);drawPath(path,tint,style=s)
            }
            fun arrow(x:Float,y:Float,dx:Float,dy:Float) {
                l(x,y,x+dx,y+dy)
                val ex=x+dx;val ey=y+dy;val len=kotlin.math.sqrt(dx*dx+dy*dy).coerceAtLeast(1f)
                val ux=dx/len;val uy=dy/len
                l(ex,ey,ex-ux*8f-uy*6f,ey-uy*8f+ux*6f)
                l(ex,ey,ex-ux*8f+uy*6f,ey-uy*8f-ux*6f)
            }
            when(glyph) {
                StudioGlyph.Back -> arrow(42f,24f,-36f,0f)
                StudioGlyph.Undo,StudioGlyph.Redo -> {
                    val mirror=glyph==StudioGlyph.Redo
                    scale(if(mirror)-1f else 1f,1f,pivot=Offset(24f,24f)){
                        val path=Path().apply{moveTo(10f,18f);lineTo(28f,18f);cubicTo(45f,18f,45f,37f,29f,37f);lineTo(21f,37f)}
                        drawPath(path,tint,style=s);p(17f to 10f,8f to 18f,17f to 26f)
                    }
                }
                StudioGlyph.Zoom,StudioGlyph.Search -> {circle(20f,20f,13f);l(30f,30f,43f,43f)}
                StudioGlyph.Save -> {p(9f to 5f,34f to 5f,42f to 13f,42f to 43f,7f to 43f,7f to 5f,close=true);rect(14f,5f,18f,15f,1f);rect(15f,29f,19f,14f,1f)}
                StudioGlyph.More -> {circle(11f,24f,3.4f,true);circle(24f,24f,3.4f,true);circle(37f,24f,3.4f,true)}
                StudioGlyph.Pencil,StudioGlyph.Edit -> {
                    p(8f to 31f,31f to 7f,41f to 17f,17f to 41f,5f to 44f,close=true,filled=ornament);l(25f,13f,35f,23f);l(10f,31f,17f,38f)
                    if(glyph==StudioGlyph.Edit)l(22f,43f,43f,43f)
                }
                StudioGlyph.Fit,StudioGlyph.Select -> {
                    for((x,y,dx,dy) in listOf(listOf(6f,6f,11f,11f),listOf(42f,6f,-11f,11f),listOf(6f,42f,11f,-11f),listOf(42f,42f,-11f,-11f)))corner(x,y,dx,dy)
                    if(glyph==StudioGlyph.Select){l(22f,6f,27f,6f);l(22f,42f,27f,42f);l(6f,22f,6f,27f);l(42f,22f,42f,27f)}
                }
                StudioGlyph.Grid -> {for(x in listOf(5f,26f))for(y in listOf(5f,26f))rect(x,y,16f,16f,3f)}
                StudioGlyph.Layers -> {if(ornament){p(24f to 4f,43f to 15f,24f to 26f,5f to 15f,close=true,filled=true)}else diamond(4f);p(5f to 23f,24f to 34f,43f to 23f);p(5f to 31f,24f to 42f,43f to 31f)}
                StudioGlyph.Brush -> {
                    val path=Path().apply{moveTo(15f,31f);cubicTo(15f,24f,24f,20f,31f,10f);quadraticBezierTo(44f,-1f,43f,10f);cubicTo(35f,23f,28f,29f,21f,36f)}
                    if(ornament)drawPath(path,gold);drawPath(path,tint,style=s)
                    val tip=Path().apply{moveTo(20f,31f);cubicTo(8f,25f,9f,41f,4f,42f);cubicTo(20f,47f,24f,38f,20f,31f);close()}
                    drawPath(tip,if(ornament)gold else tint)
                }
                StudioGlyph.Ink -> {p(24f to 4f,38f to 27f,32f to 38f,16f to 38f,10f to 27f,close=true,filled=ornament);circle(24f,26f,3f);l(24f,4f,24f,22f);l(14f,43f,34f,43f)}
                StudioGlyph.Eraser -> rotate(-42f,pivot=Offset(24f,24f)){if(ornament)drawRoundRect(Brush.linearGradient(listOf(tint,gold)),Offset(6f,12f),Size(36f,24f),CornerRadius(5f));rect(6f,12f,36f,24f,5f);l(23f,12f,23f,36f)}
                StudioGlyph.Blend -> {
                    val path=Path().apply{moveTo(24f,4f);cubicTo(20f,13f,9f,25f,9f,31f);cubicTo(9f,49f,39f,49f,39f,31f);cubicTo(39f,25f,28f,13f,24f,4f);close()}
                    drawPath(path,tint,style=s)
                }
                StudioGlyph.Shapes -> {rect(5f,5f,24f,24f,2f);if(ornament)p(26f to 17f,45f to 42f,12f to 42f,close=true,filled=true)else circle(35f,35f,10f)}
                StudioGlyph.Colour -> {
                    val shape=Path().apply{moveTo(25f,4f);cubicTo(4f,4f,0f,21f,8f,35f);cubicTo(17f,47f,28f,44f,27f,35f);cubicTo(26f,28f,43f,37f,44f,20f);cubicTo(44f,8f,34f,4f,25f,4f);close()}
                    if(ornament)drawPath(shape,gold);drawPath(shape,tint,style=s);for((x,y) in listOf(12f to 20f,20f to 12f,31f to 13f,36f to 23f))drawCircle(if(ornament)deep else tint,3f,Offset(x,y))
                }
                StudioGlyph.Guides -> {if(ornament){p(5f to 41f,42f to 41f,42f to 4f,close=true);p(21f to 32f,33f to 32f,33f to 20f,close=true);for(x in 10..32 step 6)l(x.toFloat(),36f,x.toFloat(),41f)}else rotate(-45f,pivot=Offset(24f,24f)){rect(4f,15f,40f,18f,2f);for(x in 10..38 step 7)l(x.toFloat(),15f,x.toFloat(),if(x%2==0)25f else 21f)}}
                StudioGlyph.Text -> {l(8f,7f,40f,7f);l(8f,7f,8f,14f);l(40f,7f,40f,14f);l(24f,7f,24f,41f);l(17f,41f,31f,41f)}
                StudioGlyph.Transform -> {arrow(24f,24f,0f,-20f);arrow(24f,24f,0f,20f);arrow(24f,24f,20f,0f);arrow(24f,24f,-20f,0f)}
                StudioGlyph.Import -> {rect(5f,7f,38f,34f,4f);p(7f to 34f,19f to 21f,26f to 28f,35f to 15f,42f to 25f);circle(14f,15f,3f,true)}
                StudioGlyph.Fill -> {p(5f to 25f,23f to 7f,40f to 25f,22f to 43f,close=true);l(8f,23f,37f,23f);l(14f,4f,28f,17f);drawCircle(tint,3.6f,Offset(42f,37f))}
                StudioGlyph.Plus -> {l(24f,8f,24f,40f);l(8f,24f,40f,24f)}
                StudioGlyph.Minus -> l(8f,24f,40f,24f)
                StudioGlyph.Dropper -> {rotate(-45f,pivot=Offset(24f,24f)){rect(18f,15f,12f,25f,4f);rect(13f,7f,22f,13f,4f);p(22f to 40f,24f to 45f,26f to 40f)}}
                StudioGlyph.Chevron -> p(19f to 12f,31f to 24f,19f to 36f)
                StudioGlyph.Up -> p(9f to 31f,24f to 16f,39f to 31f)
                StudioGlyph.Down -> p(9f to 17f,24f to 32f,39f to 17f)
                StudioGlyph.Star -> star(24f,24f,20f,9f)
                StudioGlyph.Clock -> {circle(24f,24f,20f);l(24f,11f,24f,25f);l(24f,25f,34f,25f)}
                StudioGlyph.Sliders -> {for((y,x) in listOf(10f to 17f,24f to 32f,38f to 22f)){l(4f,y,x-5,y);l(x+5,y,44f,y);circle(x,y,4f)}}
                StudioGlyph.Home -> p(5f to 23f,24f to 5f,43f to 23f,43f to 43f,30f to 43f,30f to 29f,18f to 29f,18f to 43f,5f to 43f,close=true)
                StudioGlyph.Settings -> {val path=Path();repeat(32){i-> val r=if(i%4 in 1..2)21f else 17f;val a=i*2*PI/32
                    val x=24f+r*cos(a).toFloat();val y=24f+r*sin(a).toFloat()
                    if(i==0)path.moveTo(x,y)else path.lineTo(x,y)
                };path.close();drawPath(path,tint,style=s);circle(24f,24f,8f)}
                StudioGlyph.Leaf -> {val path=Path().apply{moveTo(5f,42f);cubicTo(9f,15f,25f,5f,44f,3f);cubicTo(40f,24f,32f,39f,5f,42f);close()}
                    drawPath(path,Brush.linearGradient(if(paper) listOf(tint,tint.copy(alpha=.5f)) else listOf(tint,Color(0xff83933e),Color(0xff394412)),start=Offset(7f,34f),end=Offset(38f,9f)))
                    drawPath(path,tint.copy(alpha=.85f),style=Stroke(1.8f));l(5f,44f,38f,9f);l(13f,35f,12f,23f);l(20f,28f,34f,25f);l(21f,27f,22f,15f);l(29f,18f,38f,17f)}
                StudioGlyph.Texture -> {for(i in 0..130){val x=((i*73+11)%43+3).toFloat();val y=((i*37+7)%41+4).toFloat();if((x-24)*(x-24)+(y-24)*(y-24)<410f)drawCircle(tint.copy(alpha=.38f+(i%5)*.12f),.65f+(i%3)*.3f,Offset(x,y))}}
                StudioGlyph.Vector -> {val path=Path().apply { moveTo(6f,39f); cubicTo(6f,16f,23f,6f,31f,25f); cubicTo(38f,36f,40f,15f,43f,8f) };drawPath(path,tint,style=s);rect(3f,36f,7f,7f,1f);rect(20f,12f,7f,7f,1f);rect(39f,4f,7f,7f,1f)}
                StudioGlyph.Diagram -> {l(24f,12f,10f,27f);l(24f,12f,38f,27f);l(10f,27f,24f,40f);l(38f,27f,24f,40f);circle(24f,8f,6f);circle(8f,27f,6f);circle(40f,27f,6f);circle(24f,42f,5f)}
                StudioGlyph.Effects -> {for((x,y,r) in listOf(17f to 15f to 12f,35f to 29f to 11f,12f to 38f to 7f).map { Triple(it.first.first,it.first.second,it.second) }){val path=Path().apply{moveTo(x,y-r);quadraticBezierTo(x+1,y-1,x+r,y);quadraticBezierTo(x+1,y+1,x,y+r);quadraticBezierTo(x-1,y+1,x-r,y);quadraticBezierTo(x-1,y-1,x,y-r);close()};drawPath(path,tint)}}
                StudioGlyph.Animation -> {rect(12f,7f,33f,34f,2f);p(23f to 17f,35f to 24f,23f to 31f,close=true);p(7f to 13f,3f to 13f,3f to 37f,7f to 37f)}
                StudioGlyph.Export -> {rect(6f,22f,36f,22f,3f);drawRect(if(ornament)deep.copy(alpha=.4f)else Color.Transparent,Offset(17f,18f),Size(14f,8f));arrow(24f,30f,0f,-26f)}
                StudioGlyph.Paper -> {val shape=Path().apply{moveTo(10f,8f);lineTo(34f,8f);cubicTo(48f,8f,45f,28f,34f,28f);lineTo(14f,28f);cubicTo(4f,28f,2f,41f,15f,42f);lineTo(41f,32f);lineTo(34f,22f);lineTo(12f,30f);cubicTo(1f,31f,0f,12f,10f,8f);close()};if(ornament)drawPath(shape,gold);drawPath(shape,tint,style=s)}
                StudioGlyph.Stamp -> {for(i in 0 until 6){val a=i*PI/3;drawOval(tint,Offset(24f+cos(a).toFloat()*12f-6f,24f+sin(a).toFloat()*12f-6f),Size(12f,12f))};drawCircle(gold,6f,Offset(24f,24f))}
                StudioGlyph.Play -> p(12f to 5f,40f to 24f,12f to 43f,close=true)
                StudioGlyph.Pause -> {rect(12f,6f,8f,36f,2f);rect(28f,6f,8f,36f,2f)}
                StudioGlyph.Eye,StudioGlyph.EyeOff -> {val path=Path().apply{moveTo(4f,24f);quadraticBezierTo(24f,1f,44f,24f);quadraticBezierTo(24f,47f,4f,24f);close()};drawPath(path,tint,style=s);circle(24f,24f,7f);if(glyph==StudioGlyph.EyeOff)l(6f,6f,42f,42f)}
                StudioGlyph.Lock,StudioGlyph.Unlock -> {rect(9f,21f,30f,23f,4f);drawArc(tint,180f,180f,false,Offset(if(glyph==StudioGlyph.Lock)14f else 21f,5f),Size(21f,27f),style=s);l(24f,30f,24f,35f)}
                StudioGlyph.Trash -> {l(6f,10f,42f,10f);p(11f to 14f,14f to 43f,34f to 43f,37f to 14f);l(18f,5f,30f,5f);l(21f,18f,21f,35f);l(28f,18f,28f,35f)}
                StudioGlyph.Duplicate -> {rect(14f,14f,27f,27f,3f);p(7f to 33f,7f to 7f,33f to 7f)}
                StudioGlyph.Check -> p(7f to 25f,18f to 36f,42f to 11f)
                StudioGlyph.Close -> {l(10f,10f,38f,38f);l(38f,10f,10f,38f)}
                StudioGlyph.Flip -> {l(24f,5f,24f,43f);p(18f to 12f,5f to 35f,18f to 35f,close=true);p(30f to 12f,43f to 35f,30f to 35f,close=true)}
                StudioGlyph.Rotate -> {drawArc(tint,-130f,285f,false,Offset(6f,6f),Size(36f,36f),style=s);p(10f to 5f,9f to 17f,21f to 15f)}
            }
        }
    }
}
