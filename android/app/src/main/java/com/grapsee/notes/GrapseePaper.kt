package com.grapsee.notes

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/** Design-family gate; root preference provider owns persistence, not the palette. */
internal val LocalGrapseePaper = staticCompositionLocalOf { true }

/** Exact sRGB semantic roles from Grapsee Paper tokens.json. No document ink is changed. */
@Immutable
internal data class GrapseePaperPalette(val dark: Boolean) {
    val text: Color = if (dark) Color(0xFFF9F7FF) else Color(0xFF181434)
    val secondary: Color = if (dark) Color(0xFFC4C0D2) else Color(0xFF625C6C)
    val muted: Color = if (dark) Color(0xFFA29CB8) else Color(0xFF88818F)
    val background: Color = if (dark) Color(0xFF121121) else Color(0xFFFEFAF7)
    val surface: Color = if (dark) Color(0xFF1C1B30) else Color(0xFFFFFFFF)
    val fill: Color = if (dark) Color(0xFF232139) else Color(0xFFF2EEF1)
    val divider: Color = if (dark) Color(0xFF36344C) else Color(0xFFDFD9DF)
    val action: Color = if (dark) Color(0xFFBA9CFF) else Color(0xFF6923DA)
    val primaryFill: Color = if (dark) Color(0xFF7639E6) else Color(0xFF6A23DA)
    val tint: Color = if (dark) Color(0xFF342554) else Color(0xFFEEE6FF)
    val destructive: Color = if (dark) Color(0xFFFF969B) else Color(0xFFC04552)
    val mint: Color = if (dark) Color(0xFF74D8BC) else Color(0xFF1A8976)
    val amber: Color = if (dark) Color(0xFFFFCE56) else Color(0xFFFFBA10)
    val blue: Color = if (dark) Color(0xFF93C4FF) else Color(0xFF3979BA)
    val onPrimary: Color = if (dark) Color(0xFFFFFFFF) else Color(0xFFFFFFFF)
    val selectedSegment: Color = if (dark) Color(0xFF41355E) else Color(0xFFFFFFFF)
    val shadow: Color = if (dark) Color(0x65000000) else Color(0x28392246)
    val heroStroke: Color = if (dark) Color(0xFFFFC41A) else Color(0xFFFFC41A)
    val ink get() = text
    val accent get() = action
    val outline get() = divider

    companion object {
        val tagPalette = listOf(Color(0xFFFC8A98), Color(0xFFEE9C60), Color(0xFFEDBD39), Color(0xFF6BC49A), Color(0xFF4CAABD), Color(0xFF6799E7), Color(0xFF9360ED), Color(0xFFCE79C6))
    }
}

/** Reference geometry; actual viewports/safe areas remain native and adaptive. */
internal object GrapseePaperMetrics {
    val portraitWidth = 396.dp
    val landscapeWidth = 880.dp
    val inset = 22.dp
    val fieldWidth = 352.dp
    val fieldHeight = 44.dp
    val fieldRadius = 14.dp
    val primaryHeight = 49.dp
    val primaryRadius = 15.dp
    val saveWidth = 54.dp
    val saveHeight = 34.dp
    val saveRadius = 12.dp
    val defaultIcon = 20.dp
    val tabIcon = 22.dp
    val rule = 0.7.dp
    val segmentHeight = 40.dp
    val segmentRadius = 13.dp
    val recentThumbWidth = 55.dp
    val recentThumbHeight = 44.dp
    val recentThumbRadius = 10.dp
    val bookWidth = 160.dp
    val bookHeight = 177.dp
}

/** Bundled DM Sans 400/700 with platform glyph fallback for unsupported scripts. */
internal object GrapseePaperTypography {
    val family = FontFamily(
        Font(R.font.paper_dm_sans_regular, FontWeight.Normal),
        Font(R.font.paper_dm_sans_bold, FontWeight.Bold)
    )

    fun style(size: Float, bold: Boolean = false): TextStyle = TextStyle(
        fontFamily = family,
        fontSize = size.sp,
        fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
        letterSpacing = (if (size >= 23f) -0.035f else if (bold) -0.022f else -0.012f).em
    )

    val body: TextStyle get() = style(15.3f).copy(lineHeight = 24.sp)
}

private data class PaperIconResource(val standard: Int, val navigation: Int = standard, val fill: Int? = null)
private val paperIconResources = mapOf(
    "Ellipsis" to PaperIconResource(R.drawable.paper_icon_ellipsis),
    "EyeOff" to PaperIconResource(R.drawable.paper_icon_eyeoff),
    "AlignCenter" to PaperIconResource(R.drawable.paper_icon_aligncenter),
    "AlignLeft" to PaperIconResource(R.drawable.paper_icon_alignleft),
    "AlignRight" to PaperIconResource(R.drawable.paper_icon_alignright),
    "Archive" to PaperIconResource(R.drawable.paper_icon_archive),
    "ArrowDownWideNarrow" to PaperIconResource(R.drawable.paper_icon_arrowdownwidenarrow),
    "ArrowUpLeft" to PaperIconResource(R.drawable.paper_icon_arrowupleft),
    "AudioLines" to PaperIconResource(R.drawable.paper_icon_audiolines),
    "Bell" to PaperIconResource(R.drawable.paper_icon_bell),
    "BellPlus" to PaperIconResource(R.drawable.paper_icon_bellplus),
    "Blend" to PaperIconResource(R.drawable.paper_icon_blend),
    "Bold" to PaperIconResource(R.drawable.paper_icon_bold),
    "BookImage" to PaperIconResource(R.drawable.paper_icon_bookimage),
    "BookOpen" to PaperIconResource(R.drawable.paper_icon_bookopen),
    "Bookmark" to PaperIconResource(R.drawable.paper_icon_bookmark),
    "Brush" to PaperIconResource(R.drawable.paper_icon_brush),
    "CalendarDays" to PaperIconResource(R.drawable.paper_icon_calendardays),
    "Check" to PaperIconResource(R.drawable.paper_icon_check),
    "CheckCheck" to PaperIconResource(R.drawable.paper_icon_checkcheck),
    "ChevronDown" to PaperIconResource(R.drawable.paper_icon_chevrondown),
    "ChevronLeft" to PaperIconResource(R.drawable.paper_icon_chevronleft),
    "ChevronRight" to PaperIconResource(R.drawable.paper_icon_chevronright),
    "ChevronsLeftRight" to PaperIconResource(R.drawable.paper_icon_chevronsleftright),
    "Circle" to PaperIconResource(R.drawable.paper_icon_circle),
    "CircleHelp" to PaperIconResource(R.drawable.paper_icon_circlehelp),
    "CircleMinus" to PaperIconResource(R.drawable.paper_icon_circleminus),
    "CircleSlash" to PaperIconResource(R.drawable.paper_icon_circleslash),
    "CircleX" to PaperIconResource(R.drawable.paper_icon_circlex),
    "Clock3" to PaperIconResource(R.drawable.paper_icon_clock3),
    "Cloud" to PaperIconResource(R.drawable.paper_icon_cloud),
    "CopyPlus" to PaperIconResource(R.drawable.paper_icon_copyplus),
    "Crop" to PaperIconResource(R.drawable.paper_icon_crop),
    "Download" to PaperIconResource(R.drawable.paper_icon_download),
    "Droplets" to PaperIconResource(R.drawable.paper_icon_droplets),
    "Eraser" to PaperIconResource(R.drawable.paper_icon_eraser),
    "Eye" to PaperIconResource(R.drawable.paper_icon_eye),
    "FileCode" to PaperIconResource(R.drawable.paper_icon_filecode),
    "FilePlus" to PaperIconResource(R.drawable.paper_icon_fileplus),
    "FilePlus2" to PaperIconResource(R.drawable.paper_icon_fileplus2),
    "FileText" to PaperIconResource(R.drawable.paper_icon_filetext, R.drawable.paper_icon_filetext_nav, R.drawable.paper_icon_filetext_fill),
    "FileType" to PaperIconResource(R.drawable.paper_icon_filetype),
    "Film" to PaperIconResource(R.drawable.paper_icon_film),
    "Flag" to PaperIconResource(R.drawable.paper_icon_flag),
    "FlipHorizontal2" to PaperIconResource(R.drawable.paper_icon_fliphorizontal2),
    "Folder" to PaperIconResource(R.drawable.paper_icon_folder, R.drawable.paper_icon_folder_nav, R.drawable.paper_icon_folder_fill),
    "FolderInput" to PaperIconResource(R.drawable.paper_icon_folderinput),
    "FolderPlus" to PaperIconResource(R.drawable.paper_icon_folderplus),
    "FolderTree" to PaperIconResource(R.drawable.paper_icon_foldertree),
    "GalleryVerticalEnd" to PaperIconResource(R.drawable.paper_icon_galleryverticalend),
    "GitCompareArrows" to PaperIconResource(R.drawable.paper_icon_gitcomparearrows),
    "Grid2X2" to PaperIconResource(R.drawable.paper_icon_grid2x2),
    "GripVertical" to PaperIconResource(R.drawable.paper_icon_gripvertical),
    "HardDrive" to PaperIconResource(R.drawable.paper_icon_harddrive),
    "Hash" to PaperIconResource(R.drawable.paper_icon_hash),
    "Hexagon" to PaperIconResource(R.drawable.paper_icon_hexagon),
    "Highlighter" to PaperIconResource(R.drawable.paper_icon_highlighter),
    "History" to PaperIconResource(R.drawable.paper_icon_history),
    "Image" to PaperIconResource(R.drawable.paper_icon_image),
    "ImagePlus" to PaperIconResource(R.drawable.paper_icon_imageplus),
    "Images" to PaperIconResource(R.drawable.paper_icon_images),
    "Import" to PaperIconResource(R.drawable.paper_icon_import),
    "IndentIncrease" to PaperIconResource(R.drawable.paper_icon_indentincrease),
    "Info" to PaperIconResource(R.drawable.paper_icon_info),
    "Italic" to PaperIconResource(R.drawable.paper_icon_italic),
    "Languages" to PaperIconResource(R.drawable.paper_icon_languages),
    "Lasso" to PaperIconResource(R.drawable.paper_icon_lasso),
    "Layers" to PaperIconResource(R.drawable.paper_icon_layers),
    "LayoutGrid" to PaperIconResource(R.drawable.paper_icon_layoutgrid, R.drawable.paper_icon_layoutgrid_nav, R.drawable.paper_icon_layoutgrid_fill),
    "LayoutTemplate" to PaperIconResource(R.drawable.paper_icon_layouttemplate),
    "Link2" to PaperIconResource(R.drawable.paper_icon_link2),
    "List" to PaperIconResource(R.drawable.paper_icon_list),
    "ListChecks" to PaperIconResource(R.drawable.paper_icon_listchecks),
    "ListFilter" to PaperIconResource(R.drawable.paper_icon_listfilter),
    "ListOrdered" to PaperIconResource(R.drawable.paper_icon_listordered),
    "Lock" to PaperIconResource(R.drawable.paper_icon_lock),
    "LockKeyhole" to PaperIconResource(R.drawable.paper_icon_lockkeyhole),
    "Maximize" to PaperIconResource(R.drawable.paper_icon_maximize),
    "Maximize2" to PaperIconResource(R.drawable.paper_icon_maximize2),
    "Mic" to PaperIconResource(R.drawable.paper_icon_mic),
    "Minus" to PaperIconResource(R.drawable.paper_icon_minus),
    "MousePointer2" to PaperIconResource(R.drawable.paper_icon_mousepointer2),
    "Network" to PaperIconResource(R.drawable.paper_icon_network),
    "Paintbrush" to PaperIconResource(R.drawable.paper_icon_paintbrush),
    "Palette" to PaperIconResource(R.drawable.paper_icon_palette),
    "Paperclip" to PaperIconResource(R.drawable.paper_icon_paperclip),
    "Pen" to PaperIconResource(R.drawable.paper_icon_pen),
    "PenLine" to PaperIconResource(R.drawable.paper_icon_penline),
    "PenTool" to PaperIconResource(R.drawable.paper_icon_pentool),
    "Pencil" to PaperIconResource(R.drawable.paper_icon_pencil),
    "PencilLine" to PaperIconResource(R.drawable.paper_icon_pencilline),
    "Pin" to PaperIconResource(R.drawable.paper_icon_pin),
    "Pipette" to PaperIconResource(R.drawable.paper_icon_pipette),
    "Play" to PaperIconResource(R.drawable.paper_icon_play),
    "Plus" to PaperIconResource(R.drawable.paper_icon_plus),
    "Proportions" to PaperIconResource(R.drawable.paper_icon_proportions),
    "Redo2" to PaperIconResource(R.drawable.paper_icon_redo2),
    "Repeat" to PaperIconResource(R.drawable.paper_icon_repeat),
    "RotateCcw" to PaperIconResource(R.drawable.paper_icon_rotateccw),
    "RotateCw" to PaperIconResource(R.drawable.paper_icon_rotatecw),
    "Scaling" to PaperIconResource(R.drawable.paper_icon_scaling),
    "Scan" to PaperIconResource(R.drawable.paper_icon_scan),
    "ScanLine" to PaperIconResource(R.drawable.paper_icon_scanline),
    "ScanText" to PaperIconResource(R.drawable.paper_icon_scantext),
    "Scissors" to PaperIconResource(R.drawable.paper_icon_scissors),
    "Search" to PaperIconResource(R.drawable.paper_icon_search),
    "Settings" to PaperIconResource(R.drawable.paper_icon_settings),
    "Settings2" to PaperIconResource(R.drawable.paper_icon_settings2),
    "Shapes" to PaperIconResource(R.drawable.paper_icon_shapes),
    "Share" to PaperIconResource(R.drawable.paper_icon_share),
    "Share2" to PaperIconResource(R.drawable.paper_icon_share2),
    "SkipBack" to PaperIconResource(R.drawable.paper_icon_skipback),
    "SkipForward" to PaperIconResource(R.drawable.paper_icon_skipforward),
    "SlidersHorizontal" to PaperIconResource(R.drawable.paper_icon_slidershorizontal),
    "Smartphone" to PaperIconResource(R.drawable.paper_icon_smartphone),
    "Sparkles" to PaperIconResource(R.drawable.paper_icon_sparkles),
    "Square" to PaperIconResource(R.drawable.paper_icon_square),
    "Stamp" to PaperIconResource(R.drawable.paper_icon_stamp),
    "Star" to PaperIconResource(R.drawable.paper_icon_star, fill = R.drawable.paper_icon_star_fill),
    "Strikethrough" to PaperIconResource(R.drawable.paper_icon_strikethrough),
    "Tag" to PaperIconResource(R.drawable.paper_icon_tag, R.drawable.paper_icon_tag_nav, R.drawable.paper_icon_tag_fill),
    "Tags" to PaperIconResource(R.drawable.paper_icon_tags),
    "TextSelect" to PaperIconResource(R.drawable.paper_icon_textselect),
    "Trash2" to PaperIconResource(R.drawable.paper_icon_trash2),
    "Triangle" to PaperIconResource(R.drawable.paper_icon_triangle),
    "Type" to PaperIconResource(R.drawable.paper_icon_type),
    "Underline" to PaperIconResource(R.drawable.paper_icon_underline),
    "Undo2" to PaperIconResource(R.drawable.paper_icon_undo2),
    "WandSparkles" to PaperIconResource(R.drawable.paper_icon_wandsparkles),
    "X" to PaperIconResource(R.drawable.paper_icon_x),
    "Zap" to PaperIconResource(R.drawable.paper_icon_zap),
    "ZapOff" to PaperIconResource(R.drawable.paper_icon_zapoff),
    "UserRound" to PaperIconResource(R.drawable.paper_icon_userround),
    "ZoomIn" to PaperIconResource(R.drawable.paper_icon_zoomin),
)

/** Draw the supplied vector geometry. Caller controls hit target, caption and accessibility state. */
@Composable
internal fun GrapseePaperIcon(
    name: String,
    contentDescription: String?,
    modifier: Modifier = Modifier.size(24.dp),
    tint: Color = LocalContentColor.current,
    navigation: Boolean = false,
    fill: Color = Color.Unspecified,
) {
    // Unexpected new state has a visible help glyph, not a crashed or invisible control.
    val resource = paperIconResources[name] ?: paperIconResources.getValue("CircleHelp")
    val outline = if (navigation) resource.navigation else resource.standard
    Box(modifier = modifier) {
        val interior = resource.fill
        if (interior != null && fill != Color.Unspecified) {
            Icon(painterResource(interior), contentDescription = null,
                modifier = Modifier.matchParentSize(), tint = fill)
        }
        Icon(painterResource(outline), contentDescription = contentDescription,
            modifier = Modifier.matchParentSize(), tint = tint)
    }
}
