package com.mxdall.hush.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * The web app's own icon set, ported from js/icons.js: 36 hand-drawn glyphs on a 20x20 grid,
 * 1.25 stroke, butt caps and mitre joins. Generated from that file, not redrawn, so the two
 * clients carry the same shapes. Tint them the way Material icons are tinted.
 */
object WebIcons {

    private fun icon(name: String, vararg paths: String): ImageVector {
        val builder = ImageVector.Builder(
            name = name,
            defaultWidth = 20.dp,
            defaultHeight = 20.dp,
            viewportWidth = 20f,
            viewportHeight = 20f
        )
        paths.forEach { d ->
            builder.addPath(
                pathData = addPathNodes(d),
                stroke = SolidColor(Color.Black),
                strokeLineWidth = 1.25f,
                strokeLineCap = StrokeCap.Butt,
                strokeLineJoin = StrokeJoin.Miter
            )
        }
        return builder.build()
    }

    val back: ImageVector = icon(
            "back",
            "M12.5 4L6 10l6.5 6"
    )

    val bin: ImageVector = icon(
            "bin",
            "M3.5 6.5h13",
            "M8 6.5V4h4v2.5",
            "M5.6 6.5l.7 9.5h7.4l.7-9.5",
            "M8.6 9.2v4.3M11.4 9.2v4.3"
    )

    val server: ImageVector = icon(
            "server",
            "M3.5 4.0 h13.0 v5.5 h-13.0 Z",
            "M3.5 10.5 h13.0 v5.5 h-13.0 Z",
            "M6.6 6.75h.01M6.6 13.25h.01"
    )

    val bell: ImageVector = icon(
            "bell",
            "M5 13.5h10l-1.5-2.5V9a3.5 3.5 0 10-7 0v2L5 13.5z",
            "M8.5 16h3"
    )

    val call: ImageVector = icon(
            "call",
            "M4.5 3.5h3l1.3 3.7-1.8 1.2a9.6 9.6 0 004.6 4.6l1.2-1.8 3.7 1.3v3a1 1 0 01-1.1 1A14.4 14.4 0 013.5 4.6a1 1 0 011-1.1z"
    )

    val camera: ImageVector = icon(
            "camera",
            "M2.5 7h3l1.5-2h6L14.5 7h3v9.5h-15z",
            "M7.0 11.5 a3.0 3.0 0 1,0 6.0 0 a3.0 3.0 0 1,0 -6.0 0 Z"
    )

    val chats: ImageVector = icon(
            "chats",
            "M3 5.5h14v9H8.5L5 18v-3.5H3z",
            "M6.5 9h7M6.5 11.5h4"
    )

    val check: ImageVector = icon(
            "check",
            "M4 10.5l4 4 8-8"
    )

    val chev: ImageVector = icon(
            "chev",
            "M8 5l5 5-5 5"
    )

    val clock: ImageVector = icon(
            "clock",
            "M3.75 10.0 a6.25 6.25 0 1,0 12.5 0 a6.25 6.25 0 1,0 -12.5 0 Z",
            "M10 6.5V10l3 2"
    )

    val close: ImageVector = icon(
            "close",
            "M5 5l10 10M15 5L5 15"
    )

    val dots: ImageVector = icon(
            "dots",
            "M4 10h.01M10 10h.01M16 10h.01"
    )

    val edit: ImageVector = icon(
            "edit",
            "M3 17l1-4 9.5-9.5 3 3L7 16z",
            "M12.5 4.5l3 3"
    )

    val flip: ImageVector = icon(
            "flip",
            "M4 7.5h8.5a3 3 0 010 6H8",
            "M6.5 5L4 7.5 6.5 10",
            "M13.5 13.5 a1.0 1.0 0 1,0 2.0 0 a1.0 1.0 0 1,0 -2.0 0 Z"
    )

    val eye: ImageVector = icon(
            "eye",
            "M2.5 10s3-4.75 7.5-4.75S17.5 10 17.5 10s-3 4.75-7.5 4.75S2.5 10 2.5 10z",
            "M7.65 10.0 a2.35 2.35 0 1,0 4.7 0 a2.35 2.35 0 1,0 -4.7 0 Z"
    )

    val eyeoff: ImageVector = icon(
            "eyeoff",
            "M2.5 10s3-4.75 7.5-4.75S17.5 10 17.5 10s-3 4.75-7.5 4.75S2.5 10 2.5 10z",
            "M7.65 10.0 a2.35 2.35 0 1,0 4.7 0 a2.35 2.35 0 1,0 -4.7 0 Z",
            "M3.5 16.5l13-13"
    )

    val friends: ImageVector = icon(
            "friends",
            "M4.5 8.0 a3.0 3.0 0 1,0 6.0 0 a3.0 3.0 0 1,0 -6.0 0 Z",
            "M10.0 8.0 a3.0 3.0 0 1,0 6.0 0 a3.0 3.0 0 1,0 -6.0 0 Z",
            "M2.5 16c.6-2.4 2.5-3.5 5-3.5M17.5 16c-.6-2.4-2.5-3.5-5-3.5"
    )

    val gear: ImageVector = icon(
            "gear",
            "M10.3 4.3c.4-1.8 2.9-1.8 3.4 0a1.7 1.7 0 0 0 2.6 1.1c1.5-.9 3.3.8 2.4 2.4a1.7 1.7 0 0 0 1 2.6c1.8.4 1.8 2.9 0 3.4a1.7 1.7 0 0 0-1 2.6c.9 1.5-.8 3.3-2.4 2.4a1.7 1.7 0 0 0-2.6 1c-.4 1.8-2.9 1.8-3.4 0a1.7 1.7 0 0 0-2.6-1c-1.5.9-3.3-.8-2.4-2.4a1.7 1.7 0 0 0-1-2.6c-1.8-.4-1.8-2.9 0-3.4a1.7 1.7 0 0 0 1-2.6c-.9-1.5.8-3.3 2.4-2.4c1 .6 2.3.1 2.6-1.1z",
            "M9.0 12.0 a3.0 3.0 0 1,0 6.0 0 a3.0 3.0 0 1,0 -6.0 0 Z"
    )

    val heart: ImageVector = icon(
            "heart",
            "M10 16.5C5 13 3 10.5 3 8a3.5 3.5 0 016-2.5A3.5 3.5 0 0117 8c0 2.5-2 5-7 8.5z"
    )

    val key: ImageVector = icon(
            "key",
            "M3.25 10.0 a3.25 3.25 0 1,0 6.5 0 a3.25 3.25 0 1,0 -6.5 0 Z",
            "M9.75 10h7.5M14.75 10v3M17.25 10v2.2"
    )

    val lock: ImageVector = icon(
            "lock",
            "M4.5 9.0 h11.0 v7.5 h-11.0 Z",
            "M7 9V6.5a3 3 0 016 0V9"
    )

    val mic: ImageVector = icon(
            "mic",
            "M7.5 3.0 h5.0 v9.0 h-5.0 Z",
            "M4.5 10.5a5.5 5.5 0 0011 0M10 16v2"
    )

    val mute: ImageVector = icon(
            "mute",
            "M4 12V8h3l4-3v10l-4-3H4z",
            "M14 7.5l4 5M18 7.5l-4 5"
    )

    val plane: ImageVector = icon(
            "plane",
            "M17.5 2.5L2.5 8.75l5.8 2.1 2.1 5.8z",
            "M17.5 2.5L8.3 10.85"
    )

    val play: ImageVector = icon(
            "play",
            "M7.4 5.4L15.4 10L7.4 14.6z"
    )

    val plus: ImageVector = icon(
            "plus",
            "M9.25 3.5h1.5v13h-1.5z",
            "M3.5 9.25h13v1.5h-13z"
    )

    val reply: ImageVector = icon(
            "reply",
            "M8 6L3 10l5 4V11h4a4 4 0 014 4v1"
    )

    val search: ImageVector = icon(
            "search",
            "M3.75 9.0 a5.25 5.25 0 1,0 10.5 0 a5.25 5.25 0 1,0 -10.5 0 Z",
            "M13 13l4 4"
    )

    val send: ImageVector = icon(
            "send",
            "M17.5 2.5L2.5 8.75l5.8 2.1 2.1 5.8z",
            "M17.5 2.5L8.3 10.85"
    )

    val sound: ImageVector = icon(
            "sound",
            "M4 11v-2M7 14.5V5.5M10 12.5v-5M13 15.5V4.5M16 10.5v-1"
    )

    val speaker: ImageVector = icon(
            "speaker",
            "M3 8h3l4-3v10l-4-3H3z",
            "M13 7.5a4 4 0 010 5",
            "M15.5 5.5a7 7 0 010 9"
    )

    val storage: ImageVector = icon(
            "storage",
            "M4 6h12M4 10h9M4 14h12"
    )

    val theme: ImageVector = icon(
            "theme",
            "M3.75 10.0 a6.25 6.25 0 1,0 12.5 0 a6.25 6.25 0 1,0 -12.5 0 Z",
            "M10 3.75v12.5",
            "M10 3.75a6.25 6.25 0 010 12.5z"
    )

    val video: ImageVector = icon(
            "video",
            "M2.5 6.0 h10.5 v8.0 h-10.5 Z",
            "M13 10l4.5-2.5v9L13 14"
    )

    val videos: ImageVector = icon(
            "videos",
            "M2.5 4.5 h15.0 v11.0 h-15.0 Z",
            "M8.5 8l4 2-4 2z"
    )

    val you: ImageVector = icon(
            "you",
            "M6.75 7.0 a3.25 3.25 0 1,0 6.5 0 a3.25 3.25 0 1,0 -6.5 0 Z",
            "M4 16.5c1-2.8 3.2-4 6-4s5 1.2 6 4"
    )

    // ---- the shapes the web's set does not carry -------------------------------------------
    // Drawn here in the same hand: 20x20 grid, 1.25 stroke, butt caps, mitre joins, so the call
    // screens and the rest are one family rather than a mix of two.

    /** stop: a plain square */
    val stop: ImageVector = icon(
        "stop",
        "M6.5 6.5h7v7h-7z"
    )

    /** pause: two uprights */
    val pause: ImageVector = icon(
        "pause",
        "M8 5.5v9",
        "M12 5.5v9"
    )

    /** call end: the handset laid down, the way a hang-up reads */
    val callEnd: ImageVector = icon(
        "call_end",
        "M4 12.6c3.6-2.4 8.4-2.4 12 0",
        "M4.2 12.4v2.1",
        "M15.8 12.4v2.1"
    )

    /** call missed: the handset with the arrow that says it went the other way */
    val callMissed: ImageVector = icon(
        "call_missed",
        "M4 13.2c3.4-2.1 8.6-2.1 12 0",
        "M12.4 5.2l3.4 3.4",
        "M15.8 5.2v3.4h-3.4"
    )

    /** video off: the camera with its slash */
    val videoOff: ImageVector = icon(
        "video_off",
        "M3.6 7.6h7.8v5.2H3.6z",
        "M11.4 10.2l4.6-2.4v5.2l-4.6-2.4",
        "M3.2 4.4l13.6 11.2"
    )

    /** screen share: a display with the arrow going up out of it */
    val screenShare: ImageVector = icon(
        "screen_share",
        "M3.5 5.5h13v8h-13z",
        "M10 11.2V7.8",
        "M7.9 9.7L10 7.6l2.1 2.1"
    )

    /** waving hand: the palm and four fingers, drawn loose so it reads at 19dp */
    val wavingHand: ImageVector = icon(
        "waving_hand",
        "M6.2 12.4c-1-1-1.4-2.4-.9-3.4.4-.8 1.2-1 1.8-.6",
        "M7.1 8.4l2.2-3.1c.4-.6 1.2-.7 1.7-.3.4.4.5 1 .1 1.5l-1.4 2",
        "M9.7 8.5l1.1-2.4c.3-.6 1-.9 1.6-.6.6.3.8 1 .5 1.6l-1 2.2",
        "M11.9 9.3l.8-1.5c.3-.6 1-.8 1.6-.5.6.3.8 1 .5 1.6l-1.6 3.1c-.9 1.7-3 2.3-4.7 1.4",
        "M6.4 12.6c.6 1.6 2.2 2.6 3.9 2.4"
    )

    /** cached: a circular arrow */
    val cached: ImageVector = icon(
        "cached",
        "M15.4 10a5.4 5.4 0 1 1-1.6-3.8",
        "M14.1 3.6v3h-3"
    )

    /** emoji: a face with two eyes and a smile */
    val emoji: ImageVector = icon(
        "emoji",
        "M16.25 10a6.25 6.25 0 1 1-12.5 0 6.25 6.25 0 0 1 12.5 0Z",
        "M7.6 8.5h.01",
        "M12.4 8.5h.01",
        "M7.4 11.5c1.5 1.6 3.7 1.6 5.2 0"
    )

    /** circle: the plain ring */
    val circle: ImageVector = icon(
        "circle",
        "M16.25 10a6.25 6.25 0 1 1-12.5 0 6.25 6.25 0 0 1 12.5 0Z"
    )
}
