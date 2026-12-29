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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.sp
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale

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
    paperHomeAssets[name]?.let{(light,night)->
        Image(painterResource(if(dark)night else light),null,modifier,contentScale=ContentScale.Fit)
    }
}
@Composable private fun PaperNotice(p:GrapseePaperPalette,feature:String,dismiss:()->Unit){
    AlertDialog(onDismissRequest=dismiss,containerColor=p.surface,title={PaperText(feature,p,18f,true)},
        text={PaperText("Notes notifications and reminders are not available in this version. Nothing has been scheduled.",p,14f)},
        confirmButton={TextButton(onClick=dismiss){PaperText("OK",p,15f,true,color=p.action)}})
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
        PaperIconButton("Bell","Notifications",p,action=notice)
    }
}

@Composable private fun PaperHomeHeader(p:GrapseePaperPalette,dark:Boolean,search:()->Unit,notice:()->Unit,title:String="Grapsee Notes"){
    Row(Modifier.fillMaxWidth().padding(start=22.dp,end=4.dp).heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        Box(Modifier.width(29.dp).height(35.dp)){
            PaperHomeArt("feather",dark,Modifier.requiredSize(37.dp,35.dp).offset(x=(-6).dp))
        }
        Spacer(Modifier.width(4.dp))
        PaperText(title,p,16.7f,true,Modifier.weight(1f),maxLines=2)
        Box(Modifier.size(48.dp).testTag("paper-search").semantics{contentDescription="Search"}.clickable(role=Role.Button,onClick=search),
            contentAlignment=Alignment.Center){
            PaperHomeArt("search",dark,Modifier.offset(x=7.dp).size(28.dp))
        }
        Box(Modifier.size(48.dp).clickable(role=Role.Button,onClick=notice),contentAlignment=Alignment.Center){
            GrapseePaperIcon("Bell","Notifications",Modifier.offset(x=(-3.5).dp).size(22.dp),tint=p.text)
        }
    }
}

@Composable private fun PaperTabs(m:NotesModel,p:GrapseePaperPalette,selectedTab:String,onCreate:()->Unit,onScan:(()->Unit)?=null,onDraw:()->Unit){
    var createMenu by rememberSaveable{mutableStateOf(false)}
    HorizontalDivider(thickness=.7.dp,color=p.divider)
    Row(Modifier.fillMaxWidth().heightIn(min=56.dp).padding(horizontal=8.dp,vertical=2.dp),verticalAlignment=Alignment.CenterVertically){
        listOf("notes" to "FileText","folders" to "Folder","create" to "Plus","tags" to "Tag","more" to "LayoutGrid").forEach{(id,icon)->
            val chosen=id==selectedTab
            Box(Modifier.weight(1f).heightIn(min=52.dp).testTag(if(id=="create")"nav-create" else "tab-"+id).semantics{selected=chosen;contentDescription=id.replaceFirstChar{it.uppercase()}}
                .clickable(role=Role.Tab,enabled=id!="create"||m.readable&&!m.busy){if(id=="create")createMenu=true else m.root(id)},
                contentAlignment=Alignment.Center){
                if(id=="create") {
                    if(selectedTab=="notes")PaperHomeArt("create",p.dark,Modifier.size(45.dp,47.dp))
                    else Box(Modifier.size(40.dp).clip(CircleShape).background(p.primaryFill),contentAlignment=Alignment.Center){
                        GrapseePaperIcon(icon,null,Modifier.size(26.dp),tint=p.onPrimary)
                    }
                    // The dedicated 24a page is not part of this visual phase.
                    // A live native menu exposes the existing creation routes
                    // instead of silently treating the central plus as New Note.
                    DropdownMenu(createMenu,{createMenu=false}){
                        DropdownMenuItem(text={Text("New note")},leadingIcon={GrapseePaperIcon("FilePlus",null,tint=p.action)},onClick={createMenu=false;onCreate()})
                        DropdownMenuItem(text={Text("Checklist")},leadingIcon={GrapseePaperIcon("ListChecks",null,tint=p.action)},onClick={createMenu=false;m.openChecklist()})
                        if(onScan!=null)DropdownMenuItem(text={Text("Scan")},leadingIcon={GrapseePaperIcon("ScanLine",null,tint=p.action)},onClick={createMenu=false;onScan()})
                        DropdownMenuItem(text={Text("Draw")},leadingIcon={GrapseePaperIcon("Brush",null,tint=p.action)},onClick={createMenu=false;onDraw()})
                        DropdownMenuItem(text={Text("New folder")},leadingIcon={GrapseePaperIcon("FolderPlus",null,tint=p.action)},onClick={createMenu=false;m.showExpanded(ExpandedDestination.CreateFolder)})
                    }
                }else Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)){
                    if(selectedTab=="notes")PaperHomeArt(when(id){"notes"->"notes_current";"folders"->"folder_tab";"tags"->"tag_tab";else->"more_tab"},
                        p.dark,Modifier.width(35.dp).height(24.dp))
                    else GrapseePaperIcon(icon,null,Modifier.size(22.dp),tint=if(chosen)p.action else p.text,navigation=true,
                        fill=if(chosen)p.tint else Color.Unspecified)
                    PaperText(id.replaceFirstChar{it.uppercase()},p,11.5f,chosen,color=if(chosen)p.action else p.secondary,maxLines=1)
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
                Image(painterResource(R.drawable.paper_k0),null,
                    Modifier.align(Alignment.End).width(107.dp).height(88.dp),alpha=if(dark).93f else 1f,contentScale=ContentScale.Fit)
            }
        }else Row(Modifier.fillMaxWidth().heightIn(min=102.dp),verticalAlignment=Alignment.CenterVertically){
            Box(Modifier.weight(1f)){
                PaperHomeGreeting(p,dark,subtitle,"My folders",raiseStroke=true,headingSize=29f,strokeWidth=79.dp,
                    titleNudgeY=(-3).dp,strokeNudgeY=(-2.5).dp)
            }
            Spacer(Modifier.width(6.dp))
            Image(painterResource(R.drawable.paper_k0),null,
                Modifier.offset(x=(-3).dp,y=(-4.5).dp).width(107.dp).height(88.dp),alpha=if(dark).93f else 1f,contentScale=ContentScale.Fit)
        }
    }
}

/** The approved Home uses the real safe inset and no synthetic status bar.
 * Anchor its underline to native text layout, including the last wrapped line.
 * When the name cannot fit beside the original kitten, move that illustration
 * below the complete greeting rather than truncating the person's name. */
@Composable private fun PaperHomeGreeting(p:GrapseePaperPalette,dark:Boolean,subtitle:String,title:String,raiseStroke:Boolean=false,headingSize:Float=30.5f,strokeWidth:Dp=93.dp,
    titleNudgeY:Dp=0.dp,strokeNudgeX:Dp=0.dp,strokeNudgeY:Dp=0.dp){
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
        Text(subtitle,style=GrapseePaperTypography.style(12.8f).copy(lineHeight=15.sp),color=p.secondary)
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
                    strokeWidth=98.dp,titleNudgeY=(-5).dp,strokeNudgeX=6.dp,strokeNudgeY=(-1.5).dp)}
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
        Column(Modifier.offset(y=if(regular)(-2).dp else 0.dp),horizontalAlignment=Alignment.CenterHorizontally){
            PaperHomeArt(asset,dark,Modifier.widthIn(max=artWidth).fillMaxWidth().height(50.dp))
            Spacer(Modifier.height(if(regular)0.dp else 3.dp))
            Text(label,modifier=Modifier.offset(y=if(regular)(-2).dp else 0.dp),
                style=GrapseePaperTypography.style(11.6f,true).copy(lineHeight=13.sp),color=p.text,maxLines=2)
        }
    }
}
private fun paperDate(timestamp:Long,now:LocalDate):String{
    val date=Instant.ofEpochMilli(timestamp).atZone(ZoneId.systemDefault())
    val time=date.format(DateTimeFormatter.ofPattern("h:mm a",Locale.getDefault()))
    val day=when(date.toLocalDate()){now->"Today";now.minusDays(1)->"Yesterday";else->date.format(DateTimeFormatter.ofPattern("MMM d",Locale.getDefault()))}
    return "$day, $time"
}
@Composable private fun PaperNoteMenu(m:NotesModel,n:Note,p:GrapseePaperPalette,onDelete:(Note)->Unit,pinned:Boolean=false){
    var more by rememberSaveable(n.id){mutableStateOf(false)}
    Box{
        if(pinned){
            Box(Modifier.size(48.dp).testTag("paper-note-options-"+n.id)
                .clickable(enabled=m.readable&&!m.busy,role=Role.Button){more=true},
                contentAlignment=Alignment.TopCenter){
                GrapseePaperIcon("Ellipsis","Options for "+n.displayTitle,Modifier.padding(top=4.dp).size(20.dp),
                    tint=if(m.readable&&!m.busy)p.text else p.muted)
            }
        }else PaperIconButton("Ellipsis","Options for "+n.displayTitle,p,Modifier.testTag("paper-note-options-"+n.id),size=20.dp,enabled=m.readable&&!m.busy,glyphOffsetX=13.dp){more=true}
        DropdownMenu(more,{more=false}){
            DropdownMenuItem(text={Text("Edit")},onClick={more=false;m.open(n)})
            DropdownMenuItem(text={Text(if(n.pinned)"Unpin"else"Pin")},onClick={more=false;m.setNoteMetadata(n.id,pinned=!n.pinned)})
            DropdownMenuItem(text={Text(if(n.favorite)"Remove from favourites"else"Add to favourites")},onClick={more=false;m.setNoteMetadata(n.id,favorite=!n.favorite)})
            DropdownMenuItem(text={Text("Archive")},onClick={more=false;m.setNoteMetadata(n.id,archived=true)})
            DropdownMenuItem(text={Text("Delete",color=p.destructive)},onClick={more=false;onDelete(n)})
        }
    }
}

@Composable private fun PaperNoteArt(n:Note,dark:Boolean,p:GrapseePaperPalette,modifier:Modifier,book:Boolean){
    // The illustration selection is stable for actual notes. Explicit saved covers
    // have priority; automatic Paper covers reuse the same deterministic index.
    val art=noteArtworkIndex(n)
    val shape=RoundedCornerShape(if(book)11.dp else 10.dp)
    val custom=n.customCover
    if(custom!=null)CustomNoteCoverImage(custom,dark,modifier.clip(shape),"Chosen cover")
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
@Composable private fun PaperBookCard(m:NotesModel,n:Note,p:GrapseePaperPalette,dark:Boolean,now:LocalDate,modifier:Modifier,
    onOpen:(Note?)->Unit,onDelete:(Note)->Unit){
    Column(modifier){
        Box(Modifier.fillMaxWidth().padding(end=16.dp).testTag("home-note-"+n.id).semantics{contentDescription=n.displayTitle}.clickable(role=Role.Button){onOpen(n)}){
            Column{
                PaperNoteArt(n,dark,p,Modifier.fillMaxWidth().aspectRatio(160f/177f).shadow(3.dp,RoundedCornerShape(11.dp)),true)
                Box(Modifier.padding(start=11.dp).size(9.dp,12.dp).clip(GenericShape{size,_->
                    moveTo(0f,0f);lineTo(size.width,0f);lineTo(size.width,size.height)
                    lineTo(size.width/2f,size.height*.73f);lineTo(0f,size.height);close()
                // Decorative ribbon pigments are opaque; unlike action
                    // colours they do not become muddy on dark notebook paper.
                }).background(if(noteArtworkIndex(n)%2==0)Color(if(dark)0xffc38fdf else 0xffc793df)
                    else Color(if(dark)0xffedad28 else 0xfff6bd2e)))
            }
        }
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.Top){
            Column(Modifier.weight(1f).clickable{onOpen(n)}.padding(top=4.dp)) {
                PaperText(n.displayTitle,p,13.4f,true,maxLines=if(LocalDensity.current.fontScale>1.2f)Int.MAX_VALUE else 2)
                PaperText(paperDate(n.updated,now),p,11.7f,color=p.secondary,maxLines=2)
            }
            PaperNoteMenu(m,n,p,onDelete,pinned=true)
        }
    }
}
@Composable private fun PaperRecentRow(m:NotesModel,n:Note,p:GrapseePaperPalette,dark:Boolean,now:LocalDate,onOpen:(Note?)->Unit,onDelete:(Note)->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=62.dp),verticalAlignment=Alignment.Top){
        // The approved thumbnail sits at the row top, while the whole row's
        // real 62dp target remains available for touch and scroll.
        Row(Modifier.weight(1f).heightIn(min=62.dp).testTag("home-note-"+n.id).semantics{contentDescription=n.displayTitle}.clickable{onOpen(n)},verticalAlignment=Alignment.Top){
            PaperNoteArt(n,dark,p,Modifier.size(55.dp,44.dp),false)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f).padding(top=4.dp)){
                PaperText(n.displayTitle,p,14f,true,maxLines=2)
                PaperText(paperDate(n.updated,now),p,12.3f,color=p.secondary,maxLines=2)
            }
        }
        PaperNoteMenu(m,n,p,onDelete)
    }
}

@Composable internal fun PaperNotesHome(m:NotesModel,scroll:ScrollState,onOpen:(Note?)->Unit,onDelete:(Note)->Unit,onScan:()->Unit,onDraw:()->Unit){
    val dark=notesDarkTheme();val p=GrapseePaperPalette(dark)
    val today=LocalDate.now()
    val context=LocalContext.current
    val name=remember{context.getSharedPreferences("paper-profile",0).getString("display-name",null)?.trim().orEmpty()}
    var notice by rememberSaveable{mutableStateOf(false)}
    var filter by rememberSaveable{mutableStateOf(false)}
    var sortTitle by rememberSaveable{mutableStateOf(false)}
    val canEdit=m.readable&&!m.busy
    val safeTop=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val topGap=(39.dp-safeTop).coerceIn(0.dp,13.dp)
    val pinned=m.notes.filter{it.pinned&&!it.archived}.sortedByDescending{it.updated}
    val recent=recentHomeNotes(m.notes.filterNot{it.pinned}).let{if(sortTitle)it.sortedBy{n->n.displayTitle.lowercase()}else it}
    Box(Modifier.fillMaxSize().background(p.background),contentAlignment=Alignment.TopCenter){
        Column(Modifier.widthIn(max=570.dp).fillMaxSize().statusBarsPadding().navigationBarsPadding()){
            Column(Modifier.weight(1f).verticalScroll(scroll).testTag("home-scroll")){
                Spacer(Modifier.height(topGap))
                PaperHomeHeader(p,dark,{m.showExpanded(ExpandedDestination.Search)},{notice=true})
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
                        PaperHomeArt("pin",dark,Modifier.offset(y=opticalY).size(26.dp,29.dp));Spacer(Modifier.width(1.dp))
                        PaperText("Pinned",p,18f,true,Modifier.weight(1f).offset(y=opticalY))
                        Row(Modifier.heightIn(min=48.dp).clickable{m.showExpanded(ExpandedDestination.Favorites)},verticalAlignment=Alignment.CenterVertically){
                            PaperText("View all",p,12.3f,true,Modifier.offset(y=opticalY),color=p.action)
                            GrapseePaperIcon("ChevronRight",null,Modifier.offset(y=opticalY).size(17.dp),tint=p.action)
                        }
                    }
                }
                if(!m.readable)TextButton(onClick=m::reload,enabled=!m.busy,modifier=Modifier.padding(horizontal=22.dp)){PaperText(m.error?:"Opening notebook…",p,14f)}
                else if(pinned.isEmpty())PaperText("Pin a note to keep it here.",p,13f,color=p.secondary,modifier=Modifier.padding(horizontal=22.dp,vertical=10.dp))
                else Row(Modifier.fillMaxWidth().padding(start=27.dp,end=11.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                    pinned.take(2).forEach{PaperBookCard(m,it,p,dark,today,Modifier.weight(1f),onOpen,onDelete)}
                    if(pinned.size==1)Spacer(Modifier.weight(1f))
                }
                Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
                    Row(Modifier.fillMaxWidth().heightIn(min=42.dp),verticalAlignment=Alignment.CenterVertically){
                        PaperText("Recent Notes",p,18f,true,Modifier.weight(1f))
                        Box{
                            Box(Modifier.size(48.dp).semantics{contentDescription="Sort recent notes"}.clickable(role=Role.Button){filter=true},
                                contentAlignment=Alignment.Center){PaperHomeArt("view_filter",dark,Modifier.offset(x=12.dp).size(24.dp,20.dp))}
                            DropdownMenu(filter,{filter=false}){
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
                                PaperRecentRow(m,n,p,dark,today,onOpen,onDelete)
                                if(i<recent.lastIndex)HorizontalDivider(Modifier.padding(start=69.dp),thickness=.5.dp,color=p.divider)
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
                            .clickable(role=Role.Button){when(id){"folders"->m.showFolders();"archive"->m.showExpanded(ExpandedDestination.Collection("archived"));else->m.showExpanded(ExpandedDestination.Tags)}},
                            horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                            val regular=LocalDensity.current.fontScale<=1.2f
                            val artWidth=when(id){"folders"->32.dp;"tags"->34.22.dp;"collections"->36.dp;else->35.56.dp}
                            Column(Modifier.offset(y=if(regular)(-6.5).dp else 0.dp),horizontalAlignment=Alignment.CenterHorizontally){
                                PaperHomeArt(id,dark,Modifier.size(artWidth,27.56.dp))
                                Spacer(Modifier.height(3.dp));PaperText(title,p,11.4f,maxLines=if(regular)2 else Int.MAX_VALUE)
                            }
                        }
                    }
                }
            }
            PaperTabs(m,p,"notes",{onOpen(null)},onScan,onDraw)
        }
    }
    if(notice)PaperNotice(p,"Notifications"){notice=false}
}

@Composable internal fun PaperFolderLibrary(m:NotesModel){
    val dark=notesDarkTheme();val p=GrapseePaperPalette(dark)
    var search by rememberSaveable{mutableStateOf(false)}
    var query by rememberSaveable{mutableStateOf("")}
    var sortOpen by rememberSaveable{mutableStateOf(false)}
    var alpha by rememberSaveable{mutableStateOf(false)}
    var notice by rememberSaveable{mutableStateOf(false)}
    val scroll=rememberScrollState()
    val folders=m.folders.filter{it.name.contains(query.trim(),true)}.let{if(alpha)it.sortedBy{f->f.name.lowercase()}else it}
    val canEdit=m.readable&&!m.busy
    val safeTop=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val topGap=(39.dp-safeTop).coerceIn(0.dp,13.dp)
    BackHandler { if(search){search=false;query=""}else m.backFromFolders() }
    val folderIds=remember(m.folders){m.folders.map{it.id}.toSet()}
    val counts=remember(m.notes){m.notes.filterNot{it.archived}.groupingBy{it.folderId}.eachCount()}
    val count=folderIds.sumOf{counts[it]?:0}
    Box(Modifier.fillMaxSize().background(p.background),contentAlignment=Alignment.TopCenter){
        Column(Modifier.widthIn(max=570.dp).fillMaxSize().statusBarsPadding().navigationBarsPadding()){
            Column(Modifier.weight(1f).verticalScroll(scroll).testTag("paper-folders-scroll")){
                Spacer(Modifier.height(topGap))
                PaperHomeHeader(p,dark,{search=!search;if(!search)query=""},{notice=true},title="Grapsee Folders")
                if(search)OutlinedTextField(query,{query=it},Modifier.fillMaxWidth().padding(horizontal=22.dp).testTag("paper-folders-query"),label={Text("Search folders")},singleLine=true)
                Box(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
                    PaperFolderHero(p,dark,"${m.folders.size} folders · $count notes")
                }
                Spacer(Modifier.height(3.dp));HorizontalDivider(Modifier.padding(horizontal=22.dp),thickness=.7.dp,color=p.divider)
                Row(Modifier.fillMaxWidth().padding(start=22.dp,end=4.dp).heightIn(min=52.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("All folders",p,18f,true,Modifier.weight(1f).testTag("folders-heading"))
                    Box{
                        PaperIconButton("ArrowDownWideNarrow","Sort folders",p,tint=p.secondary,glyphOffsetX=(-2).dp){sortOpen=true}
                        DropdownMenu(sortOpen,{sortOpen=false}){
                            DropdownMenuItem(text={Text("Original order")},onClick={alpha=false;sortOpen=false})
                            DropdownMenuItem(text={Text("Name")},onClick={alpha=true;sortOpen=false})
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
                                val assets=listOf(R.drawable.paper_f0,R.drawable.paper_f1,R.drawable.paper_f2,R.drawable.paper_f3,R.drawable.paper_f4,R.drawable.paper_f5)
                                var menu by rememberSaveable(folderId){mutableStateOf(false)}
                                Column(Modifier.weight(1f).testTag("paper-folder-"+folderId)){
                                    Box(Modifier.fillMaxWidth().aspectRatio(163f/125f).semantics{contentDescription="Folder ${folder.name}, $actual "+if(actual==1)"note"else"notes"}.clickable(role=Role.Button,enabled=canEdit){m.showFolder(folderId)},
                                        contentAlignment=Alignment.Center){
                                        Image(painterResource(assets[Math.floorMod(folder.art,assets.size)]),null,Modifier.fillMaxSize(),
                                            contentScale=ContentScale.Fit,alpha=if(dark).93f else 1f)
                                        if(folder.cover>=0){
                                            val context=LocalContext.current
                                            val resource=remember(folder.cover,dark){
                                                context.resources.getIdentifier((if(dark)"dark"else"light")+"_expand_cover_"+folder.cover,"drawable",context.packageName)
                                            }
                                            if(resource!=0)Image(painterResource(resource),"Chosen folder cover",
                                                Modifier.align(Alignment.BottomCenter).padding(bottom=8.dp).fillMaxWidth(.82f).fillMaxHeight(.62f)
                                                    .clip(RoundedCornerShape(7.dp)),contentScale=ContentScale.Crop)
                                        }
                                    }
                                    Row(Modifier.fillMaxWidth().padding(start=8.dp),verticalAlignment=Alignment.CenterVertically){
                                        Column(Modifier.weight(1f).clickable(enabled=canEdit){m.showFolder(folderId)}.padding(top=4.dp)){
                                            PaperText(folder.name,p,15.5f,true,maxLines=2)
                                            PaperText("$actual "+if(actual==1)"note"else"notes",p,12f,color=p.secondary)
                                        }
                                        Box{
                                            PaperIconButton("Ellipsis","Folder options for "+folder.name,p,enabled=canEdit,glyphOffsetX=7.dp,glyphOffsetY=(-4).dp){menu=true}
                                            DropdownMenu(menu,{menu=false}){
                                                DropdownMenuItem(text={Text("Open folder")},onClick={menu=false;m.showFolder(folderId)})
                                                DropdownMenuItem(text={Text("New note")},onClick={menu=false;m.open(null,folderId)})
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
    if(notice)PaperNotice(p,"Notifications"){notice=false}
}
