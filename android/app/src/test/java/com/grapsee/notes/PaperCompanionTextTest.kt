package com.grapsee.notes
import org.junit.Test
import org.junit.Assert.*

class PaperCompanionTextTest {
 @Test fun previewHas200GraphemesRatherThan200CodeUnits(){
   val first="x".repeat(199)
   for(g in listOf("👩‍💻","🇧🇩","e\u0301","ক্ষ","ক্‍ষ")){
     assertEquals(first+g,(first+g+"!").paperFirstGraphemes(200))
   }
 }
 @Test fun manualWireRejectsC0C1AndInvalidSurrogatesButAllowsBanglaAndJoiners(){
   assertTrue(PaperDeskManual("বাংলা", "ক্ষ 👩‍💻","e\u0301").valid())
   for(c in listOf("\u0085","\t","\u001f","\u007f","\uD800","\uDFFF"))assertFalse(PaperDeskManual(value=c).valid())
   assertTrue(PaperDeskManual(value="😀".repeat(100)).valid())
   assertFalse(PaperDeskManual(value="😀".repeat(101)).valid())
 }
}
