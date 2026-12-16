package com.mxdall.hush

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.browser.customtabs.CustomTabsIntent
import com.mxdall.hush.core.Api
import com.mxdall.hush.core.Hush
import com.mxdall.hush.ui.HushRoot

class MainActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        Hush.session.boot()
        handleAuthIntent(intent)
        handleOpenIntent(intent)
        setContent {
            HushRoot(
                onGoogle = { startGoogleSignIn() }
            )
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleAuthIntent(intent)
        handleOpenIntent(intent)
    }

    /** A message notification carries the peer it came from. */
    private fun handleOpenIntent(intent: Intent?) {
        val peer = intent?.getStringExtra("peer") ?: return
        if (peer.isBlank()) return
        Hush.session.pendingOpenPeer = peer
        intent.removeExtra("peer")
    }

    override fun onStart() {
        super.onStart()
        Hush.session.setForeground(true)
    }

    override fun onStop() {
        super.onStop()
        Hush.session.setForeground(false)
    }

    /**
     * Google sign-in runs in a Custom Tab against Supabase's own OAuth endpoint.
     * The implicit flow hands the session back in the URL fragment of
     * hush://auth-callback, exactly as the iOS client does.
     */
    private fun startGoogleSignIn() {
        Hush.session.beginGoogle()
        val url = Api.BASE + "/auth/v1/authorize?provider=google" +
            "&redirect_to=" + Uri.encode("hush://auth-callback") +
            "&flow_type=implicit"
        runCatching {
            CustomTabsIntent.Builder()
                .setShowTitle(false)
                .setUrlBarHidingEnabled(true)
                .build()
                .launchUrl(this, Uri.parse(url))
        }.onFailure {
            Hush.session.cancelGoogle()
            runCatching { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
        }
    }

    /** The redirect is data from outside: read the tokens out and nothing else. */
    private fun handleAuthIntent(intent: Intent?) {
        val data = intent?.data ?: return
        if (data.scheme != "hush") return
        val raw = data.fragment ?: data.query ?: return
        val fields = HashMap<String, String>()
        for (pair in raw.split("&")) {
            val parts = pair.split("=", limit = 2)
            if (parts.size == 2) {
                fields[parts[0]] = Uri.decode(parts[1])
            }
        }
        val access = fields["access_token"]
        val refresh = fields["refresh_token"]
        if (access.isNullOrBlank() || refresh.isNullOrBlank()) {
            val detail = fields["error_description"] ?: fields["error"]
            if (!detail.isNullOrBlank()) {
                Hush.session.cancelGoogle()
            }
            return
        }
        val expires = fields["expires_in"]?.toLongOrNull() ?: 3600L
        Hush.session.adoptGoogle(access, refresh, expires)
    }
}
