package com.grapsee.notes

/** The typed values do not live in the note's text. Never silently drop
 * them in ordinary text, Markdown, PDF or PNG exports, even after detach. */
internal fun paperTemplateTypedText(shape:PaperTemplatePresentation?):String {
    if(shape==null)return ""
    val lines=mutableListOf<String>()
    shape.selectedMonth?.let{lines+="Habit month: $it"
        lines+=if(shape.completedDates.isEmpty())"Completed dates: none" else "Completed dates: "+shape.completedDates.joinToString(", ")}
    shape.groups.filter{it.kind=="editable-book-card"}.forEachIndexed{i,g->
        lines+="Book "+(i+1)+" rating: "+(shape.ratings[g.id]?.let{"$it/5"}?:"Unrated")}
    return lines.joinToString("\n")
}

internal fun paperTemplateImageDisclosure(note:Note):String{
    val shape=note.templatePresentation?:return ""
    val graphics=shape.groups.mapNotNull{templateGraphic(shape,it,false)}.filter{it.key !in shape.hiddenDefaultMedia}
    return if(graphics.isEmpty())"" else "Template illustrations (not embedded in text): "+graphics.joinToString(", "){it.label}
}
