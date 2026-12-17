package com.mxdall.hush.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.mxdall.hush.core.HushTheme

/** The web's CHAT_BGS list, in the same order, with the same keys. */
data class ChatBg(val key: String, val label: String)

val CHAT_BGS = listOf(
    ChatBg("", "Default"),
    ChatBg("dusk", "Dusk"),
    ChatBg("mint", "Mint"),
    ChatBg("sand", "Sand"),
    ChatBg("rose", "Rose"),
    ChatBg("midnight", "Midnight"),
    ChatBg("aurora", "Aurora"),
    ChatBg("sunset", "Sunset"),
    ChatBg("ocean", "Ocean"),
    ChatBg("forest", "Forest"),
    ChatBg("candy", "Candy"),
    ChatBg("mono", "Mono"),
    ChatBg("stripes", "Stripes"),
    ChatBg("dots", "Dots"),
    ChatBg("grid", "Grid"),
    ChatBg("waves", "Waves"),
    ChatBg("mesh", "Mesh"),
    ChatBg("confetti", "Confetti")
)

private fun gradientFor(key: String): List<Color> = when (key) {
    "dusk" -> listOf(Color(0xFF241E38), Color(0xFF0B0B12))
    "mint" -> listOf(Color(0xFF12332A), Color(0xFF071410))
    "sand" -> listOf(Color(0xFF33281B), Color(0xFF14100B))
    "rose" -> listOf(Color(0xFF331A26), Color(0xFF140A10))
    "midnight" -> listOf(Color(0xFF0E1830), Color(0xFF05070D))
    "aurora" -> listOf(Color(0xFF123038), Color(0xFF0A1A20))
    "sunset" -> listOf(Color(0xFF361A12), Color(0xFF150B08))
    "ocean" -> listOf(Color(0xFF0A1B2C), Color(0xFF04080E))
    "forest" -> listOf(Color(0xFF0E2418), Color(0xFF050D08))
    "candy" -> listOf(Color(0xFF2C1636), Color(0xFF0F0814))
    "mono" -> listOf(Color(0xFF161616), Color(0xFF000000))
    "stripes", "dots", "grid", "waves", "mesh", "confetti" ->
        listOf(Color(0xFF1A1A26), Color(0xFF0A0A12))
    else -> listOf(Color.Transparent, Color.Transparent)
}

/** The background behind a thread: gradient, pattern, or an uploaded photo. */
@Composable
fun ChatBackground(theme: String, modifier: Modifier = Modifier) {
    if (theme.isEmpty()) return
    if (theme.startsWith("img:")) {
        Box(modifier.fillMaxSize()) {
            AsyncImage(
                model = theme.removePrefix("img:"),
                contentDescription = null,
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Crop,
                alpha = 0.55f
            )
        }
        return
    }
    val colors = gradientFor(theme)
    Box(
        modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(colors))
    ) {
        if (theme in setOf("stripes", "dots", "grid", "waves", "mesh", "confetti", "aurora")) {
            Canvas(Modifier.fillMaxSize()) { drawPattern(theme) }
        }
    }
}

private fun DrawScope.drawPattern(key: String) {
    val ink = Color.White.copy(alpha = 0.045f)
    when (key) {
        "stripes" -> {
            var x = -size.height
            while (x < size.width) {
                drawLine(ink, Offset(x, 0f), Offset(x + size.height, size.height), strokeWidth = 14f)
                x += 44f
            }
        }

        "dots" -> {
            var y = 18f
            while (y < size.height) {
                var x = 18f
                while (x < size.width) {
                    drawCircle(ink, radius = 3.2f, center = Offset(x, y))
                    x += 34f
                }
                y += 34f
            }
        }

        "grid" -> {
            var x = 0f
            while (x < size.width) {
                drawLine(ink, Offset(x, 0f), Offset(x, size.height), strokeWidth = 1f)
                x += 36f
            }
            var y = 0f
            while (y < size.height) {
                drawLine(ink, Offset(0f, y), Offset(size.width, y), strokeWidth = 1f)
                y += 36f
            }
        }

        "waves" -> {
            var y = 40f
            while (y < size.height) {
                val path = Path()
                path.moveTo(0f, y)
                var x = 0f
                while (x < size.width) {
                    path.quadraticBezierTo(x + size.width / 12f, y - 16f, x + size.width / 6f, y)
                    x += size.width / 6f
                }
                drawPath(path, ink, style = androidx.compose.ui.graphics.drawscope.Stroke(width = 2f))
                y += 70f
            }
        }

        "mesh" -> {
            drawCircle(Color(0x22FFB86B), radius = size.width * 0.45f, center = Offset(size.width * 0.15f, size.height * 0.12f))
            drawCircle(Color(0x226F7CFF), radius = size.width * 0.5f, center = Offset(size.width * 0.9f, size.height * 0.5f))
            drawCircle(Color(0x227EE787), radius = size.width * 0.4f, center = Offset(size.width * 0.3f, size.height * 0.9f))
        }

        "confetti" -> {
            val palette = listOf(
                Color(0x33FFB86B), Color(0x336F7CFF), Color(0x337EE787), Color(0x33FF8BD1)
            )
            var seed = 7
            var i = 0
            while (i < 90) {
                seed = (seed * 1103515245 + 12345) and 0x7FFFFFFF
                val x = (seed % 1000) / 1000f * size.width
                seed = (seed * 1103515245 + 12345) and 0x7FFFFFFF
                val y = (seed % 1000) / 1000f * size.height
                drawRect(
                    color = palette[i % palette.size],
                    topLeft = Offset(x, y),
                    size = Size(5f, 9f)
                )
                i += 1
            }
        }

        "aurora" -> {
            drawCircle(Color(0x226F7CFF), radius = size.width * 0.6f, center = Offset(size.width * 0.7f, size.height * 0.2f))
            drawCircle(Color(0x227EE787), radius = size.width * 0.5f, center = Offset(size.width * 0.2f, size.height * 0.75f))
        }
    }
}

@Composable
fun BackgroundSheet(
    current: String,
    onPick: (String) -> Unit,
    onPickPhoto: () -> Unit,
    onDismiss: () -> Unit
) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.5f))
            .clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(topStart = 22.dp, topEnd = 22.dp))
                .background(palette.panel)
                .border(1.dp, palette.line2, RoundedCornerShape(topStart = 22.dp, topEnd = 22.dp))
                .padding(top = 16.dp, bottom = 22.dp)
        ) {
            Text(
                text = "Chat background",
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
                modifier = Modifier.padding(horizontal = 20.dp)
            )
            Spacer(Modifier.height(14.dp))
            LazyVerticalGrid(
                columns = GridCells.Fixed(4),
                modifier = Modifier.height(260.dp).padding(horizontal = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                items(CHAT_BGS) { bg ->
                    val selected = bg.key == current
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(
                            modifier = Modifier
                                .size(62.dp)
                                .clip(RoundedCornerShape(13.dp))
                                .border(
                                    if (selected) 2.dp else 1.dp,
                                    if (selected) HushTheme.accent else palette.line2,
                                    RoundedCornerShape(13.dp)
                                )
                                .clickable { onPick(bg.key) }
                        ) {
                            if (bg.key.isEmpty()) {
                                Box(Modifier.fillMaxSize().background(palette.bg2))
                            } else {
                                ChatBackground(bg.key, Modifier)
                            }
                        }
                        Spacer(Modifier.height(4.dp))
                        Text(
                            bg.label,
                            fontSize = 10.5.sp,
                            color = if (selected) palette.text else palette.muted2
                        )
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp)
                    .clip(RoundedCornerShape(13.dp))
                    .background(palette.panel2)
                    .clickable { onPickPhoto() }
                    .padding(horizontal = 14.dp, vertical = 13.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Choose a photo", fontSize = 14.5.sp, color = palette.text)
                Spacer(Modifier.width(8.dp))
                if (current.startsWith("img:")) {
                    Text("· in use", fontSize = 13.sp, color = HushTheme.accent)
                }
            }
        }
    }
}

/**
 * The profile banner, drawn with the exact gradients the web build uses for the same preset
 * (.pcard-banner.style-<key> in style.css). The chat-background presets are deliberately dark;
 * a banner is not, and using them here is why a preset banner looked like an empty panel.
 */
@Composable
fun BannerArt(key: String?, modifier: Modifier = Modifier) {
    val colors = when (key) {
        "sunset" -> listOf(Color(0xFFFF7A59), Color(0xFFFFB86B), Color(0xFFC04F8A))
        "ocean" -> listOf(Color(0xFF0B3B63), Color(0xFF1F7FA8), Color(0xFF46D3C2))
        "forest" -> listOf(Color(0xFF1D4D33), Color(0xFF2F8F5B), Color(0xFFA8D36B))
        "candy" -> listOf(Color(0xFFFF5FA2), Color(0xFFC86BFF), Color(0xFF6B9BFF))
        "mono" -> listOf(Color(0xFF2A2A33), Color(0xFF4A4A58), Color(0xFF1A1A20))
        else -> listOf(Color(0xFF5B3FA8), Color(0xFF2B7BD6), Color(0xFF31C7A8))
    }
    Box(
        modifier
            .fillMaxSize()
            .background(
                Brush.linearGradient(
                    colors = colors,
                    start = androidx.compose.ui.geometry.Offset.Zero,
                    end = androidx.compose.ui.geometry.Offset(900f, 420f)
                )
            )
    )
}
