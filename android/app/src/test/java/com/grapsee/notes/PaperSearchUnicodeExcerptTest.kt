package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.nio.charset.StandardCharsets

class PaperSearchUnicodeExcerptTest {
    private fun note(body:String,title:String="Synthetic title")=
        Note(id="synthetic-search-excerpt",title=title,body=body,updated=1L,richVersion=1)
    private fun valid(value:String){
        assertTrue("Excerpt must contain legal UTF-16",StandardCharsets.UTF_8.newEncoder().canEncode(value))
        assertFalse(value.lastOrNull()?.isHighSurrogate()==true)
        assertFalse(value.firstOrNull()?.isLowSurrogate()==true)
    }

    @Test fun titleOnlyAndBlankTypeFilterKeepWholeEmojiWithoutChangingNote(){
        val prefix="a".repeat(159)
        val original=note(prefix+"😀 tail")
        for(query in listOf("Synthetic title","")){
            val actual=paperSearchExcerpt(original,query)
            valid(actual);assertEquals(prefix,actual)
            assertEquals(prefix+"😀 tail",original.body)
        }
        val complete="a".repeat(158)+"😀"
        assertEquals(complete,paperSearchExcerpt(note(complete+" tail"),""))
    }

    @Test fun caseFoldExpansionFallbackDoesNotCutSurrogate(){
        val prefix="İ"+"a".repeat(158)
        val original=note(prefix+"😀 tail")
        val actual=paperSearchExcerpt(original,"a")
        valid(actual);assertEquals(prefix,actual)
        assertEquals(prefix+"😀 tail",original.body)
    }

    @Test fun fallbackDropsWholeFlagCombiningAndBengaliConjunct(){
        for((prefix,cluster) in listOf(
            "a".repeat(158) to "🇧🇩",
            "a".repeat(159) to "q\u0301",
            "a".repeat(158) to "ক্ত"
        )){
            val original=note(prefix+cluster+" tail")
            val actual=paperSearchExcerpt(original,"Synthetic title")
            valid(actual);assertEquals(prefix,actual);assertEquals(prefix+cluster+" tail",original.body)
        }
    }

    @Test fun matchWindowIncludesWholeContextFlagAndCombiningCluster(){
        val first=note("a".repeat(20)+"🇧🇩"+"x".repeat(43)+"needle"+" tail")
        val left=paperSearchExcerpt(first,"needle")
        valid(left);assertEquals("…🇧🇩"+"x".repeat(43)+"needle tail",left)
        val second=note("a".repeat(10)+"needle"+"x".repeat(84)+"q\u0301"+"tail")
        val right=paperSearchExcerpt(second,"needle")
        valid(right);assertEquals("a".repeat(10)+"needle"+"x".repeat(84)+"q\u0301…",right)
    }

    @Test fun ordinaryExcerptsRemainExactAndBounded(){
        val body="a".repeat(100)+"needle"+"b".repeat(200)
        val original=note(body)
        assertEquals("…"+"a".repeat(45)+"needle"+"b".repeat(85)+"…",paperSearchExcerpt(original,"needle"))
        assertEquals(body.substring(0,160),paperSearchExcerpt(original,"Synthetic title"))
        assertEquals("simple ordinary note",paperSearchExcerpt(note("simple ordinary note"),""))
    }

    @Test fun streamingBoundsMatchEditorForUnbrokenAndLongUnicodeContext(){
        val cases=listOf(
            ("বাংলা ক্ত café 🇧🇩 👩‍👩‍👧‍👦 ").repeat(500),
            "🇧🇩🇺🇸🇯"+("🇩🇪").repeat(2000)+"🇯",
            ("ক্"+"ত"+"্"+"র").repeat(1200),
            ("👩‍👩‍👧‍👦").repeat(800),
            "q"+"\u0301".repeat(6000)+" trailing"
        )
        for(body in cases){
            val positions=listOf(0,1,2,3,159,160,body.length/2,body.length-2,body.length-1).filter{it in 0 until body.length}.distinct()
            for(start in positions){
                for(end in listOf(start+1,(start+115).coerceAtMost(body.length),body.length).distinct()){
                    assertEquals("Actual editor boundaries for window "+start+".."+end,
                        richSelectionBounds(body,start,end),richExcerptWindowBounds(body,start,end))
                }
            }
        }
    }

    @Test fun enormousSingleClusterIsNeverClippedOrRewritten(){
        val cluster="q"+"\u0301".repeat(6000)
        val original=note(cluster+" tail")
        assertEquals("…",paperSearchExcerpt(original,"Synthetic title"))
        assertEquals(cluster+" tail",original.body)
        assertEquals(richSelectionBounds(cluster,0,160),richExcerptWindowBounds(cluster,0,160))
    }

}
