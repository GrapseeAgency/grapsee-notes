package com.grapsee.notes

import org.json.JSONObject

/** Optional, explicitly version-gated structural data. Legacy notes and
 * checkpoints keep their original conditional writer versions. */
internal fun readTemplatePresentation(row:JSONObject,allowed:Boolean,body:String):PaperTemplatePresentation? {
    if(!row.has("templatePresentation"))return null
    if(!allowed)throw InvalidNotebook()
    val json=row.get("templatePresentation") as? JSONObject?:throw InvalidNotebook()
    return PaperTemplatePresentation.fromJson(json).also { if(!it.isValid(body))throw InvalidNotebook() }
}
internal fun JSONObject.writeTemplatePresentation(p:PaperTemplatePresentation?,body:String) {
    if(p!=null){require(p.isValid(body));put("templatePresentation",p.toJson())}
}
