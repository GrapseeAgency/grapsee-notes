package com.grapsee.notes

import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.*
import java.io.File

internal class PaperOriginalCoverLibrary(private val app:android.content.Context){
    private val installed=PaperHQCoverStore(File(app.filesDir,"paper-hq-cover-packs"))
    private val starter by lazy{
        val raw=app.assets.open("paper_original_covers/index.json").use{it.readBytes()}
        require(paperAssetSha256(raw)=="9110978aef4a817d2391576b5390cebdfd03b92158b90dac9d6a2e316a66f733")
        val a=org.json.JSONArray(raw.toString(Charsets.UTF_8));require(a.length()==8)
        List(a.length()){i->val o=a.getJSONObject(i);PaperHQCoverRow(o.getString("id"),o.getString("title"),o.getString("sha"),o.getString("type"),o.getInt("width"),o.getInt("height"),o.getInt("bytes"))}.associateBy{it.id}
    }
    fun install(input:java.io.InputStream)=installed.install(input)
    fun rows():List<PaperHQCoverRow>{val byId=starter.toMutableMap();for(r in installed.rows()){val old=byId.put(r.id,r);require(old==null||old==r)};return byId.values.toList()}
    fun original(expected:PaperHQCoverRow):ByteArray?{
       val s=starter[expected.id];if(s!=null){if(s!=expected)return null
          return app.assets.open("paper_original_covers/"+s.sha+"."+s.type).use{it.readBytes()}.also{require(it.size==s.byteCount&&paperAssetSha256(it)==s.sha)}}
       return installed.original(expected)
    }
}
internal fun paperHQFacet(id:String,h:PaperSearchHints.Row):String{
    // Only the authored CV collection defines the penultimate term as category.
    // Other early-edition entries include prose there, never expose that as a facet.
    return if(Regex("covers:cv-[0-9]{4}").matches(id)&&h.category=="notebook-covers"&&h.terms.lastOrNull()=="Covers"&&h.terms.size>=3)
        h.terms[h.terms.lastIndex-1] else h.category
}
private data class PaperHQIndex(val originals:Map<String,PaperHQCoverRow>,val search:PaperSearchIndex,val hints:PaperSearchHints)
@Composable internal fun PaperOriginalCoverPicker(p:GrapseePaperPalette,current:()->Boolean,onBack:()->Unit,apply:(PaperVisualRef)->Boolean){
    val context=LocalContext.current.applicationContext;val store=remember{PaperOriginalCoverLibrary(context)}
    val scope=rememberCoroutineScope();val owner by rememberUpdatedState(current);val finish by rememberUpdatedState(apply)
    var version by remember{mutableIntStateOf(0)};var query by remember{mutableStateOf("")};var category by remember{mutableStateOf("")}
    var error by remember{mutableStateOf<String?>(null)};var busy by remember{mutableStateOf(false)};var selected by remember{mutableStateOf<PaperHQCoverRow?>(null)}
    val index by produceState<PaperHQIndex?>(null,version){value=null;try{
        value=withContext(Dispatchers.IO){val originals=store.rows();val hints=context.assets.open("paper_asset_catalog/paper-asset-search-metadata-v1.json").use{PaperSearchHints.decode(it.readBytes())}
            val items=originals.map{r->val h=hints.rows[r.id];require(h!=null&&h.sha==r.sha&&"cover" in h.roles)
                PaperAssetEntry(r.id,r.title,h.category,h.roles,r.sha,r.title,r.sha,r.width,r.height,r.byteCount)}
            PaperHQIndex(originals.associateBy{it.id},PaperSearchIndex(items,hints),hints)}
    }catch(e:CancellationException){throw e}catch(_:Exception){error="Could not read installed original covers."}}
    val results by produceState<List<PaperHQCoverRow>>(emptyList(),index,category,query){value=emptyList();val exact=index?:return@produceState
        value=withContext(Dispatchers.Default){val facet=category.takeIf{it.isNotEmpty()}
            (if(query.isBlank())exact.originals.values.sortedBy{it.title} else exact.search.find(query,"cover",null).mapNotNull{exact.originals[it.id]}).filter{r->facet==null||exact.hints.rows[r.id]?.let{paperHQFacet(r.id,it)==facet}==true}}}
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->if(uri!=null&&!busy&&owner()){busy=true
        scope.launch{try{withContext(Dispatchers.IO){requireNotNull(context.contentResolver.openInputStream(uri)).use(store::install)};version++;selected=null;error=null}
            catch(e:CancellationException){throw e}catch(_:Exception){error="This is not an intact Grapsee original-cover pack. Existing covers were kept."}finally{busy=false}}}}
    var ownArt by remember{mutableStateOf<PaperVisualRef?>(null)}
    val photo=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null&&!busy&&owner()){busy=true;scope.launch{try{
            val art=withContext(Dispatchers.IO){
                val name=context.contentResolver.query(uri,arrayOf(android.provider.OpenableColumns.DISPLAY_NAME),null,null,null)?.use{c->if(c.moveToFirst())c.getString(0)else null}
                readPaperVisualUri(context,uri,name?:"Custom cover")}
            if(owner()){ownArt=art;selected=null;error=null}
        }catch(e:CancellationException){throw e}catch(_:Exception){error="This image is unsupported or too large. The previous cover was not changed."}finally{busy=false}}}}
    PaperFullPageDialog(p,onBack){Column(Modifier.fillMaxSize().padding(16.dp)){
        PaperText("Original notebook covers",p,23f,true);Row{PaperTextAction(p,"Back","cover-original-back",!busy,onBack)
        PaperTextAction(p,"Install originals","cover-original-install",!busy&&owner()){picker.launch(arrayOf("*/*"))}}
        PaperText("An original you choose is kept in the note, including any file metadata. Use the regular photo chooser for a metadata-free cover.",p,12f)
        PaperTextAction(p,"Choose original from device","cover-original-device",!busy&&owner()){photo.launch(arrayOf("image/*","image/svg+xml"))}
        ownArt?.let{art->PaperVisualImage(art,p,Modifier.fillMaxWidth(),allowPlayback=false,cover=true)
            PaperText(art.sourceWidth.toString()+" × "+art.sourceHeight+" original",p,12f)
            Row{PaperTextAction(p,"Use my original","cover-original-device-use",!busy&&owner()){if(!finish(art))error="The note changed; the cover was not replaced."}
                PaperTextAction(p,"Clear preview","cover-original-device-cancel",!busy){ownArt=null}}}
        OutlinedTextField(query,{query=it;selected=null},label={Text("Describe your cover")},singleLine=true)
        val facets=remember(index){val r=index;r?.originals?.keys.orEmpty().mapNotNull{id->r?.hints?.rows?.get(id)?.let{h->paperHQFacet(id,h)}}.distinct().sorted()}
        LazyRow{items(listOf("")+facets){f->TextButton({category=f;selected=null}){Text(f.ifEmpty{"All"})}}}
        error?.let{PaperText(it,p,13f)}
        if(index?.originals?.isEmpty()==true)PaperText("Install an original-cover pack. A compatibility thumbnail will never be substituted for an original.",p,14f)
        LazyColumn(Modifier.weight(1f)){items(results,key={it.id}){r->Column(Modifier.fillMaxWidth().heightIn(min=48.dp).clickable(enabled=!busy){ownArt=null;selected=r}.padding(7.dp)){
            PaperText(r.title,p,16f,bold=r==selected);PaperText(r.width.toString()+" × "+r.height+" original",p,12f)}}}
        val candidate=selected?.takeIf{r->r in results}
        val preview by produceState<android.graphics.Bitmap?>(null,candidate){value=null;val r=candidate?:return@produceState
            value=withContext(Dispatchers.IO){store.original(r)?.let{b->val opt=BitmapFactory.Options().apply{var sample=1;while(maxOf(r.width,r.height)/sample>1050)sample*=2;inSampleSize=sample};BitmapFactory.decodeByteArray(b,0,b.size,opt)}}}
        if(candidate!=null){preview?.let{Image(remember(it){it.asImageBitmap()},candidate.title,Modifier.fillMaxWidth().aspectRatio(paperDocumentBannerAspect),contentScale=ContentScale.Crop,filterQuality=FilterQuality.High)}
            PaperTextAction(p,"Use original cover","cover-original-use",!busy&&preview!=null&&owner()){
                busy=true;scope.launch{try{val art=withContext(Dispatchers.IO){val b=requireNotNull(store.original(candidate))
                    paperCreateVisual(b,candidate.type,candidate.title,candidate.id).also{require(it.source.sha==candidate.sha&&it.sourceWidth==candidate.width&&it.sourceHeight==candidate.height)}}
                    if(!owner()||selected!=candidate||!finish(art))error="The note or source artwork changed. No cover was replaced."
                }catch(e:CancellationException){throw e}catch(_:Exception){error="The original cover could not be loaded."}finally{busy=false}}}}
    }}
}
