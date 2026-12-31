package com.grapsee.notes

/** Read only known values with their exact storage types. An old preference
 * file with a malformed individual value must not prevent local notes opening.
 * Unknown or wrong-type stored values are not written back automatically. */
internal data class PaperStoredPreferences(
    val displayName:String="",val textSize:Int=1,val defaultGrid:Boolean=false,
    val showCovers:Boolean=true,val showIllustrations:Boolean=true,val editorFormatting:Boolean=true,
    val ocrLanguage:String="eng+ben"
){
    companion object {
        fun fromValues(appearance:Map<String,*>,profile:Map<String,*>):PaperStoredPreferences=PaperStoredPreferences(
            displayName=profile["display-name"] as? String ?: "",
            textSize=(appearance["paper-text-size"] as? Int)?.takeIf{it in 0..2}?:1,
            defaultGrid=appearance["paper-grid"] as? Boolean?:false,
            showCovers=appearance["paper-covers"] as? Boolean?:true,
            showIllustrations=appearance["paper-illustrations"] as? Boolean?:true,
            editorFormatting=appearance["paper-direct-formatting"] as? Boolean?:true,
            ocrLanguage=(appearance["paper-ocr-language"] as? String)?.takeIf{it in setOf("eng","ben","eng+ben")}?:"eng+ben"
        )
    }
}
