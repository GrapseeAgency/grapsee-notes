package com.grapsee.notes

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import org.json.JSONObject
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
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
private val noteChooserShape=RoundedCornerShape(17.dp)
@Composable private fun PersonalizationFrame(
    title:String,tag:String,colors:NoteWritingColors,onCancel:()->Unit,
    footer:@Composable RowScope.()->Unit,content:androidx.compose.foundation.lazy.LazyListScope.(Int)->Unit
){
    Dialog(onDismissRequest=onCancel,properties=DialogProperties(usePlatformDefaultWidth=false)){
        BoxWithConstraints(Modifier.fillMaxWidth(.94f).widthIn(max=500.dp)){
            val count=if(maxWidth>=310.dp&&LocalDensity.current.fontScale<=1.30f)2 else 1
            val height=minOf(maxHeight*.91f,650.dp)
            Column(Modifier.fillMaxWidth().height(height).clip(RoundedCornerShape(24.dp)).background(colors.panel)
                .border(1.dp,colors.edge,RoundedCornerShape(24.dp)).padding(12.dp).testTag(tag)){
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    Text(title,Modifier.weight(1f),color=colors.ink,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=22.sp)
                    TextButton(onClick=onCancel){Text("Cancel",color=colors.accent)}
                }
                LazyColumn(Modifier.fillMaxWidth().weight(1f).testTag("note-choice-list"),verticalArrangement=Arrangement.spacedBy(8.dp),
                    contentPadding=PaddingValues(vertical=6.dp)){content(count)}
                Row(Modifier.fillMaxWidth().heightIn(min=54.dp),horizontalArrangement=Arrangement.End,verticalAlignment=Alignment.CenterVertically,content=footer)
            }
        }
    }
}
@Composable private fun PrimaryChoice(text:String,tag:String,colors:NoteWritingColors,enabled:Boolean=true,action:()->Unit){
    Button(action,Modifier.heightIn(min=48.dp).testTag(tag),enabled=enabled,shape=RoundedCornerShape(14.dp),
        colors=ButtonDefaults.buttonColors(containerColor=colors.accent,contentColor=readableNoteInk(colors.accent))){
        Text(text,fontWeight=FontWeight.SemiBold)
    }
}
@Composable private fun SectionLabel(title:String,colors:NoteWritingColors){
    Text(title,color=colors.ink,fontSize=15.sp,fontWeight=FontWeight.SemiBold)
}
@Composable internal fun NoteChoiceLoading(title:String,colors:NoteWritingColors,error:String?,onCancel:()->Unit){
    Dialog(onDismissRequest=onCancel){
        Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.panel).padding(20.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Text(title,color=colors.ink,fontSize=19.sp,fontFamily=FontFamily.Serif)
            Spacer(Modifier.height(12.dp))
            if(error==null)CircularProgressIndicator(color=colors.accent)else Text(error,color=colors.ink)
            TextButton(onClick=onCancel){Text("Close",color=colors.accent)}
        }
    }
}
@Composable internal fun NoteCoverChooser(catalog:NotePersonalizationCatalog,draft:Draft,dark:Boolean,colors:NoteWritingColors,onCancel:()->Unit,onApply:(Int?)->Unit){
    var chosen by rememberSaveable(draft.draftId){mutableStateOf(draft.artIndex)}
    PersonalizationFrame("Cover illustration","note-cover-chooser",colors,onCancel,footer={
        TextButton(onClick=onCancel,modifier=Modifier.testTag("editor-art-cancel")){Text("Cancel",color=colors.accent)}
        PrimaryChoice("Use cover","editor-art-apply",colors){onApply(chosen)}
    }){columns->
        item{
            val selected=catalog.covers.firstOrNull{it.index==chosen}
            Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.background).border(1.dp,colors.edge,noteChooserShape).padding(10.dp).testTag("editor-cover-preview")){
                if(selected!=null)NoteCoverImage(selected.index,dark,Modifier.fillMaxWidth().height(132.dp).clip(RoundedCornerShape(12.dp)),selected.title,actualTag="editor-selected-cover")
                Text(selected?.title?:"Automatic cover",color=colors.ink,fontWeight=FontWeight.Bold,fontFamily=FontFamily.Serif,fontSize=17.sp)
                Text(selected?.meaning?:"Keep an automatic cover chosen by Grapsee Notes.",color=colors.muted,fontSize=13.sp)
            }
        }
        item{
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clip(noteChooserShape).background(colors.background)
                .border(if(chosen==null)2.dp else 1.dp,if(chosen==null)colors.accent else colors.edge,noteChooserShape)
                .clickable{chosen=null}.testTag("editor-art-auto").semantics{selected=chosen==null}.padding(10.dp),
                verticalAlignment=Alignment.CenterVertically){Text("Automatic cover",color=colors.ink,modifier=Modifier.weight(1f));if(chosen==null)Text("✓",color=colors.accent)}
        }
        items(catalog.covers.chunked(columns)){row->
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(7.dp)){
                for(cover in row){
                    val active=chosen==cover.index
                    Column(Modifier.weight(1f).clip(noteChooserShape).background(colors.background)
                        .border(if(active)2.dp else .7.dp,if(active)colors.accent else colors.edge,noteChooserShape)
                        .clickable{chosen=cover.index}.testTag("editor-art-"+cover.index).semantics{selected=active;contentDescription=cover.title}.padding(6.dp)){
                        NoteCoverImage(cover.index,dark,Modifier.fillMaxWidth().height(if(columns==2)88.dp else 125.dp).clip(RoundedCornerShape(10.dp)))
                        Text(cover.title+(if(active)"  ✓" else ""),color=colors.ink,fontSize=13.sp,fontWeight=FontWeight.SemiBold,maxLines=2)
                        Text(cover.meaning,color=colors.muted,fontSize=11.sp,maxLines=2,overflow=TextOverflow.Ellipsis)
                    }
                }
                repeat(columns-row.size){Spacer(Modifier.weight(1f))}
            }
        }
    }
}
private val extraPaperColors=listOf("#FDF6EF","#FFFFFF","#FFF1D7","#E4EADD","#DCE8EB","#E8E1F2","#F4DCD8","#262524","#1A2221","#172638")
private val extraPenColors=listOf("#221B13","#4E3426","#526941","#294B68","#6F334B","#9B4625","#856324","#FFFFFF","#F2E5CE","#F8D76E","#68D9C2","#E5B7F7")
@Composable private fun ColorChoices(label:String,tag:String,values:List<String>,input:String,onChange:(String)->Unit,colors:NoteWritingColors){
    val options=remember(values){values.distinct().map{it to requireNotNull(writerSpanColor(it))}}
    val selectedColor=remember(input){canonicalNoteColor(input)}
    Column(verticalArrangement=Arrangement.spacedBy(6.dp)){
        SectionLabel(label,colors)
        LazyRow(horizontalArrangement=Arrangement.spacedBy(5.dp)){
            item{Box(Modifier.size(48.dp).clip(RoundedCornerShape(12.dp)).border(if(input.isBlank())2.dp else 1.dp,colors.accent,RoundedCornerShape(12.dp))
                .clickable{onChange("")}.testTag("$tag-default").semantics{contentDescription="Use theme "+label.lowercase(Locale.ROOT);selected=input.isBlank()},
                contentAlignment=Alignment.Center){Text("Auto",color=colors.ink,fontSize=11.sp)}}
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
        val valid=input.isBlank()||canonicalNoteColor(input)!=null
        BasicTextField(input,{if(it.length<=7)onChange(it.uppercase(Locale.ROOT))},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp)
            .clip(RoundedCornerShape(12.dp)).background(colors.background).border(1.dp,colors.edge,RoundedCornerShape(12.dp)).padding(11.dp)
            .testTag("$tag-hex").semantics{contentDescription="$label custom hex color"},
            singleLine=true,textStyle=TextStyle(color=colors.ink,fontSize=16.sp),cursorBrush=SolidColor(colors.accent),
            keyboardOptions=KeyboardOptions(capitalization=KeyboardCapitalization.Characters,keyboardType=KeyboardType.Ascii),
            decorationBox={inner->Box{if(input.isEmpty())Text("#RRGGBB or theme color",color=colors.muted,fontSize=14.sp);inner()}})
        if(!valid)Text("Enter a six-digit color, such as #F8EDDB.",color=colors.ink,fontSize=12.sp)
    }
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
    PersonalizationFrame("Personalize note","note-theme-chooser",colors,onCancel,footer={
        TextButton(onClick=onCancel,modifier=Modifier.testTag("editor-theme-cancel")){Text("Cancel",color=colors.accent)}
        PrimaryChoice("Apply theme","editor-theme-apply",colors,valid){failed=!onApply(choice,canonicalNoteColor(paper),canonicalNoteColor(pen))}
    }){columns->
        item{
            Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(preview.background).border(1.dp,preview.edge,noteChooserShape).padding(13.dp).testTag("editor-theme-preview")){
                Text(theme?.title?:"Grapsee default",color=preview.pen,fontFamily=FontFamily.Serif,fontSize=23.sp,fontWeight=FontWeight.Bold)
                Box(Modifier.fillMaxWidth().padding(vertical=7.dp).height(1.dp).background(preview.accent))
                Text("A quiet page of your own.",color=preview.pen,fontFamily=FontFamily.Serif,fontSize=17.sp)
                Text("Ideas, details and everything worth remembering.",color=preview.pen,fontFamily=FontFamily.Serif,fontSize=14.sp)
                if(noteContrast(preview.pen,preview.background)<4.5f)
                    Text("This pen and paper combination may be difficult to read.",color=preview.ink,fontSize=12.sp,modifier=Modifier.padding(top=6.dp))
                if(failed)Text("Could not apply these colors. Your note is unchanged.",color=preview.ink,fontSize=12.sp)
            }
        }
        item{SectionLabel("Twenty note themes",colors)}
        item{
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clip(noteChooserShape).background(colors.background)
                .border(if(choice==null)2.dp else 1.dp,if(choice==null)colors.accent else colors.edge,noteChooserShape)
                .clickable{select(null)}.testTag("editor-theme-default").semantics{selected=choice==null}.padding(10.dp),
                verticalAlignment=Alignment.CenterVertically){Text("Automatic • Grapsee default",Modifier.weight(1f),color=colors.ink);if(choice==null)Text("✓",color=colors.accent)}
        }
        items(catalog.themes.chunked(columns)){row->
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(7.dp)){
                for(t in row){
                    val active=choice==t.index;val p=remember(t,dark,draft.checklist){noteWritingColors(t,dark,draft.checklist,null,null)}
                    Column(Modifier.weight(1f).heightIn(min=88.dp).clip(noteChooserShape).background(p.background)
                        .border(if(active)2.dp else 1.dp,if(active)colors.accent else p.edge,noteChooserShape)
                        .clickable{select(t.index)}.testTag("editor-theme-choice-"+t.index)
                        .semantics{selected=active;contentDescription=t.title}.padding(9.dp)){
                        Text(t.title+(if(active)" ✓" else ""),color=p.ink,fontWeight=FontWeight.SemiBold,fontFamily=FontFamily.Serif,fontSize=16.sp,maxLines=2)
                        Box(Modifier.width(27.dp).padding(vertical=4.dp).height(2.dp).background(p.accent))
                        Text(t.meaning,color=p.muted,fontSize=11.sp,maxLines=2,overflow=TextOverflow.Ellipsis)
                    }
                }
                repeat(columns-row.size){Spacer(Modifier.weight(1f))}
            }
        }
        item{ColorChoices("Paper color","editor-paper",catalog.themes.map{if(dark)it.dark.background else it.light.background}+extraPaperColors,paper,{paper=it;failed=false},colors)}
        item{ColorChoices("Writing pen","editor-pen",catalog.themes.map{if(dark)it.dark.ink else it.light.ink}+extraPenColors,pen,{pen=it;failed=false},colors)}
    }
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
            TextButton(onClick={choice=null;confirming=false;failed=false},modifier=Modifier.testTag("editor-template-back")){Text("All templates",color=colors.accent)}
            PrimaryChoice(if(confirming)"Replace writing" else "Use template",if(confirming)"editor-template-confirm-replace" else "editor-template-use",colors){
                if(draft.hasWrittenContent&&!confirming)confirming=true else if(!onUse(selected,confirming))failed=true
            }
        }else TextButton(onClick=onCancel,modifier=Modifier.testTag("editor-template-cancel")){Text("Cancel",color=colors.accent)}
    }){columns->
        if(selected!=null){
            if(confirming){            item{
                Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.background).border(1.dp,colors.accent,noteChooserShape).padding(12.dp)){
                    Text("Replace your current title and writing?",color=colors.ink,fontWeight=FontWeight.Bold)
                    Text("The template replaces text and tasks. Your folder, cover, theme, and attachments stay. You can Undo this change.",color=colors.muted,fontSize=13.sp)
                    TextButton(onClick={confirming=false;failed=false},modifier=Modifier.testTag("editor-template-cancel-replace")){Text("Keep my writing",color=colors.accent)}
                }
            }
            }else{

            item{
                Column(Modifier.fillMaxWidth().clip(noteChooserShape).background(colors.background).border(1.dp,colors.edge,noteChooserShape).padding(14.dp)){
                    Text(selected.description,color=colors.muted,fontSize=14.sp)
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
            item{Text("Twenty ready-to-edit starting points. Choose one to preview before using it.",color=colors.muted,fontSize=13.sp)}
            items(catalog.templates.chunked(columns)){row->
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(7.dp)){
                    for(t in row)Column(Modifier.weight(1f).heightIn(min=122.dp).clip(noteChooserShape).background(colors.background)
                        .border(1.dp,colors.edge,noteChooserShape).clickable{choice=t.id;failed=false;confirming=false}.testTag("editor-template-"+t.id).padding(10.dp)){
                        Text(t.title,color=colors.ink,fontWeight=FontWeight.Bold,fontFamily=FontFamily.Serif,fontSize=16.sp,maxLines=2)
                        Text(if(t.checklist)"CHECKLIST" else "NOTE",color=colors.accent,fontSize=10.sp,fontWeight=FontWeight.SemiBold,modifier=Modifier.padding(vertical=3.dp))
                        Text(templateExcerpt(t),color=colors.pen,fontFamily=FontFamily.Serif,fontSize=12.sp,maxLines=3,overflow=TextOverflow.Ellipsis)
                    }
                    repeat(columns-row.size){Spacer(Modifier.weight(1f))}
                }
            }
        }
    }
}
