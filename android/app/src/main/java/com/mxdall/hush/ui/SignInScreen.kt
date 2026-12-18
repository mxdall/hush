package com.mxdall.hush.ui

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushColor
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session

private enum class AuthMode { SignIn, SignUp }

@Composable
fun SignInScreen(session: Session, onGoogle: () -> Unit) {
    var mode by remember { mutableStateOf(AuthMode.SignIn) }
    var username by remember { mutableStateOf("") }
    var display by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    val palette = HushTheme.current

    fun submit() {
        if (mode == AuthMode.SignIn) {
            session.signIn(username, password)
        } else {
            session.signUp(username, display, password)
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.bg)
    ) {
        // the light rays behind the mark
        Spotlight(
            modifier = Modifier
                .fillMaxWidth()
                .height(520.dp),
            tint = Color.White,
            intensity = 0.11f
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp)
                .padding(top = 48.dp, bottom = 40.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center
        ) {
            Column(
                modifier = Modifier.widthIn(max = 420.dp).fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                // the web's .ttl: a small glyph and the word at 22sp light, then a 13sp grey line
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        imageVector = WebIcons.plane,
                        contentDescription = null,
                        tint = palette.muted,
                        modifier = Modifier.size(15.dp)
                    )
                    Spacer(Modifier.width(9.dp))
                    Text(
                        text = "hush",
                        fontSize = 22.sp,
                        fontWeight = FontWeight.Light,
                        color = palette.text,
                        letterSpacing = (-0.015f).sp
                    )
                }
                Spacer(Modifier.height(10.dp))
                Text(
                    text = "Quiet messages, kept for good.",
                    fontSize = 13.sp,
                    lineHeight = 20.sp,
                    color = palette.muted
                )
                Spacer(Modifier.height(30.dp))

                GoogleButton(enabled = !session.busy) {
                    session.error = null
                    onGoogle()
                }

                if (session.googlePending && session.busy) {
                    Spacer(Modifier.height(10.dp))
                    Text(
                        text = "Finishing Google sign-in…",
                        fontSize = 13.sp,
                        color = palette.muted,
                        textAlign = TextAlign.Center
                    )
                }

                Spacer(Modifier.height(20.dp))

                ErrorBanner(session.error) { session.error = null }

                GlassCard(Modifier.fillMaxWidth(), radius = 22.dp) {
                Column(Modifier.fillMaxWidth().padding(16.dp)) {
                    FieldLabel("Username")
                    HushField(
                        value = username,
                        onValueChange = { username = it.trim().lowercase() },
                        placeholder = "yourname",
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Ascii,
                            imeAction = if (mode == AuthMode.SignUp) ImeAction.Next else ImeAction.Next
                        )
                    )

                    if (mode == AuthMode.SignUp) {
                        Spacer(Modifier.height(15.dp))
                        FieldLabel("Display name")
                        HushField(
                            value = display,
                            onValueChange = { display = it },
                            placeholder = "What friends see",
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next)
                        )
                    }

                    Spacer(Modifier.height(15.dp))
                    FieldLabel("Password")
                    HushField(
                        value = password,
                        onValueChange = { password = it },
                        placeholder = "At least 8 characters",
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Password,
                            imeAction = ImeAction.Done
                        ),
                        keyboardActions = KeyboardActions(onDone = { submit() }),
                        visualTransformation = PasswordVisualTransformation()
                    )

                    Spacer(Modifier.height(22.dp))
                    PrimaryButton(
                        text = if (mode == AuthMode.SignIn) "Sign in" else "Create account",
                        enabled = !session.busy
                    ) { submit() }
                }
                }

                Spacer(Modifier.height(18.dp))
                Text(
                    text = if (mode == AuthMode.SignIn) {
                        "New here? Create an account"
                    } else {
                        "Already have an account? Sign in"
                    },
                    fontSize = 12.sp,
                    color = palette.muted,
                    modifier = Modifier
                        .clickable {
                            session.error = null
                            mode = if (mode == AuthMode.SignIn) AuthMode.SignUp else AuthMode.SignIn
                        }
                        .padding(8.dp)
                )
            }
        }
    }
}
