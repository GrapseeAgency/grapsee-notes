package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.Settings
import androidx.compose.runtime.*
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import kotlinx.coroutines.*
import java.io.ByteArrayOutputStream
import java.util.UUID

private fun detectPaperVisualType(b:ByteArray):String=when{
    b.size>=8&&b[0]==(-119).toByte()&&b[1]==80.toByte()->"png"
    b.size>=6&&String(b,0,3,Charsets.US_ASCII)=="GIF"->"gif"
    b.size>=12&&String(b,0,4,Charsets.US_ASCII)=="RIFF"&&String(b,8,4,Charsets.US_ASCII)=="WEBP"->"webp"
    b.size>=4&&b[0]==(-1).toByte()&&b[1]==0xd8.toByte()->"jpeg"
    else->"svg" // strict static SVG parser rejects any other input without modifying the draft
}
private fun readInlineAttachment(context:Context,a:NoteAttachment):PaperVisualRef {
    require(a.size in 1..10L*1024*1024)
    return readPaperVisualUri(context,Uri.parse(a.uri),a.name)
}
internal fun readPaperVisualUri(context:Context,uri:Uri,label:String):PaperVisualRef{
    require(uri.scheme=="content")
    val bytes=requireNotNull(context.contentResolver.openInputStream(uri)).use{input->
        val out=ByteArrayOutputStream();val buf=ByteArray(32768)
        while(true){val n=input.read(buf);if(n<0)break;require(n>0&&out.size().toLong()+n<=10L*1024*1024);out.write(buf,0,n)}
        out.toByteArray()}
    return paperCreateVisual(bytes,detectPaperVisualType(bytes),label.filterNot{it.isISOControl()}.take(240))
}
@Composable internal fun PaperVisualImage(visual:PaperVisualRef,p:GrapseePaperPalette,modifier:Modifier=Modifier,allowPlayback:Boolean=true,cover:Boolean=false) {
    val context=LocalContext.current
    val reduced=remember(context){runCatching{Settings.Global.getFloat(context.contentResolver,Settings.Global.ANIMATOR_DURATION_SCALE,1f)==0f}.getOrDefault(false)}
    val decoded by produceState<Pair<String,Bitmap>?>(null,visual.display.sha){value=null;value=withContext(Dispatchers.Default){val b=visual.display.bytes();BitmapFactory.decodeByteArray(b,0,b.size)?.let{visual.display.sha to it}}}
    val still=decoded?.takeIf{it.first==visual.display.sha}?.second
    var playing by remember(visual.source.sha,reduced){mutableStateOf(false)}
    var motion by remember(visual.source.sha){mutableStateOf<Bitmap?>(null)}
    LaunchedEffect(visual.source.sha,playing,allowPlayback){motion=null;if(!playing||!allowPlayback||visual.sourceType!="gif"||visual.frameCount<=1)return@LaunchedEffect
        val (bitmaps,iterations)=withContext(Dispatchers.Default){val g=PaperBoundedGif.decode(visual.source.bytes());g.frames.map{f->Bitmap.createBitmap(f.pixels,g.width,g.height,Bitmap.Config.ARGB_8888) to f.durationMs} to g.iterations}
        var pass=0;do{
            for((b,ms) in bitmaps){ensureActive();motion=b;delay(ms.toLong())}
            pass++
        }while(iterations==0||pass<(iterations?:0)+1)
        playing=false
    }
    Column(modifier){val bm=if(playing)motion?:still else still
        if(bm!=null) BoxWithConstraints(Modifier.fillMaxWidth()){
            val natural=with(LocalDensity.current){visual.displayWidth.toDp()}
            val w=if(cover)maxWidth else minOf(maxWidth,natural)
            Image(remember(bm){bm.asImageBitmap()},visual.alt.ifBlank{"Note illustration"},
                Modifier.width(w).aspectRatio(if(cover)paperDocumentBannerAspect else visual.displayWidth.toFloat()/visual.displayHeight),
                contentScale=if(cover)ContentScale.Crop else ContentScale.Fit,filterQuality=FilterQuality.High)
        }
        if(allowPlayback&&visual.frameCount>1)PaperTextAction(p,if(playing)"Pause animation" else "Play animation","paper-visual-play-"+visual.source.sha){playing=!playing}}
}
internal fun PaperDocumentVisuals.atEnd(shape:PaperTemplatePresentation?):List<PaperInlineVisual>{
    val groups=shape?.takeIf{it.layoutAttached}?.groups.orEmpty()
    val groupIds=groups.map{it.id}.toSet();val fieldIds=groups.flatMap{it.fields}.map{it.id}.toSet()
    return inline.filter{it.anchorKind=="end"||it.anchorKind=="field"&&it.anchorId !in fieldIds||it.anchorKind=="group"&&it.anchorId !in groupIds}
}
@Composable internal fun PaperEndVisuals(v:PaperDocumentVisuals,shape:PaperTemplatePresentation?,p:GrapseePaperPalette,modifier:Modifier=Modifier){
    val rows=v.atEnd(shape);if(rows.isNotEmpty())Column(modifier.fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(8.dp)){
        rows.forEach{r->key(r.id){PaperVisualImage(r.visual,p,Modifier.fillMaxWidth().testTag("paper-visual-"+r.id))}}}
}
@Composable internal fun PaperVisualActions(m:NotesModel,shown:Draft,p:GrapseePaperPalette,owner:Any){
    if(shown.attachments.isEmpty()&&shown.documentVisuals.empty)return
    var open by remember(shown.draftId){mutableStateOf(false)}
    PaperTextAction(p,"Images, icons & animation","editor-open-document-visuals",!m.busy&&!m.saveRequested){open=true}
    if(!open)return
    val context=LocalContext.current.applicationContext;val scope=rememberCoroutineScope()
    var loading by remember{mutableStateOf(false)};var error by remember{mutableStateOf<String?>(null)}
    var target by remember(shown.draftId){mutableStateOf("end")};val shape=shown.templatePresentation?.takeIf{it.layoutAttached}
    fun apply(change:(PaperDocumentVisuals)->PaperDocumentVisuals){
        if(!m.changeDocumentVisuals(shown,owner,change))error="This note changed. Reopen the artwork menu."
    }
    PaperFullPageDialog(p,{open=false}){Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(18.dp)){
        PaperText("Images, icons & animation",p,24f,true);PaperTextAction(p,"Done","editor-visuals-done"){open=false}
        PaperText("Use an attached image or a static SVG icon. Animated GIFs keep their frames. Your original attachment is preserved.",p,14f)
        error?.let{PaperText(it,p,14f)}
        val refs=shape?.groups.orEmpty().flatMap{g->listOf(g.id to "After "+g.key)+g.fields.map{it.id to "After "+it.key}}
        var select by remember{mutableStateOf(false)}
        Box{TextButton(onClick={select=true}){Text(if(target=="end")"Placement: end of note" else refs.firstOrNull{it.first==target}?.second?:"Placement: end of note")}
            DropdownMenu(select,{select=false}){DropdownMenuItem({Text("End of note")},{target="end";select=false})
                refs.forEach{(id,label)->DropdownMenuItem({Text(label)},{target=id;select=false})}}}
        val old=shown.documentVisuals
        shown.attachments.forEach{a->PaperText(a.name,p,15f,true)
            for(role in listOf("Insert inline","Use as cover","Use as paper"))PaperTextAction(p,role,"paper-visual-import-"+a.id+"-"+role,!loading&&!m.busy){
                val expected=shown;val anchor=target;loading=true;error=null
                scope.launch{try{val image=withContext(Dispatchers.IO){readInlineAttachment(context,a)}
                    val ok=m.changeDocumentVisuals(expected,owner){v->when(role){
                        "Use as cover"->v.copy(cover=image);"Use as paper"->v.copy(paper=image)
                        else->{require(v.inline.size<64);val kind=when{anchor=="end"->"end";shape?.groups?.any{it.id==anchor}==true->"group";else->"field"}
                            v.copy(inline=v.inline+PaperInlineVisual(UUID.randomUUID().toString(),kind,anchor.takeUnless{kind=="end"},image))}
                    }};if(!ok)error="The note or selected artwork changed. Nothing was replaced."
                }catch(e:CancellationException){throw e}catch(_:Exception){error="This file cannot be used: choose a bounded local PNG, JPEG, still WebP, GIF, or supported static SVG."}finally{loading=false}}
            }}
        if(old.cover!=null)PaperTextAction(p,"Remove selected cover art","paper-visual-remove-cover"){apply{it.copy(cover=null)}}
        if(old.paper!=null)PaperTextAction(p,"Remove writing paper","paper-visual-remove-paper"){apply{it.copy(paper=null)}}
        old.inline.forEachIndexed{i,r->PaperText(r.visual.alt,p,15f,true)
            var label by remember(r.id,r.visual.alt){mutableStateOf(r.visual.alt)}
            OutlinedTextField(label,{if(it.length<=240&&it.none{c->c.isISOControl()})label=it},label={Text("Image description")})
            PaperTextAction(p,"Save description","paper-visual-alt-"+r.id,label!=r.visual.alt){apply{it.copy(inline=it.inline.map{v->if(v==r)v.copy(visual=v.visual.copy(alt=label))else v})}}
            PaperTextAction(p,"Move to selected position","paper-visual-position-"+r.id){apply{v->
                val kind=when{target=="end"->"end";shape?.groups?.any{it.id==target}==true->"group";else->"field"}
                v.copy(inline=v.inline.map{if(it==r)r.copy(anchorKind=kind,anchorId=target.takeUnless{kind=="end"})else it})}}
            if(i>0)PaperTextAction(p,"Move earlier","paper-visual-earlier-"+r.id){apply{v->v.copy(inline=v.inline.toMutableList().apply{add(i-1,removeAt(i))})}}
            PaperTextAction(p,"Remove image","paper-visual-remove-"+r.id){apply{v->v.copy(inline=v.inline.filterNot{it.id==r.id})}}
        }
    }}
}

@Composable internal fun PaperWritingSurface(ref:PaperVisualRef,modifier:Modifier=Modifier){
    val decoded by produceState<Pair<String,Bitmap>?>(null,ref.display.sha){value=null;value=withContext(Dispatchers.Default){val b=ref.display.bytes();BitmapFactory.decodeByteArray(b,0,b.size)?.let{ref.display.sha to it}}}
    decoded?.takeIf{it.first==ref.display.sha}?.second?.let{Image(remember(it){it.asImageBitmap()},null,modifier.alpha(.18f),contentScale=ContentScale.Crop,filterQuality=FilterQuality.High)}
}
