package com.grapsee.notes

import java.time.YearMonth

internal data class PaperTemplateRecipe(val original:NoteTemplate,val definition:PaperTemplateDefinition)
internal data class PaperPreparedTemplate(val recipe:PaperTemplateRecipe,val presentation:PaperTemplatePresentation){
    fun apply(draft:Draft,confirmed:Boolean):Draft?{
        val d=recipe.definition
        if(!presentation.layoutAttached||!presentation.isValid(d.initialBody)||presentation.templateId!=d.id||
            presentation.designID!=d.designID||presentation.definitionSHA!=d.definitionSHA)return null
        val base=applyNoteTemplate(draft,recipe.original,confirmed)?:return null
        // The current production applyNoteTemplate owns explicit cover seeding
        // (weekly 5, meeting 6, habit 8) and preserves existing/hidden choices.
        return base.copy(title=d.initialTitle,body=d.initialBody,runs=d.initialRuns,templatePresentation=presentation)
    }
}
internal fun PaperTemplateRecipe.prepare(month:YearMonth):PaperPreparedTemplate?=
    definition.instantiate(month.toString())?.let{PaperPreparedTemplate(this,it)}

internal fun loadPaperTemplateRecipes(bytes:ByteArray,available:List<NoteTemplate>):Map<String,PaperTemplateRecipe>{
    require(bytes.size in 1..512*1024)
    val root=strictLocalJsonObject(bytes)
    require(root.get("format")=="grapsee-paper-template-definitions"&&root.get("version")==1)
    val records=root.getJSONArray("definitions");require(records.length()==25)
    val source=available.associateBy{it.id};val result=LinkedHashMap<String,PaperTemplateRecipe>()
    for(i in 0 until records.length()){
        val row=records.getJSONObject(i);val d=PaperTemplateDefinition.fromJson(row)
        val old=source.getValue(d.id);val r=row.getJSONObject("sourceRecord")
        require(old==NoteTemplate(r.getString("id"),r.getString("title"),r.getString("description"),
            r.getString("noteTitle"),r.getString("body"),r.getBoolean("checklist"),richRunsFromJson(r)))
        require(validRichRuns(d.initialBody,d.initialRuns)&&d.id in paperPrimaryTemplateCategories&&
            row.getString("category")==paperPrimaryTemplateCategories[d.id]&&result.put(d.id,PaperTemplateRecipe(old,d))==null)
    }
    require(result.keys==paperPrimaryTemplateCategories.keys);return result
}
