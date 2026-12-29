package com.grapsee.notes
import org.junit.Test
import org.junit.Assert.*
class PaperEditorRouteTest{
    @Test fun pureChecklistAndMixedWritingPreserveStorage(){
        val pure=Draft(null,"Any title","- [ ] Task one\n- [x] Task two",checklist=true)
        val mixed=pure.copy(body="Real introductory paragraph\n- [ ] Task one\n- [x] Task two\nMore prose")
        assertEquals(PaperEditorRoute.Checklist,paperEditorRoute(pure))
        assertEquals(PaperEditorRoute.PopulatedNote,paperEditorRoute(mixed))
        assertTrue(mixed.checklist)
        assertEquals(2,draftChecklistLines(mixed.body).size)
        assertEquals(PaperEditorRoute.Checklist,paperEditorRoute(pure.copy(title="An entirely different title")))
        assertEquals(PaperEditorRoute.BlankNote,paperEditorRoute(Draft(null,"","")))
    }
    @Test fun blankTaskRowsAreNotInventedProse(){
        val d=Draft(null,"Checklist","- [ ] ",checklist=true)
        assertEquals(PaperEditorRoute.Checklist,paperEditorRoute(d))
        assertEquals(PaperEditorRoute.Checklist,paperEditorRoute(d.copy(body="- [ ] \n\n- [x] Done")))
    }
}
