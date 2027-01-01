package com.grapsee.notes

/** A UTF-16 projection on the current canonical body, not stored note data.
 * End is exclusive and does not consume the separator of the next field. */
internal data class PaperTemplateEditWindow(val id:String,val start:Int,val end:Int)

internal data class PaperTemplateFieldEditResult(val body:String,val runs:List<RichRun>,val fieldText:String,
    val lineCount:Int,val pending:Map<String,String>,val selectionStart:Int,val selectionEnd:Int,
    val intercepted:Boolean)

/** Native IME field edit -> one canonical rich-text replacement. Reject a
 * stale field, invalid instrument range, or unexpected cross-field transform.
 * Returns actual local caret offsets, including rich editor Enter handling. */
internal fun paperReplaceTemplateField(body:String,runs:List<RichRun>,field:PaperTemplateEditWindow,
    expectedText:String,proposedText:String,pending:Map<String,String>,editStart:Int?,editEnd:Int?,
    newSelectionStart:Int,newSelectionEnd:Int):PaperTemplateFieldEditResult? {
    if(field.id.isBlank()||field.start !in 0..body.length||field.end !in field.start..body.length)return null
    val a=field.start;val b=field.end
    if(b-a!=expectedText.length||!body.regionMatches(a,expectedText,0,expectedText.length))return null
    // Even a malformed external partition must not bisect a UTF-16 code point.
    fun boundary(i:Int)=i==0||i==body.length||!body[i-1].isHighSurrogate()||!body[i].isLowSurrogate()
    if(!boundary(a)||!boundary(b)||newSelectionStart !in 0..proposedText.length||newSelectionEnd !in 0..proposedText.length)return null
    val edit=resolveRichReplacement(expectedText,proposedText,editStart,editEnd)
    val whole=body.replaceRange(a,b,proposedText)
    val result=replaceRichWritingText(body,whole,runs,pending,a+edit.oldStart,a+edit.oldEnd,
        a+newSelectionStart,a+newSelectionEnd)
    val suffix=body.length-b
    val right=result.text.length-suffix
    if(right<a||!result.text.regionMatches(0,body,0,a)||!result.text.regionMatches(right,body,b,suffix)||
        result.selectionStart !in a..right||result.selectionEnd !in a..right)return null
    val fieldText=result.text.substring(a,right)
    return PaperTemplateFieldEditResult(result.text,result.runs,fieldText,fieldText.count{it=='\n'}+1,
        result.pending,result.selectionStart-a,result.selectionEnd-a,result.intercepted)
}
