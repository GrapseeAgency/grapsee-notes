package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import com.googlecode.tesseract.android.TessBaseAPI
import java.io.File
import java.security.MessageDigest
import java.util.UUID

/** The bundled Apache-licensed Tesseract engine and exact pinned language
 * data run in this process. No network, provider account, cloud or telemetry. */
internal object AdvancedOfflineOcr{
    private val hashes=mapOf("eng" to "7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2",
        "ben" to "31163084c279aaebd376216f0c3d5c17ad4b5fee8db49dae79c20000b5de5964")
    private fun hash(file:File):String{val md=MessageDigest.getInstance("SHA-256");file.inputStream().use{input->val b=ByteArray(8192);while(true){val n=input.read(b);if(n<0)break;md.update(b,0,n)}};return md.digest().joinToString(""){"%02x".format(it)}}
    @Synchronized private fun models(context:Context,language:String):File{
        val folder=File(context.filesDir,"offline-ocr-v1");val data=File(folder,"tessdata").apply{mkdirs()}
        for(lang in language.split("+")){
            val expected=hashes[lang]?:error("Only bundled English and Bengali are supported.")
            val file=File(data,"$lang.traineddata")
            if(file.isFile&&hash(file)==expected)continue
            val temp=File(data,"$lang-${UUID.randomUUID()}.tmp")
            try{context.assets.open("offline_ocr/tessdata/$lang.traineddata").use{input->temp.outputStream().use{input.copyTo(it)}}
                check(hash(temp)==expected){"Bundled OCR data failed its integrity check."}
                check(temp.renameTo(file)){"Could not install private OCR data."}
            }finally{temp.delete()}
        }
        return folder
    }
    fun recognize(context:Context,bitmap:Bitmap,language:String):String{
        require(language in setOf("eng","ben","eng+ben")&&bitmap.width.toLong()*bitmap.height<=8_000_000)
        val root=models(context,language);val api=TessBaseAPI()
        try{check(api.init(root.absolutePath,language)){"Could not initialize the local OCR engine."}
            api.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO);api.setImage(bitmap)
            val text=api.utF8Text?.trim().orEmpty();require(text.length<=20000){"Recognized text exceeds the local text import limit."};return text
        }finally{api.recycle()}
    }
}
