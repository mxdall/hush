package com.mxdall.hush.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color

/** One of the web's fourteen app themes. Colours come from APP_THEMES in app.js. */
data class Palette(
    val bg: Color,
    val bg2: Color,
    val panel: Color,
    val panel2: Color,
    val text: Color,
    val muted: Color,
    val muted2: Color,
    val line: Color,
    val line2: Color,
    val light: Boolean,
    val acc: Color,
    val accInk: Color,
    val accLine: Color,
    val accSoft: Color,
    val acc2: Color
)

data class ThemeDef(val key: String, val label: String, val bg: Long, val panel: Long, val owner: Boolean)

object HushTheme {

    // Two modes, matching the frozen web. The old fourteen accent palettes are gone: the point of
    // this pass is that the web, Android and iOS look like the same app, and the web is monochrome.
    val defs = listOf(
        ThemeDef("dark", "Dark", 0x000000, 0x0C0C0C, false),
        ThemeDef("light", "Light", 0xFFFFFF, 0xF4F4F4, false)
    )

    fun isLight(key: String) = key == "light" || key == "ice" || key == "paper"

    fun label(key: String) = if (isLight(key)) "Light" else "Dark"

    /** A stored key from an older build still lands on a real mode. */
    fun normalise(key: String?): String = if (isLight(key ?: "dark")) "light" else "dark"

    fun palette(key: String): Palette {
        val colors = if (isLight(key)) HushDesign.light() else HushDesign.dark()
        return Palette(
            bg = colors.bg,
            bg2 = colors.surface,
            panel = colors.surface,
            panel2 = colors.raise,
            text = colors.tx,
            muted = colors.tx2,
            muted2 = colors.tx3,
            line = colors.hair,
            line2 = colors.line2,
            light = colors.light,
            acc = colors.acc,
            accInk = colors.accInk,
            accLine = colors.accLine,
            accSoft = colors.accSoft,
            acc2 = colors.acc2
        )
    }

    /** Global palette. Reading it inside a composable recomposes when the theme changes. */
    var current: Palette by mutableStateOf(palette("dark"))

    /** The web's accent (edge.css): cyan in dark, deep cyan in light. Live states only. */
    val accent: Color get() = current.acc

    /** Destructive rows stay in text colour: the web has no red. */
    val danger: Color get() = current.text

    val online: Color get() = current.text
    val offline: Color get() = current.muted2

    // base the web mixes profile accents into
    val base15: Color get() = current.bg
    val base17: Color get() = current.panel2
}

object HushColor {

    private val accentFallback = Triple(1f, 184f / 255f, 107f / 255f)

    fun components(hex: String?): Triple<Float, Float, Float> {
        var s = hex?.trim().orEmpty()
        if (s.isEmpty()) return accentFallback
        if (s.startsWith("#")) s = s.substring(1)
        if (s.length == 3) s = s.map { "$it$it" }.joinToString("")
        if (s.length != 6) return accentFallback
        val value = s.toLongOrNull(16) ?: return accentFallback
        return Triple(
            ((value shr 16) and 0xFF) / 255f,
            ((value shr 8) and 0xFF) / 255f,
            (value and 0xFF) / 255f
        )
    }

    /**
     * Profile accents are monochrome now: a stored colour no longer paints anything, it just
     * resolves to the design's text colour so callers keep working.
     */
    fun accent(hex: String?, alpha: Float = 1f): Color =
        HushTheme.current.text.copy(alpha = alpha)

    /** Mixing a profile colour into a surface now mixes the design's text tone in instead. */
    fun mix(hex: String?, into: Color, amount: Float): Color {
        val c = HushTheme.current.text
        return Color(
            c.red * amount + into.red * (1 - amount),
            c.green * amount + into.green * (1 - amount),
            c.blue * amount + into.blue * (1 - amount),
            into.alpha
        )
    }
}
