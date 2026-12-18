package com.mxdall.hush.ui

import androidx.compose.foundation.layout.offset
import androidx.compose.ui.text.style.TextAlign
import com.mxdall.hush.core.HushDesign
import androidx.compose.foundation.layout.heightIn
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
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session
import com.mxdall.hush.core.Updater
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun YouScreen(session: Session) {
    val palette = HushTheme.current
    val clipboard = LocalClipboardManager.current
    val me = session.me
    var editing by remember { mutableStateOf(false) }

    if (editing) {
        EditProfileScreen(session) { editing = false }
        return
    }

    Column(
        Modifier
            .fillMaxSize()
            .background(palette.bg)
            .statusBarsPadding()
            .verticalScroll(rememberScrollState())
    ) {
        // the web's You tab (edge.css .pme): a 150dp banner, the 92dp avatar on top of its lower
        // edge, the name at 23sp light, the handle as a 9sp uppercase line, then the ghost button.
        Box(Modifier.fillMaxWidth().height(150.dp).background(palette.panel2)) {
            Box(Modifier.fillMaxWidth().height(1.dp).align(Alignment.BottomCenter).background(palette.line))
        }

        if (me != null) {
            Column(
                Modifier.fillMaxWidth().padding(horizontal = HushDesign.padList),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(Modifier.offset(y = (-46).dp)) {
                    Avatar(me, 92.dp)
                }
                Spacer(Modifier.height((-30).dp))
                Text(
                    me.name,
                    fontSize = 23.sp,
                    fontWeight = FontWeight.Light,
                    letterSpacing = (-0.02f).sp,
                    color = palette.text
                )
                if (me.handle.isNotEmpty()) {
                    Spacer(Modifier.height(9.dp))
                    Text(
                        me.handle,
                        fontSize = HushDesign.tCap,
                        letterSpacing = 0.22f.sp,
                        color = palette.muted2
                    )
                }
                if (!me.bio.isNullOrBlank()) {
                    Spacer(Modifier.height(12.dp))
                    Text(
                        me.bio!!,
                        fontSize = 13.sp,
                        lineHeight = 20.sp,
                        color = palette.muted,
                        textAlign = TextAlign.Center
                    )
                }
                Spacer(Modifier.height(24.dp))
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(44.dp)
                        .clip(RoundedCornerShape(22.dp))
                        .border(1.dp, palette.line2, RoundedCornerShape(22.dp))
                        .clickable { editing = true },
                    contentAlignment = Alignment.Center
                ) {
                    Text("edit profile", fontSize = 14.sp, color = palette.text)
                }
            }
        }

        Spacer(Modifier.height(24.dp))
        ErrorBanner(session.error) { session.error = null }

        Card {
            Column {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable { editing = true }
                        .padding(horizontal = 16.dp, vertical = 15.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        "Edit profile",
                        fontSize = 15.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                        modifier = Modifier.weight(1f)
                    )
                    Text("Open", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.accent)
                }
                Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable {
                            clipboard.setText(AnnotatedString(session.inviteLink()))
                        }
                        .padding(horizontal = 16.dp, vertical = 15.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(Modifier.weight(1f)) {
                        Text("Invite a friend", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                        Spacer(Modifier.height(2.dp))
                        Text(
                            "Tap to copy your invite link",
                            fontSize = 13.sp,
                            color = palette.muted
                        )
                    }
                    Text("Copy", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.accent)
                }
            }
        }

        Spacer(Modifier.height(14.dp))

        Card {
            Column(Modifier.padding(16.dp)) {
                Text("Theme", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                Spacer(Modifier.height(12.dp))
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
            }
        }

        Spacer(Modifier.height(14.dp))

        Card {
            Column {
                InfoRow("Connection", if (session.online) "Online" else "Offline")
                InfoRow("Version", com.mxdall.hush.BuildConfig.VERSION_NAME + " (native Android)")
                InfoRow(
                    "Network",
                    com.mxdall.hush.core.Api.requestCount.toString() + " requests · " +
                        (com.mxdall.hush.core.Api.bytesIn / 1024).toString() + " KB · last poll " +
                        session.lastTickMs + " ms"
                )
                CrashRow()
                UpdateSection()
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable { session.signOut() }
                        .padding(horizontal = 16.dp, vertical = 15.dp)
                ) {
                    Text("Sign out", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.danger)
                }
            }
        }

        Spacer(Modifier.height(30.dp))
    }
}

@Composable
private fun Card(content: @Composable () -> Unit) {
    val palette = HushTheme.current
    Column(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(palette.panel)
            .border(1.dp, palette.line, RoundedCornerShape(16.dp))
    ) {
        content()
    }
}

@Composable
private fun InfoRow(label: String, value: String) {
    val palette = HushTheme.current
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, fontSize = 14.5.sp, color = palette.text, modifier = Modifier.weight(1f))
        Text(value, fontSize = 13.5.sp, color = palette.muted)
    }
}

@Composable
private fun UpdateSection() {
    val palette = HushTheme.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var info by remember { mutableStateOf<Updater.Info?>(null) }
    var busy by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }

    fun runCheck() {
        if (busy != null) return
        scope.launch {
            busy = "Checking for updates..."
            note = null
            when (val found = withContext(Dispatchers.IO) { Updater.check() }) {
                is Updater.Result.Newer -> {
                    info = found.info
                    note = null
                }
                is Updater.Result.Current -> {
                    info = null
                    note = "You are on the newest build."
                }
                is Updater.Result.Failed -> {
                    info = null
                    note = "Could not check for updates: " + found.reason + ". Tap to try again."
                }
            }
            busy = null
        }
    }

    fun startInstall() {
        val target = info ?: return
        if (!Updater.canInstall(context)) {
            Updater.openInstallPermission(context)
            note = "Allow Hush to install apps, then tap Update again."
            return
        }
        scope.launch {
            busy = "Downloading ${target.versionName}..."
            note = null
            try {
                val file = withContext(Dispatchers.IO) { Updater.download(context, target) { } }
                busy = null
                Updater.install(context, file)
            } catch (t: Throwable) {
                busy = null
                note = t.message ?: "The download failed."
            }
        }
    }

    LaunchedEffect(Unit) { runCheck() }

    val current = info
    when {
        current != null -> {
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 13.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(Modifier.weight(1f)) {
                    Text(
                        "Update to " + current.versionName,
                        fontSize = 15.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text
                    )
                    Text(
                        busy ?: "A newer build is out.",
                        fontSize = 12.5.sp,
                        color = palette.muted2
                    )
                }
                Text(
                    if (busy == null) "Update" else "Working",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (busy == null) HushTheme.accent else palette.muted2,
                    modifier = Modifier
                        .clip(RoundedCornerShape(9.dp))
                        .clickable(enabled = busy == null) { startInstall() }
                        .padding(horizontal = 10.dp, vertical = 6.dp)
                )
            }
        }
        else -> {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { runCheck() }
                    .padding(horizontal = 16.dp, vertical = 13.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(Modifier.weight(1f)) {
                    Text("Check for updates", fontSize = 15.5.sp, color = palette.text)
                    note?.let { Text(it, fontSize = 12.5.sp, color = palette.muted2) }
                }
                if (busy != null) {
                    Text("Checking", fontSize = 13.sp, color = palette.muted2)
                }
            }
        }
    }
}

/** The last crash, if the app recorded one, so it can be copied and sent on. */
@Composable
private fun CrashRow() {
    val palette = HushTheme.current
    val clipboard = LocalClipboardManager.current
    var crash by remember { mutableStateOf<String?>(null) }
    var open by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        crash = com.mxdall.hush.core.Hush.session.lastCrash()
    }
    val text = crash ?: return
    Column {
        Row(
            Modifier
                .fillMaxWidth()
                .clickable { open = !open }
                .padding(horizontal = 16.dp, vertical = 13.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(Modifier.weight(1f)) {
                Text("Last crash", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.danger)
                Text(
                    text.lineSequence().take(2).joinToString(" · "),
                    fontSize = 11.5.sp,
                    color = palette.muted2,
                    maxLines = 2,
                    overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis
                )
            }
            Text(if (open) "Hide" else "Show", fontSize = 13.sp, color = palette.muted)
        }
        if (open) {
            Column(Modifier.padding(horizontal = 16.dp)) {
                Text(
                    text.take(4000),
                    fontSize = 10.5.sp,
                    color = palette.muted,
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 260.dp)
                        .verticalScroll(rememberScrollState())
                )
                Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        "Copy",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = HushTheme.accent,
                        modifier = Modifier.clickable { clipboard.setText(AnnotatedString(text)) }.padding(6.dp)
                    )
                    Text(
                        "Clear",
                        fontSize = 13.sp,
                        color = palette.muted,
                        modifier = Modifier
                            .clickable {
                                com.mxdall.hush.core.Hush.session.clearLastCrash()
                                crash = null
                            }
                            .padding(6.dp)
                    )
                }
            }
        }
    }
}
