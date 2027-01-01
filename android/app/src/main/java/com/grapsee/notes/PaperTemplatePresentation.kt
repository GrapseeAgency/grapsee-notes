package com.grapsee.notes

import java.util.UUID
import org.json.JSONObject
import org.json.JSONArray

private fun ptKey(s:String)=s.length in 1..100 && s.all{it in 'a'..'z'||it in '0'..'9'||it=='-'}
private fun ptSHA(s:String)=s.length==64&&s.all{it in 'a'..'f'||it in '0'..'9'}
private fun ptID(s:String)=s.length==36 && runCatching{UUID.fromString(s).toString()==s}.getOrDefault(false)
private fun ptDate(s:String,month:Boolean):Boolean {
 if(s.length!=(if(month) 7 else 10)||s[4]!='-'||(!month&&s[7]!='-'))return false
 fun num(i:Int,n:Int)=s.substring(i,i+n).takeIf{w->w.all{it in '0'..'9'}}?.toInt()
 val y=num(0,4)?:return false;val m=num(5,2)?:return false
 if(y<=0||m !in 1..12)return false
 if(month)return true
 val d=num(8,2)?:return false;val days=intArrayOf(31,if(y%4==0 && (y%100!=0 || y%400==0))29 else 28,31,30,31,30,31,31,30,31,30,31)
 return d in 1..days[m-1]
}
private fun JSONObject.ptOnly(vararg fields:String){require(keys().asSequence().toSet()==fields.toSet())}
private fun JSONObject.ptString(k:String)=get(k) as String
private fun JSONObject.ptInt(k:String)=get(k) as Int
private fun JSONObject.ptArray(k:String)=get(k) as JSONArray
private fun <T> JSONArray.ptMap(f:(Any)->T):List<T> = (0 until length()).map{f(get(it))}
data class PaperTemplateField(val id:String,val key:String,val kind:String,val lineCount:Int){
 fun toJson()=JSONObject().put("id",id).put("key",key).put("kind",kind).put("lineCount",lineCount)
 companion object{fun fromJson(o:JSONObject):PaperTemplateField {o.ptOnly("id","key","kind","lineCount");return PaperTemplateField(o.ptString("id"),o.ptString("key"),o.ptString("kind"),o.ptInt("lineCount"))}}
}
data class PaperTemplateGroup(val id:String,val key:String,val kind:String,val fields:List<PaperTemplateField>){
 fun toJson()=JSONObject().put("id",id).put("key",key).put("kind",kind).put("fields",JSONArray(fields.map{it.toJson()}))
 companion object{fun fromJson(o:JSONObject):PaperTemplateGroup{o.ptOnly("id","key","kind","fields");return PaperTemplateGroup(o.ptString("id"),o.ptString("key"),o.ptString("kind"),o.ptArray("fields").ptMap{PaperTemplateField.fromJson(it as JSONObject)})}}
}
data class PaperTemplatePresentation(val version:Int,val templateId:String,val designID:String,val definitionSHA:String,val layoutAttached:Boolean,val groups:List<PaperTemplateGroup>,val selectedMonth:String?,val completedDates:List<String>,val ratings:Map<String,Int>,val hiddenDefaultMedia:List<String> = emptyList()){
 fun isValid(body:String):Boolean {
  if(!ptStructure(this)||version!=1||!ptKey(templateId)||!ptKey(designID)||!ptSHA(definitionSHA)||groups.size !in 1..128 || groups.distinctBy{it.key}.size!=groups.size || completedDates.size>65536 || completedDates!=completedDates.sorted().distinct() || !completedDates.all{ptDate(it,false)})return false
  if(templateId=="paper-habit-tracker"){if(selectedMonth==null||!ptDate(selectedMonth,true))return false}else if(selectedMonth!=null||completedDates.isNotEmpty())return false
  val book=groups.filter{it.kind=="editable-book-card"}.map{it.id}.toSet()
  if(!ratings.all{(k,v)->k in book && v in 0..5})return false
  val ids=HashSet<String>();var lines=0L
  for(g in groups){if(!ptID(g.id)||!ids.add(g.id)||!ptKey(g.key)||!ptKey(g.kind)||g.fields.size>128||g.fields.distinctBy{it.key}.size!=g.fields.size)return false
   for(f in g.fields){if(!ptID(f.id)||!ids.add(f.id)||!ptKey(f.key)||f.kind !in setOf("text","heading","task")||f.lineCount<=0)return false;lines+=f.lineCount}
  }
  return !layoutAttached||lines==1L+body.count{it=='\n'}
 }
 fun fieldRanges(body:String):Map<String,Pair<Int,Int>>?{
  if(!layoutAttached||!isValid(body))return null
  val ends=ArrayList<Int>();for(i in body.indices)if(body[i]=='\n')ends.add(i);ends.add(body.length)
  val out=LinkedHashMap<String,Pair<Int,Int>>();var row=0;for(g in groups)for(f in g.fields){val a=if(row==0)0 else ends[row-1]+1;row+=f.lineCount;out[f.id]=a to ends[row-1]};return out
 }
 fun replacingField(id:String,expected:String,value:String,body:String,runs:List<RichRun>):Triple<String,List<RichRun>,PaperTemplatePresentation>?{
  val (a,b)=fieldRanges(body)?.get(id)?:return null;val old=body.substring(a,b);if(old!=expected)return null
  if(expected==value)return Triple(body,runs,this)
  val next=body.replaceRange(a,b,value);val p=copy(groups=groups.map{g->g.copy(fields=g.fields.map{if(it.id==id)it.copy(lineCount=1+value.count{c->c=='\n'})else it})});if(!p.isValid(next))return null
  val d=resolveRichReplacement(old,value)
  return Triple(next,replaceRichText(body,next,runs,editStart=a+d.oldStart,editEnd=a+d.oldEnd).runs,p)
 }
 fun detached()=copy(layoutAttached=false)
 fun toJson():JSONObject {
  val o=JSONObject().put("version",version).put("templateId",templateId).put("designID",designID).put("definitionSHA",definitionSHA).put("layoutAttached",layoutAttached).put("groups",JSONArray(groups.map{it.toJson()})).put("completedDates",JSONArray(completedDates)).put("ratings",JSONObject(ratings)).put("hiddenDefaultMedia",JSONArray(hiddenDefaultMedia))
  if(selectedMonth!=null)o.put("selectedMonth",selectedMonth)
  return o
 }
 companion object{fun fromJson(o:JSONObject):PaperTemplatePresentation{
  val names=mutableSetOf("version","templateId","designID","definitionSHA","layoutAttached","groups","completedDates","ratings","hiddenDefaultMedia");if(o.has("selectedMonth"))names.add("selectedMonth");o.ptOnly(*names.toTypedArray())
  val rats=o.get("ratings") as JSONObject;return PaperTemplatePresentation(o.ptInt("version"),o.ptString("templateId"),o.ptString("designID"),o.ptString("definitionSHA"),o.get("layoutAttached") as Boolean,o.ptArray("groups").ptMap{PaperTemplateGroup.fromJson(it as JSONObject)},if(o.has("selectedMonth"))o.ptString("selectedMonth")else null,o.ptArray("completedDates").ptMap{it as String},rats.keys().asSequence().associateWith{rats.ptInt(it)},o.ptArray("hiddenDefaultMedia").ptMap{it as String})
 }}
}
data class PaperTemplateDefinition(val id:String,val designID:String,val sourceSHA:String,val definitionSHA:String,val initialTitle:String,val initialBody:String,val initialRuns:List<RichRun>,val groups:List<Group>,val pageIcon:String,val showsPageIcon:Boolean,val accent:List<String>,val titleTreatment:String){
 data class Field(val key:String,val kind:String,val lineCount:Int)
 data class Group(val key:String,val kind:String,val fields:List<Field>)
 fun instantiate(localMonth:String):PaperTemplatePresentation? {
  fun uuid()=UUID.randomUUID().toString()
  val gs=groups.map{g->PaperTemplateGroup(uuid(),g.key,g.kind,g.fields.map{PaperTemplateField(uuid(),it.key,it.kind,it.lineCount)})}
  val p=PaperTemplatePresentation(1,id,designID,definitionSHA,true,gs,if(id=="paper-habit-tracker")localMonth else null,emptyList(),emptyMap());return p.takeIf{it.isValid(initialBody)}
 }
 companion object{fun fromJson(o:JSONObject):PaperTemplateDefinition{
  return PaperTemplateDefinition(o.ptString("id"),o.ptString("designID"),o.ptString("sourceSHA"),o.ptString("definitionSHA"),o.ptString("initialTitle"),o.ptString("initialBody"),o.ptArray("initialRuns").ptMap{it as JSONObject;RichRun(it.ptInt("start"),it.ptInt("end"),it.ptString("key"),it.ptString("value"))},o.ptArray("groups").ptMap{it as JSONObject;Group(it.ptString("key"),it.ptString("kind"),it.ptArray("fields").ptMap{f->f as JSONObject;Field(f.ptString("key"),f.ptString("kind"),f.ptInt("lineCount"))})},o.ptString("pageIcon"),o.get("showsPageIcon") as Boolean,o.ptArray("accent").ptMap{it as String},o.ptString("titleTreatment"))
 }}
}

private fun ptStructure(x:PaperTemplatePresentation):Boolean{
 val w=ptWitness[x.templateId]?:return false
 if(w[0]!=x.designID||w[1]!=x.definitionSHA||x.groups.size>128||x.hiddenDefaultMedia.size>16||x.hiddenDefaultMedia!=x.hiddenDefaultMedia.sorted().distinct()||!w[2].split(",").filter{it.isNotEmpty()}.containsAll(x.hiddenDefaultMedia))return false
 val book=x.templateId=="paper-reading-log";val ref=w[3].split(";");if(!book&&ref.size!=x.groups.size)return false
 return x.groups.withIndex().all{(i,g)->if(g.fields.size>128)false else{val fields=g.fields.joinToString(","){it.key+":"+it.kind};val shape=g.kind+"|"+fields;val sig=g.key+"|"+shape
 if(book)sig in ref||(g.key.startsWith("entry-")&&ptID(g.key.removePrefix("entry-"))&&shape==ref.last().substringAfter('|')) else sig==ref[i]}}
}

private val ptWitness:Map<String,List<String>> = mapOf(
"paper-weekly-planner" to listOf("week-day-rail","ae8f556f4860760a39947804eea677ad9c0df41d54de3df2cd437dec29535146","","day-planner|day-section-stack|line-4:heading,line-5:heading,line-6:heading,line-7:heading,line-8:heading,line-9:heading,line-10:heading;priorities|ordered-priority-list|line-0:heading,line-1:text,line-2:text,line-3:text"),
"paper-meeting-notes" to listOf("meeting-action-minutes","69aca9987708572d6eec8d47680f370b93f036c020d4cb66507b796fa1e85347","","meeting-date|date-and-attendees|line-0:text,line-1:text;agenda|agenda-notes|line-2:heading,line-3:text;actions|action-owner-due|line-6:heading,line-7:text,line-8:text;decisions|decision-log|line-4:heading,line-5:text"),
"paper-daily-journal" to listOf("handwritten-ruled-diary","968a187eef0d48ded67596d886321bfbc1466c9acf585170dd4adb08a2845143","k8","today|ruled-journal-entry|line-0:heading,line-1:text,line-2:text;beautiful|memory-callout|line-3:heading,line-4:text;tomorrow|ruled-followup|line-5:heading,line-6:text"),
"paper-habit-tracker" to listOf("monthly-habit-bead-calendar","41d95816b9f40c3cf971f51f4d1766f0c9fb5d5e53fba3a9d95fb06862a4e224","p3","habit|habit-name|line-0:text;month|real-month-grid|;weekly-routine|weekly-routine-tasks|line-1:task,line-2:task,line-3:task,line-4:task,line-5:task,line-6:task,line-7:task;reflection|reflection|line-8:text"),
"paper-reading-log" to listOf("three-entry-bookshelf-ratings","672214209c0d28043d46e46a34f49f6ca71a977c51127844e2cb165673d0666e","crop0L,p4,p5","reading-entry-one|editable-book-card|line-0:text,line-1:text,line-2:text,line-3:text,line-4:heading,line-5:text,line-6:text;reading-entry-two|editable-book-card|book-title:text,author:text,started:text,finished:text,thoughts:text,favorite-passage:text,what-i-learned:text;reading-entry-three|editable-book-card|book-title:text,author:text,started:text,finished:text,thoughts:text,favorite-passage:text,what-i-learned:text"),
"paper-project-brief" to listOf("flag-milestone-brief","45a66c5ae7ccb919bef81649d4c48dd183c49487a19055a86e873941f970f196","","goal|goal-rule|line-0:heading,line-1:text;milestones|milestone-owner|line-3:heading,line-4:text,line-5:text;scope|scope-writing|line-2:heading;success|success-criteria|line-6:heading,line-7:text"),
"daily-planner" to listOf("focus-time-dayplan","3c5c3ae2d015ce3b102eda7444737697f0adb66439c148ffa47422404eac558e","","section-1|focus-date-callout|line-0:heading,line-1:text,line-2:text;section-2|ordered-priorities|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|three-time-slot-schedule|line-7:heading,line-8:text,line-9:text,line-10:text;section-4|two-prompt-reflection|line-11:heading,line-12:text,line-13:text"),
"weekly-review" to listOf("four-quadrant-week-review","caeec0580f22bf1f1f2195e0126a0160af85c805fe225bb15a2e1b0456db8475","","section-1|wins-tally-writing|line-0:heading,line-1:text;section-2|lesson-reflection|line-2:heading,line-3:text,line-4:text;section-3|open-commitment-list|line-5:heading,line-6:text;section-4|next-week-priority-panel|line-7:heading,line-8:text,line-9:text"),
"project-plan" to listOf("objective-scope-risk-roadmap","8aa2796e097a49468ab57d4b2ba9cb1b896fb3f788ce97874437b706e9952d72","","section-1|outcome-and-success-fields|line-0:heading,line-1:text,line-2:text;section-2|included-excluded-comparison|line-3:heading,line-4:text,line-5:text;section-3|milestone-step-ledger|line-6:heading,line-7:text,line-8:text,line-9:text;section-4|risk-mitigation-pairs|line-10:heading,line-11:text,line-12:text;section-5|next-action-list|line-13:heading,line-14:text"),
"study-notes" to listOf("cornell-study-page","fa67cfece9004b03959f7b4480ddae9c103ea25e2a7e5b4305829333b148c545","","section-1|course-topic-date|line-0:heading,line-1:text,line-2:text;section-2|cornell-concept-definition-example|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|cue-question-column|line-7:heading,line-8:text;section-4|recall-prompt-writing|line-9:heading,line-10:text;section-5|review-date-plan|line-11:heading,line-12:text"),
"reading-journal" to listOf("single-book-quote-journal","cc5f07a0be588b9f34eba80a0f64e49995ff36c2c91e6262b9c3673ec3af6368","","section-1|single-book-bibliography|line-0:heading,line-1:text,line-2:text,line-3:text;section-2|key-idea-summary|line-4:heading,line-5:text;section-3|passage-quote-with-page|line-6:heading,line-7:text,line-8:text;section-4|application-reflection|line-9:heading,line-10:text"),
"research-brief" to listOf("evidence-source-ledger","2818c72780fef2f49634ceca17786a6f67998f4188dee371c25887785be2b8ba","","section-1|research-question-focus|line-0:heading,line-1:text,line-2:text;section-2|source-date-evidence-table|line-3:heading,line-4:text,line-5:text;section-3|analysis-limitations-pair|line-6:heading,line-7:text,line-8:text;section-4|next-inquiry-source|line-9:heading,line-10:text,line-11:text"),
"brainstorm" to listOf("three-idea-index-cards","32989baefcf2bb6a99824e01c3171ec7588b78a0b58ed39e683f934947553ec8","","section-1|problem-prompt|line-0:heading,line-1:text;section-2|three-editable-idea-cards|line-2:heading,line-3:text,line-4:text,line-5:text;section-3|combination-link-notes|line-6:heading,line-7:text;section-4|smallest-experiment|line-8:heading,line-9:text"),
"travel-plan" to listOf("journey-itinerary-timeline","bae1edf8a8a6faf9e956d7918588b9ea44669f80761eeccb0c93d350b2a2e5fc","","section-1|destination-date-fields|line-0:heading,line-1:text,line-2:text;section-2|transport-stay-pair|line-3:heading,line-4:text,line-5:text;section-3|day-itinerary-timeline|line-6:heading,line-7:text,line-8:text;section-4|documents-budget-contact|line-9:heading,line-10:text,line-11:text,line-12:text"),
"gratitude-journal" to listOf("three-gratitudes-memory-page","7cc08bd00ef09573b3a555707025e44a6c580abac39bf84760d6db1247ffc5ab","p8","section-1|today-date-strip|line-0:heading,line-1:text;section-2|three-numbered-gratitudes|line-2:heading,line-3:text,line-4:text,line-5:text;section-3|moment-memory-card|line-6:heading,line-7:text;section-4|gentle-reflection|line-8:heading,line-9:text"),
"habit-checklist" to listOf("daily-real-checklist-progress","880fd578bfa792eb540e949d3fe8352d30c8a348977ac29ed0b5fb4553558058","","section-1|habit-daily-task-list|line-0:heading,line-1:text,line-2:task,line-3:task,line-4:task,line-5:task"),
"grocery-list" to listOf("market-checklist-sections","676542d478e6ea55329417e7805bd49b544777eba48ba06ac4881935136cb38a","","section-1|grocery-category-task-list|line-0:heading,line-1:text,line-2:task,line-3:task,line-4:task,line-5:task"),
"packing-checklist" to listOf("departure-packing-inventory","1548e4ffcff1bba3f30c6ef589cfe6796923d4b48d5a5ac2680f21ec56d4d237","","section-1|packing-departure-task-list|line-0:heading,line-1:text,line-2:task,line-3:task,line-4:task,line-5:task,line-6:task"),
"event-plan" to listOf("event-logistics-responsibility-sheet","f45ac0469d9db9bc58f35cc670ef35ca250e13e8edb9aee4a412a6c1a7b5eff8","","section-1|event-date-location-attendance|line-0:heading,line-1:text,line-2:text,line-3:text;section-2|venue-schedule-supplies|line-4:heading,line-5:text,line-6:text,line-7:text;section-3|responsibility-owner-deadline|line-8:heading,line-9:text,line-10:text,line-11:text;section-4|estimated-actual-cost-fields|line-12:heading,line-13:text,line-14:text"),
"interview-notes" to listOf("question-answer-observation-sheet","2b3ea1512de51bd3899d134027963e83f3bd3d70e7562cf3ce889b033226e818","","section-1|interview-context-date|line-0:heading,line-1:text,line-2:text;section-2|three-question-answer-blocks|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|evidence-observations|line-7:heading,line-8:text;section-4|followup-question-list|line-9:heading,line-10:text"),
"budget-plan" to listOf("planned-actual-budget-ledger","2b6ad1e999851c08d691911aea3d80b9c5fc8d07792f197a0a3023dffbe07e83","","section-1|budget-period|line-0:heading,line-1:text;section-2|expected-actual-income|line-2:heading,line-3:text,line-4:text;section-3|expense-planned-actual-table|line-5:heading,line-6:text,line-7:text,line-8:text;section-4|savings-target-actual|line-9:heading,line-10:text,line-11:text;section-5|adjustment-review|line-12:heading,line-13:text"),
"recipe" to listOf("ingredients-method-notebook","7eb71c030904990596005db8082af4216eaf470df4387ced0ca538c1041ee542","p11","section-1|recipe-servings-prep-cook|line-0:heading,line-1:text,line-2:text,line-3:text;section-2|editable-ingredient-quantity|line-4:heading,line-5:text;section-3|three-step-method|line-6:heading,line-7:text,line-8:text,line-9:text;section-4|substitution-next-time|line-10:heading,line-11:text,line-12:text"),
"workout-log" to listOf("session-repetition-log","19c61f4cb466ccf9480d27061f7cc0c8ac28176e1b1c2a9806d1fc68ef541a3b","","section-1|session-date-goal|line-0:heading,line-1:text,line-2:text;section-2|exercise-reps-duration-table|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|recovery-feel-rest|line-7:heading,line-8:text,line-9:text;section-4|next-session-adjustment|line-10:heading,line-11:text"),
"learning-roadmap" to listOf("milestone-practice-ladder","eb2df0ca825fab95de2a2f4935b254cf79957227a77806eff21c3558565fdcda","","section-1|skill-target-focus|line-0:heading,line-1:text,line-2:text;section-2|milestone-practice-ladder|line-3:heading,line-4:text,line-5:text;section-3|resource-link-list|line-6:heading,line-7:text;section-4|evidence-next-practice|line-8:heading,line-9:text,line-10:text"),
"decision-record" to listOf("two-option-decision-sheet","ae14a6102f41a6b7273f1d2c280cb1f1f5f3c5ffe5f149a1ecd3300aac93cb9c","","section-1|context-constraints|line-0:heading,line-1:text,line-2:text;section-2|two-option-tradeoff-comparison|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|decision-and-rationale|line-7:heading,line-8:text,line-9:text;section-4|review-date-condition|line-10:heading,line-11:text,line-12:text")
)
