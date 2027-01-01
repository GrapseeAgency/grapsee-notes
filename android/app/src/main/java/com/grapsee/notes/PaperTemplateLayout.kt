package com.grapsee.notes

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle as DateTextStyle
import java.util.Locale

/** Visual grammar of the reviewed 25 real documents. It never stores (or
 * substitutes) note content: every slot below is rendered from its stable
 * actual document field by the supplied composable, once and in order. */
internal enum class PaperTemplateSectionStyle {
    DayRail, Numbered, Metadata, Section, ActionLedger, Ruled, Memory, Month,
    Checklist, Book, Goal, Comparison, Timeline, Cornell, Quote, Evidence,
    IdeaCards, QuestionBlocks, Ledger, ResourceLinks, Reflection
}
internal fun paperTemplateSectionStyle(kind:String):PaperTemplateSectionStyle = when(kind){
    "day-section-stack" -> PaperTemplateSectionStyle.DayRail
    "ordered-priority-list","ordered-priorities","three-numbered-gratitudes","three-step-method" -> PaperTemplateSectionStyle.Numbered
    "date-and-attendees","habit-name","course-topic-date","single-book-bibliography","destination-date-fields",
    "today-date-strip","event-date-location-attendance","interview-context-date","budget-period","recipe-servings-prep-cook",
    "session-date-goal","documents-budget-contact","venue-schedule-supplies","review-date-plan","review-date-condition" -> PaperTemplateSectionStyle.Metadata
    "agenda-notes","decision-log","scope-writing","success-criteria","key-idea-summary","next-inquiry-source",
    "decision-and-rationale","context-constraints","combination-link-notes","next-action-list","open-commitment-list",
    "followup-question-list","next-week-priority-panel" -> PaperTemplateSectionStyle.Section
    "action-owner-due","milestone-owner","milestone-step-ledger","responsibility-owner-deadline" -> PaperTemplateSectionStyle.ActionLedger
    "ruled-journal-entry","ruled-followup","recall-prompt-writing" -> PaperTemplateSectionStyle.Ruled
    "memory-callout","moment-memory-card","focus-date-callout","wins-tally-writing" -> PaperTemplateSectionStyle.Memory
    "real-month-grid" -> PaperTemplateSectionStyle.Month
    "weekly-routine-tasks","habit-daily-task-list","grocery-category-task-list","packing-departure-task-list" -> PaperTemplateSectionStyle.Checklist
    "editable-book-card" -> PaperTemplateSectionStyle.Book
    "goal-rule","outcome-and-success-fields","research-question-focus","problem-prompt","smallest-experiment",
    "skill-target-focus" -> PaperTemplateSectionStyle.Goal
    "included-excluded-comparison","risk-mitigation-pairs","analysis-limitations-pair","transport-stay-pair",
    "expected-actual-income","savings-target-actual","estimated-actual-cost-fields","two-option-tradeoff-comparison" -> PaperTemplateSectionStyle.Comparison
    "three-time-slot-schedule","day-itinerary-timeline","milestone-practice-ladder" -> PaperTemplateSectionStyle.Timeline
    "cornell-concept-definition-example","cue-question-column" -> PaperTemplateSectionStyle.Cornell
    "passage-quote-with-page" -> PaperTemplateSectionStyle.Quote
    "source-date-evidence-table","evidence-observations","evidence-next-practice" -> PaperTemplateSectionStyle.Evidence
    "three-editable-idea-cards" -> PaperTemplateSectionStyle.IdeaCards
    "three-question-answer-blocks" -> PaperTemplateSectionStyle.QuestionBlocks
    "expense-planned-actual-table","editable-ingredient-quantity","exercise-reps-duration-table" -> PaperTemplateSectionStyle.Ledger
    "resource-link-list" -> PaperTemplateSectionStyle.ResourceLinks
    "reflection","two-prompt-reflection","lesson-reflection","application-reflection","gentle-reflection",
    "adjustment-review","substitution-next-time","recovery-feel-rest","next-session-adjustment" -> PaperTemplateSectionStyle.Reflection
    // A future valid definition can fall back to a real, unadorned section;
    // the renderer still receives all current fields, never guessed content.
    else -> PaperTemplateSectionStyle.Section
}

internal data class PaperTemplateFieldSlot(val id:String,val heading:Boolean)
internal enum class PaperTemplateFieldVisual { Body, Heading, AccentLine, RuledLine, TableCell, QuoteLine }

@Composable
internal fun PaperTemplateFieldTypography(
    visual:PaperTemplateFieldVisual,ink:Color,accent:Color
):TextStyle = when(visual){
    PaperTemplateFieldVisual.Heading -> GrapseePaperTypography.style(18f,true).copy(color=accent,lineHeight=26.sp)
    PaperTemplateFieldVisual.AccentLine -> GrapseePaperTypography.style(15.3f,true).copy(color=accent,lineHeight=24.sp)
    PaperTemplateFieldVisual.QuoteLine -> GrapseePaperTypography.style(15.3f).copy(color=ink,lineHeight=25.sp)
    else -> GrapseePaperTypography.style(15.3f).copy(color=ink,lineHeight=24.sp)
}

@Composable
private fun TemplatePanel(
    p:GrapseePaperPalette,accent:Color,tinted:Boolean=false,content:@Composable ColumnScope.()->Unit
){
    val shape=RoundedCornerShape(10.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(if(tinted)accent.copy(alpha=if(p.dark).10f else .055f) else Color.Transparent)
        .border(.7.dp,if(tinted)accent.copy(alpha=.32f) else p.divider,shape).padding(10.dp),
        verticalArrangement=Arrangement.spacedBy(6.dp),content=content)
}

/** Shared section structure for native preview, writer and reader. Actual
 * field renderer is the single source of text/editing/checklist semantics.
 * Each rendered slot has the same layout in all three contexts. */
@Composable
internal fun PaperTemplateSection(
    p:GrapseePaperPalette,groupId:String,kind:String,fields:List<PaperTemplateFieldSlot>,accent:Color,
    leadingMedia:(@Composable ()->Unit)?=null,extra:(@Composable ()->Unit)?=null,
    field:@Composable (PaperTemplateFieldSlot,PaperTemplateFieldVisual)->Unit
){
    val style=paperTemplateSectionStyle(kind)
    val heading=fields.firstOrNull()?.takeIf{it.heading}
    val body=if(heading!=null)fields.drop(1) else fields
    @Composable fun item(slot:PaperTemplateFieldSlot,visual:PaperTemplateFieldVisual=PaperTemplateFieldVisual.Body){
        key(slot.id){field(slot,if(slot.heading)PaperTemplateFieldVisual.Heading else visual)}
    }
    @Composable fun heading(){heading?.let{item(it,PaperTemplateFieldVisual.Heading)}}
    @Composable fun simple(items:List<PaperTemplateFieldSlot>,visual:PaperTemplateFieldVisual=PaperTemplateFieldVisual.Body,ruled:Boolean=false){
        items.forEach{slot->item(slot,visual);if(ruled)PaperRule(p)}
    }
    @Composable fun columnBody(visual:PaperTemplateFieldVisual=PaperTemplateFieldVisual.Body,ruled:Boolean=false){
        heading();simple(body,visual,ruled)
    }
    Column(Modifier.fillMaxWidth().testTag("paper-template-group-$groupId"),verticalArrangement=Arrangement.spacedBy(5.dp)){
        when(style){
            PaperTemplateSectionStyle.DayRail -> {
                // Every current weekday is its own native editable field.
                // The blue rail does not replace or duplicate its true text.
                fields.forEach{slot->Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.width(3.dp).height(32.dp).clip(CircleShape).background(if(p.dark)Color(0xFF93C4FF) else Color(0xFF3979BA)))
                    Column(Modifier.weight(1f).padding(start=9.dp)){item(slot,PaperTemplateFieldVisual.AccentLine);PaperRule(p)}
                }}
            }
            PaperTemplateSectionStyle.Numbered -> {
                heading()
                // Existing original numbered text stays in the document;
                // no duplicate painted numbers or fabricated items.
                simple(body,PaperTemplateFieldVisual.Body,true)
            }
            PaperTemplateSectionStyle.Metadata -> {columnBody(PaperTemplateFieldVisual.TableCell,true)}
            PaperTemplateSectionStyle.Section -> {
                heading();if(heading!=null)Box(Modifier.width(31.dp).height(1.2.dp).background(accent))
                simple(body)
            }
            PaperTemplateSectionStyle.ActionLedger -> TemplatePanel(p,accent){columnBody(PaperTemplateFieldVisual.TableCell,true)}
            PaperTemplateSectionStyle.Ruled -> {columnBody(PaperTemplateFieldVisual.RuledLine,true)}
            PaperTemplateSectionStyle.Memory -> TemplatePanel(p,accent,tinted=true){columnBody(PaperTemplateFieldVisual.RuledLine)}
            PaperTemplateSectionStyle.Month -> {
                // No fake painted days or sample body for the actual month.
                simple(fields);extra?.invoke()
            }
            PaperTemplateSectionStyle.Checklist -> {columnBody();extra?.invoke()}
            PaperTemplateSectionStyle.Book -> TemplatePanel(p,accent){
                if(leadingMedia!=null)Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.CenterEnd){leadingMedia()}
                columnBody();extra?.invoke()
            }
            PaperTemplateSectionStyle.Goal -> {
                heading();Box(Modifier.width(44.dp).height(2.dp).background(accent.copy(alpha=.8f)))
                simple(body,PaperTemplateFieldVisual.RuledLine,true)
            }
            PaperTemplateSectionStyle.Comparison -> {
                heading()
                BoxWithConstraints(Modifier.fillMaxWidth()){
                    val wide=maxWidth>=460.dp&&LocalDensity.current.fontScale<=1.2f
                    if(wide&&body.size>=2){
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            for(slot in body.take(2))Column(Modifier.weight(1f)){TemplatePanel(p,accent,tinted=true){item(slot,PaperTemplateFieldVisual.TableCell)}}
                        }
                        simple(body.drop(2))
                    }else body.forEach{slot->TemplatePanel(p,accent,tinted=true){item(slot,PaperTemplateFieldVisual.TableCell)}}
                }
            }
            PaperTemplateSectionStyle.Timeline -> {
                heading()
                body.forEach{slot->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(9.dp)){
                    Column(Modifier.width(14.dp),horizontalAlignment=Alignment.CenterHorizontally){
                        Spacer(Modifier.height(12.dp));Box(Modifier.size(9.dp).background(accent,CircleShape));Box(Modifier.width(1.dp).height(28.dp).background(accent.copy(alpha=.35f)))
                    }
                    Column(Modifier.weight(1f)){item(slot);PaperRule(p)}
                }}
            }
            PaperTemplateSectionStyle.Cornell -> {
                heading()
                BoxWithConstraints(Modifier.fillMaxWidth()){
                    if(maxWidth>=460.dp&&LocalDensity.current.fontScale<=1.2f&&body.size>1){
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            Column(Modifier.weight(.40f)){TemplatePanel(p,accent,tinted=true){item(body.first(),PaperTemplateFieldVisual.TableCell)}}
                            Column(Modifier.weight(.60f)){TemplatePanel(p,accent){simple(body.drop(1),PaperTemplateFieldVisual.RuledLine,true)}}
                        }
                    }else TemplatePanel(p,accent){simple(body,PaperTemplateFieldVisual.RuledLine,true)}
                }
            }
            PaperTemplateSectionStyle.Quote -> {
                heading()
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(9.dp)){
                    Box(Modifier.width(3.dp).height(38.dp).background(accent))
                    Column(Modifier.weight(1f)){simple(body,PaperTemplateFieldVisual.QuoteLine,true)}
                }
            }
            PaperTemplateSectionStyle.Evidence -> TemplatePanel(p,accent){columnBody(PaperTemplateFieldVisual.TableCell,true)}
            PaperTemplateSectionStyle.IdeaCards -> {heading();body.forEach{slot->TemplatePanel(p,accent,tinted=true){item(slot)}}}
            PaperTemplateSectionStyle.QuestionBlocks -> {heading();body.forEach{slot->TemplatePanel(p,accent){item(slot,PaperTemplateFieldVisual.RuledLine)}}}
            PaperTemplateSectionStyle.Ledger -> TemplatePanel(p,accent){columnBody(PaperTemplateFieldVisual.TableCell,true)}
            PaperTemplateSectionStyle.ResourceLinks -> {heading();simple(body,PaperTemplateFieldVisual.Body,true)}
            PaperTemplateSectionStyle.Reflection -> {columnBody(PaperTemplateFieldVisual.RuledLine,true)}
        }
        if(style!=PaperTemplateSectionStyle.Book)leadingMedia?.invoke()
        if(style !in setOf(PaperTemplateSectionStyle.Book,PaperTemplateSectionStyle.Month,PaperTemplateSectionStyle.Checklist))extra?.invoke()
    }
}

/** Exact dates only. Padding cells are deliberately not actions. */
internal fun paperTemplateCalendarDates(month:YearMonth):List<LocalDate?> {
    val skip=month.atDay(1).dayOfWeek.value-1 // Monday-first, as the source reference.
    val values=List<LocalDate?>(skip){null}+(1..month.lengthOfMonth()).map(month::atDay)
    return values+List<LocalDate?>((7-values.size%7)%7){null}
}
@Composable
internal fun PaperTemplateMonthGrid(
    p:GrapseePaperPalette,groupId:String,month:YearMonth,completed:Set<LocalDate>,
    enabled:Boolean,onMonth:((YearMonth)->Unit)?=null,onDate:((LocalDate)->Unit)?=null
){
    val mark=if(p.dark)Color(0xFFFF969B)else Color(0xFFC04552)
    val currentDates=remember(month){paperTemplateCalendarDates(month)}
    val dayLabel=remember{DateTimeFormatter.ofPattern("EEEE, d MMMM uuuu",Locale.getDefault())}
    Column(Modifier.fillMaxWidth().testTag("paper-template-month-$groupId"),verticalArrangement=Arrangement.spacedBy(7.dp)){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            if(onMonth!=null)PaperIconButton("ChevronLeft","Previous month",p,Modifier.testTag("paper-template-month-previous-$groupId"),enabled=enabled&&month>YearMonth.of(1,1)){onMonth(month.minusMonths(1))}
            Text(month.format(DateTimeFormatter.ofPattern("LLLL uuuu",Locale.getDefault())),Modifier.weight(1f),
                style=GrapseePaperTypography.style(17f,true),textAlign=TextAlign.Center,color=p.text)
            if(onMonth!=null)PaperIconButton("ChevronRight","Next month",p,Modifier.testTag("paper-template-month-next-$groupId"),enabled=enabled&&month<YearMonth.of(9999,12)){onMonth(month.plusMonths(1))}
        }
        val density=LocalDensity.current
        val hit=(48f*density.fontScale.coerceIn(1f,2f)).dp
        BoxWithConstraints(Modifier.fillMaxWidth()){
            val width=7*hit.value
            val scroll=rememberScrollState()
            Column(Modifier.then(if(maxWidth<width.dp)Modifier.horizontalScroll(scroll)else Modifier),verticalArrangement=Arrangement.spacedBy(2.dp)){
                Row{
                    for(day in java.time.DayOfWeek.values())Box(Modifier.width(hit).heightIn(min=26.dp),contentAlignment=Alignment.Center){
                        Text(day.getDisplayName(DateTextStyle.SHORT_STANDALONE,Locale.getDefault()),color=p.secondary,style=GrapseePaperTypography.style(11.5f,true),textAlign=TextAlign.Center)
                    }
                }
                for(week in currentDates.chunked(7))Row{
                    for(date in week){
                        if(date==null)Spacer(Modifier.size(hit))
                        else{
                            val checked=date in completed
                            val action=if(onDate!=null)Modifier.toggleable(checked,enabled=enabled,role=Role.Checkbox){onDate(date)}else Modifier
                            Box(Modifier.size(hit).testTag("paper-template-date-$groupId-$date").then(action).semantics{
                                contentDescription=date.format(dayLabel);stateDescription=if(checked)"Completed" else "Not completed"
                            },contentAlignment=Alignment.Center){
                                Box(Modifier.size((hit.value*.72f).dp).clip(CircleShape).background(if(checked)mark else p.fill),contentAlignment=Alignment.Center){
                                    Text(date.dayOfMonth.toString(),style=GrapseePaperTypography.style(12.5f,true),color=if(checked&&p.dark)p.background else if(checked)p.onPrimary else p.text)
                                }
                            }
                        }
                    }
                }
            }
        }
        PaperText("${currentDates.count{it!=null&&it in completed}} of ${month.lengthOfMonth()} completed",p,12.5f,color=p.secondary)
    }
}

/** True persisted book rating. A blank book begins unrated and never
 * displays sample filled stars, progress, or a fictitious title. */
@Composable
internal fun PaperTemplateRating(
    p:GrapseePaperPalette,groupId:String,rating:Int?,enabled:Boolean,onRating:((Int?)->Unit)?=null
){
    val mark=if(p.dark)Color(0xFFFFCE56)else Color(0xFFFFBA10)
    Column(Modifier.fillMaxWidth().testTag("paper-template-rating-$groupId")){
        Row(Modifier.horizontalScroll(rememberScrollState())){
            for(value in 1..5){
                val chosen=(rating?:0)>=value
                val action=if(onRating!=null)Modifier.clickable(enabled=enabled,role=Role.Button){onRating(value)}else Modifier
                Box(Modifier.size(48.dp).then(action).testTag("paper-template-rating-$groupId-$value").semantics{
                    contentDescription="$value of 5 stars";selected=rating==value
                },contentAlignment=Alignment.Center){
                    GrapseePaperIcon("Star",null,Modifier.size(23.dp),tint=mark,fill=if(chosen)mark else Color.Unspecified)
                }
            }
        }
        if(onRating!=null)PaperTextAction(p,if(rating==null)"Unrated" else "Clear rating","paper-template-rating-clear-$groupId",enabled&&rating!=null){onRating(null)}
        else PaperText(if(rating==null)"Unrated" else "$rating of 5 stars",p,12.5f,color=p.secondary)
    }
}
