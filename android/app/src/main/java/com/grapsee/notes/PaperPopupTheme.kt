package com.grapsee.notes

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Native Material text-field labels interpolate installed typography styles.
 * Keep all their tracking values in Sp, like the untouched Material styles.
 * This preserves the Paper em tracking at the style's actual font size,
 * without changing the direct PaperText/WriterField typography. */
internal fun paperPopupTextStyle(size:Float,bold:Boolean=false):TextStyle{
    val base=GrapseePaperTypography.style(size,bold)
    return base.copy(letterSpacing=(base.letterSpacing.value*base.fontSize.value).sp)
}

/** Scope native popup controls to the active Paper design, not the older
 * global olive/green theme. Existing legacy routes and note-specific writing
 * surfaces keep their own themes. */
@Composable internal fun PaperPopupTheme(p:GrapseePaperPalette,content:@Composable ()->Unit){
    val scheme=MaterialTheme.colorScheme.copy(
        primary=p.action,onPrimary=if(p.dark)p.background else p.onPrimary,primaryContainer=p.tint,onPrimaryContainer=p.text,
        secondary=p.secondary,onSecondary=p.background,secondaryContainer=p.fill,onSecondaryContainer=p.text,
        background=p.background,onBackground=p.text,surface=p.surface,onSurface=p.text,
        surfaceVariant=p.fill,onSurfaceVariant=p.secondary,surfaceTint=p.action,
        outline=p.divider,outlineVariant=p.divider,error=p.destructive,onError=p.background,
        surfaceContainerLowest=p.background,surfaceContainerLow=p.surface,surfaceContainer=p.surface,
        surfaceContainerHigh=p.surface,surfaceContainerHighest=p.fill
    )
    val type=MaterialTheme.typography.copy(
        bodyLarge=paperPopupTextStyle(14f),bodyMedium=paperPopupTextStyle(13f),
        labelLarge=paperPopupTextStyle(13f,true)
    )
    MaterialTheme(colorScheme=scheme,typography=type,content=content)
}
@OptIn(ExperimentalMaterial3Api::class)
@Composable internal fun PaperDropdownMenu(p:GrapseePaperPalette,expanded:Boolean,onDismissRequest:()->Unit,
    content:@Composable ColumnScope.()->Unit){
    PaperPopupTheme(p){
        DropdownMenu(expanded=expanded,onDismissRequest=onDismissRequest,modifier=Modifier.testTag("paper-popup-menu"),shape=RoundedCornerShape(14.dp),
            containerColor=p.surface,tonalElevation=0.dp,shadowElevation=4.dp,
            border=BorderStroke(.7.dp,p.divider),content=content)
    }
}
