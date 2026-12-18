package com.mxdall.hush.ui

import androidx.compose.ui.graphics.Color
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
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushColor
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Profile
import kotlinx.coroutines.launch
import com.mxdall.hush.core.Session

private val EMOJI_CHOICES = listOf(
    "\uD83D\uDE42", "\uD83C\uDF19", "\uD83D\uDD25", "\uD83C\uDF0A", "\uD83E\uDE90",
    "\uD83C\uDFB5", "\uD83D\uDEE0\uFE0F", "\uD83C\uDF1F", "\uD83E\uDD8B", "\uD83D\uDC7E",
    "\uD83C\uDF3F", "\u2604\uFE0F", "\uD83C\uDFAD", "\uD83E\uDDCA", "\uD83C\uDF08", "\uD83D\uDCAB"
)

private val ACCENT_CHOICES = listOf(
    "#ffb86b", "#6f7cff", "#7ee787", "#c084fc", "#57d4ff", "#ff8bd1",
    "#ff6b6b", "#ffd166", "#4ade80", "#f472b6", "#38bdf8", "#a78bfa"
)

@Composable
fun EditProfileScreen(session: Session, onBack: () -> Unit) {
    val palette = HushTheme.current
    val me: Profile? = session.me
    var display by remember { mutableStateOf(me?.display_name ?: "") }
    var emoji by remember { mutableStateOf(me?.emoji ?: "\uD83D\uDE42") }
    var accent by remember { mutableStateOf(me?.accent ?: "#ffb86b") }
    var bio by remember { mutableStateOf(me?.bio ?: "") }
    var pronouns by remember { mutableStateOf(me?.pronouns ?: "") }
    var link by remember { mutableStateOf(me?.link ?: "") }
    var ring by remember { mutableStateOf(me?.ring ?: "none") }
    var banner by remember { mutableStateOf(me?.banner_style?.takeIf { it.isNotBlank() } ?: "aurora") }
    var bannerUrl by remember { mutableStateOf(me?.banner_url?.takeIf { it.isNotBlank() }) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val context = androidx.compose.ui.platform.LocalContext.current
    val bannerPicker = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val bytes = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                if (bytes != null) {
                    bannerUrl = "uploading"
                    session.uploadBanner(bytes)
                }
            }
        }
    }
    val photoPicker = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val bytes = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                if (bytes != null) session.uploadAvatar(bytes)
            }
        }
    }

    Column(
        Modifier
            .fillMaxSize()
            .background(palette.bg)
            .statusBarsPadding()
            .imePadding()
    ) {
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = HushDesign.padList, top = 6.dp, bottom = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconAction(
                icon = HushIcons.Filled.ArrowBack,
                contentDescription = "Back",
                onClick = onBack
            )
            Spacer(Modifier.width(8.dp))
            Text(
                "edit profile",
                fontSize = HushDesign.tTitle,
                fontWeight = FontWeight.Medium,
                letterSpacing = HushDesign.titleTracking,
                color = palette.text
            )
            Spacer(Modifier.weight(1f))
            Box(
                Modifier
                    .clip(RoundedCornerShape(HushDesign.pillRadius))
                    .background(palette.acc)
                    .clickable {
                        session.saveProfile(
                            mapOf(
                                "display_name" to display.trim(),
                                "avatar_emoji" to emoji,
                                "accent" to accent,
                                "bio" to bio.trim(),
                                "pronouns" to pronouns.trim(),
                                "link" to link.trim(),
                                "ring" to ring,
                                "banner_style" to (if (bannerUrl == null) banner else null),
                                "banner_url" to (if (bannerUrl == "uploading") me?.banner_url else bannerUrl)
                            )
                        )
                        onBack()
                    }
                    .padding(horizontal = 15.dp, vertical = 8.dp)
            ) {
                Text(
                    "save",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.accInk
                )
            }
        }

        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            Column(Modifier.fillMaxWidth().padding(vertical = 14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Avatar(
                    Profile(
                        id = me?.id ?: "",
                        display_name = display,
                        avatar_emoji = emoji,
                        accent = accent,
                        ring = ring,
                        avatar_url = me?.avatar_url
                    ),
                    84.dp
                )
                Spacer(Modifier.height(10.dp))
                Text(
                    "Change photo",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = HushTheme.accent,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .clickable {
                            photoPicker.launch(
                                androidx.activity.result.PickVisualMediaRequest(
                                    androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia.ImageOnly
                                )
                            )
                        }
                        .padding(horizontal = 12.dp, vertical = 6.dp)
                )
            }

            FieldLabel("Avatar")
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                EMOJI_CHOICES.take(8).forEach { choice ->
                    EmojiChip(choice, choice == emoji) { emoji = choice }
                }
            }
            Spacer(Modifier.height(6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                EMOJI_CHOICES.drop(8).forEach { choice ->
                    EmojiChip(choice, choice == emoji) { emoji = choice }
                }
            }

            Spacer(Modifier.height(18.dp))
            FieldLabel("Accent")
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                ACCENT_CHOICES.take(6).forEach { hex ->
                    AccentChip(hex, hex == accent) { accent = hex }
                }
            }
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                ACCENT_CHOICES.drop(6).forEach { hex ->
                    AccentChip(hex, hex == accent) { accent = hex }
                }
            }

            Spacer(Modifier.height(18.dp))
            FieldLabel("Avatar ring")
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                listOf("none", "glow", "dash", "thick", "double").forEach { key ->
                    val on = key == ring
                    Box(
                        Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (on) HushTheme.accent.copy(alpha = 0.18f) else palette.panel)
                            .border(1.dp, if (on) HushTheme.accent else palette.line2, RoundedCornerShape(10.dp))
                            .clickable { ring = key }
                            .padding(horizontal = 11.dp, vertical = 7.dp)
                    ) {
                        Text(
                            key.replaceFirstChar { it.uppercase() },
                            fontSize = 12.sp,
                            color = if (on) palette.text else palette.muted
                        )
                    }
                }
            }

            session.profileSaveError?.let { message ->
                Spacer(Modifier.height(12.dp))
                Box(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(HushTheme.danger.copy(alpha = 0.16f))
                        .border(1.dp, HushTheme.danger.copy(alpha = 0.5f), RoundedCornerShape(12.dp))
                        .padding(12.dp)
                ) {
                    Text(message, fontSize = 12.5.sp, color = Color(0xFFFFC9C9))
                }
            }
            session.profileSaved.takeIf { it }?.let {
                Spacer(Modifier.height(12.dp))
                Text("Saved.", fontSize = 12.5.sp, color = HushTheme.accent)
            }

            Spacer(Modifier.height(18.dp))
            FieldLabel("Profile banner")
            // what the banner actually looks like, live
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(110.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(palette.panel)
                    .border(1.dp, palette.line2, RoundedCornerShape(14.dp))
            ) {
                if (bannerUrl != null && bannerUrl != "uploading") {
                    coil.compose.AsyncImage(
                        model = bannerUrl,
                        contentDescription = "Your banner",
                        modifier = Modifier.fillMaxSize(),
                        contentScale = androidx.compose.ui.layout.ContentScale.Crop
                    )
                } else {
                    BannerArt(key = banner, modifier = Modifier.fillMaxSize())
                }
                if (session.bannerUploading) {
                    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.45f)), contentAlignment = Alignment.Center) {
                        Text(
                            "Uploading " + (session.bannerUploadProgress * 100).toInt() + "%",
                            fontSize = 13.sp,
                            color = Color.White
                        )
                    }
                }
                session.bannerUploadError?.let { message ->
                    Box(
                        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Text("Upload failed: " + message, fontSize = 12.5.sp, color = Color(0xFFFF9A9A))
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                listOf("aurora", "sunset", "ocean", "forest", "candy", "mono").forEach { key ->
                    val on = key == banner && bannerUrl == null
                    Box(
                        Modifier
                            .size(42.dp)
                            .clip(RoundedCornerShape(11.dp))
                            .border(
                                if (on) 2.dp else 1.dp,
                                if (on) HushTheme.accent else palette.line2,
                                RoundedCornerShape(11.dp)
                            )
                            .clickable {
                                banner = key
                                bannerUrl = null
                            }
                    ) {
                        BannerArt(key = key, modifier = Modifier.fillMaxSize())
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    Modifier
                        .clip(RoundedCornerShape(11.dp))
                        .background(Color.White.copy(alpha = 0.07f))
                        .border(1.dp, palette.line2, RoundedCornerShape(11.dp))
                        .clickable {
                            bannerPicker.launch(
                                androidx.activity.result.PickVisualMediaRequest(
                                    androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia.ImageOnly
                                )
                            )
                        }
                        .padding(horizontal = 13.dp, vertical = 9.dp)
                ) {
                    Text("Upload a photo", fontSize = 13.sp, color = palette.text)
                }
                if (bannerUrl != null) {
                    Box(
                        Modifier
                            .clip(RoundedCornerShape(11.dp))
                            .background(Color.White.copy(alpha = 0.07f))
                            .border(1.dp, palette.line2, RoundedCornerShape(11.dp))
                            .clickable { bannerUrl = null }
                            .padding(horizontal = 13.dp, vertical = 9.dp)
                    ) {
                        Text("Remove photo", fontSize = 13.sp, color = palette.muted)
                    }
                }
            }

            Spacer(Modifier.height(18.dp))
            FieldLabel("Display name")
            HushField(display, { display = it }, "What friends see")
            Spacer(Modifier.height(14.dp))
            FieldLabel("Bio")
            HushField(bio, { bio = it }, "A line about you", singleLine = false)
            Spacer(Modifier.height(14.dp))
            FieldLabel("Pronouns")
            HushField(pronouns, { pronouns = it }, "he / him", keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next))
            Spacer(Modifier.height(14.dp))
            FieldLabel("Link")
            HushField(
                link,
                { link = it },
                "https://",
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Done)
            )
            Spacer(Modifier.height(28.dp))
        }
    }
}

@Composable
private fun EmojiChip(value: String, selected: Boolean, onClick: () -> Unit) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .size(38.dp)
            .clip(CircleShape)
            .background(if (selected) HushTheme.accent.copy(alpha = 0.22f) else palette.panel)
            .border(1.dp, if (selected) HushTheme.accent else palette.line2, CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(value, fontSize = 18.sp)
    }
}

@Composable
private fun AccentChip(hex: String, selected: Boolean, onClick: () -> Unit) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .size(34.dp)
            .clip(CircleShape)
            .background(HushColor.accent(hex))
            .border(if (selected) 2.dp else 1.dp, if (selected) palette.text else palette.line2, CircleShape)
            .clickable(onClick = onClick)
    )
}
