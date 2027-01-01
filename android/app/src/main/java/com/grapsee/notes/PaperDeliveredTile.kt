package com.grapsee.notes

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

private val deliveredPreviewLanes=Semaphore(2)
private sealed interface DeliveredPreview{
    data object Pending:DeliveredPreview
    data object Missing:DeliveredPreview
    data class Ready(val image:androidx.compose.ui.graphics.ImageBitmap):DeliveredPreview
}
/** Only composed tiles decode a real verified source. Display samples are
 * never used to make a document's durable selected leaf. */
@Composable internal fun PaperDeliveredTile(identity:Any,title:String,width:Int,height:Int,p:GrapseePaperPalette,modifier:Modifier,load:()->ByteArray?){
    val receipt=remember(identity){mutableStateOf<DeliveredPreview>(DeliveredPreview.Pending)}
    LaunchedEffect(receipt){
        receipt.value=try{withContext(Dispatchers.IO){deliveredPreviewLanes.withPermit{
            val b=load()?:return@withPermit DeliveredPreview.Missing
            val opt=BitmapFactory.Options().apply{var n=1;while(maxOf(width,height)/n>480)n*=2;inSampleSize=n}
            val bmp=BitmapFactory.decodeByteArray(b,0,b.size,opt)?:return@withPermit DeliveredPreview.Missing
            DeliveredPreview.Ready(bmp.asImageBitmap())
        }}}catch(e:CancellationException){throw e}catch(_:Exception){DeliveredPreview.Missing}
    }
    Box(modifier,contentAlignment=Alignment.Center){when(val state=receipt.value){
        DeliveredPreview.Pending->CircularProgressIndicator(Modifier.size(20.dp),color=p.action,strokeWidth=2.dp)
        DeliveredPreview.Missing->PaperText("Artwork unavailable",p,12f,maxLines=2)
        is DeliveredPreview.Ready->Image(state.image,title,Modifier.fillMaxSize(),contentScale=ContentScale.Fit,filterQuality=FilterQuality.High)
    }}
}
