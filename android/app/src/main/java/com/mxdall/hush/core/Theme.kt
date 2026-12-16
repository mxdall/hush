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
    val light: Boolean
)

data class ThemeDef(val key: String, val label: String, val bg: Long, val panel: Long, val owner: Boolean)

object HushTheme {

    val defs = listOf(
        ThemeDef("midnight", "Midnight", 0x0A0A0C, 0x14141A, false),
        ThemeDef("slate", "Slate", 0x101216, 0x1A1E24, false),
        ThemeDef("ocean", "Ocean", 0x081420, 0x0E2130, false),
        ThemeDef("forest", "Forest", 0x08150F, 0x0E2418, false),
        ThemeDef("violet", "Violet", 0x0F0A1C, 0x1A1230, false),
        ThemeDef("rose", "Rose", 0x170B12, 0x26131F, false),
        ThemeDef("sunset", "Sunset", 0x170F0A, 0x271A12, false),
        ThemeDef("mono", "Mono", 0x000000, 0x101010, false),
        ThemeDef("light", "Light", 0xF7F7FA, 0xFFFFFF, false),
        ThemeDef("ice", "Ice", 0xEEF3F8, 0xFFFFFF, false),
        ThemeDef("paper", "Paper", 0xF6F1E7, 0xFFFDF7, false),
        ThemeDef("crimson", "Crimson", 0x1A0507, 0x2A0A0E, true),
        ThemeDef("royal", "Royal", 0x0B0620, 0x170F38, true),
        ThemeDef("gold", "Gold", 0x12100A, 0x221D10, true)
    )

    fun isLight(key: String) = key == "light" || key == "ice" || key == "paper"

    fun label(key: String) = defs.firstOrNull { it.key == key }?.label ?: "Midnight"

    private fun Long.toColor(): Color = Color(0xFF000000L or this)

    private fun lift(hex: Long, by: Int): Color {
        val r = (((hex shr 16) and 0xFF) + by).coerceAtMost(255).toInt()
        val g = (((hex shr 8) and 0xFF) + by).coerceAtMost(255).toInt()
        val b = ((hex and 0xFF) + by).coerceAtMost(255).toInt()
        return Color(r, g, b)
    }

    private fun blend(a: Color, b: Color, t: Float): Color = Color(
        a.red * (1 - t) + b.red * t,
        a.green * (1 - t) + b.green * t,
        a.blue * (1 - t) + b.blue * t,
        1f
    )

    fun palette(key: String): Palette {
        val def = defs.firstOrNull { it.key == key } ?: defs[0]
        val light = isLight(def.key)
        val black = Color(0xFF000000)
        // Dark themes keep their hue but sink toward true black, so panels read
        // as glass on black rather than as grey blocks.
        val ground = if (light) def.bg.toColor() else blend(def.bg.toColor(), black, 0.5f)
        val panelTone = if (light) def.panel.toColor() else blend(def.panel.toColor(), black, 0.38f)
        return Palette(
            bg = ground,
            bg2 = panelTone,
            panel = panelTone,
            panel2 = if (light) def.panel.toColor() else lift(def.panel, 4).let { blend(it, black, 0.30f) },
            text = if (light) Color(0xFF14141A) else Color(0xFFF4F4F6),
            muted = if (light) Color(0xFF5B5B66) else Color(0xFF8D8D99),
            muted2 = if (light) Color(0xFF8A8A96) else Color(0xFF6B6B76),
            line = if (light) Color.Black.copy(alpha = 0.10f) else Color.White.copy(alpha = 0.075f),
            line2 = if (light) Color.Black.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.13f),
            light = light
        )
    }

    /** Global palette. Reading it inside a composable recomposes when the theme changes. */
    var current: Palette by mutableStateOf(palette("midnight"))

    val accent = Color(0xFFFFB86B)
    val danger = Color(0xFFFF6B6B)
    val online = Color(0xFF43D98A)
    val offline = Color(0xFF5B5B66)

    // base the web mixes profile accents into
    val base15 = Color(0xFF15151B)
    val base17 = Color(0xFF17171D)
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

    fun accent(hex: String?, alpha: Float = 1f): Color {
        val c = components(hex)
        return Color(c.first, c.second, c.third).copy(alpha = alpha)
    }

    fun mix(hex: String?, into: Color, amount: Float): Color {
        val c = components(hex)
        return Color(
            c.first * amount + into.red * (1 - amount),
            c.second * amount + into.green * (1 - amount),
            c.third * amount + into.blue * (1 - amount),
            into.alpha
        )
    }
}
