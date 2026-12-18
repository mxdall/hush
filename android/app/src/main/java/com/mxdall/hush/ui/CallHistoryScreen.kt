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
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session

@Composable
fun CallHistoryScreen(session: Session, onBack: () -> Unit) {
    val palette = HushTheme.current

    LaunchedEffect(Unit) { session.loadCallHistory() }

    Column(Modifier.fillMaxSize().background(palette.bg).statusBarsPadding()) {
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = HushDesign.padList, top = 6.dp, bottom = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconAction(
                icon = WebIcons.back,
                contentDescription = "Back",
                onClick = onBack
            )
            Spacer(Modifier.width(8.dp))
            Text(
                "calls",
                fontSize = HushDesign.tTitle,
                fontWeight = FontWeight.Medium,
                letterSpacing = HushDesign.titleTracking,
                color = palette.text
            )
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
                                missed -> HushIcons.Filled.CallMissed
                                row.kind == "video" -> WebIcons.video
                                else -> WebIcons.call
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
