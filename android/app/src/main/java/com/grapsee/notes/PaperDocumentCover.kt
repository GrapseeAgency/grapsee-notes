package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/** Screen 15's actual miniature cover is 163 x 45 logical units.
 * Use the same measured banner ratio at the real document width, with no
 * notebook spine, raised tile, nested card or fabricated replacement image. */
internal const val paperDocumentBannerAspect=163f/45f
internal fun paperDocumentBannerHeight(widthPixels:Int):Int {
    require(widthPixels>0)
    return (widthPixels.toDouble()*45.0/163.0).roundToInt().coerceAtLeast(1)
}
internal sealed interface PaperDocumentCoverChoice {
    data class Embedded(val art:PaperVisualRef):PaperDocumentCoverChoice
    data class Custom(val cover:CustomNoteCover):PaperDocumentCoverChoice
    data class Paper(val index:Int):PaperDocumentCoverChoice
    data class Legacy(val index:Int):PaperDocumentCoverChoice
}
internal fun paperDocumentCoverChoice(paper:Int?,legacy:Int?,custom:CustomNoteCover?,hidden:Boolean?):PaperDocumentCoverChoice? = when {
    hidden==true->null
    custom!=null->PaperDocumentCoverChoice.Custom(custom)
    paper!=null&&paper in 0 until paperNoteCoverCount->PaperDocumentCoverChoice.Paper(paper)
    legacy!=null&&legacy in 0 until noteAppearanceCount->PaperDocumentCoverChoice.Legacy(legacy)
    else->null
}
internal fun Draft.paperDocumentCoverChoice():PaperDocumentCoverChoice?=if(hideCover!=true&&documentVisuals.cover!=null)PaperDocumentCoverChoice.Embedded(documentVisuals.cover) else paperDocumentCoverChoice(paperCoverIndex,artIndex,customCover,hideCover)
internal fun Note.paperDocumentCoverChoice():PaperDocumentCoverChoice?=if(hideCover!=true&&documentVisuals.cover!=null)PaperDocumentCoverChoice.Embedded(documentVisuals.cover) else paperDocumentCoverChoice(paperCoverIndex,artIndex,customCover,hideCover)

/** The same center-fill geometry is used by the native banner and explicit
 * PDF/PNG document export. The original artwork is never rewritten. */
internal data class PaperDocumentCoverCrop(val scale:Float,val left:Float,val top:Float,val right:Float,val bottom:Float)
internal fun paperDocumentCoverCrop(sourceWidth:Int,sourceHeight:Int,targetWidth:Int,targetHeight:Int):PaperDocumentCoverCrop {
    require(sourceWidth>0&&sourceHeight>0&&targetWidth>0&&targetHeight>0)
    val scale=maxOf(targetWidth.toFloat()/sourceWidth,targetHeight.toFloat()/sourceHeight)
    val w=sourceWidth*scale
    val h=sourceHeight*scale
    val x=(targetWidth-w)/2f
    val y=(targetHeight-h)/2f
    return PaperDocumentCoverCrop(scale,x,y,x+w,y+h)
}
internal data class PaperDocumentCoverResource(val resource:Int,val sourceWidth:Int,val sourceHeight:Int)

/** Two original high-resolution assets reproduce the existing saved
 * thumbnail exactly when downsampled: p4 (Kingfisher) and p5 (Sailing boat).
 * Old saved cover identities remain stable; every other selection keeps its
 * exact existing source, including sources whose original pixels are small.
 * Never upscale a different illustration to pretend to be the original. */
internal fun paperDocumentCoverResource(context:Context,choice:PaperDocumentCoverChoice,dark:Boolean):PaperDocumentCoverResource?=when(choice){
    is PaperDocumentCoverChoice.Embedded,is PaperDocumentCoverChoice.Custom->null
    is PaperDocumentCoverChoice.Legacy->{
        val index=choice.index
        val id=context.resources.getIdentifier((if(dark)"dark_"else"light_")+"expand_thumb_"+index,"drawable",context.packageName)
        if(id==0)null else if(index<10)PaperDocumentCoverResource(id,176,104)else PaperDocumentCoverResource(id,768,450)
    }
    is PaperDocumentCoverChoice.Paper->when(choice.index){
        0->PaperDocumentCoverResource(R.drawable.paper_p5_document,1254,1254)
        1->PaperDocumentCoverResource(R.drawable.paper_p6,332,228)
        2->PaperDocumentCoverResource(R.drawable.paper_p7,333,233)
        3->PaperDocumentCoverResource(R.drawable.paper_p4_document,1190,1322)
        4->PaperDocumentCoverResource(R.drawable.paper_p8,333,232)
        5->PaperDocumentCoverResource(if(dark)R.drawable.paper_crop0d else R.drawable.paper_crop0l,280,381)
        6->PaperDocumentCoverResource(if(dark)R.drawable.paper_crop1d else R.drawable.paper_crop1l,280,381)
        7->PaperDocumentCoverResource(R.drawable.paper_p2,120,96)
        8->PaperDocumentCoverResource(R.drawable.paper_p3,120,96)
        9->PaperDocumentCoverResource(R.drawable.paper_p11,331,232)
        10->PaperDocumentCoverResource(R.drawable.paper_p9,332,228)
        11->PaperDocumentCoverResource(R.drawable.paper_p10,331,228)
        12->PaperDocumentCoverResource(R.drawable.paper_p12,333,228)
        else->null
    }
}

/** Verify actual original raster dimensions at decode. Used by export at full
 * source resolution and by UI with a target-aware bounded power-of-two sample. */
internal fun decodePaperDocumentResource(context:Context,resource:PaperDocumentCoverResource,sample:Int=1):Bitmap? {
    require(sample in setOf(1,2,4,8))
    val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true;inScaled=false}
    BitmapFactory.decodeResource(context.resources,resource.resource,bounds)
    if(bounds.outWidth!=resource.sourceWidth||bounds.outHeight!=resource.sourceHeight)return null
    return BitmapFactory.decodeResource(context.resources,resource.resource,BitmapFactory.Options().apply{
        inScaled=false;inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888
    })
}
private data class PaperDocumentCoverDecode(val resource:PaperDocumentCoverResource,val sample:Int,val bitmap:Bitmap?,val failed:Boolean=false)

/** Cancel only the writing gutter, not the safe-area/window insets. The real
 * image, touch surface, and aspect ratio all use the widened document width. */
internal fun Modifier.paperDocumentBleed(gutter:Dp):Modifier=layout{measurable,c->
    if(!c.hasBoundedWidth){val m=measurable.measure(c);layout(m.width,m.height){m.place(0,0)}}
    else{val edge=gutter.roundToPx();val w=c.maxWidth+2*edge
        val m=measurable.measure(c.copy(minWidth=w,maxWidth=w));layout(c.maxWidth,m.height){m.place(-edge,0)}}
}
@Composable internal fun PaperDocumentCoverBanner(
    choice:PaperDocumentCoverChoice,p:GrapseePaperPalette,actualTag:String,description:String,
    modifier:Modifier=Modifier
){
    BoxWithConstraints(modifier.fillMaxWidth().aspectRatio(paperDocumentBannerAspect)){
        if(choice is PaperDocumentCoverChoice.Embedded){PaperVisualImage(choice.art,p,Modifier.fillMaxSize().testTag(actualTag),allowPlayback=false,cover=true)}else if(choice is PaperDocumentCoverChoice.Custom){
            CustomNoteCoverImage(choice.cover,p.dark,Modifier.fillMaxSize(),description,actualTag,contentScale=ContentScale.Crop,
                filterQuality=FilterQuality.High)
        }else{
            val context=LocalContext.current.applicationContext
            val resource=remember(context,choice,p.dark){paperDocumentCoverResource(context,choice,p.dark)}
            if(resource==null){
                PaperText("Cover unavailable",p,12f,color=p.secondary,modifier=Modifier.align(Alignment.Center))
            }else{
                val density=LocalDensity.current
                val width=if(maxWidth.value.isFinite())with(density){maxWidth.roundToPx()}else resource.sourceWidth
                val height=if(maxHeight.value.isFinite())with(density){maxHeight.roundToPx()}else resource.sourceHeight
                val sample=coverDecodeSample(resource.sourceWidth,resource.sourceHeight,width,height)
                val decoded by produceState(PaperDocumentCoverDecode(resource,sample,null),resource,sample){
                    value=PaperDocumentCoverDecode(resource,sample,null)
                    val bitmap=try{withContext(Dispatchers.IO){decodePaperDocumentResource(context,resource,sample)}}
                    catch(e:CancellationException){throw e}catch(_:Exception){null}
                    currentCoroutineContext().ensureActive()
                    value=PaperDocumentCoverDecode(resource,sample,bitmap,bitmap==null)
                }
                val current=decoded.takeIf{it.resource==resource&&it.sample==sample}
                val actual=current?.bitmap
                if(actual!=null){
                    val image=remember(actual){actual.asImageBitmap()}
                    Image(image,description,Modifier.fillMaxSize().testTag(actualTag),contentScale=ContentScale.Crop,filterQuality=FilterQuality.High)
                }else PaperText(if(current?.failed==true)"Cover unavailable"else"Loading cover…",p,12f,color=p.secondary,
                    modifier=Modifier.align(Alignment.Center))
            }
        }
    }
}
