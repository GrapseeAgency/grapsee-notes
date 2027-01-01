package com.grapsee.notes

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import org.json.JSONObject
import java.util.Locale
import kotlin.math.roundToInt
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

internal data class NoteThemeColors(val background:String,val ink:String,val muted:String,val accent:String,val edge:String,val secondary:String)
internal data class NoteTheme(val index:Int,val id:String,val title:String,val meaning:String,val light:NoteThemeColors,val dark:NoteThemeColors)
internal data class NoteCover(val index:Int,val title:String,val meaning:String)
internal data class NotePersonalizationCatalog(val covers:List<NoteCover>,val themes:List<NoteTheme>,val templates:List<NoteTemplate>)

/** Single native typed projection of the shared versioned catalog. */
internal fun parseNotePersonalizationCatalog(json:String):NotePersonalizationCatalog{
    val root=JSONObject(json)
    require(root.getInt("version")==1)
    fun text(o:JSONObject,k:String)=o.getString(k).also{require(it.isNotBlank())}
    fun color(o:JSONObject,k:String)=requireNotNull(canonicalNoteColor(o.getString(k)))
    fun colors(o:JSONObject)=NoteThemeColors(color(o,"background"),color(o,"ink"),color(o,"muted"),color(o,"accent"),color(o,"edge"),color(o,"secondary"))
    val coverRows=root.getJSONArray("covers")
    val themeRows=root.getJSONArray("themes")
    val templateRows=root.getJSONArray("templates")
    require(coverRows.length()==noteAppearanceCount&&themeRows.length()==noteAppearanceCount&&templateRows.length()==20)
    val covers=List(coverRows.length()){i->coverRows.getJSONObject(i).let{o->
        NoteCover(o.getInt("index"),text(o,"title"),text(o,"meaning")).also{require(it.index==i)}
    }}
    val themes=List(themeRows.length()){i->themeRows.getJSONObject(i).let{o->
        NoteTheme(o.getInt("index"),text(o,"id"),text(o,"title"),text(o,"meaning"),colors(o.getJSONObject("light")),colors(o.getJSONObject("dark")))
            .also{require(it.index==i)}
    }}
    val templates=List(templateRows.length()){i->templateRows.getJSONObject(i).let{o->
        val runs=o.getJSONArray("runs")
        NoteTemplate(text(o,"id"),text(o,"title"),text(o,"description"),text(o,"noteTitle"),o.getString("body"),
            o.getBoolean("checklist"),List(runs.length()){j->runs.getJSONObject(j).let{r->
                RichRun(r.getInt("start"),r.getInt("end"),text(r,"key"),text(r,"value"))
            }}).also{require(validNoteTemplate(it))}
    }}
    require(covers.map{it.title}.distinct().size==covers.size)
    require(themes.map{it.id}.distinct().size==themes.size)
    require(templates.map{it.id}.distinct().size==templates.size)
    require(runCatching{templates.map{templateArtworkGlyph(it.id)}.toSet().size==20}.getOrDefault(false))
    return NotePersonalizationCatalog(covers,themes,templates)
}

@Immutable
internal data class NoteWritingColors(
    val background:Color,val ink:Color,val muted:Color,val accent:Color,val edge:Color,val panel:Color,
    val pen:Color,val customized:Boolean,val customBackground:Boolean,
)
internal fun noteContrast(a:Color,b:Color):Float{
    val x=a.luminance();val y=b.luminance()
    return (maxOf(x,y)+.05f)/(minOf(x,y)+.05f)
}
internal fun readableNoteInk(background:Color):Color{
    val dark=Color(0xff211b13);val light=Color(0xfffff8ec)
    val warm=if(noteContrast(dark,background)>=noteContrast(light,background))dark else light
    if(noteContrast(warm,background)>=4.5f)return warm
    // Arbitrary midtone paper can make both warm inks slightly too low.
    return if(noteContrast(Color.Black,background)>=noteContrast(Color.White,background))Color.Black else Color.White
}
/** Untouched default selection retains the approved original palette.
 * Paper changes the real surface; pen changes unstyled note writing only. */
internal fun noteWritingColors(theme:NoteTheme?,dark:Boolean,checklist:Boolean,paperColor:String?,penColor:String?):NoteWritingColors{
    val defaultBg=if(checklist)if(dark)Color(0xff141315)else Color(0xfffdf6ef)else if(dark)Color(0xff17221d)else Color(0xfffdf1df)
    val defaultInk=if(dark)Color(0xffffe8c3)else Color(0xff291e0f)
    val defaultMuted=if(dark)Color(0xffb9a48e)else Color(0xff72654e)
    val defaultAccent=if(dark)Color(0xffccae68)else Color(0xff8c6d36)
    val defaultEdge=if(dark)Color(0xff89764f)else Color(0xffdec3a1)
    val defaultPanel=if(dark)if(checklist)Color(0xff201f1e)else Color(0xff202b25)else Color(0xfffff7eb)
    val palette=theme?.let{if(dark)it.dark else it.light}
    fun hex(v:String?,fallback:Color)=v?.let(::writerSpanColor)?:fallback
    val paper=paperColor?.let(::writerSpanColor)
    val explicitPen=penColor?.let(::writerSpanColor)
    val bg=paper?:hex(palette?.background,defaultBg)
    val rawInk=hex(palette?.ink,defaultInk)
    val customBackground=theme!=null||paper!=null
    if(!customBackground)return NoteWritingColors(defaultBg,defaultInk,defaultMuted,defaultAccent,defaultEdge,defaultPanel,
        explicitPen?:defaultInk,explicitPen!=null,false)
    val ink=if(noteContrast(rawInk,bg)>=4.5f)rawInk else readableNoteInk(bg)
    val rawMuted=hex(palette?.muted,defaultMuted)
    val softened=lerp(ink,bg,.20f)
    val muted=when{noteContrast(rawMuted,bg)>=4.5f->rawMuted;noteContrast(softened,bg)>=4.5f->softened;else->ink}
    val rawAccent=hex(palette?.accent,defaultAccent)
    val alternateAccent=if(bg.luminance()<.35f)Color(0xffffd58a)else Color(0xff59451f)
    val accent=when{
        noteContrast(rawAccent,bg)>=4.5f->rawAccent
        noteContrast(alternateAccent,bg)>=4.5f->alternateAccent
        else->ink
    }
    val edge=hex(palette?.edge,lerp(ink,bg,.70f)).let{if(noteContrast(it,bg)>=1.35f)it else lerp(ink,bg,.62f)}
    val panel=lerp(bg,ink,if(bg.luminance()<.35f).075f else .035f)
    return NoteWritingColors(bg,ink,muted,accent,edge,panel,explicitPen?:ink,true,true)
}

internal const val newCoverSourceWidth=768
internal const val newCoverSourceHeight=450
/** Decode only as many actual source pixels as the current crop needs. Power
 * of two buckets are stable across minor layout changes, with a small floor
 * on quality and no up-front full-bitmap allocation for list thumbnails. */
internal fun coverDecodeSample(sourceWidth:Int,sourceHeight:Int,targetWidth:Int,targetHeight:Int):Int{
    val w=targetWidth.coerceAtLeast(1);val h=targetHeight.coerceAtLeast(1)
    var sample=1
    while(sample<8&&sourceWidth/(sample*2)>=w&&sourceHeight/(sample*2)>=h)sample*=2
    return sample
}
private data class CoverDecodeKey(val resource:Int,val sample:Int)
private data class CoverDecodeState(val key:CoverDecodeKey,val bitmap:Bitmap?,val failed:Boolean=false)
private object CoverBitmaps {
    // Pixel memory, not just number of keys. Active ImageBitmap wrappers may
    // retain an evicted bitmap; never recycle pixels still visible on screen.
    private val cache=object:LruCache<CoverDecodeKey,Bitmap>(8*1024*1024){
        override fun sizeOf(key:CoverDecodeKey,value:Bitmap)=value.allocationByteCount.coerceAtLeast(1)
    }
    private val locks=ConcurrentHashMap<CoverDecodeKey,Any>()
    fun get(key:CoverDecodeKey):Bitmap?=cache.get(key)
    fun decode(resources:Resources,key:CoverDecodeKey):Bitmap?{
        val lock=locks.computeIfAbsent(key){Any()}
        return synchronized(lock){
            cache.get(key)?:BitmapFactory.decodeResource(resources,key.resource,BitmapFactory.Options().apply{
                inScaled=false;inSampleSize=key.sample;inPreferredConfig=Bitmap.Config.ARGB_8888
            })?.also{cache.put(key,it)}
        }
    }
}
@Composable internal fun NoteCoverImage(index:Int,dark:Boolean,modifier:Modifier=Modifier,description:String?=null,actualTag:String?=null){
    val context=LocalContext.current
    val res=remember(index,dark){context.resources.getIdentifier((if(dark)"dark_" else "light_")+"expand_thumb_"+index,"drawable",context.packageName)}
    val actualModifier=if(actualTag==null)Modifier else Modifier.testTag(actualTag)
    if(res==0){
        Box(modifier.background(Color(0xff362e27)),contentAlignment=Alignment.Center){Text("Cover unavailable",color=Color.White,fontSize=11.sp)}
    }else if(index<10){
        // Approved original small cover resources retain their exact prior
        // direct rendering. Only newly supplied large images need this path.
        Image(painterResource(res),description,modifier.then(actualModifier),contentScale=ContentScale.Crop)
    }else BoxWithConstraints(modifier){
        val density=LocalDensity.current
        val targetWidth=if(maxWidth.value.isFinite())with(density){maxWidth.roundToPx()}else newCoverSourceWidth
        val targetHeight=if(maxHeight.value.isFinite())with(density){maxHeight.roundToPx()}else newCoverSourceHeight
        val key=CoverDecodeKey(res,coverDecodeSample(newCoverSourceWidth,newCoverSourceHeight,targetWidth,targetHeight))
        val cached=remember(key){CoverBitmaps.get(key)}
        val loaded by produceState(CoverDecodeState(key,cached),key){
            value=CoverDecodeState(key,cached)
            if(cached==null){
                val bitmap=try{withContext(Dispatchers.IO){CoverBitmaps.decode(context.resources,key)}}
                catch(cancel:CancellationException){throw cancel}
                catch(_:Exception){null}
                currentCoroutineContext().ensureActive()
                value=CoverDecodeState(key,bitmap,bitmap==null)
            }
        }
        // A previous cover or sample must never represent the current
        // selection while a new IO decode is running or a lazy cell is reused.
        val actual=loaded.takeIf{it.key==key}
        val bitmap=actual?.bitmap
        if(bitmap!=null){
            val image=remember(bitmap){bitmap.asImageBitmap()}
            Image(bitmap=image,contentDescription=description,modifier=Modifier.fillMaxSize().then(actualModifier),contentScale=ContentScale.Crop)
        }else{
            val loading=actual?.failed!=true
            val showLabel=maxWidth>=65.dp&&maxHeight>=30.dp
            Box(Modifier.fillMaxSize().background(if(dark)Color(0xff272421)else Color(0xffeee4d6))
                .semantics{contentDescription=if(loading)"Loading cover" else "Cover unavailable"},contentAlignment=Alignment.Center){
                if(showLabel)Text(if(loading)"Loading cover" else "Cover unavailable",
                    color=if(dark)Color(0xffe0cbb0)else Color(0xff524332),fontSize=10.sp)
            }
        }
    }
}
/** Private user cover pixels share the same bounded display policy as the
 * supplied cover resources. The cache key retains only a digest, never a
 * giant encoded image string; decode and validation never block composition. */
private data class CustomCoverDecodeKey(val digest:String,val sample:Int)
private data class CustomCoverDecodeState(val cover:CustomNoteCover,val sample:Int,val bitmap:Bitmap?,val failed:Boolean=false)
private object CustomCoverBitmaps{
    private val cache=object:LruCache<CustomCoverDecodeKey,Bitmap>(8*1024*1024){
        override fun sizeOf(key:CustomCoverDecodeKey,value:Bitmap)=value.allocationByteCount.coerceAtLeast(1)
    }
    private val locks=Array(16){Any()}
    fun load(cover:CustomNoteCover,sample:Int):Bitmap?{
        if(!cover.isValid)return null
        val bytes=cover.bytes()
        if(bytes.isEmpty()||bytes.size>2*1024*1024)return null
        val digest=java.security.MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString(""){String.format(Locale.ROOT,"%02x",it.toInt() and 255)}
        val key=CustomCoverDecodeKey(digest,sample)
        val lock=locks[(key.hashCode() and Int.MAX_VALUE)%locks.size]
        return synchronized(lock){
            cache.get(key)?:run{
                val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
                BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
                if(bounds.outWidth!=cover.width||bounds.outHeight!=cover.height)return@synchronized null
                BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{
                    inSampleSize=sample;inScaled=false;inPreferredConfig=Bitmap.Config.ARGB_8888
                })?.also{cache.put(key,it)}
            }
        }
    }
}
@Composable internal fun CustomNoteCoverImage(
    cover:CustomNoteCover,dark:Boolean,modifier:Modifier=Modifier,description:String?=null,actualTag:String?=null,contentScale:ContentScale=ContentScale.Crop,
    filterQuality:FilterQuality=FilterQuality.Low,
){
    BoxWithConstraints(modifier){
        val density=LocalDensity.current
        val targetWidth=if(maxWidth.value.isFinite())with(density){maxWidth.roundToPx()}else cover.width
        val targetHeight=if(maxHeight.value.isFinite())with(density){maxHeight.roundToPx()}else cover.height
        val sample=coverDecodeSample(cover.width,cover.height,targetWidth,targetHeight)
        val loaded by produceState(CustomCoverDecodeState(cover,sample,null),cover,sample){
            value=CustomCoverDecodeState(cover,sample,null)
            val bitmap=try{withContext(Dispatchers.IO){CustomCoverBitmaps.load(cover,sample)}}
            catch(cancel:CancellationException){throw cancel}
            catch(_:Exception){null}
            currentCoroutineContext().ensureActive()
            value=CustomCoverDecodeState(cover,sample,bitmap,bitmap==null)
        }
        // Reused lazy rows must not render an earlier user's cover even for
        // one frame while the new actual private bytes are decoding.
        val current=loaded.takeIf{it.cover==cover&&it.sample==sample}
        val bitmap=current?.bitmap
        if(bitmap!=null){
            val image=remember(bitmap){bitmap.asImageBitmap()}
            Image(bitmap=image,contentDescription=description,
                modifier=Modifier.fillMaxSize().then(if(actualTag==null)Modifier else Modifier.testTag(actualTag)),contentScale=contentScale,filterQuality=filterQuality)
        }else{
            val loading=current?.failed!=true
            val showLabel=maxWidth>=65.dp&&maxHeight>=30.dp
            Box(Modifier.fillMaxSize().background(if(dark)Color(0xff272421)else Color(0xffeee4d6))
                .semantics{contentDescription=if(loading)"Loading custom cover" else "Custom cover unavailable"},contentAlignment=Alignment.Center){
                if(showLabel)Text(if(loading)"Loading cover" else "Cover unavailable",
                    color=if(dark)Color(0xffe0cbb0)else Color(0xff524332),fontSize=10.sp)
            }
        }
    }
}
private val noteChooserShape=RoundedCornerShape(17.dp)
/** Stable meaningful native pictograms for all twenty real editable templates.
 * These are decorative vector strokes, not emoji or invented command labels. */
internal enum class TemplateArtworkGlyph {
    Meeting,Daily,Weekly,Project,Study,Reading,Research,Brainstorm,Travel,Gratitude,Habit,Grocery,Packing,Event,Interview,Budget,Recipe,Workout,Learning,Decision
}
internal fun templateArtworkGlyph(id:String):TemplateArtworkGlyph=when(id){
    "meeting-notes"->TemplateArtworkGlyph.Meeting
    "daily-planner"->TemplateArtworkGlyph.Daily
    "weekly-review"->TemplateArtworkGlyph.Weekly
    "project-plan"->TemplateArtworkGlyph.Project
    "study-notes"->TemplateArtworkGlyph.Study
    "reading-journal"->TemplateArtworkGlyph.Reading
    "research-brief"->TemplateArtworkGlyph.Research
    "brainstorm"->TemplateArtworkGlyph.Brainstorm
    "travel-plan"->TemplateArtworkGlyph.Travel
    "gratitude-journal"->TemplateArtworkGlyph.Gratitude
    "habit-checklist"->TemplateArtworkGlyph.Habit
    "grocery-list"->TemplateArtworkGlyph.Grocery
    "packing-checklist"->TemplateArtworkGlyph.Packing
    "event-plan"->TemplateArtworkGlyph.Event
    "interview-notes"->TemplateArtworkGlyph.Interview
    "budget-plan"->TemplateArtworkGlyph.Budget
    "recipe"->TemplateArtworkGlyph.Recipe
    "workout-log"->TemplateArtworkGlyph.Workout
    "learning-roadmap"->TemplateArtworkGlyph.Learning
    "decision-record"->TemplateArtworkGlyph.Decision
    else->error("Unknown note template: $id")
}
@Composable private fun TemplateArtworkIcon(id:String,color:Color,modifier:Modifier=Modifier){
    val kind=templateArtworkGlyph(id)
    val standard=when(kind){
        TemplateArtworkGlyph.Meeting->ExpandedGlyph.Person
        TemplateArtworkGlyph.Daily->ExpandedGlyph.CalendarCheck
        TemplateArtworkGlyph.Weekly->ExpandedGlyph.Clock
        TemplateArtworkGlyph.Project->ExpandedGlyph.Folder
        TemplateArtworkGlyph.Study->ExpandedGlyph.Book
        TemplateArtworkGlyph.Reading->ExpandedGlyph.Note
        TemplateArtworkGlyph.Research->ExpandedGlyph.Search
        TemplateArtworkGlyph.Brainstorm->ExpandedGlyph.Callout
        TemplateArtworkGlyph.Travel->ExpandedGlyph.Location
        TemplateArtworkGlyph.Gratitude->ExpandedGlyph.Heart
        TemplateArtworkGlyph.Habit->ExpandedGlyph.ListGlyph
        TemplateArtworkGlyph.Packing->ExpandedGlyph.Briefcase
        TemplateArtworkGlyph.Learning->ExpandedGlyph.Cap
        TemplateArtworkGlyph.Decision->ExpandedGlyph.Check
        else->null
    }
    if(standard!=null){ExpandedIcon(standard,color,modifier);return}
    Canvas(modifier){
        val w=size.width;val h=size.height;val sw=(minOf(w,h)*.065f).coerceAtLeast(1f)
        fun line(x:Float,y:Float,a:Float,b:Float)=drawLine(color,Offset(w*x,h*y),Offset(w*a,h*b),sw,StrokeCap.Round)
        fun ring(x:Float,y:Float,r:Float)=drawCircle(color,minOf(w,h)*r,Offset(w*x,h*y),style=Stroke(sw))
        fun rounded(x:Float,y:Float,ww:Float,hh:Float)=drawRoundRect(color,Offset(w*x,h*y),Size(w*ww,h*hh),CornerRadius(minOf(w,h)*.065f),style=Stroke(sw))
        when(kind){
            TemplateArtworkGlyph.Grocery->{
                line(.05f,.17f,.19f,.17f);line(.19f,.17f,.32f,.69f);line(.32f,.69f,.84f,.69f)
                line(.27f,.35f,.93f,.35f);line(.93f,.35f,.83f,.59f);line(.83f,.59f,.30f,.59f)
                ring(.38f,.84f,.07f);ring(.78f,.84f,.07f)
            }
            TemplateArtworkGlyph.Event->{
                rounded(.14f,.21f,.72f,.67f);line(.14f,.39f,.86f,.39f);line(.30f,.10f,.30f,.31f);line(.70f,.10f,.70f,.31f)
                line(.50f,.48f,.50f,.79f);line(.34f,.635f,.66f,.635f)
            }
            TemplateArtworkGlyph.Interview->{
                rounded(.08f,.13f,.84f,.74f);ring(.33f,.36f,.12f)
                drawArc(color,180f,180f,false,Offset(w*.13f,h*.48f),Size(w*.40f,h*.31f),style=Stroke(sw))
                line(.61f,.34f,.80f,.34f);line(.61f,.50f,.80f,.50f);line(.61f,.66f,.75f,.66f)
            }
            TemplateArtworkGlyph.Budget->{
                line(.12f,.12f,.12f,.88f);line(.12f,.88f,.90f,.88f)
                rounded(.25f,.58f,.13f,.27f);rounded(.46f,.42f,.13f,.43f);rounded(.67f,.22f,.13f,.63f)
            }
            TemplateArtworkGlyph.Recipe->{
                line(.28f,.26f,.28f,.89f);line(.14f,.12f,.14f,.40f);line(.28f,.12f,.28f,.40f);line(.42f,.12f,.42f,.40f);line(.14f,.40f,.42f,.40f)
                line(.74f,.13f,.74f,.89f);line(.74f,.13f,.62f,.49f);line(.62f,.49f,.74f,.49f)
            }
            TemplateArtworkGlyph.Workout->{
                ring(.63f,.18f,.09f);line(.55f,.31f,.40f,.48f);line(.40f,.48f,.64f,.65f)
                line(.64f,.65f,.81f,.90f);line(.40f,.48f,.24f,.70f);line(.24f,.70f,.08f,.75f)
                line(.55f,.31f,.75f,.45f);line(.75f,.45f,.92f,.39f);line(.53f,.33f,.34f,.36f);line(.34f,.36f,.22f,.24f)
            }
            else->error("Unmapped template artwork")
        }
    }
}
@Composable private fun ChooserIcon(glyph:ExpandedGlyph,colors:NoteWritingColors,modifier:Modifier=Modifier.size(22.dp)){
    ExpandedIcon(glyph,colors.accent,modifier)
}
@Composable private fun PersonalizationFrame(
    title:String,tag:String,colors:NoteWritingColors,onCancel:()->Unit,
    listState:LazyListState=rememberLazyListState(),
    footer:@Composable ()->Unit,content:androidx.compose.foundation.lazy.LazyListScope.(Int)->Unit
){
    Dialog(onDismissRequest=onCancel,properties=DialogProperties(usePlatformDefaultWidth=false)){
        BoxWithConstraints(Modifier.fillMaxWidth(.94f).widthIn(max=500.dp)){
            val fontScale=LocalDensity.current.fontScale
            val count=if(maxWidth>=310.dp&&fontScale<=1.30f)2 else 1
            val shortHeader=maxWidth<350.dp||fontScale>1.20f
            val stackedFooter=maxWidth<360.dp||fontScale>1.10f
            val height=minOf(maxHeight*.91f,650.dp)
            Column(Modifier.fillMaxWidth().height(height).shadow(9.dp,RoundedCornerShape(24.dp))
                .clip(RoundedCornerShape(24.dp)).background(Brush.verticalGradient(listOf(lerp(colors.panel,colors.background,.38f),colors.panel)))
                .border(1.dp,colors.edge,RoundedCornerShape(24.dp)).padding(12.dp).testTag(tag)){
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.size(36.dp).clip(CircleShape).background(colors.background)
                        .border(1.dp,colors.edge,CircleShape),contentAlignment=Alignment.Center){
                        ChooserIcon(when(tag){"note-cover-chooser"->ExpandedGlyph.ImageIcon;"note-theme-chooser"->ExpandedGlyph.Palette;else->ExpandedGlyph.Note},colors)
                    }
                    Spacer(Modifier.width(8.dp))
                    Text(title,Modifier.weight(1f),color=colors.ink,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=22.sp)
                    SecondaryChoice("Close",tag+"-close",ExpandedGlyph.Close,colors,iconOnly=shortHeader,action=onCancel)
                }
                LazyColumn(Modifier.fillMaxWidth().weight(1f).testTag("note-choice-list"),state=listState,verticalArrangement=Arrangement.spacedBy(8.dp),
                    contentPadding=PaddingValues(vertical=6.dp)){content(count)}
                if(stackedFooter){
                    Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.End,verticalArrangement=Arrangement.spacedBy(3.dp)){footer()}
                }else Row(Modifier.fillMaxWidth().heightIn(min=54.dp),horizontalArrangement=Arrangement.spacedBy(8.dp,Alignment.End),verticalAlignment=Alignment.CenterVertically){footer()}
            }
        }
    }
}
@Composable private fun PrimaryChoice(text:String,tag:String,colors:NoteWritingColors,enabled:Boolean=true,action:()->Unit){
    val shape=RoundedCornerShape(30.dp)
    val fill=if(enabled)colors.accent else lerp(colors.panel,colors.accent,.42f)
    val ink=readableNoteInk(fill)
    // Visual pill is compact and wide; the actual semantics/touch surface is
    // still at least 48dp. Labels can expand rather than being clipped.
    Box(Modifier.heightIn(min=48.dp).widthIn(min=104.dp).testTag(tag)
        .clickable(enabled=enabled,role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
        Row(Modifier.widthIn(min=104.dp).heightIn(min=36.dp).clip(shape)
            .background(fill).border(1.dp,colors.edge,shape).padding(horizontal=13.dp,vertical=7.dp),
            horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
            ExpandedIcon(ExpandedGlyph.Check,ink,Modifier.size(17.dp).testTag("chooser-action-icon-"+tag))
            Spacer(Modifier.width(7.dp));Text(text,color=ink,fontSize=14.sp,fontWeight=FontWeight.SemiBold)
        }
    }
}
/** Secondary native action: real short outlined pill, clear icon and
 * label; an adaptive icon-only close still has the full accessible name. */
@Composable private fun SecondaryChoice(
    label:String,tag:String,glyph:ExpandedGlyph,colors:NoteWritingColors,enabled:Boolean=true,iconOnly:Boolean=false,action:()->Unit,
){
    val shape=RoundedCornerShape(28.dp)
    val tint=if(enabled)colors.accent else colors.muted
    Box(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag(tag)
        .clickable(enabled=enabled,role=Role.Button,onClick=action)
        .then(if(iconOnly)Modifier.semantics{contentDescription=label} else Modifier),contentAlignment=Alignment.Center){
        Row(Modifier.heightIn(min=34.dp).clip(shape).background(colors.background.copy(alpha=.72f)).border(1.dp,colors.edge,shape)
            .padding(horizontal=if(iconOnly)9.dp else 11.dp,vertical=6.dp),horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
            ExpandedIcon(glyph,tint,Modifier.size(18.dp).testTag("chooser-action-icon-"+tag))
            if(!iconOnly){Spacer(Modifier.width(6.dp));Text(label,color=tint,fontSize=14.sp,fontWeight=FontWeight.Medium)}
        }
    }
}
/** Visible, equal-sized actual mode/shortcut tile, with a real glyph and
 * readable label rather than a tiny icon-only control. No nested click target. */
@Composable private fun ChooserModeTile(
    title:String,subtitle:String,glyph:ExpandedGlyph,tag:String,colors:NoteWritingColors,
    modifier:Modifier=Modifier,active:Boolean=false,enabled:Boolean=true,loading:Boolean=false,
    swatch:Color?=null,onClick:()->Unit,
){
    val shape=RoundedCornerShape(15.dp)
    Column(modifier.heightIn(min=82.dp).clip(shape)
        .background(if(active)lerp(colors.background,colors.accent,.09f)else colors.background)
        .border(if(active)2.dp else 1.dp,if(active)colors.accent else colors.edge,shape)
        .clickable(enabled=enabled,role=Role.Button,onClick=onClick)
        .testTag(tag).then(if(tag=="editor-art-auto"||tag=="editor-custom-cover-import"||tag=="editor-art-none")Modifier.semantics{selected=active}else Modifier).padding(10.dp),verticalArrangement=Arrangement.spacedBy(4.dp)){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).background(swatch?:colors.panel)
                .border(.8.dp,colors.edge,RoundedCornerShape(10.dp)),contentAlignment=Alignment.Center){
                ExpandedIcon(glyph,swatch?.let(::readableNoteInk)?:colors.accent,Modifier.size(25.dp).testTag("chooser-mode-icon-"+tag))
            }
            Spacer(Modifier.weight(1f))
            if(loading)CircularProgressIndicator(Modifier.size(20.dp),color=colors.accent,strokeWidth=2.dp)
            else ChooserIcon(if(active)ExpandedGlyph.Check else ExpandedGlyph.Arrow,colors,Modifier.size(18.dp))
        }
        Text(title,color=colors.ink,fontFamily=FontFamily.Serif,fontSize=15.sp,fontWeight=FontWeight.SemiBold)
        Text(subtitle,color=colors.muted,fontSize=11.sp,lineHeight=14.sp)
    }
}
@Composable private fun SectionLabel(title:String,colors:NoteWritingColors,glyph:ExpandedGlyph=ExpandedGlyph.Note){
    Row(verticalAlignment=Alignment.CenterVertically){
        ChooserIcon(glyph,colors,Modifier.size(19.dp))
        Spacer(Modifier.width(7.dp))
        Text(title,color=colors.ink,fontSize=15.sp,fontWeight=FontWeight.SemiBold)
    }
}
@Composable internal fun NoteChoiceLoading(title:String,colors:NoteWritingColors,error:String?,onCancel:()->Unit){
    Dialog(onDismissRequest=onCancel){
        Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.panel).padding(20.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Text(title,color=colors.ink,fontSize=19.sp,fontFamily=FontFamily.Serif)
            Spacer(Modifier.height(12.dp))
            if(error==null)CircularProgressIndicator(color=colors.accent)else Text(error,color=colors.ink)
            SecondaryChoice("Close","note-choice-loading-close",ExpandedGlyph.Close,colors,action=onCancel)
        }
    }
}
/** A picked image stays staged until the owner accepts Apply. The generic
 * candidate is the app's actual validated image model: no URI or text-only
 * placeholder. Its native preview is supplied by the real image loader. */
internal enum class NoteCoverChoiceMode { Automatic, Preset, CurrentCustom, ImportedCustom, Hidden }
internal fun shouldStageImportedCover(handledRevision:Long,revision:Long,hasCandidate:Boolean):Boolean=
    hasCandidate&&revision!=handledRevision

@Composable internal fun <C:Any> NoteCoverChooser(
    catalog:NotePersonalizationCatalog,draft:Draft,dark:Boolean,colors:NoteWritingColors,
    onCancel:()->Unit,currentCustom:C?,importedCandidate:C?,candidateRevision:Long,importBusy:Boolean,importError:String?,
    onPickCustom:()->Unit,onApply:(Int?,C?)->Boolean,onHide:()->Boolean,customPreview:@Composable (C,Modifier)->Unit,
){
    var chosen by rememberSaveable(draft.draftId){mutableStateOf(if(currentCustom==null&&importedCandidate==null)draft.artIndex else null)}
    // Save only a small selection mode and handled VM revision. The actual
    // private bytes live in the active ViewModel/draft and never SavedState.
    var modeValue by rememberSaveable(draft.draftId){mutableStateOf(when{
        importedCandidate!=null->NoteCoverChoiceMode.ImportedCustom.ordinal
        currentCustom!=null->NoteCoverChoiceMode.CurrentCustom.ordinal
        draft.hideCover==true->NoteCoverChoiceMode.Hidden.ordinal
        draft.artIndex!=null->NoteCoverChoiceMode.Preset.ordinal
        else->NoteCoverChoiceMode.Automatic.ordinal
    })}
    var handledRevision by rememberSaveable(draft.draftId){mutableStateOf(candidateRevision)}
    var applyFailed by rememberSaveable(draft.draftId){mutableStateOf(false)}
    val mode=NoteCoverChoiceMode.entries.getOrElse(modeValue){NoteCoverChoiceMode.Automatic}
    val stagedCustom=when(mode){
        NoteCoverChoiceMode.CurrentCustom->currentCustom
        NoteCoverChoiceMode.ImportedCustom->importedCandidate
        else->null
    }
    val missingCustom=mode in setOf(NoteCoverChoiceMode.CurrentCustom,NoteCoverChoiceMode.ImportedCustom)&&stagedCustom==null
    val missingPreset=mode==NoteCoverChoiceMode.Preset&&catalog.covers.none{it.index==chosen}
    // A canceled picker and an Activity recreation do not create a new
    // revision. Thus a manually selected preset cannot be overwritten by an
    // old pending image; an explicit newly imported image can replace it.
    LaunchedEffect(candidateRevision,importedCandidate){
        if(shouldStageImportedCover(handledRevision,candidateRevision,importedCandidate!=null)){
            handledRevision=candidateRevision;modeValue=NoteCoverChoiceMode.ImportedCustom.ordinal
            chosen=null;applyFailed=false
        }
    }
    PersonalizationFrame("Cover illustration","note-cover-chooser",colors,onCancel,footer={
        SecondaryChoice("Cancel","editor-art-cancel",ExpandedGlyph.Close,colors,action=onCancel)
        PrimaryChoice("Use cover","editor-art-apply",colors,!importBusy&&!missingCustom&&!missingPreset){
            val index=if(mode==NoteCoverChoiceMode.Preset)chosen else null
            val accepted=if(mode==NoteCoverChoiceMode.Hidden)onHide()else onApply(index,stagedCustom)
            if(!accepted)applyFailed=true
        }
    }){columns->
        item(key="cover-preview"){
            val selected=catalog.covers.firstOrNull{mode==NoteCoverChoiceMode.Preset&&it.index==chosen}
            val custom=stagedCustom
            val title=if(mode==NoteCoverChoiceMode.Hidden)"No cover" else if(custom!=null)"Your photo" else if(missingCustom)"Choose your image again" else if(missingPreset)"Choose cover again" else selected?.title?:"Automatic cover"
            val description=if(mode==NoteCoverChoiceMode.Hidden)"This note will have no automatic or custom cover artwork." else if(custom!=null)"Ready to apply to this note." else if(missingCustom)"Import the missing photo again, or select another cover." else if(missingPreset)"Select another artwork." else selected?.meaning?:"Use the app's original cover choices."
            Column(Modifier.fillMaxWidth().clip(noteChooserShape)
                .background(Brush.horizontalGradient(listOf(colors.background,lerp(colors.background,colors.panel,.55f))))
                .border(1.dp,colors.edge,noteChooserShape).padding(10.dp).testTag("editor-cover-preview")){
                val art:@Composable (Modifier)->Unit={mod->
                    if(custom!=null)Box(mod.clip(RoundedCornerShape(10.dp)).testTag("editor-custom-cover-preview")){
                        customPreview(custom,Modifier.fillMaxSize())
                    }else if(selected!=null)NoteCoverImage(selected.index,dark,mod.clip(RoundedCornerShape(10.dp)),selected.title,actualTag="editor-selected-cover")
                    else Box(mod.then(if(mode==NoteCoverChoiceMode.Hidden)Modifier.testTag("paper-cover-none-preview")else Modifier).clip(RoundedCornerShape(10.dp)).background(colors.panel).border(.7.dp,colors.edge,RoundedCornerShape(10.dp)),contentAlignment=Alignment.Center){
                        ChooserIcon(if(mode==NoteCoverChoiceMode.Hidden||missingCustom||missingPreset)ExpandedGlyph.ImageOff else ExpandedGlyph.Bloom,colors,Modifier.size(32.dp))
                    }
                }
                val words:@Composable ()->Unit={
                    Text(if(missingCustom||missingPreset)"SELECT AGAIN" else "CURRENT SELECTION",color=colors.accent,fontSize=10.sp,fontWeight=FontWeight.SemiBold)
                    Text(title,color=colors.ink,fontFamily=FontFamily.Serif,fontSize=17.sp,fontWeight=FontWeight.Bold)
                    Text(description,color=colors.muted,fontSize=12.sp,lineHeight=16.sp)
                    if(selected!=null)Text("Illustration "+(selected.index+1)+" of "+catalog.covers.size,color=colors.accent,fontSize=11.sp,modifier=Modifier.padding(top=2.dp))
                }
                if(columns==2||custom==null&&selected==null){
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                        if(custom==null&&selected==null)art(Modifier.size(64.dp))
                        else art(Modifier.width(118.dp).aspectRatio(768f/450f))
                        Spacer(Modifier.width(12.dp));Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(3.dp)){words()}
                    }
                }else{
                    Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.Center){
                        art(Modifier.widthIn(max=190.dp).fillMaxWidth().aspectRatio(768f/450f))
                    }
                    Spacer(Modifier.height(7.dp));words()
                }
                if(applyFailed)Text("This cover could not be applied. Your note is unchanged.",color=colors.ink,fontSize=13.sp,modifier=Modifier.padding(top=5.dp))
            }
        }
        item(key="cover-modes"){
            val customChoice:@Composable (Modifier)->Unit={mod->
                ChooserModeTile(
                    if(importBusy)"Preparing image…" else if(stagedCustom!=null)"Replace your photo" else "Choose your photo",
                    if(importBusy)"Please wait" else "Import a picture",
                    ExpandedGlyph.ImageIcon,"editor-custom-cover-import",colors,mod,
                    active=stagedCustom!=null,enabled=!importBusy,loading=importBusy,onClick=onPickCustom)
            }
            val autoChoice:@Composable (Modifier)->Unit={mod->
                ChooserModeTile("Automatic","Let Grapsee choose",ExpandedGlyph.Bloom,"editor-art-auto",colors,mod,
                    active=mode==NoteCoverChoiceMode.Automatic,enabled=!importBusy){
                    chosen=null;modeValue=NoteCoverChoiceMode.Automatic.ordinal;applyFailed=false
                }
            }
            Column(verticalArrangement=Arrangement.spacedBy(6.dp)){
                if(columns==2)Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    customChoice(Modifier.weight(1f));autoChoice(Modifier.weight(1f))
                }else{customChoice(Modifier.fillMaxWidth());autoChoice(Modifier.fillMaxWidth())}
                ChooserModeTile("No cover","Hide all cover artwork",ExpandedGlyph.ImageOff,"editor-art-none",colors,Modifier.fillMaxWidth(),
                    active=mode==NoteCoverChoiceMode.Hidden,enabled=!importBusy){chosen=null;modeValue=NoteCoverChoiceMode.Hidden.ordinal;applyFailed=false}
                if(!importError.isNullOrBlank())Text(importError,color=colors.ink,fontSize=13.sp,modifier=Modifier.padding(horizontal=6.dp).testTag("editor-custom-cover-error"))
            }
        }
        item(key="cover-gallery-heading"){
            Row(Modifier.fillMaxWidth().padding(vertical=2.dp),verticalAlignment=Alignment.CenterVertically){
                Column(Modifier.weight(1f)){
                    SectionLabel(catalog.covers.size.toString()+" illustrated covers",colors,ExpandedGlyph.ImageIcon)
                    Text("Tap an illustration to preview, then use cover.",color=colors.muted,fontSize=11.sp,modifier=Modifier.padding(top=3.dp))
                }
                Box(Modifier.clip(CircleShape).background(colors.background).border(.8.dp,colors.edge,CircleShape).padding(horizontal=9.dp,vertical=5.dp)){
                    Text(catalog.covers.size.toString(),color=colors.accent,fontSize=12.sp,fontWeight=FontWeight.Bold)
                }
            }
        }
        items(catalog.covers.chunked(columns),key={row->"cover-row-"+row.first().index}){row->
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(7.dp)){
                for(cover in row){
                    val active=mode==NoteCoverChoiceMode.Preset&&chosen==cover.index
                    Column(Modifier.weight(1f).clip(noteChooserShape)
                        .background(if(active)lerp(colors.background,colors.accent,.08f)else colors.background)
                        .border(if(active)2.dp else .7.dp,if(active)colors.accent else colors.edge,noteChooserShape)
                        .clickable(enabled=!importBusy,role=Role.Button){chosen=cover.index;modeValue=NoteCoverChoiceMode.Preset.ordinal;applyFailed=false}
                        .testTag("editor-art-"+cover.index).semantics{selected=active;contentDescription=cover.title+". "+cover.meaning}.padding(6.dp)){
                        Box{
                            NoteCoverImage(cover.index,dark,Modifier.fillMaxWidth().aspectRatio(768f/450f).clip(RoundedCornerShape(10.dp)))
                            if(active)Box(Modifier.align(Alignment.TopEnd).padding(5.dp).size(24.dp).clip(CircleShape)
                                .background(colors.background).border(1.dp,colors.accent,CircleShape),contentAlignment=Alignment.Center){
                                ChooserIcon(ExpandedGlyph.Check,colors,Modifier.size(15.dp))
                            }
                        }
                        Row(Modifier.fillMaxWidth().padding(top=5.dp),verticalAlignment=Alignment.CenterVertically){
                            Text(cover.title,Modifier.weight(1f),color=colors.ink,fontFamily=FontFamily.Serif,fontSize=14.sp,fontWeight=FontWeight.SemiBold,maxLines=2)
                            if(!active)ChooserIcon(ExpandedGlyph.Arrow,colors,Modifier.size(16.dp))
                        }
                        Text(cover.meaning,color=colors.muted,fontSize=11.sp,lineHeight=14.sp,maxLines=2,overflow=TextOverflow.Ellipsis)
                    }
                }
                repeat(columns-row.size){Spacer(Modifier.weight(1f))}
            }
        }
    }
}

private val extraPaperColors=listOf("#FDF6EF","#FFFFFF","#FFF1D7","#E4EADD","#DCE8EB","#E8E1F2","#F4DCD8","#262524","#1A2221","#172638")
private val extraPenColors=listOf("#221B13","#4E3426","#526941","#294B68","#6F334B","#9B4625","#856324","#FFFFFF","#F2E5CE","#F8D76E","#68D9C2","#E5B7F7")
internal fun noteRgbHex(red:Int,green:Int,blue:Int):String=
    String.format(Locale.ROOT,"#%02X%02X%02X",red.coerceIn(0,255),green.coerceIn(0,255),blue.coerceIn(0,255))

@Composable private fun ColorChoices(label:String,tag:String,values:List<String>,input:String,onChange:(String)->Unit,colors:NoteWritingColors,fallbackColor:Color){
    val options=remember(values){values.distinct().map{it to requireNotNull(writerSpanColor(it))}}
    val selectedColor=remember(input){canonicalNoteColor(input)}
    val liveColor=selectedColor?.let(::writerSpanColor)?:fallbackColor
    val red=(liveColor.red*255f).roundToInt().coerceIn(0,255)
    val green=(liveColor.green*255f).roundToInt().coerceIn(0,255)
    val blue=(liveColor.blue*255f).roundToInt().coerceIn(0,255)
    var adjustOpen by rememberSaveable(tag){mutableStateOf(false)}
    val keyboard=LocalSoftwareKeyboardController.current
    val focus=LocalFocusManager.current
    Column(verticalArrangement=Arrangement.spacedBy(6.dp)){
        SectionLabel(label,colors,if(tag=="editor-paper")ExpandedGlyph.Palette else ExpandedGlyph.Pencil)
        LazyRow(horizontalArrangement=Arrangement.spacedBy(5.dp)){
            item{Box(Modifier.size(48.dp).clip(RoundedCornerShape(12.dp)).border(if(input.isBlank())2.dp else 1.dp,colors.accent,RoundedCornerShape(12.dp))
                .clickable{onChange("")}.testTag("$tag-default").semantics{contentDescription="Use theme "+label.lowercase(Locale.ROOT);selected=input.isBlank()},
                contentAlignment=Alignment.Center){
                    Column(horizontalAlignment=Alignment.CenterHorizontally){
                        ChooserIcon(ExpandedGlyph.Bloom,colors,Modifier.size(17.dp))
                        Text("Auto",color=colors.ink,fontSize=10.sp)
                    }
                }}
            items(options,key={it.first}){(value,swatch)->
                val active=selectedColor==value
                Box(Modifier.size(48.dp).clickable{onChange(value)}.testTag("$tag-"+value.removePrefix("#"))
                    .semantics{selected=active;contentDescription="$label $value"},contentAlignment=Alignment.Center){
                    Box(Modifier.size(42.dp).clip(CircleShape).background(swatch)
                        .border(if(active)3.dp else 1.dp,if(active)colors.accent else colors.edge,CircleShape),contentAlignment=Alignment.Center){
                        if(active)Text("✓",color=readableNoteInk(swatch),fontWeight=FontWeight.Bold)
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clip(RoundedCornerShape(14.dp)).background(colors.background)
            .border(1.dp,colors.edge,RoundedCornerShape(14.dp))
            .clickable(role=Role.Button){adjustOpen=!adjustOpen}
            .testTag("$tag-adjust-color").semantics{stateDescription=if(adjustOpen)"Expanded" else "Collapsed"}.padding(horizontal=10.dp,vertical=8.dp),
            verticalAlignment=Alignment.CenterVertically){
            Box(Modifier.size(30.dp).clip(CircleShape).background(liveColor).border(1.dp,colors.edge,CircleShape),contentAlignment=Alignment.Center){
                ChooserIcon(ExpandedGlyph.Adjust,colors.copy(accent=readableNoteInk(liveColor)),Modifier.size(17.dp))
            }
            Spacer(Modifier.width(9.dp))
            Column(Modifier.weight(1f)){
                Text("Adjust color",color=colors.ink,fontSize=14.sp,fontWeight=FontWeight.SemiBold)
                Text(if(input.isBlank())"Theme color • "+noteRgbHex(red,green,blue) else noteRgbHex(red,green,blue),color=colors.muted,fontSize=12.sp)
            }
            ChooserIcon(if(adjustOpen)ExpandedGlyph.Close else ExpandedGlyph.Palette,colors,Modifier.size(19.dp))
        }
        if(adjustOpen){
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.background)
                .border(1.dp,colors.accent,RoundedCornerShape(14.dp)).padding(10.dp).testTag("$tag-rgb-controls")){
                Text("Mix your own color",color=colors.ink,fontSize=14.sp,fontWeight=FontWeight.Medium)
                Box(Modifier.fillMaxWidth().height(42.dp).clip(RoundedCornerShape(9.dp)).background(liveColor)
                    .border(1.dp,colors.edge,RoundedCornerShape(9.dp)),contentAlignment=Alignment.Center){
                    Text(noteRgbHex(red,green,blue),color=readableNoteInk(liveColor),fontWeight=FontWeight.SemiBold)
                }
                RgbChoiceChannel(label,tag,"Red",red,colors){onChange(noteRgbHex(it,green,blue))}
                RgbChoiceChannel(label,tag,"Green",green,colors){onChange(noteRgbHex(red,it,blue))}
                RgbChoiceChannel(label,tag,"Blue",blue,colors){onChange(noteRgbHex(red,green,it))}
            }
        }
        val valid=input.isBlank()||canonicalNoteColor(input)!=null
        BasicTextField(input,{if(it.length<=7)onChange(it.uppercase(Locale.ROOT))},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp)
            .clip(RoundedCornerShape(12.dp)).background(colors.background).border(1.dp,colors.edge,RoundedCornerShape(12.dp)).padding(11.dp)
            .testTag("$tag-hex").semantics{contentDescription="$label custom hex color"},
            singleLine=true,textStyle=TextStyle(color=colors.ink,fontSize=16.sp),cursorBrush=SolidColor(colors.accent),
            keyboardOptions=KeyboardOptions(capitalization=KeyboardCapitalization.Characters,keyboardType=KeyboardType.Ascii,imeAction=ImeAction.Done),
            keyboardActions=KeyboardActions(onDone={focus.clearFocus();keyboard?.hide()}),
            decorationBox={inner->Row(verticalAlignment=Alignment.CenterVertically){
                ChooserIcon(ExpandedGlyph.Pencil,colors,Modifier.size(17.dp))
                Spacer(Modifier.width(8.dp));Box(Modifier.weight(1f)){if(input.isEmpty())Text("#RRGGBB or theme color",color=colors.muted,fontSize=14.sp,maxLines=1,overflow=TextOverflow.Ellipsis);inner()}
            }})
        if(!valid)Text("Enter a six-digit color, such as #F8EDDB.",color=colors.ink,fontSize=12.sp)
    }
}
@Composable private fun RgbChoiceChannel(label:String,tag:String,channel:String,value:Int,colors:NoteWritingColors,onChange:(Int)->Unit){
    Column(Modifier.fillMaxWidth()){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            Text(channel,color=colors.ink,fontSize=13.sp,fontWeight=FontWeight.Medium,modifier=Modifier.weight(1f))
            Text(value.toString(),color=colors.muted,fontSize=13.sp)
        }
        Slider(value=value.toFloat(),onValueChange={onChange(it.roundToInt())},valueRange=0f..255f,
            modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("$tag-rgb-"+channel.lowercase(Locale.ROOT))
                .semantics{contentDescription="$label $channel channel"},
            colors=SliderDefaults.colors(thumbColor=colors.accent,activeTrackColor=colors.accent,inactiveTrackColor=colors.edge))
    }
}
/** Four actual content items before the grouped palette rows. Keep this
 * navigation arithmetic shared with the native direct-control regression. */
internal fun themeManualItemIndex(themeCount:Int,columns:Int):Int{
    require(themeCount>=0&&columns in 1..2)
    return 4+(themeCount+columns-1)/columns
}
@Composable internal fun NoteThemeChooser(catalog:NotePersonalizationCatalog,draft:Draft,dark:Boolean,colors:NoteWritingColors,onCancel:()->Unit,onApply:(Int?,String?,String?)->Boolean){
    var choice by rememberSaveable(draft.draftId){mutableStateOf(draft.themeIndex)}
    var paper by rememberSaveable(draft.draftId){mutableStateOf(draft.paperColor.orEmpty())}
    var pen by rememberSaveable(draft.draftId){mutableStateOf(draft.penColor.orEmpty())}
    var failed by rememberSaveable(draft.draftId){mutableStateOf(false)}
    val theme=catalog.themes.firstOrNull{it.index==choice}
    val preview=remember(theme,dark,draft.checklist,paper,pen){noteWritingColors(theme,dark,draft.checklist,canonicalNoteColor(paper),canonicalNoteColor(pen))}
    val valid=(paper.isBlank()||canonicalNoteColor(paper)!=null)&&(pen.isBlank()||canonicalNoteColor(pen)!=null)
    fun select(index:Int?){choice=index;paper="";pen="";failed=false}
    val listState=rememberLazyListState()
    val scope=rememberCoroutineScope()
    PersonalizationFrame("Note theme","note-theme-chooser",colors,onCancel,listState=listState,footer={
        SecondaryChoice("Cancel","editor-theme-cancel",ExpandedGlyph.Close,colors,action=onCancel)
        PrimaryChoice("Apply theme","editor-theme-apply",colors,valid){failed=!onApply(choice,canonicalNoteColor(paper),canonicalNoteColor(pen))}
    }){columns->
        val rows=catalog.themes.chunked(columns)
        // Four real list items precede the palette rows. The manual edit
        // shortcuts target the actual separate paper/pen editor rows, not a
        // modal within a modal or an invisible color setting.
        val firstManual=themeManualItemIndex(catalog.themes.size,columns)
        item(key="theme-preview"){
            Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(preview.background)
                .border(1.dp,preview.edge,noteChooserShape).padding(12.dp).testTag("editor-theme-preview")){
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(11.dp),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.size(52.dp).clip(RoundedCornerShape(13.dp)).background(preview.panel).border(.8.dp,preview.edge,RoundedCornerShape(13.dp)),contentAlignment=Alignment.Center){
                        Text("Aa",color=preview.pen,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=26.sp)
                    }
                    Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(3.dp)){
                        Text("LIVE WRITING PREVIEW",color=preview.ink,fontSize=10.sp,fontWeight=FontWeight.SemiBold)
                        Text(if(theme==null&&(paper.isNotBlank()||pen.isNotBlank()))"Custom colors" else theme?.title?:"Grapsee default",color=preview.pen,fontFamily=FontFamily.Serif,fontSize=19.sp,fontWeight=FontWeight.Bold)
                        Text("A quiet page of your own.",color=preview.pen,fontFamily=FontFamily.Serif,fontSize=14.sp)
                    }
                }
                Box(Modifier.fillMaxWidth().padding(top=9.dp,bottom=6.dp).height(1.dp).background(preview.accent))
                Text("Paper "+noteRgbHex((preview.background.red*255).roundToInt(),(preview.background.green*255).roundToInt(),(preview.background.blue*255).roundToInt())+
                    "  ·  Pen "+noteRgbHex((preview.pen.red*255).roundToInt(),(preview.pen.green*255).roundToInt(),(preview.pen.blue*255).roundToInt()),
                    color=preview.muted,fontSize=11.sp)
                if(noteContrast(preview.pen,preview.background)<4.5f)
                    Text("This paper and pen combination may be difficult to read.",color=preview.ink,fontSize=12.sp,modifier=Modifier.padding(top=4.dp))
                if(failed)Text("Could not apply these colors. Your note is unchanged.",color=preview.ink,fontSize=12.sp)
            }
        }
        item(key="theme-direct-colors"){
            Column(verticalArrangement=Arrangement.spacedBy(6.dp)){
                val paperShortcut:@Composable (Modifier)->Unit={mod->
                    ChooserModeTile("Paper color","Edit background",ExpandedGlyph.Note,"editor-theme-paper-direct",colors,mod,
                        swatch=preview.background,onClick={scope.launch{listState.scrollToItem(firstManual)}})
                }
                val penShortcut:@Composable (Modifier)->Unit={mod->
                    ChooserModeTile("Pen color","Edit writing ink",ExpandedGlyph.Pencil,"editor-theme-pen-direct",colors,mod,
                        swatch=preview.pen,onClick={scope.launch{listState.scrollToItem(firstManual+1)}})
                }
                if(columns==2)Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    paperShortcut(Modifier.weight(1f));penShortcut(Modifier.weight(1f))
                }else{paperShortcut(Modifier.fillMaxWidth());penShortcut(Modifier.fillMaxWidth())}
            }
        }
        item(key="theme-gallery-heading"){
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                Column(Modifier.weight(1f)){
                    SectionLabel(catalog.themes.size.toString()+" note themes",colors,ExpandedGlyph.Palette)
                    Text("Pick a ready-made palette, or customize paper and ink above.",color=colors.muted,fontSize=12.sp,modifier=Modifier.padding(top=4.dp))
                }
                Box(Modifier.clip(CircleShape).background(colors.background).border(.8.dp,colors.edge,CircleShape).padding(horizontal=9.dp,vertical=5.dp)){
                    Text(catalog.themes.size.toString(),color=colors.accent,fontSize=12.sp,fontWeight=FontWeight.Bold)
                }
            }
        }
        item(key="theme-automatic"){
            val original=choice==null&&paper.isBlank()&&pen.isBlank()
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clip(noteChooserShape).background(colors.background)
                .border(if(original)2.dp else 1.dp,if(original)colors.accent else colors.edge,noteChooserShape)
                .clickable(role=Role.Button){select(null)}.testTag("editor-theme-default").semantics{selected=original}.padding(10.dp),
                verticalAlignment=Alignment.CenterVertically){
                ChooserIcon(ExpandedGlyph.Bloom,colors);Spacer(Modifier.width(8.dp))
                Column(Modifier.weight(1f)){
                    Text("Original Grapsee",color=colors.ink,fontFamily=FontFamily.Serif,fontWeight=FontWeight.SemiBold)
                    Text("Return to the app's original scene",color=colors.muted,fontSize=11.sp)
                }
                ChooserIcon(if(original)ExpandedGlyph.Check else ExpandedGlyph.Arrow,colors)
            }
        }
        items(rows,key={row->"theme-row-"+row.first().id}){row->
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(7.dp)){
                for(t in row){
                    val active=choice==t.index;val p=remember(t,dark,draft.checklist){noteWritingColors(t,dark,draft.checklist,null,null)}
                    Column(Modifier.weight(1f).heightIn(min=104.dp).clip(noteChooserShape).background(p.background)
                        .border(if(active)2.dp else 1.dp,if(active)p.accent else p.edge,noteChooserShape)
                        .clickable(role=Role.Button){select(t.index)}.testTag("editor-theme-choice-"+t.index)
                        .semantics{selected=active;contentDescription=t.title+". "+t.meaning}.padding(10.dp)){
                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                            Text("Aa",color=p.ink,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=25.sp)
                            Spacer(Modifier.width(8.dp))
                            Box(Modifier.size(16.dp).clip(CircleShape).background(p.accent).border(1.dp,p.edge,CircleShape))
                            Spacer(Modifier.weight(1f))
                            ExpandedIcon(if(active)ExpandedGlyph.Check else ExpandedGlyph.Arrow,p.ink,Modifier.size(18.dp))
                        }
                        Box(Modifier.fillMaxWidth().padding(vertical=5.dp).height(1.dp).background(p.accent.copy(alpha=.6f)))
                        Text(t.title,color=p.ink,fontWeight=FontWeight.SemiBold,fontFamily=FontFamily.Serif,fontSize=16.sp,maxLines=2)
                        Text(t.meaning,color=p.muted,fontSize=11.sp,lineHeight=14.sp,maxLines=2,overflow=TextOverflow.Ellipsis)
                        if(active&&(paper.isNotBlank()||pen.isNotBlank()))Text("Custom colors staged",color=p.accent,fontSize=11.sp,modifier=Modifier.padding(top=4.dp))
                    }
                }
                repeat(columns-row.size){Spacer(Modifier.weight(1f))}
            }
        }
        item(key="theme-manual-paper"){
            Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.background).border(1.dp,colors.edge,noteChooserShape).padding(11.dp)
                .testTag("editor-theme-paper-panel"),verticalArrangement=Arrangement.spacedBy(8.dp)){
                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.weight(1f)){SectionLabel("Customize paper",colors,ExpandedGlyph.Note)}
                    SecondaryChoice("Themes","editor-paper-gallery-return",ExpandedGlyph.Back,colors){scope.launch{listState.scrollToItem(0)}}
                }
                Text("Choose a swatch, mix your own color, or enter a hex value.",color=colors.muted,fontSize=12.sp)
                ColorChoices("Paper color","editor-paper",catalog.themes.map{if(dark)it.dark.background else it.light.background}+extraPaperColors,paper,{paper=it;failed=false},colors,preview.background)
            }
        }
        item(key="theme-manual-pen"){
            Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.background).border(1.dp,colors.edge,noteChooserShape).padding(11.dp)
                .testTag("editor-theme-pen-panel"),verticalArrangement=Arrangement.spacedBy(8.dp)){
                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.weight(1f)){SectionLabel("Customize pen",colors,ExpandedGlyph.Pencil)}
                    SecondaryChoice("Themes","editor-pen-gallery-return",ExpandedGlyph.Back,colors){scope.launch{listState.scrollToItem(0)}}
                }
                Text("Set the color used for ordinary writing. Existing explicit rich colors stay intact.",color=colors.muted,fontSize=12.sp)
                ColorChoices("Writing pen","editor-pen",catalog.themes.map{if(dark)it.dark.ink else it.light.ink}+extraPenColors,pen,{pen=it;failed=false},colors,preview.pen)
            }
        }
    }
}

/** Three real, stable categories for the existing twenty editable templates.
 * These labels organize the user-visible catalog without adding fake items. */
internal enum class TemplateShelf(val title:String,val glyph:ExpandedGlyph){
    Plan("Plan & organize",ExpandedGlyph.CalendarCheck),
    Learn("Study & create",ExpandedGlyph.Book),
    Life("Life & habits",ExpandedGlyph.Heart)
}
internal fun templateShelf(id:String):TemplateShelf=when(id){
    "meeting-notes","daily-planner","weekly-review","project-plan","event-plan","budget-plan","decision-record"->TemplateShelf.Plan
    "study-notes","reading-journal","research-brief","brainstorm","interview-notes","learning-roadmap"->TemplateShelf.Learn
    "travel-plan","gratitude-journal","habit-checklist","grocery-list","packing-checklist","recipe","workout-log"->TemplateShelf.Life
    else->error("Unknown template shelf: $id")
}
private fun templateExcerpt(template:NoteTemplate):String=template.body.lineSequence().joinToString("\n"){line->
    if(template.checklist)checklistTask(line)?.let{(if(it.checked)"☑ " else "☐ ")+it.text}?:checklistProseText(line) else line
}.take(260)
@Composable internal fun NoteTemplateChooser(catalog:NotePersonalizationCatalog,draft:Draft,colors:NoteWritingColors,onCancel:()->Unit,onUse:(NoteTemplate,Boolean)->Boolean){
    var choice by rememberSaveable(draft.draftId){mutableStateOf<String?>(null)}
    var confirming by rememberSaveable(draft.draftId){mutableStateOf(false)}
    var failed by rememberSaveable(draft.draftId){mutableStateOf(false)}
    val selected=catalog.templates.firstOrNull{it.id==choice}
    PersonalizationFrame(if(selected==null)"Choose a template" else selected.title,"note-template-chooser",colors,onCancel,footer={
        if(selected!=null){
            SecondaryChoice("All templates","editor-template-back",ExpandedGlyph.Back,colors){choice=null;confirming=false;failed=false}
            PrimaryChoice(if(confirming)"Replace writing" else "Use template",if(confirming)"editor-template-confirm-replace" else "editor-template-use",colors){
                if(draft.hasWrittenContent&&!confirming)confirming=true else if(!onUse(selected,confirming))failed=true
            }
        }else SecondaryChoice("Cancel","editor-template-cancel",ExpandedGlyph.Close,colors,action=onCancel)
    }){columns->
        if(selected!=null){
            if(confirming){            item{
                Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.background).border(1.dp,colors.accent,noteChooserShape).padding(12.dp)){
                    Text("Replace your current title and writing?",color=colors.ink,fontWeight=FontWeight.Bold)
                    Text("The template replaces text and tasks. Your folder, cover, theme, and attachments stay. You can Undo this change.",color=colors.muted,fontSize=13.sp)
                    SecondaryChoice("Keep my writing","editor-template-cancel-replace",ExpandedGlyph.Back,colors){confirming=false;failed=false}
                }
            }
            }else{

            item{
                Column(Modifier.fillMaxWidth().testTag("editor-template-preview").clip(noteChooserShape).background(colors.background).border(1.dp,colors.edge,noteChooserShape).padding(14.dp)){
                    Row(verticalAlignment=Alignment.CenterVertically){
                        TemplateArtworkIcon(selected.id,colors.accent,Modifier.size(30.dp));Spacer(Modifier.width(10.dp))
                        Text(selected.description,color=colors.muted,fontSize=14.sp)
                    }
                    Row(Modifier.fillMaxWidth().padding(top=10.dp),verticalAlignment=Alignment.CenterVertically){
                        ChooserIcon(if(selected.checklist)ExpandedGlyph.ListGlyph else ExpandedGlyph.Pencil,colors,Modifier.size(18.dp))
                        Spacer(Modifier.width(7.dp));Text("Editable preview",color=colors.accent,fontSize=12.sp,fontWeight=FontWeight.SemiBold)
                        Spacer(Modifier.weight(1f));Text("Not applied yet",color=colors.muted,fontSize=11.sp)
                    }
                    Text(selected.noteTitle,color=colors.pen,fontSize=23.sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,modifier=Modifier.padding(vertical=10.dp))
                    Box(Modifier.fillMaxWidth().height(1.dp).background(colors.accent))
                    if(selected.checklist){
                        selected.body.split('\n').forEach{line->
                            val task=checklistTask(line)
                            if(task!=null)Row(Modifier.fillMaxWidth().padding(vertical=5.dp),verticalAlignment=Alignment.CenterVertically){
                                Text(if(task.checked)"☑" else "☐",color=colors.accent,fontSize=17.sp)
                                Spacer(Modifier.width(8.dp));Text(task.text,color=colors.pen,fontFamily=FontFamily.Serif,fontSize=15.sp)
                            }else Text(checklistProseText(line),color=colors.pen,fontFamily=FontFamily.Serif,fontSize=15.sp,modifier=Modifier.padding(vertical=4.dp))
                        }
                    }else{
                        val formatted=remember(selected,colors.accent){styledWriting(selected.body,0,selected.runs,16.sp,linkColor=colors.accent).value}
                        Text(formatted,color=colors.pen,fontFamily=FontFamily.Serif,fontSize=16.sp,lineHeight=22.sp,modifier=Modifier.padding(top=9.dp))
                    }
                    Text("Every field and task becomes editable writing.",color=colors.muted,fontSize=12.sp,modifier=Modifier.padding(top=10.dp))
                }
            }
            }
            if(failed)item{Text("The writing changed or this template could not be applied. Your draft is unchanged.",color=colors.ink,fontSize=13.sp)}
        }else{
            item(key="template-heading"){
                Row(Modifier.fillMaxWidth().padding(vertical=4.dp),verticalAlignment=Alignment.CenterVertically){
                    Column(Modifier.weight(1f)){
                        SectionLabel(catalog.templates.size.toString()+" editable templates",colors,ExpandedGlyph.Note)
                        Text("Choose a real starting point, read the preview, then use it.",color=colors.muted,fontSize=12.sp,modifier=Modifier.padding(top=3.dp))
                    }
                    Box(Modifier.clip(CircleShape).background(colors.background).border(.8.dp,colors.edge,CircleShape).padding(horizontal=9.dp,vertical=5.dp)){
                        Text(catalog.templates.size.toString(),color=colors.accent,fontSize=12.sp,fontWeight=FontWeight.Bold)
                    }
                }
            }
            for(shelf in TemplateShelf.entries){
                val group=catalog.templates.filter{templateShelf(it.id)==shelf}
                if(group.isNotEmpty()){
                    item(key="template-shelf-"+shelf.name){
                        Row(Modifier.fillMaxWidth().padding(top=4.dp),verticalAlignment=Alignment.CenterVertically){
                            SectionLabel(shelf.title,colors,shelf.glyph)
                            Spacer(Modifier.weight(1f))
                            Text(group.size.toString()+" templates",color=colors.muted,fontSize=11.sp)
                        }
                    }
                    items(group.chunked(columns),key={row->"template-row-"+row.first().id}){row->
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            for(t in row)Column(Modifier.weight(1f).heightIn(min=130.dp).clip(noteChooserShape)
                                .background(Brush.verticalGradient(listOf(colors.background,lerp(colors.background,colors.panel,.45f))))
                                .border(.9.dp,colors.edge,noteChooserShape)
                                .clickable(role=Role.Button){choice=t.id;failed=false;confirming=false}
                                .testTag("editor-template-"+t.id).semantics{contentDescription=t.title+". "+t.description+". Preview template."}.padding(10.dp)){
                                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                                    Box(Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(colors.panel)
                                        .border(.8.dp,colors.edge,RoundedCornerShape(12.dp)),contentAlignment=Alignment.Center){
                                        TemplateArtworkIcon(t.id,colors.accent,Modifier.size(28.dp).testTag("editor-template-icon-"+t.id))
                                    }
                                    Spacer(Modifier.weight(1f))
                                    ExpandedIcon(if(t.checklist)ExpandedGlyph.ListGlyph else ExpandedGlyph.Note,colors.muted,Modifier.size(16.dp))
                                }
                                Text(t.title,color=colors.ink,fontWeight=FontWeight.Bold,fontFamily=FontFamily.Serif,fontSize=16.sp,maxLines=2,modifier=Modifier.padding(top=7.dp))
                                Text(if(t.checklist)"CHECKLIST" else "NOTE",color=colors.accent,fontSize=10.sp,fontWeight=FontWeight.SemiBold,modifier=Modifier.padding(vertical=3.dp))
                                Text(t.description,color=colors.muted,fontSize=12.sp,lineHeight=15.sp,maxLines=3,overflow=TextOverflow.Ellipsis)
                                Text(templateExcerpt(t),color=colors.pen,fontFamily=FontFamily.Serif,fontSize=11.sp,maxLines=2,overflow=TextOverflow.Ellipsis,modifier=Modifier.padding(top=5.dp))
                                Row(Modifier.fillMaxWidth().padding(top=7.dp),verticalAlignment=Alignment.CenterVertically){
                                    Text("Preview",color=colors.accent,fontSize=12.sp,fontWeight=FontWeight.SemiBold)
                                    Spacer(Modifier.weight(1f));ExpandedIcon(ExpandedGlyph.Arrow,colors.accent,Modifier.size(16.dp))
                                }
                            }
                            repeat(columns-row.size){Spacer(Modifier.weight(1f))}
                        }
                    }
                }
            }
        }
    }
}
