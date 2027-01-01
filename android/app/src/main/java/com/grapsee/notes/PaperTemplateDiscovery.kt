package com.grapsee.notes

import java.text.Normalizer
import java.util.Locale

/** Stable catalog classification from the Paper 25 design handoff, not
 * keyword guesses from editable text. Classic/custom entries stay addressable. */
internal val paperPrimaryTemplateCategories: Map<String,String> = linkedMapOf(
    "paper-weekly-planner" to "Planning",
    "paper-meeting-notes" to "Work",
    "paper-daily-journal" to "Journal",
    "paper-habit-tracker" to "Planning",
    "paper-reading-log" to "Study",
    "paper-project-brief" to "Work",
    "daily-planner" to "Planning",
    "weekly-review" to "Planning",
    "project-plan" to "Work",
    "study-notes" to "Study",
    "reading-journal" to "Study",
    "research-brief" to "Study",
    "brainstorm" to "Work",
    "travel-plan" to "Planning",
    "gratitude-journal" to "Journal",
    "habit-checklist" to "Planning",
    "grocery-list" to "Personal",
    "packing-checklist" to "Planning",
    "event-plan" to "Work",
    "interview-notes" to "Work",
    "budget-plan" to "Personal",
    "recipe" to "Personal",
    "workout-log" to "Personal",
    "learning-roadmap" to "Study",
    "decision-record" to "Work"
)
internal val paperTemplateCategories = listOf("All", "Planning", "Work", "Journal", "Study", "Personal", "Classic")
private fun searchKey(t: String): String =
    Normalizer.normalize(t.trim(), Normalizer.Form.NFC).lowercase(Locale.ROOT)

internal fun paperDiscoverTemplates(available: List<NoteTemplate>, category: String, query: String, explore: Boolean): List<NoteTemplate> {
    val words = searchKey(query).split(Regex("\\s+")).filter(String::isNotEmpty)
    val ranks = paperPrimaryTemplateCategories.keys.withIndex().associate { it.value to it.index }
    return available.asSequence().filter { t ->
        val group = paperPrimaryTemplateCategories[t.id] ?: if (t.id == "meeting-notes") "Classic" else null
        when {
            category != "All" -> group == category
            explore && words.isEmpty() -> t.id in ranks
            else -> true
        }
    }.filter { t ->
        if (words.isEmpty()) true else {
            val haystack = searchKey(listOf(t.title, t.description, t.noteTitle, t.body,
                paperPrimaryTemplateCategories[t.id] ?: if (t.id == "meeting-notes") "Classic" else "").joinToString(" "))
            words.all(haystack::contains)
        }
    }.sortedBy { ranks[it.id] ?: Int.MAX_VALUE }.toList()
}
