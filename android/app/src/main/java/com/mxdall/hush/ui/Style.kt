package com.mxdall.hush.ui

import androidx.compose.foundation.Canvas
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushTheme

/**
 * The look from the reference: true black ground, glassy panels with a hairline
 * border and a soft top light, small tight pills, and type doing the work.
 * Every helper reads the current palette so the 14 themes keep working.
 */
private fun inkAlpha(alpha: Float): Color =
    if (HushTheme.current.light) Color.Black.copy(alpha = alpha) else Color.White.copy(alpha = alpha)

@Composable
fun GlassCard(
    modifier: Modifier = Modifier,
    radius: Dp = 20.dp,
    content: @Composable ColumnScope.() -> Unit
) {
    val shape = RoundedCornerShape(radius)
    Column(
        modifier
            .clip(shape)
            .background(
                Brush.verticalGradient(
                    listOf(inkAlpha(0.062f), inkAlpha(0.018f))
                )
            )
            .border(1.dp, inkAlpha(0.085f), shape)
    ) {
        content()
    }
}

/** A hairline that reads as an edge rather than a divider. */
@Composable
fun Hairline(modifier: Modifier = Modifier, alpha: Float = 0.07f) {
    Box(
        modifier
            .fillMaxWidth()
            .height(1.dp)
            .background(inkAlpha(alpha))
    )
}

/** The soft beam behind a hero: sign in, and the call screen. */
@Composable
fun Spotlight(
    modifier: Modifier = Modifier,
    tint: Color = Color.White,
    intensity: Float = 0.10f
) {
    Canvas(modifier) {
        val beams = listOf(-0.42f, -0.18f, 0.18f, 0.42f)
        beams.forEach { spread ->
            val topX = size.width * (0.5f + spread * 0.18f)
            val bottomX = size.width * (0.5f + spread)
            val width = size.width * 0.13f
            val path = Path().apply {
                moveTo(topX - width * 0.2f, 0f)
                lineTo(bottomX - width, size.height)
                lineTo(bottomX + width, size.height)
                lineTo(topX + width * 0.2f, 0f)
                close()
            }
            drawPath(
                path,
                Brush.verticalGradient(
                    listOf(tint.copy(alpha = intensity), tint.copy(alpha = 0f)),
                    startY = 0f,
                    endY = size.height
                )
            )
        }
        // the pooled glow at the top centre
        drawCircle(
            brush = Brush.radialGradient(
                listOf(tint.copy(alpha = intensity * 0.9f), tint.copy(alpha = 0f)),
                center = Offset(size.width * 0.5f, 0f),
                radius = size.width * 0.75f
            ),
            radius = size.width * 0.75f,
            center = Offset(size.width * 0.5f, 0f)
        )
    }
}

@Composable
fun Kicker(text: String, modifier: Modifier = Modifier, color: Color? = null) {
    Text(
        text = text.uppercase(),
        fontSize = 10.sp,
        fontWeight = FontWeight.SemiBold,
        letterSpacing = 1.4.sp,
        color = color ?: HushTheme.current.muted2,
        modifier = modifier
    )
}

/** Small, tight pill: the reference's button language. */
@Composable
fun Pill(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    filled: Boolean = false,
    enabled: Boolean = true,
    tint: Color = HushTheme.accent
) {
    val palette = HushTheme.current
    val press = remember { MutableInteractionSource() }
    val pressed by press.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.955f else 1f, tween(90), label = "press")
    Box(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(CircleShape)
            .background(if (filled) tint else inkAlpha(0.06f))
            .border(1.dp, if (filled) Color.Transparent else inkAlpha(0.10f), CircleShape)
            .clickable(interactionSource = press, indication = null, enabled = enabled, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 7.dp)
    ) {
        Text(
            text = text,
            fontSize = 12.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (filled) Color(0xFF0A0A0B) else palette.text
        )
    }
}

/** A sheet surface: glass, rounded top, hairline, grabber. */
@Composable
fun SheetSurface(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit
) {
    val palette = HushTheme.current
    val shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp)
    Column(
        modifier
            .fillMaxWidth()
            .clip(shape)
            .background(
                Brush.verticalGradient(
                    listOf(
                        if (palette.light) Color.White else Color(0xFF101013),
                        if (palette.light) Color(0xFFF7F7FA) else Color(0xFF070708)
                    )
                )
            )
            .border(1.dp, inkAlpha(0.09f), shape)
    ) {
        Box(
            Modifier
                .padding(top = 10.dp, bottom = 2.dp)
                .fillMaxWidth(),
            contentAlignment = androidx.compose.ui.Alignment.Center
        ) {
            Box(
                Modifier
                    .width(36.dp)
                    .height(3.dp)
                    .clip(CircleShape)
                    .background(inkAlpha(0.16f))
            )
        }
        content()
    }
}

/**
 * A sheet slides up from the bottom edge and fades in when it opens. Exit is not animated: the
 * sheets are composed conditionally, so there is nothing on screen to animate out.
 */
@Composable
fun SheetEntrance(content: @Composable () -> Unit) {
    val state = remember { MutableTransitionState(false) }
    LaunchedEffect(Unit) { state.targetState = true }
    AnimatedVisibility(
        visibleState = state,
        enter = fadeIn(tween(150)) + slideInVertically(tween(240)) { it }
    ) { content() }
}

/**
 * Sheets used to slide up from the bottom edge with an Animatable. That animation was the bug
 * behind the dim screen with no card: every recomposition restarted the entrance from fully
 * translated, so the incoming call card sat off screen while its scrim covered everything, and
 * taps on the call screen looked like they did nothing. A sheet now appears in place: no
 * translation, no animation, nothing that can leave it off screen.
 */
@Composable
fun Modifier.sheetEntrance(): Modifier = this

/**
 * A window-level overlay. Anything drawn inside a screen is clipped to that screen's area, so an
 * overlay like the story viewer would sit under the tab bar; a Dialog gets its own window above
 * the activity, which is what these need.
 */
@Composable
fun FullScreenOverlay(onDismiss: (() -> Unit)? = null, content: @Composable () -> Unit) {
    androidx.compose.ui.window.Dialog(
        onDismissRequest = { onDismiss?.invoke() },
        properties = androidx.compose.ui.window.DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        Box(Modifier.fillMaxSize()) { content() }
    }
}
