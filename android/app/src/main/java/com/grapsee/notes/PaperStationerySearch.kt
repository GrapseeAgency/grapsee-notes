package com.grapsee.notes

internal class PaperStationeryIndex(val rows:List<PaperStyleRow>,val hints:PaperSearchHints,val missing:Int){
    private val byId=rows.associateBy{it.id}
    // Authentic row hash/role must match the descriptive metadata. Category
    // chips retain the original style vocabulary; canonical hint category is
    // bound by exact SHA, never used to introduce an unknown style.
    private val search=PaperSearchIndex(rows.map{r->
        val category=r.category.lowercase(java.util.Locale.ROOT).replace(Regex("[^a-z0-9]+"),"-").trim('-')
        PaperAssetEntry(r.id,r.title,category,setOf(r.role),r.sha,r.title,r.sha,r.width,r.height,r.byteCount)
    },hints)
    fun matching(query:String,role:String,category:String):List<PaperStyleRow>{
        val result=if(query.isBlank())rows else search.find(query,role,null).mapNotNull{byId[it.id]}
        return result.filter{it.role==role&&(category.isEmpty()||it.category==category)}
    }
}
