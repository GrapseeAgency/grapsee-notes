package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PersonalizationNavigationPerformanceTest {
    @Test fun historyWriteDoesNotInvalidateExactlyMatchedSearchSource(){
        val original=NotebookSnapshot(listOf(Note("id","Long native responsiveness audit","Actual body",1)),emptyList())
        val submitted=original.copy(recentSearches=listOf("Long native responsiveness audit"))
        assertEquals(searchMatchingSnapshot(original),searchMatchingSnapshot(submitted))
        assertEquals(searchNotebook(original,"Long native responsiveness audit"),searchNotebook(submitted,"Long native responsiveness audit"))
        val changed=submitted.copy(notes=listOf(original.notes.single().copy(title="Changed note")))
        assertNotEquals(searchMatchingSnapshot(original),searchMatchingSnapshot(changed))
    }
    @Test fun recentEightMatchesExistingActualOrderForLargeRealisticCollection(){
        val notes=(0 until 10000).map{i->Note("id-${i.toString().padStart(5,'0')}","Note $i","Actual text",(i%203).toLong(),archived=i%7==0)}.shuffled(kotlin.random.Random(9))
        val sorted=searchNotes(notes.filterNot{it.archived},"").take(8)
        assertEquals(sorted,recentHomeNotes(notes))
        assertEquals(8,recentHomeNotes(notes).size)
        assertEquals(emptyList<Note>(),recentHomeNotes(notes.filter{it.archived}))
        assertEquals(sorted.take(2),recentHomeNotes(sorted.take(2)))
        val baseline=mutableListOf<Long>();val bounded=mutableListOf<Long>()
        repeat(7){
            var start=System.nanoTime();val reference=searchNotes(notes.filterNot{it.archived},"").take(8)
            baseline+=System.nanoTime()-start
            start=System.nanoTime();val result=recentHomeNotes(notes);bounded+=System.nanoTime()-start
            assertEquals(reference,result)
        }
        println("Host synthetic 10k Home full-sort median=${baseline.sorted()[3]/1e6} ms, bounded median=${bounded.sorted()[3]/1e6} ms; not device UI timing")
    }
}
