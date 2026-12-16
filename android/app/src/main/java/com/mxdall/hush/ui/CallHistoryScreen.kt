package com.mxdall.hush.ui

import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.CallMissed
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushDate
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session

@Composable
fun CallHistoryScreen(session: Session, onBack: () -> Unit) {
    val palette = HushTheme.current

    LaunchedEffect(Unit) { session.loadCallHistory() }

    Column(Modifier.fillMaxSize().background(palette.bg).statusBarsPadding()) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            CircleIconButton(
                icon = Icons.AutoMirrored.Filled.ArrowBack,
                contentDescription = "Back",
                iconSize = 20.dp,
                onClick = onBack
            )
            Spacer(Modifier.width(12.dp))
            Text("Recent calls", fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
        }

        if (session.callHistory.isEmpty()) {
            EmptyNote(
                title = "No calls yet",
                detail = "Calls you make and receive show up here."
            )
            return@Column
        }

        LazyColumn(Modifier.fillMaxSize()) {
            items(session.callHistory, key = { it.id }) { row ->
                val mine = row.caller == session.me?.id
                val other = if (mine) row.callee else row.caller
                val profile = session.profileFor(other)
                val missed = !mine && (row.status == "declined" || row.status == "missed")
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable { other?.let { session.startCall(it, row.kind == "video") } }
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Avatar(profile, 46.dp)
                    Spacer(Modifier.width(13.dp))
                    Column(Modifier.weight(1f)) {
                        Text(
                            profile.name,
                            fontSize = 15.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if (missed) HushTheme.danger else palette.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = listOf(
                                if (mine) "Outgoing" else "Incoming",
                                if (row.kind == "video") "video" else "voice",
                                row.status ?: ""
                            ).filter { it.isNotEmpty() }.joinToString(" · "),
                            fontSize = 12.5.sp,
                            color = palette.muted
                        )
                    }
                    Text(
                        HushDate.short(row.created_at, HushDate.twelveHour),
                        fontSize = 12.sp,
                        color = palette.muted2
                    )
                    Spacer(Modifier.width(10.dp))
                    Box(
                        Modifier
                            .size(36.dp)
                            .clip(CircleShape)
                            .background(palette.panel),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = when {
                                missed -> Icons.Filled.CallMissed
                                row.kind == "video" -> Icons.Filled.Videocam
                                else -> Icons.Filled.Call
                            },
                            contentDescription = null,
                            tint = if (missed) HushTheme.danger else palette.text,
                            modifier = Modifier.size(17.dp)
                        )
                    }
                }
            }
            item { Spacer(Modifier.height(20.dp)) }
        }
    }
}
