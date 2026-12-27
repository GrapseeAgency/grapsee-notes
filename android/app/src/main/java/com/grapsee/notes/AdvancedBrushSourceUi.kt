package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayInputStream
import java.util.Base64
import kotlin.math.max

/**
 * Decode only the chosen file, downsample before allocation, respect all eight
 * EXIF orientations. Keep the two actual coverage masks, never the URI/image.
 */
internal fun prepareBrushSources(bytes:ByteArray):Pair<AdvancedBrushSource?,AdvancedBrushSource?>{
    require(bytes.size in 1..16*1024*1024){"Choose an image no larger than 16 MiB."}
    val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
    BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
    require(bounds.outWidth in 1..32768&&bounds.outHeight in 1..32768){"Unsupported image or dimensions."}
    var sample=1
    while(max(bounds.outWidth,bounds.outHeight)/sample>512)sample*=2
    val input=BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888})?:error("Could not decode brush source.")
    var oriented=input
    try{
        val orientation=runCatching{ByteArrayInputStream(bytes).use{ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION,1)}}.getOrDefault(1)
        val matrix=Matrix().apply{when(orientation){2->setScale(-1f,1f);3->setRotate(180f);4->setScale(1f,-1f)
            5->{setRotate(90f);postScale(-1f,1f)};6->setRotate(90f);7->{setRotate(-90f);postScale(-1f,1f)};8->setRotate(-90f)}}
        if(!matrix.isIdentity)oriented=Bitmap.createBitmap(input,0,0,input.width,input.height,matrix,true)
        val w=oriented.width;val h=oriented.height;val pixels=IntArray(w*h);oriented.getPixels(pixels,0,w,0,0,w,h)
        fun mask(alpha:Boolean)=try{AdvancedBrushSource.fromPixels(pixels,w,h,alpha)}catch(_:IllegalArgumentException){null}
        return (mask(false) to mask(true)).also{require(it.first!=null||it.second!=null){"Image has no usable ink or alpha."}}
    }finally{if(oriented!==input)oriented.recycle();input.recycle()}
}
@Composable private fun SourcePreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,source:AdvancedBrushSource,tag:String){
    val bmp=remember(source,p.dark){
        val samples=Base64.getDecoder().decode(source.alpha);val ink=if(p.dark)0xe3d9bd else 0x233329
        Bitmap.createBitmap(IntArray(samples.size){i->((samples[i].toInt() and 255) shl 24) or ink},source.width,source.height,Bitmap.Config.ARGB_8888)
    }
    Image(bmp.asImageBitmap(),"Actual brush mask, "+source.width+" by "+source.height,Modifier.fillMaxWidth().height(m.d(84,42f)).advPanel(p,m.radius).testTag(tag),contentScale=ContentScale.Fit)
}
@Composable internal fun BrushSourcePicker(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,tip:Boolean,profileId:String,
    source:AdvancedBrushSource?,apply:(AdvancedBrushSource?)->Boolean){
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    val key=if(tip)"shape" else "texture";val label=if(tip)"tip" else "texture"
    val active by rememberUpdatedState(profileId);val perform by rememberUpdatedState(apply)
    var target by rememberSaveable{mutableStateOf<String?>(null)};var busy by remember{mutableStateOf(false)}
    var value by remember(profileId,key){mutableStateOf<Pair<AdvancedBrushSource?,AdvancedBrushSource?>?>(null)}
    var alpha by remember(profileId,key){mutableStateOf(false)};var message by remember(profileId,key){mutableStateOf<String?>(null)}
    val chooser=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        val requested=target
        if(uri!=null&&requested!=null&&requested==active&&!busy){busy=true
            scope.launch{try{val pair=withContext(Dispatchers.IO){
                val b=context.contentResolver.openInputStream(uri)?.use{it.readBytesBounded(16*1024*1024)}?:error("Cannot open chosen image.")
                prepareBrushSources(b)}
                if(active==requested){value=pair;alpha=pair.first==null;message=null}
            }catch(e:CancellationException){throw e}catch(e:Exception){message=e.message?: "Could not read brush image."}finally{busy=false}}}
    }
    source?.let{SourcePreview(p,m,it,"advanced-brush-"+key+"-current-mask")}
    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvButton(p,m,"Import "+label+" image","advanced-brush-"+key+"-source-import",{target=profileId;chooser.launch(arrayOf("image/*"))},Modifier.weight(1f),StudioGlyph.Import,enabled=!busy,compact=true)
        if(source!=null)AdvButton(p,m,"Reset source","advanced-brush-"+key+"-source-reset",{perform(null)},Modifier.weight(1f),StudioGlyph.Undo,compact=true)
    }
    if(busy)AdvText("Reading brush image…",p,m,15)
    message?.let{AdvText(it,p,m,15,maxLines=3)}
    val pair=value
    if(pair!=null)AdvDialog(p,m,"Prepare "+label+" source","advanced-brush-"+key+"-source-dialog",{value=null}){
        AdvTabs(p,m,listOf(AdvTab("ink","Dark ink"),AdvTab("alpha","Alpha silhouette")),if(alpha)"alpha"else"ink","advanced-brush-"+key+"-mask-mode",{alpha=it=="alpha"},Modifier.fillMaxWidth())
        AdvText(if(alpha)"Opaque pixels paint; transparent pixels do not."else "Dark pixels paint; white and transparent pixels do not.",p,m,16,muted=true,maxLines=3)
        val preview=if(alpha)pair.second else pair.first
        if(preview!=null)SourcePreview(p,m,preview,"advanced-brush-"+key+"-source-preview")
        else AdvText("This image has no coverage in the selected mode.",p,m,16)
        AdvButton(p,m,"Use this "+label,"advanced-brush-"+key+"-source-apply",{
            if(target==active&&preview!=null&&perform(preview)){value=null;message=null}
        },Modifier.fillMaxWidth(),StudioGlyph.Check,enabled=preview!=null)
    }
}
