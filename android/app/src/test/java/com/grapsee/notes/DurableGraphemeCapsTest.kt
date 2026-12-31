package com.grapsee.notes

import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DurableGraphemeCapsTest {
    @get:Rule val temporary=TemporaryFolder()
    private val completeClusters=listOf("🌊","🇧🇩","👩‍👧‍👦","e\u0301","ক্\u09b7","ক্‍ষ","\r\n")

    @Test fun existingUtf16CapsKeepOnlyCompleteNativeGraphemesWithoutNewText(){
        for(cap in listOf(60,80,120,160,200,20000)){
            assertEquals("a".repeat(cap),("a".repeat(cap)+"ordinary tail").takeCompleteGraphemes(cap))
            for(cluster in completeClusters){
                val before="a".repeat(cap-1)
                assertEquals("cluster=$cluster cap=$cap",before,(before+cluster+"tail").takeCompleteGraphemes(cap))
                val exact="a".repeat(cap-cluster.length)+cluster
                assertEquals("exact cluster=$cluster cap=$cap",exact,(exact+"tail").takeCompleteGraphemes(cap))
            }
        }
        val unchanged="বাংলা 🌊 e\u0301";assertSame(unchanged,unchanged.takeCompleteGraphemes(200))
        assertEquals("","anything".takeCompleteGraphemes(0))
        assertEquals("",("e"+"\u0301".repeat(25000)).takeCompleteGraphemes(20000))
    }

    @Test fun actualSearchHistoryAtOldBoundarySavesAndReopensWithoutChangingLongNote(){
        val path=temporary.root.toPath().resolve("notes.json");val notebook=Notebook(path)
        val originalBody="বাংলা 🌊 "+"long note ".repeat(3500)
        val saved=notebook.commitDraft(notebook.snapshot(),Draft(null,"Existing private writing",originalBody))
        val old=notebook.recordSearch(saved,"Ordinary history")
        val prefix="a".repeat(199)
        val crossing=prefix+"🌊 tail"
        val next=notebook.recordSearch(old,crossing)
        assertEquals(listOf(prefix,"Ordinary history"),next.recentSearches)
        assertEquals(saved.notes,next.notes);assertEquals(originalBody,next.notes.single().body)
        assertEquals(next,Notebook(path).snapshot())
        val before=Files.readAllBytes(path)
        val complete="b".repeat(198)+"🌊"
        val later=notebook.recordSearch(next,complete+"tail")
        assertEquals(complete,later.recentSearches.first());assertEquals(saved.notes,later.notes)
        assertEquals(later,Notebook(path).snapshot());assertFalse(before.contentEquals(Files.readAllBytes(path)))
    }

    @Test fun customTemplateExistingUiCapPreservesWholeClusterAndOldLargerStoredTemplate(){
        val path=temporary.root.toPath().resolve("templates.json");val store=PaperTemplateStore(path,emptyList())
        val oldBody="Existing larger template 🌊 "+"private writing ".repeat(2200)
        assertTrue(oldBody.length>20000)
        val old=store.saveCustom(store.snapshot(),title="Old real template",description="Original",noteTitle="Old title",body=oldBody,checklist=false,runs=emptyList())
        val original=old.customTemplates.single();val prefix="x".repeat(19999)
        val accepted=(prefix+"👩‍👧‍👦"+" remainder").takeCompleteGraphemes(20000)
        assertEquals(prefix,accepted)
        val next=store.saveCustom(old,title="New template",description="Created locally",noteTitle="New title",body=accepted,checklist=false,runs=emptyList())
        assertEquals(original,next.customTemplates.first());assertEquals(oldBody,next.customTemplates.first().body)
        assertEquals(accepted,next.customTemplates.last().body)
        assertEquals(next,PaperTemplateStore(path,emptyList()).snapshot())
    }
}
