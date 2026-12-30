package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class PaperDisposableDeviceFileNameTest {
    @Test fun exactSyntheticNamesOnly(){
        val token="8a26ea7a-b1f9-4fe5-b8c0-353e03a14834"
        for(n in listOf("GrapseePaperC-$token-copy.png","Grapsee-notebook-qa-$token.json","GrapseePaperMP4-$token.mp4","GrapseePaperPNG-$token.png"))
            assertTrue(PaperDisposableDeviceFile.validName(n))
        for(n in listOf("A river in bloom.mp4","A river in bloom.png","GrapseePaperPNG-$token.png.bak","GrapseePaperPNG-*.png","../GrapseePaperPNG-$token.png","../Grapsee-notebook-qa-$token.json","GrapseePaperMP4-$token.mp4;rm","GrapseePaperMP4-$token.mp4.bak","GrapseePaperMP4-*.mp4","'GrapseePaperMP4-$token.mp4'","GrapseePaperMP4-$token.mp4\n"))
            assertFalse(PaperDisposableDeviceFile.validName(n))
    }
    @Test fun actualStatStructureRejectsUnknownErrorsAndChangedPaths(){
        val path="/sdcard/Download/Grapsee-notebook-qa-8a26ea7a-b1f9-4fe5-b8c0-353e03a14834.json"
        fun stat(out:String,err:String)=PaperDisposableDeviceFile.classifyStat(path,out,err)
        val missing="stat: '$path': No such file or directory\n"
        assertTrue(stat("",missing)?.explicitlyMissing==true)
        assertTrue(stat("","stat: $path: No such file or directory\r\n")?.explicitlyMissing==true)
        assertEquals(PaperDisposableDeviceFile.StatIdentity("regular file",123,456,789),stat("regular file,123,456,789\n","")?.identity)
        assertEquals(PaperDisposableDeviceFile.StatIdentity("directory",123,457,0),stat("directory,123,457,0\n","")?.identity)
        for((out,err) in listOf("" to "","regular file,123,456,789\n" to missing,"" to missing.replace(path,"$path.other"),
            "" to "stat: '$path': Permission denied\n","" to "stat: '$path': Not a directory\n",
            "" to "stat: No such file or directory\n","symbolic link,123,456,789\n" to "",
            "regular file,123,0,789\n" to "","regular file,123,456,-1\n" to "","regular file\n" to ""))
            assertNull("Reject unverified stat output/error",stat(out,err))
    }
}
