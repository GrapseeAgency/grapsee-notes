package com.grapsee.notes

import androidx.compose.material3.Typography
import androidx.compose.ui.text.lerp
import androidx.compose.ui.unit.TextUnitType
import org.junit.Assert.*
import org.junit.Test

class PaperPopupTypographyTest {
    @Test fun originalMixedUnitsReproduceRealMaterialLabelInterpolationException(){
        val directPaper=GrapseePaperTypography.style(14f)
        val nativeSmall=Typography().bodySmall
        assertEquals(TextUnitType.Em,directPaper.letterSpacing.type)
        assertEquals(TextUnitType.Sp,nativeSmall.letterSpacing.type)
        val error=assertThrows(IllegalArgumentException::class.java){lerp(directPaper,nativeSmall,.5f)}
        assertTrue(error.message.orEmpty().contains("Em and Sp"))
    }
    @Test fun popupTrackingNormalizesToEquivalentSpAndNativeLabelAnimationIsSafe(){
        val native=Typography()
        val sizes=listOf(14f to false,13f to false,13f to true)
        sizes.forEach{(size,bold)->
            val direct=GrapseePaperTypography.style(size,bold)
            val fixed=paperPopupTextStyle(size,bold)
            assertEquals(TextUnitType.Em,direct.letterSpacing.type)
            assertEquals(TextUnitType.Sp,fixed.letterSpacing.type)
            assertEquals(direct.letterSpacing.value*direct.fontSize.value,fixed.letterSpacing.value,.0001f)
            assertEquals(direct,fixed.copy(letterSpacing=direct.letterSpacing))
            listOf(native.bodySmall,native.labelSmall,native.bodyLarge).forEach{other->
                for(fraction in listOf(0f,.25f,.5f,.75f,1f)){
                    assertEquals(TextUnitType.Sp,lerp(fixed,other,fraction).letterSpacing.type)
                    assertEquals(TextUnitType.Sp,lerp(other,fixed,fraction).letterSpacing.type)
                }
            }
        }
    }
}
