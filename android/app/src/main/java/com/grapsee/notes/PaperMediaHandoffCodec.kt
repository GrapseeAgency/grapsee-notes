package com.grapsee.notes

/** Legacy 5/6-field ticket with absent or 6-field attachment, plus protective
 * actual attachment provenance v2 marker and 8 metadata fields. Reject
 * malformed/replayed cross-draft results rather than dropping valid media. */
internal fun decodePaperMediaHandoffResult(fields:List<String>):Pair<MediaHandoffTicket,NoteAttachment?>?{
    val ticketSize=when(fields.size){5,11,14->5;6,12,15->6;else->return null}
    val ticket=MediaHandoffTicket.decode(fields.take(ticketSize))?:return null
    val payload=fields.drop(ticketSize)
    if(payload.isEmpty())return ticket to null
    if(payload.size==9&&payload.firstOrNull()!="paper-attachment-v2"||payload.size==6&&payload.firstOrNull()=="paper-attachment-v2")return null
    val actual=decodePendingAttachments(payload).singleOrNull()?:return null
    if(actual.first!=ticket.draftId)return null
    return ticket to actual.second
}
