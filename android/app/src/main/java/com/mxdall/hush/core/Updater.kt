package com.mxdall.hush.core

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.mxdall.hush.BuildConfig
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * In-app update check. The published manifest is read on every check and the apkUrl is taken
 * from it verbatim - the release asset name changes with each build, so it is never built from
 * the version string here.
 */
object Updater {
    const val MANIFEST_URL = "https://github.com/mxdall/hush/releases/download/android/android.json"
    private const val AUTHORITY_SUFFIX = ".updates"

    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .cache(null) // a release manifest must never be served from a cache
        .build()

    data class Info(val versionCode: Int, val versionName: String, val apkUrl: String)

    /** What a check produced: a newer build, nothing newer, or a failure worth showing. */
    sealed class Result {
        data class Newer(val info: Info) : Result()
        object Current : Result()
        data class Failed(val reason: String) : Result()
    }

    /**
     * Reads the published manifest. Never cached: a cache-busting query plus no-store headers,
     * and the response is checked for a usable versionCode rather than assumed. A failure is
     * reported as a failure - it used to come back as "no newer build", which claimed the app
     * was up to date when the fetch had simply not worked.
     */
    fun check(): Result {
        return try {
            val req = Request.Builder()
                .url(MANIFEST_URL + "?t=" + System.currentTimeMillis())
                .header("Cache-Control", "no-cache, no-store, max-age=0")
                .header("Pragma", "no-cache")
                .header("Accept", "application/json")
                .build()
            client.newCall(req).execute().use { res ->
                if (!res.isSuccessful) return Result.Failed("the server answered HTTP " + res.code)
                val body = res.body?.string().orEmpty()
                if (body.isBlank()) return Result.Failed("the manifest was empty")
                val o = try {
                    JSONObject(body)
                } catch (t: Throwable) {
                    return Result.Failed("the manifest could not be read")
                }
                val vc = o.optInt("versionCode", -1)
                val vn = o.optString("versionName", "")
                val url = o.optString("apkUrl", "")
                if (vc < 0) return Result.Failed("the manifest has no versionCode")
                if (url.isBlank()) return Result.Failed("the manifest has no download link")
                if (vc > BuildConfig.VERSION_CODE) Result.Newer(Info(vc, vn, url)) else Result.Current
            }
        } catch (t: Throwable) {
            Result.Failed(t.message?.take(80) ?: "the check did not go through")
        }
    }

    fun apkFile(context: Context, info: Info): File {
        val dir = File(context.filesDir, "updates")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, "Hush-${info.versionCode}.apk")
    }

    /** Downloads the APK next to the app's files and reports 0..1 as it goes. */
    fun download(context: Context, info: Info, onProgress: (Float) -> Unit): File {
        val target = apkFile(context, info)
        val tmp = File(target.path + ".part")
        val req = Request.Builder().url(info.apkUrl).header("Cache-Control", "no-cache").build()
        client.newCall(req).execute().use { res ->
            if (!res.isSuccessful) throw IllegalStateException("Download failed: HTTP ${res.code}")
            val body = res.body ?: throw IllegalStateException("Download failed: empty response")
            val total = body.contentLength()
            body.byteStream().use { input ->
                tmp.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    var done = 0L
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        out.write(buf, 0, n)
                        done += n
                        if (total > 0) onProgress((done.toFloat() / total).coerceIn(0f, 1f))
                    }
                }
            }
        }
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) throw IllegalStateException("Could not save the download")
        onProgress(1f)
        return target
    }

    fun canInstall(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls()

    fun openInstallPermission(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            context.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + context.packageName))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (t: Throwable) {
            // some panels have no such screen; the installer prompt is the fallback
        }
    }

    /** Hands the downloaded file to the system installer. */
    fun install(context: Context, file: File) {
        val uri: Uri = FileProvider.getUriForFile(context, context.packageName + AUTHORITY_SUFFIX, file)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        context.startActivity(intent)
    }
}
