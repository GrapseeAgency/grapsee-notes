package com.grapsee.notes

/** Actual displayed Home note and route incarnation, held only in the
 * current ViewModel. Equality is deliberately request-reference identity. */
internal class HomeNoteDeleteRequest(val note:Note,val routeOwner:Any){
    fun matches(active:HomeNoteDeleteRequest?,owner:Any,inHome:Boolean,current:Note?):Boolean=
        active===this&&owner===routeOwner&&inHome&&current==note
    fun canConfirm(active:HomeNoteDeleteRequest?,owner:Any,inHome:Boolean,current:Note?,readable:Boolean,busy:Boolean,pending:Boolean)=
        matches(active,owner,inHome,current)&&readable&&!busy&&!pending
}
