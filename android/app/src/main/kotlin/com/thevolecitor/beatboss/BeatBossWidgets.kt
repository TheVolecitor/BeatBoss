package com.thevolecitor.beatboss

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.view.KeyEvent
import android.widget.RemoteViews
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

object BeatBossWidgetManager {
    private const val PREFS_NAME = "beatboss_widget_prefs"
    private const val KEY_TITLE = "title"
    private const val KEY_ARTIST = "artist"
    private const val KEY_ALBUM = "album"
    private const val KEY_ART_URL = "art_url"
    private const val KEY_ART_PATH = "art_path"
    private const val KEY_IS_PLAYING = "is_playing"
    private const val KEY_PROGRESS = "progress"

    private val executor = Executors.newSingleThreadExecutor()

    fun updateFromFlutter(
        context: Context,
        title: String?,
        artist: String?,
        album: String?,
        artUrl: String?,
        isPlaying: Boolean,
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val prevArtUrl = prefs.getString(KEY_ART_URL, null)
        val prevArtPath = prefs.getString(KEY_ART_PATH, null)

        val editor = prefs.edit()
            .putString(KEY_TITLE, title?.takeIf { it.isNotBlank() } ?: "BeatBoss")
            .putString(KEY_ARTIST, artist?.takeIf { it.isNotBlank() } ?: "Tap to play music")
            .putString(KEY_ALBUM, album ?: "")
            .putBoolean(KEY_IS_PLAYING, isPlaying)

        val normalizedArt = artUrl?.trim().orEmpty()
        val artChanged = normalizedArt != prevArtUrl
        if (artChanged) {
            editor.putString(KEY_ART_URL, normalizedArt)
            if (normalizedArt.isEmpty()) {
                editor.remove(KEY_ART_PATH)
            }
        }
        editor.apply()

        refreshAllWidgets(context)

        if (artChanged && normalizedArt.isNotEmpty()) {
            executor.execute {
                val cachedPath = downloadOrCopyArt(context, normalizedArt)
                if (cachedPath != null) {
                    prefs.edit().putString(KEY_ART_PATH, cachedPath).apply()
                    refreshAllWidgets(context)
                } else if (prevArtPath != null) {
                    prefs.edit().remove(KEY_ART_PATH).apply()
                    refreshAllWidgets(context)
                }
            }
        }
    }

    private fun downloadOrCopyArt(context: Context, artUrl: String): String? {
        return try {
            val outFile = File(context.cacheDir, "beatboss_widget_art.jpg")
            if (artUrl.startsWith("http://") || artUrl.startsWith("https://")) {
                val conn = (URL(artUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 6000
                    readTimeout = 6000
                    setRequestProperty("User-Agent", "BeatBoss/1.0")
                }
                conn.inputStream.use { input ->
                    val bytes = input.readBytes()
                    if (bytes.isNotEmpty()) {
                        outFile.writeBytes(bytes)
                        return outFile.absolutePath
                    }
                }
                null
            } else {
                val localPath = artUrl.removePrefix("file://")
                val src = File(localPath)
                if (src.exists() && src.length() > 0) src.absolutePath else null
            }
        } catch (_: Exception) {
            null
        }
    }

    fun updateProgressFromFlutter(context: Context, progress: Int) {
        val clamped = progress.coerceIn(0, 1000)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putInt(KEY_PROGRESS, clamped).apply()

        val manager = AppWidgetManager.getInstance(context)
        val providers = listOf(
            BeatBossSmallWidgetProvider::class.java to R.layout.widget_small,
            BeatBossSquareWidgetProvider::class.java to R.layout.widget_square,
            BeatBossMediumWidgetProvider::class.java to R.layout.widget_medium,
            BeatBossLargeWidgetProvider::class.java to R.layout.widget_large,
        )
        for ((cls, layoutRes) in providers) {
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) continue
            val views = RemoteViews(context.packageName, layoutRes)
            views.setProgressBar(R.id.widget_progress, 1000, clamped, false)
            manager.partiallyUpdateAppWidget(ids, views)
        }
    }

    fun refreshAllWidgets(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val providers = listOf(
            BeatBossSmallWidgetProvider::class.java to R.layout.widget_small,
            BeatBossSquareWidgetProvider::class.java to R.layout.widget_square,
            BeatBossMediumWidgetProvider::class.java to R.layout.widget_medium,
            BeatBossLargeWidgetProvider::class.java to R.layout.widget_large,
        )
        for ((cls, layoutRes) in providers) {
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            for (id in ids) {
                updateWidget(context, manager, id, layoutRes)
            }
        }
    }

    fun updateWidget(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        layoutRes: Int,
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val title = prefs.getString(KEY_TITLE, "BeatBoss") ?: "BeatBoss"
        val artist = prefs.getString(KEY_ARTIST, "Tap to play music") ?: "Tap to play music"
        val album = prefs.getString(KEY_ALBUM, "") ?: ""
        val artPath = prefs.getString(KEY_ART_PATH, null)
        val isPlaying = prefs.getBoolean(KEY_IS_PLAYING, false)
        val progress = prefs.getInt(KEY_PROGRESS, 0).coerceIn(0, 1000)

        val views = RemoteViews(context.packageName, layoutRes)
        views.setTextViewText(R.id.widget_title, title)
        views.setTextViewText(R.id.widget_artist, artist)
        views.setProgressBar(R.id.widget_progress, 1000, progress, false)
        if (layoutRes == R.layout.widget_medium || layoutRes == R.layout.widget_large) {
            views.setTextViewText(R.id.widget_album, album)
        }
        views.setImageViewResource(
            R.id.widget_btn_play,
            if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
        )

        val bitmap = loadRoundedBitmap(artPath, 512, 28f)
        if (bitmap != null) {
            views.setImageViewBitmap(R.id.widget_art, bitmap)
        } else {
            views.setImageViewResource(R.id.widget_art, R.drawable.ic_widget_music_note)
        }

        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
        if (launchIntent != null) {
            val openPending = PendingIntent.getActivity(
                context,
                appWidgetId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or mutableOrImmutableFlag(),
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPending)
        }

        views.setOnClickPendingIntent(
            R.id.widget_btn_prev,
            mediaButtonPendingIntent(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS, 101),
        )
        views.setOnClickPendingIntent(
            R.id.widget_btn_play,
            mediaButtonPendingIntent(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, 102),
        )
        views.setOnClickPendingIntent(
            R.id.widget_btn_next,
            mediaButtonPendingIntent(context, KeyEvent.KEYCODE_MEDIA_NEXT, 103),
        )

        manager.updateAppWidget(appWidgetId, views)
    }

    private fun mediaButtonPendingIntent(
        context: Context,
        keyCode: Int,
        requestCode: Int,
    ): PendingIntent {
        val command = when (keyCode) {
            KeyEvent.KEYCODE_MEDIA_PREVIOUS -> "previous"
            KeyEvent.KEYCODE_MEDIA_NEXT -> "next"
            else -> "play_pause"
        }
        val intent = Intent("com.beatboss.app.WIDGET_ACTION").apply {
            setPackage(context.packageName)
            putExtra("command", command)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or mutableOrImmutableFlag(),
        )
    }

    private fun mutableOrImmutableFlag(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0

    fun requestPinWidget(context: Context, size: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return false

        val cls = when (size) {
            "small" -> BeatBossSmallWidgetProvider::class.java
            "square" -> BeatBossSquareWidgetProvider::class.java
            "large" -> BeatBossLargeWidgetProvider::class.java
            else -> BeatBossMediumWidgetProvider::class.java
        }
        return manager.requestPinAppWidget(ComponentName(context, cls), null, null)
    }

    private fun loadRoundedBitmap(path: String?, targetPx: Int, radiusPx: Float): Bitmap? {
        if (path.isNullOrBlank()) return null
        val file = File(path)
        if (!file.exists()) return null
        return try {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, opts)
            if (opts.outWidth <= 0 || opts.outHeight <= 0) return null

            var sample = 1
            while (opts.outWidth / sample > targetPx * 2 && opts.outHeight / sample > targetPx * 2) {
                sample *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
            val raw = BitmapFactory.decodeFile(path, decodeOpts) ?: return null
            val scaled = Bitmap.createScaledBitmap(raw, targetPx, targetPx, true)
            if (scaled != raw) raw.recycle()

            val out = Bitmap.createBitmap(targetPx, targetPx, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            }
            canvas.drawRoundRect(
                RectF(0f, 0f, targetPx.toFloat(), targetPx.toFloat()),
                radiusPx,
                radiusPx,
                paint,
            )
            scaled.recycle()
            out
        } catch (_: Exception) {
            null
        }
    }
}

abstract class BaseBeatBossWidgetProvider(private val layoutRes: Int) : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            BeatBossWidgetManager.updateWidget(context, appWidgetManager, appWidgetId, layoutRes)
        }
    }
}

class BeatBossSmallWidgetProvider :
    BaseBeatBossWidgetProvider(R.layout.widget_small)

class BeatBossSquareWidgetProvider :
    BaseBeatBossWidgetProvider(R.layout.widget_square)

class BeatBossMediumWidgetProvider :
    BaseBeatBossWidgetProvider(R.layout.widget_medium)

class BeatBossLargeWidgetProvider :
    BaseBeatBossWidgetProvider(R.layout.widget_large)

