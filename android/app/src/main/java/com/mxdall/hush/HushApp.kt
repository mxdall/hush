package com.mxdall.hush

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.disk.DiskCache
import coil.memory.MemoryCache
import com.mxdall.hush.core.Hush
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

class HushApp : Application(), ImageLoaderFactory {

    /**
     * One image loader for the whole app with an explicit memory and disk cache. Avatars and
     * media are small and repeated constantly in the lists, so they should come from memory the
     * second time rather than being downloaded and decoded again on a slow phone.
     */
    override fun newImageLoader(): ImageLoader = ImageLoader.Builder(this)
        .memoryCache {
            MemoryCache.Builder(this)
                .maxSizePercent(0.20)
                .build()
        }
        .diskCache {
            DiskCache.Builder()
                .directory(cacheDir.resolve("image_cache"))
                .maxSizeBytes(64L * 1024 * 1024)
                .build()
        }
        .crossfade(false)
        .build()


    override fun onCreate() {
        super.onCreate()
        installCrashRecorder()
        Hush.attach(this)
    }

    /**
     * Records the last crash to a file before the process dies, so a "keeps stopping" report can
     * be turned into a real stack trace from the app itself instead of a guess. The You tab reads
     * this file and can copy it.
     */
    private fun installCrashRecorder() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            runCatching {
                val trace = StringWriter().also { sw ->
                    PrintWriter(sw).use { pw ->
                        pw.println("thread: " + thread.name)
                        pw.println("version: " + BuildConfig.VERSION_NAME + " (" + BuildConfig.VERSION_CODE + ")")
                        pw.println("when: " + java.text.SimpleDateFormat("yyyy-MM-dd HH:mm:ss", java.util.Locale.US)
                            .format(java.util.Date()))
                        error.printStackTrace(pw)
                    }
                }.toString()
                File(filesDir, "last-crash.txt").writeText(trace.take(20_000))
            }
            previous?.uncaughtException(thread, error)
        }
    }
}
