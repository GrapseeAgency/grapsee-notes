package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperStoredPreferencesTest {
    @Test fun exactValidTypesAndFalseRemainUnchanged(){
        val appearance=linkedMapOf<String,Any>("paper-text-size" to 2,"paper-grid" to true,"paper-covers" to false,
            "paper-illustrations" to false,"paper-direct-formatting" to false,"paper-ocr-language" to "ben","unknown" to 99L)
        val profile=linkedMapOf<String,Any>("display-name" to "বাংলা 🪴","future" to true)
        val a=appearance.toMap();val p=profile.toMap()
        assertEquals(PaperStoredPreferences("বাংলা 🪴",2,true,false,false,false,"ben"),PaperStoredPreferences.fromValues(appearance,profile))
        assertEquals(a,appearance);assertEquals(p,profile)
    }
    @Test fun missingWrongTypesAndOutOfRangeUseOnlyKnownSafeDefaults(){
        val appearance=linkedMapOf<String,Any>("paper-text-size" to "large","paper-grid" to 0,"paper-covers" to false,
            "paper-illustrations" to "true","paper-direct-formatting" to 1L,"paper-ocr-language" to "unknown")
        val profile=linkedMapOf<String,Any>("display-name" to 42)
        val before=appearance.toMap();assertEquals(PaperStoredPreferences(showCovers=false),PaperStoredPreferences.fromValues(appearance,profile))
        assertEquals(before,appearance);assertEquals(mapOf("display-name" to 42),profile)
        assertEquals(PaperStoredPreferences(),PaperStoredPreferences.fromValues(emptyMap<String,Any>(),emptyMap<String,Any>()))
        for(v in listOf(-1,3,100,1L,true))assertEquals(1,PaperStoredPreferences.fromValues(mapOf("paper-text-size" to v),emptyMap<String,Any>()).textSize)
    }
}
