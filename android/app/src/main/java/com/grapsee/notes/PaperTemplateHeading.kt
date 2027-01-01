package com.grapsee.notes
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.*
import androidx.compose.ui.unit.dp

@Composable internal fun paperTemplateHeadingStyle(d:PaperTemplateDefinition?,base:TextStyle):TextStyle{
    if(d?.titleTreatment!="Caveat genuine editable title")return base
    val assets=LocalContext.current.assets
    val family=remember(assets){FontFamily(Font("advanced_fonts/caveat/Caveat-Bold.ttf",assets,FontWeight.Bold))}
    return base.copy(fontFamily=family)
}
@Composable internal fun PaperTemplatePageIcon(d:PaperTemplateDefinition?,p:GrapseePaperPalette){
    if(d==null||!d.showsPageIcon)return
    val token=d.accent.getOrNull(if(p.dark)1 else 0)
    val tint=remember(token,p.action){runCatching{Color(android.graphics.Color.parseColor(token))}.getOrDefault(p.action)}
    GrapseePaperIcon(d.pageIcon,null,Modifier.padding(bottom=4.dp).size(23.dp),tint=tint)
}
@Composable internal fun PaperTemplateTitle(d:PaperTemplateDefinition?,title:String,p:GrapseePaperPalette,size:Float,ink:Color=p.text){
    PaperTemplatePageIcon(d,p)
    Text(title,style=paperTemplateHeadingStyle(d,GrapseePaperTypography.style(size,true)),color=ink)
}
