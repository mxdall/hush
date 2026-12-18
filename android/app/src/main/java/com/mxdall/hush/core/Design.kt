package com.mxdall.hush.core

import com.mxdall.hush.R

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * The frozen web's design tokens, taken from its css/system.css so the two clients draw the same
 * app. Monochrome only: black, white and four greys, with no accent colour anywhere.
 *
 * Every screen should take colours, radii, spacing and type from here rather than inventing them.
 */
object HushDesign {

    val bubbleRadius = 22.dp
    val cardRadius = 16.dp
    val pillRadius = 28.dp

    val padScreen = 26.dp
    val padList = 24.dp
    val gutter = 16.dp

    val tH1 = 27.sp
    val tTitle = 22.sp
    val tName = 15.sp
    val tBody = 14.5.sp
    val tMeta = 12.5.sp
    val tCap = 9.sp

    /** Title tracking from the web: h1 and header titles are tightened slightly. */
    val titleTracking = (-0.016f).sp
    /** Uppercase captions and timestamps are opened up instead. */
    val capTracking = 0.1f.sp
    val timeTracking = 0.04f.sp

    fun dark(): HushColors = HushColors(
        bg = Color(0xFF000000),
        surface = Color(0xFF0C0C0C),
        raise = Color(0xFF141414),
        line = Color(0xFF1E1E1E),
        line2 = Color(0xFF2A2A2A),
        hair = Color(0xFF242424),
        fill = Color(0xFF1A1A1A),
        tx = Color(0xFFFFFFFF),
        tx2 = Color(0xFF8A8A8A),
        tx3 = Color(0xFF4D4D4D),
        inv = Color(0xFF000000),
        light = false,
        acc = Color(0xFF4CD6FF),
        accInk = Color(0xFF04161C),
        accLine = Color(0x8C4CD6FF),
        accSoft = Color(0x244CD6FF),
        acc2 = Color(0xFF8B5CF6)
    )

    fun light(): HushColors = HushColors(
        bg = Color(0xFFFFFFFF),
        surface = Color(0xFFF4F4F4),
        raise = Color(0xFFECECEC),
        line = Color(0xFFE2E2E2),
        line2 = Color(0xFFD2D2D2),
        hair = Color(0xFFE8E8E8),
        fill = Color(0xFFEFEFEF),
        tx = Color(0xFF0A0A0A),
        tx2 = Color(0xFF6B6B6B),
        tx3 = Color(0xFF9A9A9A),
        inv = Color(0xFFFFFFFF),
        light = true,
        acc = Color(0xFF0A6E92),
        accInk = Color(0xFFFFFFFF),
        accLine = Color(0x730A6E92),
        accSoft = Color(0x1A0A6E92),
        acc2 = Color(0xFF8B5CF6)
    )
}

/** One mode's colours. Named after the web's variables so the two are easy to compare. */
data class HushColors(
    val bg: Color,
    val surface: Color,
    val raise: Color,
    val line: Color,
    val line2: Color,
    val hair: Color,
    val fill: Color,
    val tx: Color,
    val tx2: Color,
    val tx3: Color,
    val inv: Color,
    val light: Boolean,
    /** The web's one accent, from edge.css: live states only - the selected tab, an unread count,
     *  a link, the send disc, the ring on your own bubble, a story ring. */
    val acc: Color,
    val accInk: Color,
    val accLine: Color,
    val accSoft: Color,
    /** The second stop of the story and send gradient. */
    val acc2: Color
)

/**
 * The two faces the web draws with: Satoshi for reading, Space Grotesk for titles and numerals.
 *
 * They arrive as TTF/OTF files in res/font. Until then both fall back to the platform face, so the
 * layout and sizes are already right and swapping them in is a two-line change here.
 */
object HushFonts {

    /** The real faces, from the repo's fonts/ttf (Satoshi FFL, Space Grotesk OFL). */
    val loaded: Boolean = true

    /** Satoshi: everything that is read - messages, names, lists, buttons. */
    val read: FontFamily = FontFamily(
        Font(R.font.satoshi_light, FontWeight.Light),
        Font(R.font.satoshi_regular, FontWeight.Normal),
        Font(R.font.satoshi_medium, FontWeight.Medium),
        Font(R.font.satoshi_bold, FontWeight.Bold)
    )

    /** Space Grotesk: titles and numerals. */
    val display: FontFamily = FontFamily(
        Font(R.font.space_grotesk_regular, FontWeight.Normal),
        Font(R.font.space_grotesk_medium, FontWeight.Medium),
        Font(R.font.space_grotesk_bold, FontWeight.Bold)
    )
}
