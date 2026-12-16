package com.mxdall.hush.ui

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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session

/** The settings sheet behind the gear in the chats header. */
@Composable
fun SettingsSheet(
    session: Session,
    onClose: () -> Unit,
    onOpenCalls: () -> Unit
) {
    val palette = HushTheme.current
    val statuses = listOf(
        "online" to "Online",
        "away" to "Away",
        "dnd" to "Do not disturb",
        "offline" to "Invisible"
    )

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable(onClick = onClose),
        contentAlignment = Alignment.BottomCenter
    ) {
        SheetEntrance {
        Column(
            Modifier
                .fillMaxWidth()
                .height(560.dp)
                .clip(RoundedCornerShape(topStart = 22.dp, topEnd = 22.dp))
                .background(palette.panel)
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(20.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column {
                    Kicker("Hush")
                    Spacer(Modifier.height(3.dp))
                    Text(
                        "Settings",
                        fontSize = 24.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-1).sp,
                        color = palette.text
                    )
                }
                Spacer(Modifier.weight(1f))
                Text(
                    "Done",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = HushTheme.accent,
                    modifier = Modifier
                        .clip(RoundedCornerShape(9.dp))
                        .clickable(onClick = onClose)
                        .padding(horizontal = 10.dp, vertical = 5.dp)
                )
            }

            Spacer(Modifier.height(18.dp))
            Label("Status")
            Row(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                statuses.forEach { (key, label) ->
                    val on = session.myStatus() == key
                    Box(
                        Modifier
                            .clip(RoundedCornerShape(11.dp))
                            .background(if (on) HushTheme.accent.copy(alpha = 0.2f) else palette.panel2)
                            .border(1.dp, if (on) HushTheme.accent else palette.line2, RoundedCornerShape(11.dp))
                            .clickable { session.setStatus(key) }
                            .padding(horizontal = 10.dp, vertical = 7.dp)
                    ) {
                        Text(label, fontSize = 12.sp, color = if (on) palette.text else palette.muted)
                    }
                }
            }

            Spacer(Modifier.height(18.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Show last seen", fontSize = 15.sp, color = palette.text)
                    Text(
                        "Friends see when you were last online",
                        fontSize = 12.5.sp,
                        color = palette.muted2
                    )
                }
                Switch(
                    checked = session.showLastSeen,
                    onCheckedChange = { session.applyShowLastSeen(it) },
                    colors = SwitchDefaults.colors(
                        checkedThumbColor = Color(0xFF111111),
                        checkedTrackColor = HushTheme.accent,
                        uncheckedTrackColor = palette.panel2
                    )
                )
            }

            Spacer(Modifier.height(18.dp))
            Label("Theme")
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                HushTheme.defs.chunked(4).forEach { row ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        row.forEach { def ->
                            val selected = def.key == session.theme
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                modifier = Modifier
                                    .width(66.dp)
                                    .clickable { session.applyTheme(def.key) }
                            ) {
                                Box(
                                    Modifier
                                        .size(44.dp)
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(HushTheme.palette(def.key).bg)
                                        .border(
                                            if (selected) 2.dp else 1.dp,
                                            if (selected) HushTheme.accent else palette.line2,
                                            RoundedCornerShape(12.dp)
                                        )
                                ) {
                                    Box(
                                        Modifier
                                            .align(Alignment.BottomEnd)
                                            .padding(7.dp)
                                            .size(12.dp)
                                            .clip(CircleShape)
                                            .background(HushTheme.palette(def.key).panel2)
                                    )
                                }
                                Spacer(Modifier.height(4.dp))
                                Text(
                                    def.label,
                                    fontSize = 10.5.sp,
                                    color = if (selected) palette.text else palette.muted2
                                )
                            }
                        }
                    }
                }
            }

            Spacer(Modifier.height(20.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(13.dp))
                    .background(palette.panel2)
                    .clickable(onClick = onOpenCalls)
                    .padding(horizontal = 14.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Recent calls", fontSize = 14.5.sp, color = palette.text, modifier = Modifier.weight(1f))
                Text("Open", fontSize = 13.sp, color = HushTheme.accent)
            }

            Spacer(Modifier.height(10.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(13.dp))
                    .background(palette.panel2)
                    .clickable { session.signOut() }
                    .padding(horizontal = 14.dp, vertical = 14.dp)
            ) {
                Text("Sign out", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.danger)
            }

            Spacer(Modifier.height(24.dp))
        }
        }
    }
}

@Composable
private fun Label(text: String) {
    Text(
        text = text.uppercase(),
        fontSize = 11.5.sp,
        fontWeight = FontWeight.SemiBold,
        color = HushTheme.current.muted2,
        letterSpacing = 0.6.sp,
        modifier = Modifier.padding(bottom = 9.dp)
    )
}
