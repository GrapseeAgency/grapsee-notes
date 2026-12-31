package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.sp
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

@Composable internal fun PaperText(text:String,p:GrapseePaperPalette,size:Float,bold:Boolean=false,
    modifier:Modifier=Modifier,color:Color=p.text,maxLines:Int=Int.MAX_VALUE){
    Text(text,modifier=modifier,style=GrapseePaperTypography.style(size,bold),color=color,
        maxLines=maxLines,overflow=TextOverflow.Ellipsis)
}

@Composable internal fun PaperIconButton(icon:String,label:String,p:GrapseePaperPalette,
    modifier:Modifier=Modifier,size:Dp=22.dp,tint:Color=p.text,enabled:Boolean=true,hit:Dp=48.dp,
    glyphOffsetX:Dp=0.dp,glyphOffsetY:Dp=0.dp,action:()->Unit){
    Box(modifier.size(hit).clickable(enabled=enabled,role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
        GrapseePaperIcon(icon,label,Modifier.offset(x=glyphOffsetX,y=glyphOffsetY).size(size),tint=if(enabled)tint else p.muted)
    }
}

private val paperHomeAssets=mapOf(
    "archive" to (R.drawable.paper_home_archive_l to R.drawable.paper_home_archive_d),
    "bell_with_unread" to (R.drawable.paper_home_bell_with_unread_l to R.drawable.paper_home_bell_with_unread_d),
    "checklist" to (R.drawable.paper_home_checklist_l to R.drawable.paper_home_checklist_d),
    "collections" to (R.drawable.paper_home_collections_l to R.drawable.paper_home_collections_d),
    "create" to (R.drawable.paper_home_create_l to R.drawable.paper_home_create_d),
    "draw" to (R.drawable.paper_home_draw_l to R.drawable.paper_home_draw_d),
    "feather" to (R.drawable.paper_home_feather_l to R.drawable.paper_home_feather_d),
    "folder_tab" to (R.drawable.paper_home_folder_tab_l to R.drawable.paper_home_folder_tab_d),
    "folders" to (R.drawable.paper_home_folders_l to R.drawable.paper_home_folders_d),
    "greeting_stroke" to (R.drawable.paper_home_greeting_stroke_l to R.drawable.paper_home_greeting_stroke_d),
    "more_tab" to (R.drawable.paper_home_more_tab_l to R.drawable.paper_home_more_tab_d),
    "new_note" to (R.drawable.paper_home_new_note_l to R.drawable.paper_home_new_note_d),
    "notes_current" to (R.drawable.paper_home_notes_current_l to R.drawable.paper_home_notes_current_d),
    "pin" to (R.drawable.paper_home_pin_l to R.drawable.paper_home_pin_d),
    "scan" to (R.drawable.paper_home_scan_l to R.drawable.paper_home_scan_d),
    "search" to (R.drawable.paper_home_search_l to R.drawable.paper_home_search_d),
    "sleeping_kitten" to (R.drawable.paper_home_sleeping_kitten_l to R.drawable.paper_home_sleeping_kitten_d),
    "tag_tab" to (R.drawable.paper_home_tag_tab_l to R.drawable.paper_home_tag_tab_d),
    "tags" to (R.drawable.paper_home_tags_l to R.drawable.paper_home_tags_d),
    "view_filter" to (R.drawable.paper_home_view_filter_l to R.drawable.paper_home_view_filter_d),
)
@Composable internal fun PaperHomeArt(name:String,dark:Boolean,modifier:Modifier=Modifier){
    if(!LocalPaperIllustrations.current&&name in setOf("sleeping_kitten","greeting_stroke")){Spacer(modifier);return}
    if(!LocalPaperIllustrations.current&&name in setOf("new_note","checklist","scan","draw","folders","tags","collections","archive")){GrapseePaperIcon(when(name){"new_note"->"FilePlus";"checklist"->"ListChecks";"scan"->"ScanLine";"draw"->"Brush";"folders"->"Folder";"tags"->"Tags";"collections"->"Layers";else->"Archive"},null,modifier,tint=GrapseePaperPalette(dark).action);return}
    paperHomeAssets[name]?.let{(light,night)->
        Image(painterResource(if(dark)night else light),null,modifier,contentScale=ContentScale.Fit)
    }
}
@Composable private fun PaperHeader(p:GrapseePaperPalette,dark:Boolean,title:String,search:()->Unit,notice:()->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        Box(Modifier.width(29.dp).height(35.dp)){
            PaperHomeArt("feather",dark,Modifier.requiredSize(37.dp,35.dp).offset(x=(-6).dp))
        }
        Spacer(Modifier.width(4.dp))
        PaperText(title,p,16.7f,true,Modifier.weight(1f),maxLines=2)
        Box(Modifier.size(48.dp).testTag("paper-search").semantics{contentDescription="Search"}.clickable(role=Role.Button,onClick=search),
            contentAlignment=Alignment.Center){PaperHomeArt("search",dark,Modifier.size(28.dp,28.dp))}
        PaperIconButton("Bell","Notifications",p,Modifier.testTag("paper-notifications"),action=notice)
    }
}

/** Optical placements follow the approved reference at ordinary phone widths.
 * On narrower phones or enlarged text, the actual adaptive layout wins. */
@Composable private fun paperReferenceOptics():Boolean =
    LocalConfiguration.current.screenWidthDp>=380 && LocalDensity.current.fontScale<=1.2f

/** The approved two-column shelves and reader have more paper whitespace at
 * their normal portrait viewport. Compact, landscape, IME and enlarged-text
 * layouts keep their existing adaptive flow; real content is always scrollable. */
@Composable internal fun paperMeasuredShelfOptics():Boolean {
    val configuration=LocalConfiguration.current;val density=LocalDensity.current
    return configuration.screenWidthDp>=380&&configuration.screenHeightDp>=800&&density.fontScale<=1.05f&&WindowInsets.ime.getBottom(density)==0
}

@Composable internal fun PaperHomeHeader(p:GrapseePaperPalette,dark:Boolean,search:()->Unit,notice:()->Unit,title:String="Grapsee Notes",unread:Int=0){
    Row(Modifier.fillMaxWidth().padding(start=22.dp,end=4.dp).heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        Box(Modifier.width(29.dp).height(35.dp)){
            PaperHomeArt("feather",dark,Modifier.requiredSize(37.dp,35.dp).offset(x=(-3.3).dp))
        }
        Spacer(Modifier.width(4.dp))
        PaperText(title,p,16.7f,true,Modifier.weight(1f),maxLines=2)
        Box(Modifier.size(48.dp).testTag("paper-search").semantics{contentDescription="Search"}.clickable(role=Role.Button,onClick=search),
            contentAlignment=Alignment.Center){
            PaperHomeArt("search",dark,Modifier.offset(x=7.dp).size(28.dp))
        }
        Box(Modifier.size(48.dp).testTag("paper-notifications").clickable(role=Role.Button,onClick=notice),contentAlignment=Alignment.Center){
            GrapseePaperIcon("Bell",if(unread>0)"Notifications, $unread unread"else"Notifications",Modifier.offset(x=(-3.5).dp).size(22.dp),tint=p.text)
            if(unread>0)Box(Modifier.align(Alignment.Center).offset(x=5.dp,y=(-8).dp).size(7.dp)
                .clip(RoundedCornerShape(50)).background(p.action))
        }
    }
}

@Composable internal fun PaperTabs(m:NotesModel,p:GrapseePaperPalette,selectedTab:String,onCreate:()->Unit,onScan:(()->Unit)?=null,onDraw:()->Unit,homeMarks:Boolean=selectedTab=="notes"){
    var createMenu by rememberSaveable{mutableStateOf(false)}
    val optics=paperReferenceOptics()
    PaperSaveReceiptFooter(p)
    HorizontalDivider(thickness=.7.dp,color=p.divider)
    Row(Modifier.fillMaxWidth().heightIn(min=56.dp).padding(horizontal=8.dp,vertical=2.dp),verticalAlignment=Alignment.CenterVertically){
        listOf("notes" to "FileText","folders" to "Folder","create" to "Plus","tags" to "Tag","more" to "LayoutGrid").forEach{(id,icon)->
            val chosen=id==selectedTab
            Box(Modifier.weight(1f).heightIn(min=52.dp).testTag(if(id=="create")"nav-create" else "tab-"+id).semantics{selected=chosen;contentDescription=id.replaceFirstChar{it.uppercase()}}
                .clickable(role=Role.Tab,enabled=id!="create"||m.readable&&!m.busy){if(id=="create")m.showExpanded(ExpandedDestination.Create) else m.root(id)},
                contentAlignment=Alignment.Center){
                if(id=="create") {
                    // Both approved Home and Folders use the same original
                    // central create mark. The surrounding button is still native.
                    PaperHomeArt("create",p.dark,Modifier.offset(y=if(optics)1.dp else 0.dp).size(44.44.dp,47.11.dp))
                }else{
                    // The approved selected Notes mark is shared by Home
                    // and its actual Notes-section destinations. Other tabs
                    // keep their existing native outline/selected treatment.
                    val homeMark=homeMarks||(id=="notes"&&chosen)
                    val markX=if(optics&&homeMark)when(id){"notes"->1.dp;"folders"->1.8.dp;"tags"->(-1.3).dp;else->2.2.dp} else 0.dp
                    Column(Modifier.offset(x=markX),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)){
                        if(homeMark){
                            val markWidth=when(id){"notes"->29.33.dp;"folders"->30.22.dp;"tags"->34.67.dp;else->36.44.dp}
                            PaperHomeArt(when(id){"notes"->"notes_current";"folders"->"folder_tab";"tags"->"tag_tab";else->"more_tab"},
                                p.dark,Modifier.offset(y=if(optics)2.2.dp else 0.dp).width(markWidth).height(24.dp))
                        }else GrapseePaperIcon(icon,null,Modifier.offset(y=if(optics)3.dp else 0.dp).size(22.dp),tint=if(chosen&&id=="notes")p.onPrimary else if(chosen)p.action else p.text,navigation=true,
                            fill=if(chosen&&id=="notes")p.primaryFill else if(chosen)p.tint else Color.Unspecified)
                        PaperText(id.replaceFirstChar{it.uppercase()},p,11.5f,chosen,Modifier.offset(y=if(optics&&homeMark)(-1).dp else if(optics&&selectedTab=="folders")1.5.dp else 0.dp),color=if(chosen)p.action else p.secondary,maxLines=1)
                    }
                }
            }
        }
    }
}

@Composable private fun PaperFolderHero(p:GrapseePaperPalette,dark:Boolean,subtitle:String){
    BoxWithConstraints(Modifier.fillMaxWidth()){
        val compact=maxWidth<300.dp||LocalDensity.current.fontScale>1.2f
        if(compact){
            Column(Modifier.fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(4.dp)){
                PaperHomeGreeting(p,dark,subtitle,"My folders",headingSize=29f,strokeWidth=75.dp)
                if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k0),null,
                    Modifier.align(Alignment.End).width(107.dp).height(88.dp),alpha=if(dark).93f else 1f,contentScale=ContentScale.Fit)
            }
        }else Row(Modifier.fillMaxWidth().heightIn(min=102.dp),verticalAlignment=Alignment.CenterVertically){
            Box(Modifier.weight(1f)){
                PaperHomeGreeting(p,dark,subtitle,"My folders",raiseStroke=true,headingSize=29f,strokeWidth=79.dp,
                    titleNudgeY=(-3).dp,strokeNudgeY=(-2.5).dp,subtitleNudgeY=if(paperReferenceOptics())(-2.2).dp else 0.dp)
            }
            Spacer(Modifier.width(6.dp))
            if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k0),null,
                Modifier.offset(x=(-3).dp,y=(-4.5).dp).width(107.dp).height(88.dp),alpha=if(dark).93f else 1f,contentScale=ContentScale.Fit)
        }
    }
}

/** The approved Home uses the real safe inset and no synthetic status bar.
 * Anchor its underline to native text layout, including the last wrapped line.
 * When the name cannot fit beside the original kitten, move that illustration
 * below the complete greeting rather than truncating the person's name. */
@Composable private fun PaperHomeGreeting(p:GrapseePaperPalette,dark:Boolean,subtitle:String,title:String,raiseStroke:Boolean=false,headingSize:Float=30.5f,strokeWidth:Dp=93.dp,
    titleNudgeY:Dp=0.dp,strokeNudgeX:Dp=0.dp,strokeNudgeY:Dp=0.dp,subtitleNudgeY:Dp=0.dp){
    val density=LocalDensity.current
    val titleStyle=GrapseePaperTypography.style(headingSize,true).copy(lineHeight=(headingSize+4.5f).sp)
    val context=LocalContext.current
    // Measure the visible ink's bottom with the exact bundled font; do not
    // position the accent at the bottom of the line's excess font leading.
    // Stacked/accessibility layout deliberately keeps a safer natural gap.
    val inkPaint=remember(context,density,headingSize){
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{
            typeface=context.resources.getFont(R.font.paper_dm_sans_bold)
            textSize=with(density){headingSize.sp.toPx()}
        }
    }
    data class LastLine(val left:Float,val right:Float,val strokeOffset:Float,val availableWidth:Float)
    var lastLine by remember(title,density,headingSize){mutableStateOf<LastLine?>(null)}
    Column(verticalArrangement=Arrangement.spacedBy(2.dp)){
        Text(subtitle,modifier=Modifier.offset(y=subtitleNudgeY),style=GrapseePaperTypography.style(12.8f).copy(lineHeight=15.sp),color=p.secondary)
        Text(title,style=titleStyle,color=p.text,modifier=Modifier.fillMaxWidth().offset(y=titleNudgeY),onTextLayout={result->
            if(result.lineCount>0){
                val index=result.lineCount-1
                val left=minOf(result.getLineLeft(index),result.getLineRight(index)).coerceAtLeast(0f)
                val right=maxOf(result.getLineLeft(index),result.getLineRight(index)).coerceAtMost(result.size.width.toFloat())
                val begin=result.getLineStart(index)
                val end=result.getLineEnd(index,visibleEnd=true)
                val ink=android.graphics.Rect()
                if(end>begin)inkPaint.getTextBounds(title,begin,end,ink)
                val bottom=result.getLineBaseline(index)+ink.bottom
                // The following accent box is after the text and its 2dp gap.
                // In normal-width reference layout, optical nudges adjust the
                // accent's transparent margins, not the real paragraph bounds.
                val raise=(bottom-result.size.height).coerceIn(with(density){(-12).dp.toPx()},0f)
                val bounds=LastLine(left,right,raise,result.size.width.toFloat())
                if(lastLine!=bounds)lastLine=bounds
            }
        })
        Box(Modifier.fillMaxWidth().height(9.dp)){
            lastLine?.let{(left,right,strokeOffset,availableWidth)->
                val width=with(density){(right-left).coerceAtLeast(0f).toDp()}.coerceAtMost(strokeWidth)
                if(width>0.dp){
                    val boxWidth=with(density){availableWidth.toDp()}
                    val x=(with(density){right.toDp()}-width+strokeNudgeX).coerceIn(0.dp,(boxWidth-width).coerceAtLeast(0.dp))
                    val y=titleNudgeY+strokeNudgeY+if(raiseStroke)with(density){strokeOffset.toDp()} else 0.dp
                    PaperHomeArt("greeting_stroke",dark,Modifier.absoluteOffset(x=x,y=y).width(width)
                        .requiredHeight(if(raiseStroke)10.dp else 9.dp))
                }
            }
        }
    }
}
@Composable private fun PaperHomeHero(p:GrapseePaperPalette,dark:Boolean,subtitle:String,title:String){
    val density=LocalDensity.current
    val measurer=rememberTextMeasurer()
    BoxWithConstraints(Modifier.fillMaxWidth()){
        val width=maxWidth
        val singleLine=measurer.measure(AnnotatedString(title),style=GrapseePaperTypography.style(31f,true),
            maxLines=1,softWrap=false,constraints=Constraints(maxWidth=with(density){width.roundToPx()})).size.width
        val textWidth=with(density){(width-153.dp).coerceAtLeast(0.dp).roundToPx()}
        val stacked=width<300.dp||density.fontScale>1.2f||singleLine>textWidth
        if(stacked){
            Column(Modifier.fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(4.dp)){
                PaperHomeGreeting(p,dark,subtitle,title)
                PaperHomeArt("sleeping_kitten",dark,Modifier.align(Alignment.End).width(133.dp).height(87.dp))
            }
        }else{
            Row(Modifier.fillMaxWidth().heightIn(min=88.dp).padding(end=14.dp),verticalAlignment=Alignment.CenterVertically){
                Box(Modifier.weight(1f)){PaperHomeGreeting(p,dark,subtitle,title,raiseStroke=true,headingSize=31f,
                    strokeWidth=93.dp,titleNudgeY=(-5).dp,strokeNudgeX=5.dp,strokeNudgeY=(-2.8).dp)}
                Spacer(Modifier.width(6.dp))
                PaperHomeArt("sleeping_kitten",dark,Modifier.offset(y=(-3.5).dp).width(133.dp).height(87.dp))
            }
        }
    }
}

@Composable private fun PaperTool(p:GrapseePaperPalette,dark:Boolean,label:String,asset:String,tag:String,modifier:Modifier,enabled:Boolean,action:()->Unit){
    Column(modifier.heightIn(min=68.dp).testTag(tag).clickable(enabled=enabled,role=Role.Button,onClick=action),
        horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
        // Use each original crop window's distinct proportions.
        val artWidth=when(asset){"new_note"->68.dp;"checklist"->57.dp;"scan"->49.dp;else->73.dp}
        val regular=LocalDensity.current.fontScale<=1.2f
        val optics=paperReferenceOptics()
        val artX=if(optics)when(asset){"new_note"->(-2.2).dp;"checklist"->4.4.dp;"scan"->.9.dp;else->4.4.dp} else 0.dp
        val labelX=if(optics)when(asset){"checklist"->4.4.dp;"scan"->.9.dp;"draw"->3.dp;else->0.dp} else 0.dp
        Column(Modifier.offset(y=if(regular)(-2).dp else 0.dp),horizontalAlignment=Alignment.CenterHorizontally){
            PaperHomeArt(asset,dark,Modifier.offset(x=artX,y=if(optics)(-1.8).dp else 0.dp).widthIn(max=artWidth).fillMaxWidth().height(50.dp))
            Spacer(Modifier.height(if(regular)0.dp else 3.dp))
            Text(label,modifier=Modifier.offset(x=labelX,y=if(regular)(-2).dp else 0.dp),
                style=GrapseePaperTypography.style(11.6f,true).copy(lineHeight=13.sp),color=p.text,maxLines=2)
        }
    }
}
internal fun paperDate(timestamp:Long,now:LocalDate):String{
    val date=Instant.ofEpochMilli(timestamp).atZone(ZoneId.systemDefault())
    val time=date.format(DateTimeFormatter.ofPattern("h:mm a",Locale.getDefault()))
    val day=when(date.toLocalDate()){now->"Today";now.minusDays(1)->"Yesterday";else->date.format(DateTimeFormatter.ofPattern("MMM d",Locale.getDefault()))}
    return "$day, $time"
}
@Composable internal fun PaperNoteMenu(m:NotesModel,n:Note,p:GrapseePaperPalette,onDelete:(Note)->Unit,pinned:Boolean=false){
    var more by rememberSaveable(n.id){mutableStateOf(false)}
    Box{
        if(pinned){
            Box(Modifier.size(48.dp).testTag("paper-note-options-"+n.id)
                .clickable(enabled=m.readable&&!m.busy,role=Role.Button){more=true},
                contentAlignment=Alignment.TopCenter){
                GrapseePaperIcon("Ellipsis","Options for "+n.displayTitle,Modifier.padding(top=if(paperReferenceOptics())3.dp else 4.dp).size(20.dp),
                    tint=if(m.readable&&!m.busy)p.text else p.muted)
            }
        }else {
            val optics=paperReferenceOptics()
            PaperIconButton("Ellipsis","Options for "+n.displayTitle,p,Modifier.testTag("paper-note-options-"+n.id),
                size=if(optics)19.dp else 20.dp,enabled=m.readable&&!m.busy,
                glyphOffsetX=if(optics)14.dp else 13.dp,glyphOffsetY=if(optics)(-3.4).dp else 0.dp){more=true}
        }
        PaperDropdownMenu(p,more,{more=false}){
            DropdownMenuItem(text={Text("Edit")},onClick={more=false;m.open(n)})
            DropdownMenuItem(text={Text(if(n.pinned)"Unpin"else"Pin")},onClick={more=false;m.setNoteMetadata(n.id,pinned=!n.pinned)})
            DropdownMenuItem(text={Text(if(n.favorite)"Remove from favourites"else"Add to favourites")},onClick={more=false;m.setNoteMetadata(n.id,favorite=!n.favorite)})
            DropdownMenuItem(text={Text("Archive")},onClick={more=false;m.setNoteMetadata(n.id,archived=true)})
            DropdownMenuItem(text={Text("Delete",color=p.destructive)},onClick={more=false;onDelete(n)})
        }
    }
}

@Composable internal fun PaperNoteArt(n:Note,dark:Boolean,p:GrapseePaperPalette,modifier:Modifier,book:Boolean,respectPreference:Boolean=true){
    if(n.hideCover==true){Box(modifier.testTag("paper-note-cover-hidden-"+n.id).clip(RoundedCornerShape(10.dp)).background(p.fill),contentAlignment=Alignment.Center){GrapseePaperIcon("FileText","No cover",Modifier.size(22.dp),tint=p.muted)};return}
    if(respectPreference&&!LocalPaperShowCovers.current){Box(modifier.clip(RoundedCornerShape(10.dp)).background(p.fill),contentAlignment=Alignment.Center){GrapseePaperIcon("FileText",null,Modifier.size(22.dp),tint=p.secondary)};return}
    // The illustration selection is stable for actual notes. Explicit saved covers
    // have priority; automatic Paper covers reuse the same deterministic index.
    val art=noteArtworkIndex(n)
    val shape=RoundedCornerShape(if(book)11.dp else 10.dp)
    val custom=n.customCover
    if(custom!=null)CustomNoteCoverImage(custom,dark,modifier.clip(shape),"Chosen cover")
    else if(n.paperCoverIndex!=null){
        val resource=when{!book&&n.paperCoverIndex==5->if(dark)R.drawable.paper_crop0d else R.drawable.paper_crop0l;!book&&n.paperCoverIndex==6->if(dark)R.drawable.paper_crop1d else R.drawable.paper_crop1l;else->paperCoverResource(n.paperCoverIndex,dark)}
        if(resource!=null){
            val nativeSpine=book&&n.paperCoverIndex in setOf(1,2)
            val bookModifier=modifier.clip(shape).then(if(nativeSpine)Modifier.drawWithContent{
                drawContent();drawRect(Color(0x35211036),Offset(size.width*.07f,0f),Size(size.width*.016f,size.height));drawRect(Color(0x42FFFFFF),Offset(size.width*.087f,0f),Size(size.width*.01f,size.height))
            }else Modifier)
            Image(painterResource(resource),null,bookModifier,contentScale=ContentScale.Crop,alpha=if(dark&&n.paperCoverIndex !in 5..6).87f else 1f)
        }
        else NoteCoverImage(art,dark,modifier.clip(shape))
    }
    else if(n.artIndex!=null)NoteCoverImage(art,dark,modifier.clip(shape))
    else {
        // Same artwork identity in the pinned and recent presentations.
        // For mountains/gingham the supplied crop omits the book spine only.
        val index=Math.floorMod(n.id.hashCode(),4)
        val resource=when(index){
            0->R.drawable.paper_p2
            1->R.drawable.paper_p3
            2->if(book){if(dark)R.drawable.paper_book0d else R.drawable.paper_book0l}
                else if(dark)R.drawable.paper_crop0d else R.drawable.paper_crop0l
            else->if(book){if(dark)R.drawable.paper_book1d else R.drawable.paper_book1l}
                else if(dark)R.drawable.paper_crop1d else R.drawable.paper_crop1l
        }
        Image(painterResource(resource),null,modifier.clip(shape),contentScale=ContentScale.Crop,
            alpha=if(index<2&&dark).87f else 1f)
    }
}
@Composable internal fun PaperBookCard(m:NotesModel,n:Note,p:GrapseePaperPalette,dark:Boolean,now:LocalDate,modifier:Modifier,
    onOpen:(Note?)->Unit,onDelete:(Note)->Unit,artInset:Dp=16.dp,tagPrefix:String="home-note-",folderGrid:Boolean=false,menuOverride:(@Composable ()->Unit)?=null,metadataOverride:String?=null){
    val optics=paperReferenceOptics()
    val shelf=folderGrid&&paperMeasuredShelfOptics()
    val artY=if(optics)1.3.dp else 0.dp
    // These are isolated supplied stationery details, transparent over the
    // actual book body. Explicit user covers and other covers keep their own
    // appearance and the existing generic bookmark.
    val showCover=LocalPaperShowCovers.current&&n.hideCover!=true
    // The folder/pinned shelf reference uses the original book body (whose
    // elastic is already drawn flush) and its separate native ribbon shape.
    // The Home-only overlay remains untouched, as do real custom cover choices.
    val decorationResource=if(!shelf&&showCover&&n.customCover==null&&n.artIndex==null&&n.paperCoverIndex==null)when(Math.floorMod(n.id.hashCode(),4)){
        2->if(dark)R.drawable.paper_book0_decor_d else R.drawable.paper_book0_decor_l
        3->if(dark)R.drawable.paper_book1_decor_d else R.drawable.paper_book1_decor_l
        else->null
    }else null
    val decoration=decorationResource?.let{ImageBitmap.imageResource(it)}
    Column(modifier){
        BoxWithConstraints(Modifier.fillMaxWidth().padding(end=artInset).testTag(tagPrefix+n.id).semantics{contentDescription=n.displayTitle}.clickable(role=Role.Button){onOpen(n)}){
            // Reserve the scaled decoration tail before the actual metadata
            // text area, including the latter's existing top padding. This
            // keeps wider books' real artwork out of the title/timestamp.
            val bookWidth=maxWidth
            val tail=(bookWidth*(31f/360f)+artY-(if(optics)3.dp else 4.dp)).coerceAtLeast(12.dp)
            Column{
                // The supplied pinned artwork itself is exactly 360×399.
                PaperNoteArt(n,dark,p,Modifier.offset(y=artY).fillMaxWidth().aspectRatio(360f/399f).shadow(3.dp,RoundedCornerShape(11.dp)),true)
                if(decoration!=null)Spacer(Modifier.height(tail))
                else if(showCover)Box(Modifier.padding(start=if(folderGrid)bookWidth*(10f/160f)else 11.dp).offset(y=artY).size(if(folderGrid)bookWidth*(10f/160f)else 9.dp,if(folderGrid)bookWidth*(11f/160f)else 12.dp).clip(GenericShape{size,_->
                    moveTo(0f,0f);lineTo(size.width,0f);lineTo(size.width,size.height)
                    lineTo(size.width/2f,size.height*.73f);lineTo(0f,size.height);close()
                // Decorative ribbon pigments are opaque; unlike action
                    // colours they do not become muddy on dark notebook paper.
                }).background(if(folderGrid){
                    val lavender=if(shelf&&n.customCover==null&&n.artIndex==null&&n.paperCoverIndex==null&&Math.floorMod(n.id.hashCode(),4) in 2..3)Math.floorMod(n.id.hashCode(),4)==2 else n.paperCoverIndex==1||n.paperCoverIndex!=2&&noteArtworkIndex(n)%2==0
                    if(lavender)Color(0xffbe87e3)else Color(0xfff5b629)
                }else if(noteArtworkIndex(n)%2==0)Color(if(dark)0xffc38fdf else 0xffc793df)
                    else Color(if(dark)0xffedad28 else 0xfff6bd2e)))
            }
            if(decoration!=null)Canvas(Modifier.matchParentSize()){
                // Supplied mask: 360×436, transparent across the native
                // body (360×399, origin y6). Scale by the real card width.
                val width=size.width.roundToInt().coerceAtLeast(1)
                val height=(width*(436f/360f)).roundToInt().coerceAtLeast(1)
                val top=(artY.toPx()-width*(6f/360f)).roundToInt()
                drawImage(decoration,dstOffset=IntOffset(0,top),dstSize=IntSize(width,height),filterQuality=FilterQuality.Medium)
            }
        }
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.Top){
            Column(Modifier.weight(1f).then(if(shelf)Modifier.heightIn(min=48.dp)else Modifier).clickable{onOpen(n)}.padding(top=if(shelf)5.dp else if(optics)3.dp else 4.dp)) {
                PaperText(n.displayTitle,p,if(shelf)14.4f else 13.4f,true,maxLines=if(LocalDensity.current.fontScale>1.2f)Int.MAX_VALUE else 2)
                if(shelf)Spacer(Modifier.height(2.dp))
                PaperText(metadataOverride?:paperDate(n.updated,now),p,11.7f,color=p.secondary,maxLines=2)
            }
            if(menuOverride!=null)menuOverride()else PaperNoteMenu(m,n,p,onDelete,pinned=true)
        }
    }
}
@Composable private fun PaperRecentRow(m:NotesModel,n:Note,p:GrapseePaperPalette,dark:Boolean,now:LocalDate,onOpen:(Note?)->Unit,onDelete:(Note)->Unit,divider:Boolean){
    val optics=paperReferenceOptics()
    val density=LocalDensity.current
    var measuredRow by remember(n.id,density){mutableIntStateOf(0)}
    var measuredText by remember(n.id,density){mutableIntStateOf(0)}
    Column(Modifier.fillMaxWidth()){
        Row(Modifier.fillMaxWidth().heightIn(min=62.dp).onSizeChanged{measuredRow=it.height},verticalAlignment=Alignment.Top){
            // The entire real 62dp target remains available. A long title or
            // expanded timestamp can enlarge this row without overlapping it.
            Row(Modifier.weight(1f).heightIn(min=62.dp).testTag("home-note-"+n.id).semantics{contentDescription=n.displayTitle}.clickable{onOpen(n)},verticalAlignment=Alignment.Top){
                if(optics)Spacer(Modifier.width(1.dp))
                PaperNoteArt(n,dark,p,Modifier.size(if(optics)54.dp else 55.dp,44.dp),false)
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f).onSizeChanged{measuredText=it.height}.padding(top=if(optics)2.5.dp else 4.dp)){
                    PaperText(n.displayTitle,p,14f,true,maxLines=2)
                    PaperText(paperDate(n.updated,now),p,if(optics)11.8f else 12.3f,color=p.secondary,maxLines=2)
                }
            }
            PaperNoteMenu(m,n,p,onDelete)
        }
        if(divider){
            // Lift only the painted divider when the actually measured text
            // leaves clearance. Keep the original row pitch and full touch
            // regions; wrapped or enlarged real content always wins.
            val lift=9.5.dp
            val clearance=with(density){(lift+3.dp).roundToPx()}
            val canLift=optics&&measuredRow>0&&measuredText>0&&measuredText+clearance<=measuredRow
            HorizontalDivider(Modifier.padding(start=if(optics)70.dp else 69.dp).offset(y=if(canLift)-lift else 0.dp),
                thickness=.5.dp,color=p.divider)
        }
    }
}

@Composable internal fun PaperNotesHome(m:NotesModel,scroll:ScrollState,onOpen:(Note?)->Unit,onDelete:(Note)->Unit,onScan:()->Unit,onDraw:()->Unit){
    val dark=notesDarkTheme();val p=GrapseePaperPalette(dark)
    val today=LocalDate.now()
    val name=m.paperDisplayName.trim()
    var filter by rememberSaveable{mutableStateOf(false)}
    var sortTitle by rememberSaveable{mutableStateOf(false)}
    val canEdit=m.readable&&!m.busy
    val safeTop=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val topGap=(39.dp-safeTop).coerceIn(0.dp,13.dp)
    val pinned=m.notes.filter{it.pinned&&!it.archived}.sortedByDescending{it.updated}
    val recent=recentHomeNotes(m.notes.filterNot{it.pinned}).let{if(sortTitle)it.sortedBy{n->n.displayTitle.lowercase()}else it}
    Box(Modifier.fillMaxSize().background(p.background),contentAlignment=Alignment.TopCenter){
        Column(Modifier.widthIn(max=570.dp).fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding()){
            Column(Modifier.weight(1f).verticalScroll(scroll).testTag("home-scroll")){
                Spacer(Modifier.height(topGap))
                PaperHomeHeader(p,dark,{m.showExpanded(ExpandedDestination.Search)},{m.showExpanded(ExpandedDestination.Notifications)},unread=m.paperReminders.unreadCount)
                Spacer(Modifier.height(if(safeTop>=40.dp)0.dp else 6.dp))
                Box(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
                    PaperHomeHero(p,dark,today.format(DateTimeFormatter.ofPattern("EEEE, d MMMM",Locale.getDefault())),if(name.isBlank())"Hello"else"Hello, "+name)
                }
                Spacer(Modifier.height(8.dp))
                Row(Modifier.fillMaxWidth().padding(horizontal=15.dp)){
                    PaperTool(p,dark,"New Note","new_note","home-new-note",Modifier.weight(1f),canEdit){onOpen(null)}
                    PaperTool(p,dark,"Checklist","checklist","home-checklist",Modifier.weight(1f),canEdit){m.openChecklist()}
                    PaperTool(p,dark,"Scan","scan","home-scan",Modifier.weight(1f),canEdit,onScan)
                    PaperTool(p,dark,"Draw","draw","home-draw",Modifier.weight(1f),canEdit,onDraw)
                }
                Spacer(Modifier.height(7.dp))
                Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
                    HorizontalDivider(thickness=.7.dp,color=p.divider)
                    Row(Modifier.fillMaxWidth().heightIn(min=54.dp),verticalAlignment=Alignment.CenterVertically){
                        val opticalY=if(LocalDensity.current.fontScale<=1.2f)4.dp else 0.dp
                        val optics=paperReferenceOptics()
                        PaperHomeArt("pin",dark,Modifier.offset(x=if(optics)(-2.2).dp else 0.dp,y=opticalY).size(26.dp,29.dp));Spacer(Modifier.width(1.dp))
                        PaperText("Pinned",p,18f,true,Modifier.weight(1f).offset(y=opticalY))
                        // Move the actual clickable cell, not just its arrow.
                        Row(Modifier.offset(x=if(optics)7.dp else 0.dp).heightIn(min=48.dp)
                            .clickable{m.showExpanded(ExpandedDestination.Favorites)},verticalAlignment=Alignment.CenterVertically){
                            PaperText("View all",p,12.3f,true,Modifier.offset(y=opticalY),color=p.action)
                            if(optics)Spacer(Modifier.width(3.5.dp))
                            GrapseePaperIcon("ChevronRight",null,Modifier.offset(y=opticalY).size(17.dp),tint=p.action)
                        }
                    }
                }
                if(!m.readable)TextButton(onClick=m::reload,enabled=!m.busy,modifier=Modifier.padding(horizontal=22.dp)){PaperText(m.error?:"Opening notebook…",p,14f)}
                else if(pinned.isEmpty())PaperText("Pin a note to keep it here.",p,13f,color=p.secondary,modifier=Modifier.padding(horizontal=22.dp,vertical=10.dp))
                else Row(Modifier.fillMaxWidth().padding(start=27.dp,end=10.5.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                    pinned.take(2).forEach{PaperBookCard(m,it,p,dark,today,Modifier.weight(1f),onOpen,onDelete)}
                    if(pinned.size==1)Spacer(Modifier.weight(1f))
                }
                Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
                    Row(Modifier.fillMaxWidth().heightIn(min=42.dp),verticalAlignment=Alignment.CenterVertically){
                        val optics=paperReferenceOptics()
                        PaperText("Recent Notes",p,if(optics)18.6f else 18f,true,Modifier.weight(1f))
                        Box(Modifier.offset(x=if(optics)3.dp else 0.dp)){
                            Box(Modifier.size(48.dp).semantics{contentDescription="Sort recent notes"}.clickable(role=Role.Button){filter=true},
                                contentAlignment=Alignment.Center){PaperHomeArt("view_filter",dark,Modifier.offset(x=12.dp,y=if(optics)(-1.5).dp else 0.dp).size(24.dp,20.dp))}
                            PaperDropdownMenu(p,filter,{filter=false}){
                                DropdownMenuItem(text={Text("Recently updated")},onClick={sortTitle=false;filter=false})
                                DropdownMenuItem(text={Text("Title")},onClick={sortTitle=true;filter=false})
                            }
                        }
                    }
                    if(m.readable&&recent.isEmpty())TextButton(onClick={onOpen(null)},enabled=canEdit){PaperText("Create your first note",p,14f,color=p.action)}
                    else if(recent.isNotEmpty()){
                        // Two reference rows fit the nested list, with all
                        // eight of the real recent slots reachable by scrolling.
                        Column(Modifier.heightIn(max=124.dp).verticalScroll(rememberScrollState()).testTag("home-recent-list")){
                            recent.forEachIndexed{i,n->
                                PaperRecentRow(m,n,p,dark,today,onOpen,onDelete,divider=i<recent.lastIndex)
                            }
                        }
                    }
                    Spacer(Modifier.height(4.dp))
                }
            }
            // The Home reference keeps this separate shortcut band directly
            // above the global tabs. Preserve reachability independently of
            // notebook content length and leave that content freely scrollable.
            Column(Modifier.fillMaxWidth()){
                HorizontalDivider(Modifier.padding(horizontal=22.dp),thickness=.7.dp,color=p.divider)
                Row(Modifier.fillMaxWidth().padding(horizontal=10.dp).heightIn(min=72.dp),verticalAlignment=Alignment.CenterVertically){
                    listOf("Folders" to "folders","Tags" to "tags","Collections" to "collections","Archive" to "archive").forEach{(title,id)->
                        Column(Modifier.weight(1f).heightIn(min=72.dp).testTag(if(id=="folders")"quick-folder-access"else"paper-quick-"+id)
                            .clickable(role=Role.Button){when(id){"folders"->m.showFolders();"archive"->m.showExpanded(ExpandedDestination.Archive);"collections"->m.showExpanded(ExpandedDestination.CollectionsLibrary);else->m.showExpanded(ExpandedDestination.Tags)}},
                            horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                            val regular=LocalDensity.current.fontScale<=1.2f
                            val artWidth=when(id){"folders"->32.dp;"tags"->34.22.dp;"collections"->36.dp;else->35.56.dp}
                            Column(Modifier.offset(y=if(regular)(-6.5).dp else 0.dp),horizontalAlignment=Alignment.CenterHorizontally){
                                PaperHomeArt(id,dark,Modifier.offset(y=if(paperReferenceOptics())4.dp else 0.dp).size(artWidth,27.56.dp))
                                Spacer(Modifier.height(3.dp));PaperText(title,p,11.4f,maxLines=if(regular)2 else Int.MAX_VALUE)
                            }
                        }
                    }
                }
            }
            PaperTabs(m,p,"notes",{onOpen(null)},onScan,onDraw)
        }
    }
}

// Stable stationery identities, shared with the iPhone Paper folder
// library. These are built-in IDs, never display names or test-profile data.
private val paperFolderArtwork=mapOf(
    "work" to R.drawable.paper_f0, "personal" to R.drawable.paper_f1,
    "journal" to R.drawable.paper_f2, "ideas" to R.drawable.paper_f3,
    "study" to R.drawable.paper_f4, "travel" to R.drawable.paper_f5,
    "projects" to R.drawable.paper_f6, "reading" to R.drawable.paper_f7
)
// Exactly the existing create-folder chooser's seven colour swatches.
// Persisted older values outside the chooser retain its legacy clamp.
internal val paperFolderChoiceColors=listOf(
    Color(0xff777844),Color(0xff9eaa91),Color(0xff8ca5ac),Color(0xffc28e72),
    Color(0xffd4aa6a),Color(0xffa49aaf),Color(0xffd7a59b)
)

/** A user's folder is real stationery in their chosen colour, carrying
 * their actual cover and selected glyph. Do not silently replace those
 * fields with one of the six built-in illustrations. */
@Composable internal fun PaperFolderArtwork(folder:NoteFolder,p:GrapseePaperPalette,modifier:Modifier=Modifier){
    // Catalog folder art is already a complete folder silhouette. Render
    // the exact embedded PNG whole; ordinary user photos stay inset below.
    if(folder.catalogArtworkID!=null&&folder.customCover!=null){
        CustomNoteCoverImage(folder.customCover,p.dark,modifier,"Chosen folder artwork",actualTag="paper-folder-catalog-image-${folder.id}",contentScale=ContentScale.Fit)
        return
    }
    val supplied=folder.paperIllustration?.let{paperFolderIllustrations.getOrNull(it)}
        ?:paperFolderArtwork[folder.id]?.takeIf{folder.paperIllustration==null&&folder.customCover==null&&folder.color==0&&folder.icon==0&&folder.cover<0}
    if(supplied!=null){
        Image(painterResource(supplied),null,modifier,contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
        return
    }
    val tint=paperFolderChoiceColors[folder.color.coerceIn(paperFolderChoiceColors.indices)]
    val iconInk=if(noteContrast(Color.White,tint)>=noteContrast(Color(0xff181434),tint))Color.White else Color(0xff181434)
    val covers=if(p.dark)listOf(R.drawable.dark_expand_cover_0,R.drawable.dark_expand_cover_1,R.drawable.dark_expand_cover_2,R.drawable.dark_expand_cover_3)
        else listOf(R.drawable.light_expand_cover_0,R.drawable.light_expand_cover_1,R.drawable.light_expand_cover_2,R.drawable.light_expand_cover_3)
    val cover=covers.getOrNull(folder.cover)
    Box(modifier.testTag("paper-folder-custom-"+folder.id),contentAlignment=Alignment.Center){
        Canvas(Modifier.fillMaxSize().testTag("paper-folder-color-"+folder.id+"-"+folder.color)){
            val w=size.width;val h=size.height
            // A restrained, material paper tab and two sheet edges; the front
            // pigment is the exact saved swatch, not a generated substitute.
            val back=Path().apply{
                moveTo(w*.028f,h*.14f);quadraticBezierTo(w*.028f,h*.035f,w*.11f,h*.035f)
                lineTo(w*.31f,h*.035f);lineTo(w*.43f,h*.13f);lineTo(w*.91f,h*.13f)
                quadraticBezierTo(w*.974f,h*.13f,w*.974f,h*.23f);lineTo(w*.974f,h*.91f)
                quadraticBezierTo(w*.974f,h*.97f,w*.91f,h*.97f);lineTo(w*.10f,h*.97f)
                quadraticBezierTo(w*.028f,h*.97f,w*.028f,h*.88f);close()
            }
            drawPath(back,tint.copy(alpha=.76f))
            drawPath(back,p.divider,style=Stroke(1.dp.toPx()))
            val sheetRadius=CornerRadius(5.dp.toPx())
            drawRoundRect(p.fill,topLeft=Offset(w*.14f,h*.11f),size=Size(w*.79f,h*.67f),cornerRadius=sheetRadius)
            drawRoundRect(p.surface,topLeft=Offset(w*.085f,h*.17f),size=Size(w*.86f,h*.68f),cornerRadius=sheetRadius)
            val front=Path().apply{
                moveTo(w*.028f,h*.28f);quadraticBezierTo(w*.028f,h*.205f,w*.105f,h*.205f)
                lineTo(w*.91f,h*.205f);quadraticBezierTo(w*.974f,h*.205f,w*.974f,h*.28f)
                lineTo(w*.974f,h*.87f);quadraticBezierTo(w*.974f,h*.97f,w*.90f,h*.97f)
                lineTo(w*.10f,h*.97f);quadraticBezierTo(w*.028f,h*.97f,w*.028f,h*.87f);close()
            }
            drawPath(front,tint)
            drawPath(front,p.divider,style=Stroke(1.dp.toPx()))
        }
        if(folder.customCover!=null)CustomNoteCoverImage(folder.customCover,p.dark,
            Modifier.align(Alignment.BottomCenter).padding(bottom=8.dp).fillMaxWidth(.82f).fillMaxHeight(.62f).clip(RoundedCornerShape(7.dp)),"Chosen folder photo")
        else if(cover!=null)Image(painterResource(cover),"Chosen folder cover",
            Modifier.align(Alignment.BottomCenter).padding(bottom=8.dp).fillMaxWidth(.82f).fillMaxHeight(.62f)
                .clip(RoundedCornerShape(7.dp)).testTag("paper-folder-cover-"+folder.id+"-"+folder.cover),contentScale=ContentScale.Crop)
        Box(Modifier.align(if(cover!=null||folder.customCover!=null)Alignment.BottomEnd else Alignment.Center)
            .then(if(cover!=null||folder.customCover!=null)Modifier.padding(end=8.dp,bottom=8.dp).size(34.dp).clip(CircleShape).background(tint)
                else Modifier.offset(y=8.dp).size(40.dp)),contentAlignment=Alignment.Center){
            ExpandedFolderChoiceIcon(folder.icon,iconInk,Modifier.size(26.dp).testTag("paper-folder-icon-"+folder.id+"-"+folder.icon))
        }
    }
}

@Composable internal fun PaperFolderLibrary(m:NotesModel){
    val dark=notesDarkTheme();val p=GrapseePaperPalette(dark)
    var search by rememberSaveable{mutableStateOf(false)}
    var query by rememberSaveable{mutableStateOf("")}
    var sortOpen by rememberSaveable{mutableStateOf(false)}
    var alpha by rememberSaveable{mutableStateOf(false)}
    val scroll=rememberScrollState()
    val folders=orderedChildFolders(m.folders,null,alpha).filter{it.name.contains(query.trim(),true)}
    val canEdit=m.readable&&!m.busy
    val safeTop=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val topGap=(39.dp-safeTop).coerceIn(0.dp,13.dp)
    val focus=LocalFocusManager.current;val keyboard=LocalSoftwareKeyboardController.current
    fun blurFolderFilter(){focus.clearFocus(force=true);keyboard?.hide()}
    fun clearFolderFilter(){blurFolderFilter();search=false;query=""}
    BackHandler { if(search)clearFolderFilter()else m.backFromFolders() }
    val folderIds=remember(m.folders){m.folders.map{it.id}.toSet()}
    val counts=remember(m.notes){m.notes.filterNot{it.archived}.groupingBy{it.folderId}.eachCount()}
    val count=folderIds.sumOf{counts[it]?:0}
    Box(Modifier.fillMaxSize().background(p.background),contentAlignment=Alignment.TopCenter){
        Column(Modifier.widthIn(max=570.dp).fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding()){
            Column(Modifier.weight(1f).verticalScroll(scroll).testTag("paper-folders-scroll")){
                Spacer(Modifier.height(topGap))
                PaperHomeHeader(p,dark,{blurFolderFilter();m.showExpanded(ExpandedDestination.Search)},{m.showExpanded(ExpandedDestination.Notifications)},title="Grapsee Folders",unread=m.paperReminders.unreadCount)
                if(search)PaperPopupTheme(p){
                    OutlinedTextField(query,{query=it},Modifier.fillMaxWidth().padding(horizontal=22.dp).testTag("paper-folders-query"),
                        label={Text("Search folders")},singleLine=true)
                }
                Box(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
                    PaperFolderHero(p,dark,"${m.folders.size} folders · $count notes")
                }
                Spacer(Modifier.height(3.dp));HorizontalDivider(Modifier.padding(horizontal=22.dp),thickness=.7.dp,color=p.divider)
                Row(Modifier.fillMaxWidth().padding(start=22.dp,end=4.dp).heightIn(min=52.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("All folders",p,18f,true,Modifier.weight(1f).testTag("folders-heading"))
                    Box{
                        PaperIconButton("ArrowDownWideNarrow","Sort or find folders",p,Modifier.testTag("paper-folders-sort"),tint=p.secondary,glyphOffsetX=(-2).dp){sortOpen=true}
                        PaperDropdownMenu(p,sortOpen,{sortOpen=false}){
                            DropdownMenuItem(text={Text("Original order")},onClick={alpha=false;sortOpen=false})
                            DropdownMenuItem(text={Text("Name")},onClick={alpha=true;sortOpen=false})
                            // Global header Search opens the actual 04 screen.
                            // Keep the previous local filter as an explicit real menu action.
                            DropdownMenuItem(text={Text("Find folders")},leadingIcon={GrapseePaperIcon("Search",null,Modifier.size(20.dp),tint=p.secondary)},
                                modifier=Modifier.testTag("paper-choose-folder-filter"),onClick={sortOpen=false;search=true})
                            if(search)DropdownMenuItem(text={Text("Clear folder filter")},leadingIcon={GrapseePaperIcon("CircleX",null,Modifier.size(20.dp),tint=p.secondary)},
                                modifier=Modifier.testTag("paper-clear-folder-filter"),onClick={sortOpen=false;clearFolderFilter()})
                        }
                    }
                    PaperIconButton("FolderPlus","Create folder",p,Modifier.testTag("paper-create-folder"),tint=p.action,enabled=canEdit,glyphOffsetX=(-8).dp){m.showExpanded(ExpandedDestination.CreateFolder)}
                }
                if(!m.readable)TextButton(onClick=m::reload,enabled=!m.busy,modifier=Modifier.padding(horizontal=22.dp)){PaperText(m.error?:"Opening notebook…",p,14f)}
                else if(folders.isEmpty())PaperText("No matching folders.",p,14f,color=p.secondary,modifier=Modifier.padding(horizontal=22.dp,vertical=12.dp))
                else {
                    val oneColumn=LocalDensity.current.fontScale>1.4f
                    folders.chunked(if(oneColumn)1 else 2).forEach{row->
                        Row(Modifier.fillMaxWidth().padding(start=24.dp,end=25.dp),horizontalArrangement=Arrangement.spacedBy(21.dp)){
                            row.forEach{folder->
                                val folderId=folder.id
                                val actual=counts[folderId]?:0
                                var menu by rememberSaveable(folderId){mutableStateOf(false)}
                                Column(Modifier.weight(1f).testTag("paper-folder-"+folderId)){
                                    Box(Modifier.fillMaxWidth().aspectRatio(163f/125f).semantics{contentDescription="Folder ${folder.name}, $actual "+if(actual==1)"note"else"notes"}.clickable(role=Role.Button,enabled=canEdit){m.showFolder(folderId)},
                                        contentAlignment=Alignment.Center){
                                        PaperFolderArtwork(folder,p,Modifier.fillMaxSize())
                                    }
                                    Row(Modifier.fillMaxWidth().padding(start=8.dp),verticalAlignment=Alignment.CenterVertically){
                                        Column(Modifier.weight(1f).clickable(enabled=canEdit){m.showFolder(folderId)}.padding(top=4.dp)){
                                            PaperText(folder.name,p,15.5f,true,maxLines=2)
                                            PaperText("$actual "+if(actual==1)"note"else"notes",p,12f,color=p.secondary)
                                        }
                                        Box{
                                            PaperIconButton("Ellipsis","Folder options for "+folder.name,p,enabled=canEdit,glyphOffsetX=7.dp,glyphOffsetY=(-4).dp){menu=true}
                                            PaperDropdownMenu(p,menu,{menu=false}){
                                                DropdownMenuItem(text={Text("Open folder")},onClick={menu=false;m.showFolder(folderId)})
                                                DropdownMenuItem(text={Text("New note")},onClick={menu=false;m.open(null,folderId)})
                                                DropdownMenuItem(text={Text(if(folder.pinned)"Unpin folder"else"Pin folder")},onClick={menu=false;m.setPaperFolderPinned(folder.id,!folder.pinned)})
                                            }
                                        }
                                    }
                                }
                            }
                            if(row.size==1&&!oneColumn)Spacer(Modifier.weight(1f))
                        }
                        Spacer(Modifier.height(10.dp))
                    }
                }
            }
            PaperTabs(m,p,"folders",{m.open(null)},onDraw={m.openDrawing(dark)})
        }
    }
}
