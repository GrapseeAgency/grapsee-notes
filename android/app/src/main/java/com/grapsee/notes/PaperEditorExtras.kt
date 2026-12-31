package com.grapsee.notes

import android.app.DatePickerDialog
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

internal fun paperCoverResource(index:Int,dark:Boolean):Int?=when(index){
    0->R.drawable.paper_p5_thumb;1->R.drawable.paper_p6;2->R.drawable.paper_p7;3->R.drawable.paper_p4_thumb;4->R.drawable.paper_p8
    5->if(dark)R.drawable.paper_book0d else R.drawable.paper_book0l
    6->if(dark)R.drawable.paper_book1d else R.drawable.paper_book1l
    7->R.drawable.paper_p2;8->R.drawable.paper_p3;9->R.drawable.paper_p11;10->R.drawable.paper_p9;11->R.drawable.paper_p10;12->R.drawable.paper_p12;else->null
}
private val paperCoverNames=listOf("Sailing boat","Pencil and books","Iris flowers","Kingfisher","Sleeping cat","Mountain journal","Daisy notebook","Cottage garden","Cherries","Coffee and croissant","Golden memories","Quiet afternoon","Winter stationery")
@Composable internal fun PaperChecklistProgress(p:GrapseePaperPalette,body:String){
    val rows=draftChecklistLines(body).filter{it.second.text.isNotBlank()};val complete=rows.count{it.second.checked};val fraction=if(rows.isEmpty())0f else complete.toFloat()/rows.size
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
        PaperText("$complete of ${rows.size} completed",p,13f,color=p.secondary)
        Box(Modifier.weight(1f).height(6.dp).clip(RoundedCornerShape(6.dp)).background(p.fill)){Box(Modifier.fillMaxWidth(fraction).fillMaxHeight().background(p.action))}
        PaperText("${(fraction*100).toInt()}%",p,12.5f,true,color=p.action)
    }
}
@Composable internal fun PaperCompletedHeader(p:GrapseePaperPalette,count:Int,expanded:Boolean,onToggle:()->Unit,onClear:()->Unit){
    PaperRule(p);Spacer(Modifier.height(8.dp));Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-checklist-completed").clickable(role=Role.Button,onClick=onToggle),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            GrapseePaperIcon(if(expanded)"ChevronDown"else"ChevronRight",null,Modifier.size(17.dp),tint=p.secondary);PaperText("Completed ($count)",p,16f,true,maxLines=2)
        }
        PaperTextAction(p,"Clear","paper-checklist-clear"){onClear()}
    }
}
@Composable internal fun PaperChecklistToolbar(p:GrapseePaperPalette,enabled:Boolean,onIndent:()->Unit,onSort:()->Unit,onDue:()->Unit,onAttach:()->Unit,onTags:()->Unit){
    val tools=listOf(Triple("Indent","IndentIncrease",onIndent),Triple("Sort","ArrowDownWideNarrow",onSort),Triple("Due date","CalendarDays",onDue),Triple("Attach","Paperclip",onAttach),Triple("Tags","Tags",onTags))
    PaperRule(p);BoxWithConstraints(Modifier.fillMaxWidth()){
        val per=if(maxWidth<275.dp||LocalDensity.current.fontScale>1.35f)3 else 5
        Column{tools.chunked(per).forEach{row->Row(Modifier.fillMaxWidth().heightIn(min=60.dp)){
            row.forEach{(label,icon,action)->Column(Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-checklist-tool-"+label.lowercase().replace(" ","-")).clickable(enabled=enabled,role=Role.Button,onClick=action),verticalArrangement=Arrangement.Center,horizontalAlignment=Alignment.CenterHorizontally){
                GrapseePaperIcon(icon,null,Modifier.size(20.dp),tint=p.text);Spacer(Modifier.height(4.dp));PaperText(label,p,11.2f,maxLines=2)
            }};repeat(per-row.size){Spacer(Modifier.weight(1f))}
        }}}
    }
}
@Composable internal fun PaperLiveFormattingStrip(p:GrapseePaperPalette,enabled:Boolean,onFormat:(String)->Unit,onAll:()->Unit){
    val actions=listOf("Aa" to "all","B" to "bold","I" to "italic","U" to "underline","S" to "strike","Highlight" to "highlight","Bullet list" to "bullet","Numbered list" to "numbered")
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically){
        actions.forEach{(label,id)->Box(Modifier.width(48.dp).heightIn(min=48.dp).testTag("paper-format-$id").clickable(enabled=enabled,role=Role.Button){
            if(id=="all")onAll()else onFormat(if(id=="highlight")"highlight-fef08a" else id)
        },contentAlignment=Alignment.Center){
            when(id){"highlight"->GrapseePaperIcon("Highlighter",label,Modifier.size(21.dp),tint=p.action);"bullet"->GrapseePaperIcon("List",label,Modifier.size(21.dp),tint=p.text);"numbered"->GrapseePaperIcon("ListOrdered",label,Modifier.size(21.dp),tint=p.text);else->Text(label,color=p.text,style=GrapseePaperTypography.style(16f,id=="bold").copy(fontStyle=if(id=="italic")FontStyle.Italic else FontStyle.Normal,textDecoration=when(id){"underline"->androidx.compose.ui.text.style.TextDecoration.Underline;"strike"->androidx.compose.ui.text.style.TextDecoration.LineThrough;else->null}))}
        }}
    }
}
@Composable internal fun PaperChecklistDateDialog(p:GrapseePaperPalette,current:Long?,onClose:()->Unit,onApply:(Long?)->Unit){
    val context=LocalContext.current;val zone=ZoneId.systemDefault()
    val today=remember(current){current?.let{Instant.ofEpochMilli(it).atZone(zone).toLocalDate()}?: LocalDate.now()}
    var date by rememberSaveable(current){mutableStateOf(today.toString())}
    PaperPopupTheme(p){AlertDialog(onDismissRequest=onClose,containerColor=p.surface,title={PaperText("Checklist due date",p,19f,true)},text={Column{
        PaperText("Choose a date for this checklist. It does not create an alarm.",p,13f,color=p.secondary)
        PaperTextAction(p,LocalDate.parse(date).toString(),"paper-checklist-choose-date"){
            val chosen=LocalDate.parse(date);DatePickerDialog(context,{_,y,m,d->date=LocalDate.of(y,m+1,d).toString()},chosen.year,chosen.monthValue-1,chosen.dayOfMonth).show()
        }
        if(current!=null)PaperTextAction(p,"Remove date","paper-checklist-remove-date"){onApply(null)}
    }},confirmButton={TextButton(onClick={onApply(LocalDate.parse(date).atStartOfDay(zone).toInstant().toEpochMilli())}){Text("Apply")}},dismissButton={TextButton(onClick=onClose){Text("Cancel")}})}
}
@Composable internal fun PaperChecklistSortDialog(p:GrapseePaperPalette,onClose:()->Unit,onApply:(Int)->Unit){
    PaperPopupTheme(p){AlertDialog(onDismissRequest=onClose,containerColor=p.surface,title={PaperText("Sort checklist",p,19f,true)},text={Column{
        listOf("Incomplete first","A to Z","Z to A").forEachIndexed{i,label->PaperTextAction(p,label,"paper-checklist-sort-$i"){onApply(i)}}
    }},confirmButton={TextButton(onClick=onClose){Text("Cancel")}})}
}
@Composable internal fun PaperFullPageDialog(p:GrapseePaperPalette,onClose:()->Unit,content:@Composable ()->Unit){
    PaperFullPageDialog(p,onClose,false,content)
}
@Composable private fun PaperFullPageDialog(p:GrapseePaperPalette,onClose:()->Unit,flatSystemChrome:Boolean,content:@Composable ()->Unit){
    Dialog(onDismissRequest=onClose,properties=DialogProperties(usePlatformDefaultWidth=false,decorFitsSystemWindows=false)){
        val window=(LocalView.current.parent as? DialogWindowProvider)?.window
        DisposableEffect(window,p.dark,p.background,flatSystemChrome){
            window?.let{w->
                w.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(p.background.toArgb()))
                WindowCompat.setDecorFitsSystemWindows(w,false)
                if(flatSystemChrome){
                    // This is a genuinely full-page cover picker, not a dimmed
                    // modal sheet. Keep native status/navigation bars and their
                    // contrast, without a dark overlay from the Activity behind it.
                    if(android.os.Build.VERSION.SDK_INT>=30){
                        // Floating Dialog windows can still fit the *parent*
                        // frame to system bars even when decorFits=false.
                        // Keep the full actual cover window within the display;
                        // PaperPortraitPage handles its real status/nav/IME
                        // insets below instead of fitting them a second time.
                        val attrs=w.attributes
                        attrs.setFitInsetsTypes(0)
                        attrs.setFitInsetsSides(0)
                        attrs.layoutInDisplayCutoutMode=android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                        w.attributes=attrs
                    }
                    w.clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND)
                    w.setDimAmount(0f)
                    @Suppress("DEPRECATION")
                    w.statusBarColor=p.background.toArgb()
                    @Suppress("DEPRECATION")
                    w.navigationBarColor=p.background.toArgb()
                    if(android.os.Build.VERSION.SDK_INT>=29)w.isStatusBarContrastEnforced=false
                }
                WindowCompat.getInsetsController(w,w.decorView).apply{isAppearanceLightStatusBars=!p.dark;isAppearanceLightNavigationBars=!p.dark}
                if(android.os.Build.VERSION.SDK_INT>=29)w.isNavigationBarContrastEnforced=false
            }
            onDispose{}
        }
        PaperPopupTheme(p){Box(Modifier.fillMaxSize().background(p.background)
            .then(if(flatSystemChrome&&android.os.Build.VERSION.SDK_INT>=30)Modifier.displayCutoutPadding() else Modifier)){content()}}
    }
}
@Composable private fun PaperCoverAction(p:GrapseePaperPalette,icon:String,label:String,tag:String,enabled:Boolean,
    modifier:Modifier=Modifier,measured:Boolean=false,onClick:()->Unit){
    val tint=if(!enabled)p.muted else if(measured&&icon=="CircleSlash")p.secondary else p.action
    Box(modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag(tag)
        .clickable(enabled=enabled,role=Role.Button,onClick=onClick),contentAlignment=Alignment.Center){
        Row(Modifier.offset(x=if(measured){if(icon=="CircleSlash")(-13).dp else (-6).dp}else 0.dp).padding(horizontal=8.dp),
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(measured)9.5.dp else 5.dp)){
            GrapseePaperIcon(icon,null,Modifier.size(if(measured){if(icon=="CircleSlash")17.dp else 19.dp}else 18.dp),tint=tint)
            PaperText(label,p,13.5f,true,color=tint,maxLines=2)
        }
    }
}
@Composable private fun PaperCoverSample(p:GrapseePaperPalette,paper:Int?,legacy:Int?,custom:CustomNoteCover?,modifier:Modifier,tag:String?=null,bookPreview:Boolean=true,hidden:Boolean=false){
    // The placeholder has exactly one native marker; a second TestTag on
    // the same semantic node can mask the actual hidden-cover state.
    val marker=if(hidden)"paper-cover-none-preview"else tag
    val clipped=modifier.clip(RoundedCornerShape(11.dp))
    val actualModifier=clipped.let{if(marker!=null)it.testTag(marker)else it}
    if(hidden)Box(actualModifier.background(p.fill),contentAlignment=Alignment.Center){Column(horizontalAlignment=Alignment.CenterHorizontally){GrapseePaperIcon("CircleSlash",null,Modifier.size(26.dp),tint=p.muted);PaperText("No cover",p,12.5f,color=p.secondary)}}
    // The decoder owns the one marker on its actual loaded Image. Do
    // not duplicate it on the enclosing Box or identify a placeholder
    // as a successfully rendered cover.
    else if(custom!=null)CustomNoteCoverImage(custom,p.dark,clipped,"Chosen photo",actualTag=tag)
    else if(paper!=null){val resource=when{!bookPreview&&paper==5->if(p.dark)R.drawable.paper_crop0d else R.drawable.paper_crop0l;!bookPreview&&paper==6->if(p.dark)R.drawable.paper_crop1d else R.drawable.paper_crop1l;else->paperCoverResource(paper,p.dark)};if(resource!=null)Image(painterResource(resource),paperCoverNames.getOrNull(paper),actualModifier,contentScale=ContentScale.Crop,alpha=if(p.dark&&paper !in 5..6).87f else 1f)}
    else if(legacy!=null)NoteCoverImage(legacy,p.dark,clipped,actualTag=tag)
    else Box(actualModifier.background(p.fill),contentAlignment=Alignment.Center){GrapseePaperIcon("FileText","Automatic cover",Modifier.size(40.dp),tint=p.action)}
}
@Composable internal fun PaperNoteCoverPage(m:NotesModel,d:Draft,catalog:NotePersonalizationCatalog,p:GrapseePaperPalette,onCancel:()->Unit,onPick:()->Unit,onBrowseCatalog:()->Unit,ownerCurrent:()->Boolean,onApply:(Int?,Int?,CustomNoteCover?,Boolean)->Boolean){
    var paper by rememberSaveable(d.draftId){mutableStateOf(d.paperCoverIndex.takeIf{m.chooserCustomCover==null})}
    var legacy by rememberSaveable(d.draftId){mutableStateOf(d.artIndex.takeIf{m.chooserCustomCover==null})}
    var mode by rememberSaveable(d.draftId){mutableIntStateOf(if(m.chooserCustomCover!=null)2 else if(d.hideCover==true)3 else if(d.customCover!=null)1 else 0)}
    var revision by rememberSaveable(d.draftId){mutableStateOf(m.customCoverCandidateRevision)}
    var category by rememberSaveable{mutableStateOf("All")}
    var failed by rememberSaveable{mutableStateOf(false)}
    val imported=m.chooserCustomCover
    val custom=if(mode==2)imported else if(mode==1)d.customCover else null
    LaunchedEffect(m.customCoverCandidateRevision,imported){if(imported!=null&&revision!=m.customCoverCandidateRevision){revision=m.customCoverCandidateRevision;mode=2;paper=null;legacy=null;failed=false}}
    val enabled=!m.busy&&!m.customCoverImportBusy&&(mode==0||mode==3||custom!=null)
    val categories=listOf("All","Nature","Floral","Food","Animals")
    // Approved stationery gallery uses real cover identities, not fixture
    // note IDs. The persisted IDs remain unchanged, only browse order varies.
    val ids=when(category){"Nature"->listOf(5,3,0,7,2,1);"Floral"->listOf(6,2);"Food"->listOf(8,9);"Animals"->listOf(3,4);else->listOf(5,6,3,0,8,7,9,2,4,1,10,11,12)}
    val classics=if(category=="All")catalog.covers else catalog.covers.filter{(it.title+" "+it.meaning).contains(category.removeSuffix("s"),true)}
    val measured=paperMeasuredShelfOptics()
    val actionsEnabled=!m.busy&&!m.customCoverImportBusy
    PaperFullPageDialog(p,onCancel,flatSystemChrome=true){PaperPortraitPage(p,"note-cover-chooser"){
        PaperPageHeader(p,"Choose cover",onCancel){PaperTextAction(p,"Apply","editor-art-apply",enabled){
            // An old rendered Apply after cancellation/catalogue return/
            // recreation is not a failure of this actual new chooser.
            // Only the exact live owner can change its local error state.
            if(ownerCurrent())failed=!onApply(paper,legacy,custom,mode==3)
        }}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=if(measured)20.dp else 22.dp),horizontalAlignment=Alignment.CenterHorizontally){
            item("preview"){
                Spacer(Modifier.height(17.dp))
                val book=measured&&mode==0&&custom==null&&legacy==null&&paper in setOf(5,6)
                Box(Modifier.size(122.dp,136.dp)){
                    // Only the actual two supplied notebook covers carry
                    // their native stationery ribbon; no custom image is altered.
                    if(book)Box(Modifier.align(Alignment.BottomStart).offset(x=7.625.dp,y=7.625.dp)
                        .size(7.625.dp,10.675.dp).clip(GenericShape{size,_->
                            moveTo(0f,0f);lineTo(size.width,0f);lineTo(size.width,size.height)
                            lineTo(size.width/2,size.height*.73f);lineTo(0f,size.height);close()
                        }).background(if(paper==5)Color(0xffbe87e3)else Color(0xfff5b629)))
                    PaperCoverSample(p,paper,legacy,custom,Modifier.fillMaxSize().then(if(book)
                        Modifier.shadow(2.dp,RoundedCornerShape(11.dp),clip=false,ambientColor=p.shadow,spotColor=p.shadow)else Modifier),
                        "paper-cover-preview",hidden=mode==3)
                }
                Spacer(Modifier.height(if(measured)24.dp else 19.dp))
                PaperText(d.title.ifBlank{"Untitled note"},p,if(measured)16.6f else 17f,true,maxLines=3)
                Spacer(Modifier.height(if(measured)20.dp else 14.dp))
                Row(Modifier.fillMaxWidth().padding(horizontal=if(measured)2.dp else 0.dp)
                    .then(if(measured)Modifier else Modifier.horizontalScroll(rememberScrollState())),
                    verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.Center){
                    PaperCoverAction(p,"Images","My photos","editor-custom-cover-pick",actionsEnabled,
                        if(measured)Modifier.weight(1f)else Modifier,measured,onPick)
                    if(measured)Box(Modifier.width(.75.dp).height(24.dp).background(p.divider))
                    PaperCoverAction(p,"CircleSlash","Remove","editor-art-none",actionsEnabled,
                        if(measured)Modifier.weight(1f)else Modifier,measured){paper=null;legacy=null;mode=3;failed=false}
                }
                if(mode==3)PaperTextAction(p,"Use automatic cover","editor-art-auto",enabled){paper=null;legacy=null;mode=0;failed=false}
                m.customCoverImportError?.let{PaperText(it,p,13f,color=p.destructive,maxLines=4)}
                if(failed)PaperText("Could not apply this cover. Your choices are kept.",p,13f,color=p.destructive)
                if(measured){
                    Spacer(Modifier.height(14.dp));PaperRule(p,Modifier.padding(horizontal=2.dp));Spacer(Modifier.height(17.dp))
                }
                Row(Modifier.fillMaxWidth().padding(horizontal=if(measured)2.dp else 0.dp).horizontalScroll(rememberScrollState()),
                    horizontalArrangement=Arrangement.spacedBy(if(measured)5.dp else 7.dp)){
                    val widths=listOf(47.dp,75.dp,66.dp,61.dp,80.dp)
                    categories.forEachIndexed{i,label->
                        val visual=widths[i]
                        Box(Modifier.heightIn(min=48.dp).widthIn(min=if(measured)visual.coerceAtLeast(48.dp)else 48.dp)
                            .testTag("paper-cover-category-$label").semantics{selected=category==label}
                            .clickable(role=Role.Button){category=label},contentAlignment=Alignment.Center){
                            val pill=if(measured)Modifier.size(visual,31.dp)else Modifier
                            Box(pill.clip(RoundedCornerShape(if(measured)15.5.dp else 12.dp))
                                .background(if(category==label)p.tint else p.fill)
                                .then(if(measured)Modifier else Modifier.padding(horizontal=12.dp,vertical=8.dp)),
                                contentAlignment=Alignment.Center){
                                PaperText(label,p,if(measured)12.5f else 13f,bold=measured,color=if(category==label)p.action else p.secondary,maxLines=if(measured)1 else Int.MAX_VALUE)
                            }
                        }
                    }
                }
                if(measured)Spacer(Modifier.height(12.dp))
            }
            items(ids.chunked(3),key={"paper-"+it.first()}){row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(if(measured)6.dp else 10.dp)){row.forEach{index->
                val chosen=mode==0&&paper==index
                Column(Modifier.weight(1f).testTag("paper-cover-$index").semantics{selected=chosen}
                    .clickable(enabled=enabled,role=Role.Button){paper=index;legacy=null;mode=0;failed=false},horizontalAlignment=Alignment.CenterHorizontally){
                    val shape=RoundedCornerShape(14.dp)
                    Box(Modifier.fillMaxWidth().aspectRatio(if(measured)114f/124f else .90f).clip(shape)
                        .then(if(chosen&&measured)Modifier.border(2.dp,p.action,shape)
                            else Modifier.background(if(chosen)p.tint else Color.Transparent)).padding(4.dp)){
                        PaperCoverSample(p,index,null,null,Modifier.fillMaxSize(),bookPreview=false)
                        if(chosen)Box(Modifier.align(if(measured)Alignment.TopEnd else Alignment.BottomEnd)
                            .padding(if(measured)7.dp else 4.dp).size(22.dp)
                            .clip(if(measured)CircleShape else RoundedCornerShape(7.dp)).background(if(measured)p.primaryFill else p.action),
                            contentAlignment=Alignment.Center){GrapseePaperIcon("Check",null,Modifier.size(14.dp),tint=p.onPrimary)}
                    };Spacer(Modifier.height(8.dp))
                }};repeat(3-row.size){Spacer(Modifier.weight(1f))}}
            }
            if(classics.isNotEmpty())item("classic-title"){PaperText("Classic illustrations",p,17f,true,Modifier.fillMaxWidth().padding(top=10.dp,bottom=8.dp))}
            items(classics.chunked(3),key={"classic-"+it.first().index}){row->Row(Modifier.fillMaxWidth().padding(horizontal=if(measured)2.dp else 0.dp),horizontalArrangement=Arrangement.spacedBy(10.dp)){row.forEach{cover->Column(Modifier.weight(1f).testTag("editor-artwork-${cover.index}").semantics{selected=mode==0&&legacy==cover.index}.clickable(enabled=enabled){mode=0;legacy=cover.index;paper=null;failed=false},horizontalAlignment=Alignment.CenterHorizontally){
                Box(Modifier.fillMaxWidth().aspectRatio(.90f).clip(RoundedCornerShape(14.dp)).background(if(mode==0&&legacy==cover.index)p.tint else Color.Transparent).padding(4.dp)){PaperCoverSample(p,null,cover.index,null,Modifier.fillMaxSize())};PaperText(cover.title,p,12f,maxLines=2);Spacer(Modifier.height(12.dp))
            }};repeat(3-row.size){Spacer(Modifier.weight(1f))}}}
            if(ids.isEmpty()&&classics.isEmpty())item("empty"){PaperText("No illustrations in this category yet.",p,13f,color=p.secondary)}
            item("asset-catalog"){
                PaperTextAction(p,"Browse more notebook covers","editor-catalog-cover-browse",actionsEnabled,onBrowseCatalog)
            }
            item("tail"){Spacer(Modifier.height(12.dp))}
        }
    }}
}
@Composable private fun PaperTemplateMiniature(p:GrapseePaperPalette,t:NoteTemplate,modifier:Modifier=Modifier){
    val lines=t.body.lineSequence().filter{it.isNotBlank()}.toList()
    val week=t.id=="paper-weekly-planner";val meeting=t.id=="paper-meeting-notes"
    Column(modifier.fillMaxSize()){
        if(week||meeting){
            val art=if(week)if(p.dark)R.drawable.paper_crop0d else R.drawable.paper_crop0l else if(p.dark)R.drawable.paper_crop1d else R.drawable.paper_crop1l
            Image(painterResource(art),null,Modifier.fillMaxWidth().height(45.dp),contentScale=ContentScale.Crop)
        }
        Column(Modifier.fillMaxWidth().weight(1f).padding(horizontal=12.dp,vertical=if(week||meeting)5.dp else 10.dp)){
            PaperText(t.noteTitle,p,12.8f,true,color=p.action,maxLines=1)
            Spacer(Modifier.height(5.dp))
            val shown=when(t.id){
                "paper-weekly-planner"->lines.filter{it in listOf("Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday")}.take(3).map{it.take(3)}
                "paper-meeting-notes"->lines.filter{it.startsWith("Date")||it=="Agenda"||it=="Actions"}.take(3)
                "paper-habit-tracker"->lines.filter{checklistTask(it)!=null}.take(5).map{checklistTask(it)?.text.orEmpty()}
                "paper-reading-log"->lines.filter{it.startsWith("Book title")||it.startsWith("Author")||it.startsWith("Thoughts")}.take(3)
                "paper-project-brief"->lines.filter{it=="Goal"||it=="Milestones"||it.startsWith("Due date")}.take(3)
                else->lines.take(5)
            }
            if(t.id=="paper-habit-tracker"){
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)){shown.forEach{day->Column(Modifier.weight(1f),horizontalAlignment=Alignment.CenterHorizontally){PaperText(day.take(1),p,8.5f,color=p.secondary);repeat(3){Box(Modifier.padding(vertical=2.dp).size(10.dp).border(.7.dp,p.divider,RoundedCornerShape(3.dp)))}}}}
                Image(painterResource(R.drawable.paper_p3),null,Modifier.align(Alignment.End).size(33.dp,27.dp).clip(RoundedCornerShape(5.dp)),contentScale=ContentScale.Crop)
            }else shown.forEachIndexed{i,line->
                Row(Modifier.fillMaxWidth().heightIn(min=19.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)){
                    if(t.id=="paper-reading-log"){val art=when(i){0->if(p.dark)R.drawable.paper_crop0d else R.drawable.paper_crop0l;1->R.drawable.paper_p4_thumb;else->R.drawable.paper_p5_thumb};Image(painterResource(art),null,Modifier.size(21.dp,23.dp).clip(RoundedCornerShape(3.dp)),contentScale=ContentScale.Crop)}
                    PaperText(line,p,9.3f,color=p.secondary,maxLines=1,modifier=Modifier.weight(1f));if(week)Box(Modifier.width(27.dp).height(.7.dp).background(p.divider))
                }
                if(!week&&t.id!="paper-reading-log")PaperRule(p)
            }
        }
    }
}
/** Opening a template preview freezes the exact current draft. Native
 * IME text completing after this preview must never be silently replaced. */
internal data class PaperTemplateUseTarget(val template:NoteTemplate,val draft:Draft?){
    fun matches(currentTemplate:NoteTemplate,currentDraft:Draft?):Boolean=template==currentTemplate&&draft==currentDraft
}
@Composable internal fun PaperTemplateLibrary(m:NotesModel,catalog:NotePersonalizationCatalog,p:GrapseePaperPalette,onClose:()->Unit,draft:Draft?,onUse:(NoteTemplate,Boolean)->Boolean,fullDialog:Boolean=true){
    val context=LocalContext.current;val builtins=remember(catalog){catalog.templates+paperAdditionalTemplates}
    val store=remember(builtins){PaperTemplateStore(context.filesDir.toPath().resolve("paper-templates-v1.json"),builtins)}
    var snapshot by remember{mutableStateOf<PaperTemplateSnapshot?>(null)};var error by remember{mutableStateOf<String?>(null)};var busy by remember{mutableStateOf(false)}
    val scope=rememberCoroutineScope()
    fun refresh(){scope.launch{try{snapshot=withContext(Dispatchers.IO){store.snapshot()};error=null}catch(e:Exception){error="Templates are unavailable. Retry to read your saved choices."}}}
    LaunchedEffect(store){refresh()}
    fun persist(onSaved:()->Unit={},change:(PaperTemplateSnapshot)->PaperTemplateSnapshot){val expected=snapshot?:return;if(busy)return;busy=true;scope.launch{try{snapshot=withContext(Dispatchers.IO){change(expected)};error=null;onSaved()}catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){error=e.message?.take(180)?:"Could not save the template choice.";snapshot=withContext(Dispatchers.IO){runCatching{store.snapshot()}.getOrNull()}}finally{busy=false}}}
    var query by rememberSaveable{mutableStateOf("")};var searchVisible by rememberSaveable{mutableStateOf(false)};var deleteCustom by remember{mutableStateOf<NoteTemplate?>(null)};var tab by rememberSaveable{mutableIntStateOf(0)};var category by rememberSaveable{mutableStateOf("All")};var chosen by rememberSaveable{mutableStateOf<String?>(null)};var useTarget by remember{mutableStateOf<PaperTemplateUseTarget?>(null)};var useError by remember{mutableStateOf<String?>(null)};var custom by rememberSaveable{mutableStateOf(false)}
    val all=snapshot?.templates(builtins).orEmpty()
    val available=when(tab){1->all.filter{it.id in snapshot?.favoriteIds.orEmpty()};2->snapshot?.customTemplates.orEmpty();else->all}
    val ordered=available.sortedBy{t->val ix=paperAdditionalTemplates.indexOfFirst{it.id==t.id};if(ix<0)100 else ix}
    val rows=ordered.filter{t->query.isBlank()||(t.title+" "+t.description+" "+t.noteTitle+" "+t.body).contains(query,true)}.filter{t->when(category){"Planning"->listOf("week","planner","project","goal","habit","plan").any{it in (t.title+" "+t.description).lowercase()};"Journal"->listOf("journal","diary","reflection","memory").any{it in (t.title+" "+t.description).lowercase()};"Work"->listOf("meeting","project","work","brief","agenda").any{it in (t.title+" "+t.description).lowercase()};"Personal"->listOf("journal","habit","reading","personal","diary").any{it in (t.title+" "+t.description).lowercase()};"Study"->listOf("reading","study","learn","lecture").any{it in (t.title+" "+t.description).lowercase()};else->true}}
    val selected=all.firstOrNull{it.id==chosen}
    val screen:@Composable ()->Unit={val measured=paperCMeasuredOptics();PaperPortraitPage(p,"note-template-chooser"){
        PaperPageHeader(p,"Templates",onClose){PaperIconButton("Search","Search templates",p,Modifier.testTag("paper-template-search")){searchVisible=!searchVisible;if(!searchVisible)query=""};PaperIconButton("Plus","New template",p,Modifier.testTag("paper-template-create"),enabled=snapshot!=null&&!busy){custom=true}}
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            if(measured)Spacer(Modifier.height(14.dp))
            PaperSegment(p,listOf("Explore","Saved","My templates"),tab,"paper-templates-tab"){tab=it;category="All"}
            if(measured)Spacer(Modifier.height(11.dp))
            if(searchVisible)PaperInputField(p,query,{query=it},"Search templates","paper-template-query","Search")
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)){listOf("All","Planning","Work","Journal","Study").forEach{label->Box(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).clickable{category=label}.testTag("paper-template-category-$label"),contentAlignment=Alignment.Center){Box(Modifier.clip(RoundedCornerShape(12.dp)).background(if(category==label)p.tint else p.fill).padding(horizontal=13.dp,vertical=8.dp)){PaperText(label,p,13f,color=if(category==label)p.action else p.secondary)}}}}
        }
        if(error!=null){PaperText(error!!,p,13f,color=p.destructive,modifier=Modifier.padding(horizontal=22.dp));PaperTextAction(p,"Retry","paper-template-retry"){refresh()}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp),contentPadding=PaddingValues(top=if(measured)24.dp else 0.dp),verticalArrangement=Arrangement.spacedBy(12.dp)){
            if(snapshot==null)item("loading"){PaperText("Opening templates…",p,14f,color=p.secondary)}
            else if(rows.isEmpty())item("empty"){PaperText("No templates here. Create or save a template to see it.",p,14f,color=p.secondary)}
            items(rows.chunked(2),key={it.first().id}){row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(14.dp)){row.forEach{t->
                Column(Modifier.weight(1f),horizontalAlignment=Alignment.Start){
                    Box(Modifier.fillMaxWidth().height(146.dp).clip(RoundedCornerShape(11.dp)).background(p.surface).border(.7.dp,p.divider,RoundedCornerShape(11.dp)).testTag("editor-template-${t.id}").clickable{
                        val live=m.draft
                        if((draft==null&&live==null)||(draft!=null&&live?.draftId==draft.draftId)){
                            useTarget=PaperTemplateUseTarget(t,live);useError=null;chosen=t.id
                        }else{error="The writing changed. Reopen the template library."}
                    }){
                        PaperTemplateMiniature(p,t)
                        PaperIconButton("Bookmark",if(t.id in snapshot?.favoriteIds.orEmpty())"Remove saved template"else"Save template",p,Modifier.align(Alignment.TopEnd).testTag("paper-template-favorite-${t.id}").semantics{this.selected=t.id in snapshot?.favoriteIds.orEmpty()},size=18.dp,tint=if(t.id in snapshot?.favoriteIds.orEmpty())p.action else p.secondary,enabled=!busy){persist{store.setFavorite(it,t.id,t.id !in it.favoriteIds)}}
                    }
                    PaperText(t.title,p,14.5f,true,Modifier.padding(top=8.dp),maxLines=2)
                    Spacer(Modifier.height(if(measured)17.dp else 24.dp))
                }
            };repeat(2-row.size){Spacer(Modifier.weight(1f))}}}
        }
    }}
    if(fullDialog)PaperFullPageDialog(p,onClose,screen)else screen()
    if(selected!=null){
        fun dismissTemplate(){chosen=null;useTarget=null;useError=null}
        PaperPopupTheme(p){AlertDialog(onDismissRequest=::dismissTemplate,containerColor=p.surface,title={PaperText(selected.title,p,19f,true)},text={Column(Modifier.verticalScroll(rememberScrollState())){
            PaperText(selected.description,p,13f,color=p.secondary);Spacer(Modifier.height(12.dp));PaperText(selected.noteTitle,p,16f,true);PaperText(selected.body,p,13f,maxLines=30)
            if(useTarget?.draft?.hasWrittenContent==true)PaperText("Using this template replaces the current written title and body. Existing attachments and metadata remain.",p,13f,color=p.destructive)
            if(useTarget==null||useError!=null)PaperText(useError?:"The preview was interrupted. Close and reopen it before using the template.",p,13f,color=p.destructive,maxLines=5)
            if(selected.id.startsWith("paper-custom-"))PaperTextAction(p,"Delete custom template","paper-template-delete",!busy){deleteCustom=selected;dismissTemplate()}
        }},confirmButton={TextButton(enabled=useTarget!=null&&!busy,onClick={
            val exact=useTarget;val live=m.draft
            if(exact==null||!exact.matches(selected,live)){useTarget=null;useError="The template or your writing changed. Close and reopen the preview; your new writing is kept."}
            else if(onUse(exact.template,exact.draft?.hasWrittenContent==true))dismissTemplate()
        }){Text(if(useTarget?.draft?.hasWrittenContent==true)"Replace writing"else"Use template")}},dismissButton={TextButton(onClick=::dismissTemplate){Text("Cancel")}})}
    }
    deleteCustom?.let{template->PaperPopupTheme(p){AlertDialog(onDismissRequest={deleteCustom=null},title={Text("Delete custom template?")},text={Text(template.title+" will be removed from your template library. Notes previously created from it are kept.")},confirmButton={TextButton(enabled=!busy,onClick={persist{saved->if(saved.customTemplates.none{it==template})throw IllegalStateException("The template changed. Reopen it.");store.deleteCustom(saved,template.id)};deleteCustom=null}){Text("Delete",color=p.destructive)}},dismissButton={TextButton(onClick={deleteCustom=null}){Text("Cancel")}})}}
    if(custom){var name by rememberSaveable{mutableStateOf("")};var title by rememberSaveable{mutableStateOf(draft?.title.orEmpty())};var body by rememberSaveable{mutableStateOf(draft?.body.orEmpty())};val draftBody=draft?.body
        PaperPopupTheme(p){AlertDialog(onDismissRequest={if(!busy)custom=false},containerColor=p.surface,title={PaperText("Create template",p,19f,true)},text={Column(Modifier.verticalScroll(rememberScrollState())){OutlinedTextField(name,{name=it.takeCompleteGraphemes(120)},label={Text("Template name")},enabled=!busy);OutlinedTextField(title,{title=it.takeCompleteGraphemes(120)},label={Text("Note title")},enabled=!busy);OutlinedTextField(body,{body=it.takeCompleteGraphemes(20000)},label={Text("Template content")},minLines=4,enabled=!busy);error?.let{PaperText(it,p,12.5f,color=p.destructive,maxLines=5)};PaperText("Saved privately on this device.",p,12f,color=p.secondary)}},confirmButton={TextButton(enabled=name.isNotBlank()&&title.isNotBlank()&&body.isNotBlank()&&!busy,onClick={val capturedName=name;val capturedTitle=title;val capturedBody=body;persist(onSaved={custom=false;tab=2}){store.saveCustom(it,null,capturedName,"My personal template",capturedTitle,capturedBody,draft?.checklist==true&&capturedBody==draftBody,if(capturedBody==draftBody)draft?.runs.orEmpty()else emptyList())}}){Text("Save")}},dismissButton={TextButton(onClick={custom=false},enabled=!busy){Text("Cancel")}})}
    }
}
