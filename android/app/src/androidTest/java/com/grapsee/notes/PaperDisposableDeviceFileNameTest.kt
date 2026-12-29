package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class PaperDisposableDeviceFileNameTest {
    @Test fun exactSyntheticNamesOnly(){
        val token="8a26ea7a-b1f9-4fe5-b8c0-353e03a14834"
        for(n in listOf("GrapseePaperC-$token-copy.png","Grapsee-notebook-qa-$token.json","GrapseePaperMP4-$token.mp4"))
            assertTrue(PaperDisposableDeviceFile.validName(n))
        for(n in listOf("A river in bloom.mp4","../Grapsee-notebook-qa-$token.json","GrapseePaperMP4-$token.mp4;rm","GrapseePaperMP4-$token.mp4.bak","GrapseePaperMP4-*.mp4","'GrapseePaperMP4-$token.mp4'","GrapseePaperMP4-$token.mp4\n"))
            assertFalse(PaperDisposableDeviceFile.validName(n))
    }
}
