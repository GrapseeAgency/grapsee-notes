package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperTemplateFieldEditTest {
    @Test fun multilineEditChangesOnlyTheNamedOccurrenceAndShiftsFollowingRichText(){
        val note="same\nsame\nশেষ";val window=PaperTemplateEditWindow("second",5,9)
        val after=paperReplaceTemplateField(note,listOf(RichRun(10,note.length,"bold","true")),window,
            "same","same\n🐈",emptyMap(),4,4,7,7)!!
        assertEquals("same\nsame\n🐈\nশেষ",after.body)
        assertEquals(2,after.lineCount);assertEquals(7,after.selectionStart)
        assertEquals("শেষ",after.runs.single().let{after.body.substring(it.start,it.end)})
    }
    @Test fun emptyTrailingFieldRemainsAnEditableLocation(){
        val after=paperReplaceTemplateField("A\n",emptyList(),PaperTemplateEditWindow("last",2,2),"","B",emptyMap(),
            0,0,1,1)!!
        assertEquals("A\nB",after.body);assertEquals(1,after.lineCount)
    }
    @Test fun staleTextSplitSurrogateAndInvalidSelectionAreRefused(){
        val w=PaperTemplateEditWindow("hero",0,2)
        assertNull(paperReplaceTemplateField("🐈",emptyList(),w,"xx","ok",emptyMap(),0,2,2,2))
        assertNull(paperReplaceTemplateField("🐈",emptyList(),w.copy(end=1),"🐈".take(1),"x",emptyMap(),0,1,1,1))
        assertNull(paperReplaceTemplateField("🐈",emptyList(),w,"🐈","x",emptyMap(),0,2,4,4))
    }
}
