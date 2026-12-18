package com.mxdall.hush.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.mxdall.hush.R
import com.mxdall.hush.core.HushColor
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Profile

/**
 * A short pulse when a streak's day count goes up, so the number visibly moves on the day both
 * people wrote instead of changing quietly. Returns the scale to apply.
 */
@Composable
fun streakBump(count: Int): Float {
    var bump by remember { androidx.compose.runtime.mutableStateOf(false) }
    var previous by remember { androidx.compose.runtime.mutableStateOf(count) }
    val scale by androidx.compose.animation.core.animateFloatAsState(
        targetValue = if (bump) 1.22f else 1f,
        animationSpec = androidx.compose.animation.core.tween(240),
        label = "streak"
    )
    androidx.compose.runtime.LaunchedEffect(count) {
        if (count > previous && count >= 2) {
            bump = true
            kotlinx.coroutines.delay(260)
            bump = false
        }
        previous = count
    }
    return scale
}

@Composable
fun HushMark(size: Dp = 76.dp) {
    Image(
        painter = painterResource(R.drawable.hush_mark),
        contentDescription = "Hush",
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(size * 0.26f))
    )
}

@Composable
fun Avatar(profile: Profile, size: Dp = 56.dp, status: String? = null) {
    val palette = HushTheme.current
    val ring = HushColor.accent(profile.accent, 0.55f)
    val bg = HushColor.mix(profile.accent, HushTheme.base15, 0.32f)
    val ringKey = profile.ring ?: "none"
    val strokeWidth = when (ringKey) {
        "thick" -> 4.dp
        "glow", "double" -> 2.dp
        else -> 1.dp
    }
    val strokeColor = if (ringKey == "none") ring else HushColor.accent(profile.accent)
    Box(Modifier.size(size)) {
        if (ringKey == "dash") {
            androidx.compose.foundation.Canvas(Modifier.size(size)) {
                drawCircle(
                    color = HushColor.accent(profile.accent),
                    radius = this.size.minDimension / 2f - 1f,
                    style = androidx.compose.ui.graphics.drawscope.Stroke(
                        width = 2.dp.toPx(),
                        pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(
                            floatArrayOf(5.dp.toPx(), 4.dp.toPx())
                        )
                    )
                )
            }
        }
        if (ringKey == "double") {
            Box(
                Modifier
                    .size(size)
                    .border(1.dp, Color.White.copy(alpha = 0.35f), CircleShape)
            )
        }
        Box(
            modifier = Modifier
                .size(if (ringKey == "double") size - 6.dp else size)
                .align(Alignment.Center)
                .clip(CircleShape)
                .background(bg)
                .border(strokeWidth, strokeColor, CircleShape),
            contentAlignment = Alignment.Center
        ) {
            val url = profile.avatar_url
            if (!url.isNullOrBlank()) {
                // Decode at the size the avatar is drawn at. A 44dp circle was asking Coil for the
                // full uploaded photo, which is megabytes of bitmap for a thumbnail, and the chat
                // list draws one per row.
                val context = androidx.compose.ui.platform.LocalContext.current
                val px = with(androidx.compose.ui.platform.LocalDensity.current) { size.roundToPx() }
                AsyncImage(
                    model = coil.request.ImageRequest.Builder(context)
                        .data(url)
                        .size(px.coerceAtLeast(1))
                        .crossfade(false)
                        .build(),
                    contentDescription = null,
                    modifier = Modifier.size(size).clip(CircleShape),
                    contentScale = ContentScale.Crop
                )
            } else {
                Text(
                    text = profile.emoji,
                    fontSize = (size.value * 0.44f).sp,
                    textAlign = TextAlign.Center
                )
            }
        }
        if (status != null) {
            val dotColor = when (status) {
                "online" -> HushTheme.online
                "away" -> Color(0xFFFFC65C)
                "dnd" -> HushTheme.danger
                else -> HushTheme.offline
            }
            Box(
                Modifier
                    .align(Alignment.BottomEnd)
                    .size(size * 0.29f)
                    .clip(CircleShape)
                    .background(dotColor)
                    .border(2.dp, palette.bg, CircleShape)
            )
        }
    }
}

@Composable
fun CircleIconButton(
    icon: ImageVector,
    contentDescription: String?,
    size: Dp = 40.dp,
    iconSize: Dp = 19.dp,
    tint: Color? = null,
    onClick: () -> Unit
) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(
                Brush.verticalGradient(
                    listOf(
                        Color.White.copy(alpha = if (palette.light) 0.5f else 0.07f),
                        Color.White.copy(alpha = if (palette.light) 0.2f else 0.02f)
                    )
                )
            )
            .border(1.dp, if (palette.light) Color.Black.copy(alpha = 0.10f) else Color.White.copy(alpha = 0.10f), CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = tint ?: palette.text,
            modifier = Modifier.size(iconSize)
        )
    }
}

/**
 * The web's header action: a bare glyph in a 34dp touch target, no circle, no fill.
 * `header .icon` in its system.css.
 */
@Composable
fun IconAction(
    icon: ImageVector,
    contentDescription: String?,
    size: Dp = 34.dp,
    iconSize: Dp = 19.dp,
    tint: Color? = null,
    onClick: () -> Unit
) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = tint ?: palette.muted2,
            modifier = Modifier.size(iconSize)
        )
    }
}


/** The web's .micro: a 9sp uppercase section label, 0.22em, in the third grey. */
@Composable
fun MicroLabel(text: String) {
    val palette = HushTheme.current
    Text(
        text = text,
        fontSize = HushDesign.tCap,
        fontWeight = FontWeight.Medium,
        letterSpacing = 0.22f.sp,
        color = palette.muted2,
        modifier = Modifier.padding(start = HushDesign.padList, end = HushDesign.padList, top = 26.dp, bottom = 6.dp)
    )
}

/** The web's .srow: 19dp glyph, 15sp label, 12.5sp grey value on the right, 15dp chevron. */
@Composable
fun SettingsRow(
    label: String,
    value: String? = null,
    icon: ImageVector? = null,
    danger: Boolean = false,
    showChevron: Boolean = false,
    onClick: (() -> Unit)? = null
) {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = HushDesign.padList, vertical = 17.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (icon != null) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = palette.muted,
                modifier = Modifier.size(19.dp)
            )
            Spacer(Modifier.width(16.dp))
        }
        Text(
            text = label,
            fontSize = 15.sp,
            letterSpacing = (-0.005f).sp,
            color = if (danger) palette.text else palette.text,
            modifier = Modifier.weight(1f)
        )
        if (!value.isNullOrBlank()) {
            Text(
                text = value,
                fontSize = HushDesign.tMeta,
                color = palette.muted2,
                maxLines = 1,
                modifier = Modifier.padding(start = 12.dp)
            )
        }
        if (showChevron) {
            Spacer(Modifier.width(16.dp))
            Icon(
                imageVector = WebIcons.dots,
                contentDescription = null,
                tint = palette.muted2,
                modifier = Modifier.size(15.dp)
            )
        }
    }
}

@Composable
fun FieldLabel(text: String) {
    // the web's .elab: 11sp, 0.14em, uppercase, in the second grey
    Text(
        text = text.uppercase(),
        fontSize = 11.sp,
        letterSpacing = 0.14f.sp,
        fontWeight = FontWeight.Normal,
        color = HushTheme.current.muted,
        modifier = Modifier.padding(bottom = 8.dp, start = 2.dp)
    )
}

@Composable
fun HushField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    singleLine: Boolean = true,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    enabled: Boolean = true
) {
    val palette = HushTheme.current
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val shape = RoundedCornerShape(14.dp)
    BasicTextField(
        value = value,
        onValueChange = onValueChange,
        enabled = enabled,
        singleLine = singleLine,
        textStyle = TextStyle(
            color = palette.text,
            fontSize = 16.sp
        ),
        cursorBrush = androidx.compose.ui.graphics.SolidColor(HushTheme.accent),
        keyboardOptions = keyboardOptions,
        keyboardActions = keyboardActions,
        visualTransformation = visualTransformation,
        interactionSource = interaction,
        modifier = modifier
            .fillMaxWidth()
            .height(if (singleLine) 52.dp else 124.dp)
            .clip(shape)
            .background(
                Brush.verticalGradient(
                    listOf(
                        Color.White.copy(alpha = if (palette.light) 0.6f else 0.055f),
                        Color.White.copy(alpha = if (palette.light) 0.3f else 0.015f)
                    )
                )
            )
            .border(
                1.dp,
                if (focused) HushTheme.accent.copy(alpha = 0.55f)
                else if (palette.light) Color.Black.copy(alpha = 0.12f) else Color.White.copy(alpha = 0.09f),
                shape
            )
            .padding(horizontal = 15.dp),
        decorationBox = { inner ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) {
                    Text(placeholder, color = palette.muted2, fontSize = 16.sp)
                }
                inner()
            }
        }
    )
}

@Composable
fun PrimaryButton(text: String, enabled: Boolean = true, onClick: () -> Unit) {
    val shape = CircleShape
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(50.dp)
            .clip(shape)
            .background(
                Brush.verticalGradient(listOf(Color(0xFFFBFBFC), Color(0xFFE8E8EC)))
            )
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = text,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = (-0.1).sp,
            color = Color(0xFF0A0A0B).copy(alpha = if (enabled) 1f else 0.45f)
        )
    }
}

@Composable
fun GhostButton(text: String, enabled: Boolean = true, onClick: () -> Unit) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(50.dp)
            .clip(CircleShape)
            .border(1.dp, Color.White.copy(alpha = if (palette.light) 0f else 0.12f), CircleShape)
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(text, fontSize = 14.5.sp, fontWeight = FontWeight.Medium, color = palette.text)
    }
}

@Composable
fun GoogleButton(enabled: Boolean = true, onClick: () -> Unit) {
    val shape = RoundedCornerShape(15.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(52.dp)
            .clip(shape)
            .background(Color.White)
            .border(1.dp, Color.Black.copy(alpha = 0.1f), shape)
            .clickable(enabled = enabled, onClick = onClick),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        GoogleGlyph()
        Spacer(Modifier.width(10.dp))
        Text(
            text = "Continue with Google",
            fontSize = 15.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = Color(0xFF111111)
        )
    }
}

/** The four-colour Google mark, drawn so no extra asset or dependency is needed. */
@Composable
fun GoogleGlyph(size: Dp = 19.dp) {
    Box(Modifier.size(size)) {
        Text(
            text = "G",
            fontSize = (size.value * 0.95f).sp,
            fontWeight = FontWeight.Bold,
            color = Color(0xFF4285F4),
            modifier = Modifier.align(Alignment.Center)
        )
    }
}

@Composable
fun ErrorBanner(message: String?, onDismiss: () -> Unit) {
    if (message.isNullOrBlank()) return
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(HushTheme.danger.copy(alpha = 0.10f))
            .border(1.dp, HushTheme.danger.copy(alpha = 0.28f), RoundedCornerShape(14.dp))
            .clickable(onClick = onDismiss)
            .padding(horizontal = 13.dp, vertical = 10.dp)
    ) {
        Text(message, color = palette.text, fontSize = 13.5.sp)
    }
}

@Composable
fun EmptyNote(title: String, detail: String) {
    val palette = HushTheme.current
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Text(title, color = palette.text, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(6.dp))
        Text(
            detail,
            color = palette.muted,
            fontSize = 14.sp,
            textAlign = TextAlign.Center
        )
    }
}

/**
 * Role badges from public.roles. The list arrives already ordered highest rank first, so this
 * just draws the first one or two and stops; a plain member has no roles and draws nothing.
 */
@Composable
fun RoleBadges(roles: List<com.mxdall.hush.core.RoleBadge>, max: Int = 2) {
    if (roles.isEmpty()) return
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        roles.take(max).forEach { role ->
            val tint = HushColor.accent(role.color, 1f)
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(9.dp))
                    .background(HushColor.accent(role.color, 0.16f))
                    .border(1.dp, HushColor.accent(role.color, 0.45f), RoundedCornerShape(9.dp))
                    .padding(horizontal = 8.dp, vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (role.emoji.isNotBlank()) {
                    Text(role.emoji, fontSize = 11.sp)
                    Spacer(Modifier.width(4.dp))
                }
                Text(
                    role.label.ifBlank { role.key },
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = tint
                )
            }
        }
    }
}
