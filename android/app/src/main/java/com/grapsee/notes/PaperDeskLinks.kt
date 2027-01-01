package com.grapsee.notes

import android.database.sqlite.SQLiteDatabase
/** Checks optional restored Desk records against authoritative notebook row
 * UUIDs only. A list index or a similar label can never claim an old task. */
internal object PaperDeskLinks{
    fun verify(db:SQLiteDatabase,notes:Map<String,Note>){
        val cached=HashMap<String,Map<String,DeskTaskBinding>>()
        db.rawQuery("SELECT id,note,label,stage,created,doneDay,doneAt FROM tasks ORDER BY note,id",null).use{c->while(c.moveToNext()){
            val note=notes[c.getString(1)]?:error("Task owner missing")
            val known=cached.getOrPut(note.id){(paperStructuredDeskTasks(note)+paperOrdinaryDeskTasks(note)).associateBy{it.id}}
            val b=known[c.getString(0)]?:error("Task needs its original source row")
            require(b.label==c.getString(2)&&b.checked==(c.getString(3)=="done"))
            b.source?.let{row->require(row.createdDay==c.getString(4)&&row.completedDay==c.getString(5)&&row.completedAt==(if(c.isNull(6))null else c.getLong(6))){"Task dates do not match the saved checklist"}}
        }}
    }
}
internal fun paperDeskOwners(book:NotebookSnapshot):Map<String,Note> = (book.deletedNotes.map{it.note.copy(archived=true)}+book.notes).associateBy{it.id}
