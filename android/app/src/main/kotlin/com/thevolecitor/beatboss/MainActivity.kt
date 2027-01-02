package com.thevolecitor.beatboss

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.MediaRouter2
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.CookieManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val networkChannelName = "com.beatboss.app/network"
    private val widgetChannelName = "com.beatboss.app/home_widget"
    private val castChannelName = "com.beatboss.app/cast"
    private val autoChannelName = "com.beatboss.app/android_auto"
    private val displayChannelName = "com.beatboss.app/display"
    private val updaterChannelName = "com.beatboss.app/updater"
    private val downloadsChannelName = "com.beatboss.app/downloads"
    private val safChannelName = "com.beatboss.app/saf"
    private val safTreeRequestCode = 9412
    private var pendingSafTreeResult: MethodChannel.Result? = null
    private val videoExportChannelName = "com.beatboss.app/video_export"
    private val deepLinkChannelName = "com.thevolecitor.beatboss/deep_link"
    private val webViewCookieChannelName = "com.beatboss.app/webview_cookies"
    private val discordRpcChannelName = "com.beatboss.app/discord_rpc"
    private val downloadNotifChannelId = "beatboss_downloads"
    private var networkChannel: MethodChannel? = null
    private var widgetChannel: MethodChannel? = null
    private var autoChannel: MethodChannel? = null
    private var videoExportChannel: MethodChannel? = null
    private var deepLinkChannel: MethodChannel? = null
    private var discordAndroidIpc: DiscordAndroidIpc? = null
    private var initialDeepLink: String? = null
    private var activeAnimatedSession: LyricsVideoEncoder.AnimatedSession? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var widgetActionReceiver: BroadcastReceiver? = null
    private var autoActionReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        val netChan = MethodChannel(messenger, networkChannelName)
        networkChannel = netChan
        netChan.setMethodCallHandler { call, result ->
            if (call.method == "isCellular") {
                result.success(isOnCellular())
            } else {
                result.notImplemented()
            }
        }
        registerNetworkCallback()

        initialDeepLink = extractDeepLink(intent)
        val dlChan = MethodChannel(messenger, deepLinkChannelName)
        deepLinkChannel = dlChan
        dlChan.setMethodCallHandler { call, result ->
            if (call.method == "getInitialLink") {
                val link = initialDeepLink
                initialDeepLink = null
                result.success(link)
            } else {
                result.notImplemented()
            }
        }

        val discordIpc = DiscordAndroidIpc(this)
        discordAndroidIpc = discordIpc
        MethodChannel(messenger, discordRpcChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "sendFrame" -> {
                    val frame = call.argument<String>("frame")
                    if (frame.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        discordIpc.sendFrameAsync(frame) { ok ->
                            mainHandler.post { result.success(ok) }
                        }
                    }
                }
                "dispose" -> {
                    discordIpc.dispose()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, webViewCookieChannelName).setMethodCallHandler { call, result ->
            if (call.method == "getCookies") {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing URL", null)
                } else {
                    try {
                        result.success(CookieManager.getInstance().getCookie(url))
                    } catch (e: Exception) {
                        result.error(
                            "COOKIE_READ_FAILED",
                            e.message ?: "Failed to read cookies",
                            null,
                        )
                    }
                }
            } else {
                result.notImplemented()
            }
        }

        val widgetChan = MethodChannel(messenger, widgetChannelName)
        widgetChannel = widgetChan
        widgetChan.setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidget" -> {
                    val title = call.argument<String>("title")
                    val artist = call.argument<String>("artist")
                    val album = call.argument<String>("album")
                    val artUrl = call.argument<String>("artUrl")
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    BeatBossWidgetManager.updateFromFlutter(
                        applicationContext,
                        title = title,
                        artist = artist,
                        album = album,
                        artUrl = artUrl,
                        isPlaying = isPlaying,
                    )
                    result.success(true)
                }
                "updateWidgetProgress" -> {
                    val progress = call.argument<Int>("progress") ?: 0
                    BeatBossWidgetManager.updateProgressFromFlutter(
                        applicationContext,
                        progress,
                    )
                    result.success(true)
                }
                "requestPinWidget" -> {
                    val size = call.argument<String>("size") ?: "medium"
                    result.success(
                        BeatBossWidgetManager.requestPinWidget(applicationContext, size),
                    )
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, castChannelName).setMethodCallHandler { call, result ->
            if (call.method == "openOutputSwitcher") {
                result.success(openMediaOutputSwitcher())
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(messenger, displayChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "setHighFps" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    result.success(applyHighRefreshRate(enabled))
                }
                "isTvDevice" -> {
                    result.success(isAndroidTvDevice())
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, updaterChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing APK path", null)
                    } else {
                        installApk(path, result)
                    }
                }
                "getSupportedAbis" -> {
                    result.success(Build.SUPPORTED_ABIS.toList())
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, downloadsChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "showProgress" -> {
                    val id = call.argument<String>("id") ?: ""
                    val title = call.argument<String>("title") ?: "Downloading"
                    val subtitle = call.argument<String>("subtitle") ?: ""
                    val progress = (call.argument<Number>("progress") ?: 0).toInt()
                    showDownloadProgressNotification(id, title, subtitle, progress)
                    result.success(true)
                }
                "complete" -> {
                    val id = call.argument<String>("id") ?: ""
                    val title = call.argument<String>("title") ?: "Download"
                    val success = call.argument<Boolean>("success") ?: true
                    val message = call.argument<String>("message")
                    completeDownloadNotification(id, title, success, message)
                    result.success(true)
                }
                "cancel" -> {
                    val id = call.argument<String>("id") ?: ""
                    cancelDownloadNotification(id)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, safChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickSafDirectory" -> {
                    if (pendingSafTreeResult != null) {
                        result.error("BUSY", "Directory picker already active", null)
                        return@setMethodCallHandler
                    }
                    pendingSafTreeResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                        )
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, safTreeRequestCode)
                }
                "exportAudioFile" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val destDir = call.argument<String>("destDir") ?: ""
                    val fileName = call.argument<String>("fileName") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "audio/mp4"
                    Thread {
                        try {
                            val outPath = exportAudioFileToDestination(sourcePath, destDir, fileName, mimeType)
                            mainHandler.post { result.success(outPath) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("EXPORT_FAILED", e.message ?: "Export failed", null) }
                        }
                    }.start()
                }
                "deleteUri" -> {
                    val uriStr = call.argument<String>("uri") ?: ""
                    Thread {
                        val ok = deleteContentUri(uriStr)
                        mainHandler.post { result.success(ok) }
                    }.start()
                }
                "uriExists" -> {
                    val uriStr = call.argument<String>("uri") ?: ""
                    Thread {
                        val ok = contentUriExists(uriStr)
                        mainHandler.post { result.success(ok) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }

        val autoChan = MethodChannel(messenger, autoChannelName)
        autoChannel = autoChan
        autoChan.setMethodCallHandler { call, result ->
            when (call.method) {
                "setReady" -> {
                    BeatBossAutoBridge.isFlutterReady = true
                    result.success(BeatBossAutoBridge.consumePendingCommand())
                }
                "syncQueue" -> {
                    val json = call.argument<String>("json") ?: "[]"
                    val currentIndex = (call.argument<Number>("currentIndex") ?: -1).toInt()
                    BeatBossAutoBridge.saveQueue(applicationContext, json, currentIndex)
                    result.success(true)
                }
                "syncLibrary" -> {
                    val favs = call.argument<String>("favourites") ?: "[]"
                    val playlists = call.argument<String>("playlists") ?: "[]"
                    val downloads = call.argument<String>("downloads") ?: "[]"
                    BeatBossAutoBridge.saveLibrary(applicationContext, favs, playlists, downloads)
                    result.success(true)
                }
                "syncPlaybackState" -> {
                    BeatBossAutoBridge.savePlaybackState(
                        applicationContext,
                        title = call.argument<String>("title") ?: "",
                        artist = call.argument<String>("artist") ?: "",
                        album = call.argument<String>("album") ?: "",
                        artUrl = call.argument<String>("artUrl") ?: "",
                        isPlaying = call.argument<Boolean>("isPlaying") ?: false,
                        positionMs = (call.argument<Number>("positionMs") ?: 0).toLong(),
                        durationMs = (call.argument<Number>("durationMs") ?: 0).toLong(),
                    )
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        registerWidgetActionReceiver()
        registerAutoActionReceiver()

        val videoChan = MethodChannel(messenger, videoExportChannelName)
        videoExportChannel = videoChan
        videoChan.setMethodCallHandler { call, result ->
            when (call.method) {
                "exportStatic" -> {
                    val pngPath = call.argument<String>("pngPath") ?: ""
                    val audioPath = call.argument<String>("audioPath") ?: ""
                    val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                    val durationMs = (call.argument<Number>("durationMs") ?: 10000).toLong()
                    val outputPath = call.argument<String>("outputPath") ?: ""
                    Thread {
                        try {
                            val out = LyricsVideoEncoder.exportStatic(
                                pngPath = pngPath,
                                audioPath = audioPath,
                                startMs = startMs,
                                durationMs = durationMs,
                                outputPath = outputPath,
                                callback = object : LyricsVideoEncoder.ProgressCallback {
                                    override fun onProgress(progress: Double, status: String) {
                                        mainHandler.post {
                                            videoExportChannel?.invokeMethod(
                                                "onProgress",
                                                mapOf("progress" to progress, "status" to status),
                                            )
                                        }
                                    }
                                },
                            )
                            mainHandler.post { result.success(out) }
                        } catch (t: Throwable) {
                            mainHandler.post {
                                result.error("VIDEO_EXPORT_FAILED", t.message ?: t.toString(), null)
                            }
                        }
                    }.start()
                }
                "startAnimated" -> {
                    val width = (call.argument<Number>("width") ?: 720).toInt()
                    val height = (call.argument<Number>("height") ?: 720).toInt()
                    val fps = (call.argument<Number>("fps") ?: 24).toInt()
                    val frameCount = (call.argument<Number>("frameCount") ?: 24).toInt()
                    val audioPath = call.argument<String>("audioPath") ?: ""
                    val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                    val durationMs = (call.argument<Number>("durationMs") ?: 10000).toLong()
                    val outputPath = call.argument<String>("outputPath") ?: ""
                    val bitRate = (call.argument<Number>("bitRate") ?: 3_500_000).toInt()
                    Thread {
                        try {
                            activeAnimatedSession?.cancel()
                            val session = LyricsVideoEncoder.AnimatedSession(
                                width = width,
                                height = height,
                                fps = fps,
                                frameCount = frameCount,
                                audioPath = audioPath,
                                startMs = startMs,
                                durationMs = durationMs,
                                outputPath = outputPath,
                                bitRate = bitRate,
                            )
                            session.start()
                            activeAnimatedSession = session
                            mainHandler.post { result.success(true) }
                        } catch (t: Throwable) {
                            mainHandler.post {
                                result.error("VIDEO_EXPORT_FAILED", t.message ?: t.toString(), null)
                            }
                        }
                    }.start()
                }
                "pushFrame" -> {
                    val rgba = call.argument<ByteArray>("rgba")
                    val session = activeAnimatedSession
                    if (rgba == null || session == null) {
                        result.error("VIDEO_EXPORT_FAILED", "No active animated session", null)
                    } else {
                        Thread {
                            try {
                                session.pushRgbaFrame(rgba)
                                mainHandler.post { result.success(true) }
                            } catch (t: Throwable) {
                                mainHandler.post {
                                    result.error("VIDEO_EXPORT_FAILED", t.message ?: t.toString(), null)
                                }
                            }
                        }.start()
                    }
                }
                "repeatFrame" -> {
                    val count = (call.argument<Number>("count") ?: 1).toInt().coerceAtLeast(1)
                    val session = activeAnimatedSession
                    if (session == null) {
                        result.error("VIDEO_EXPORT_FAILED", "No active animated session", null)
                    } else {
                        Thread {
                            try {
                                session.repeatLastFrame(count)
                                mainHandler.post { result.success(true) }
                            } catch (t: Throwable) {
                                mainHandler.post {
                                    result.error("VIDEO_EXPORT_FAILED", t.message ?: t.toString(), null)
                                }
                            }
                        }.start()
                    }
                }
                "exportAnimatedNative" -> {
                    val bgPngPath = call.argument<String>("bgPngPath") ?: ""
                    val audioPath = call.argument<String>("audioPath") ?: ""
                    val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                    val durationMs = (call.argument<Number>("durationMs") ?: 10000).toLong()
                    val outputPath = call.argument<String>("outputPath") ?: ""
                    val fps = (call.argument<Number>("fps") ?: 24).toInt()
                    val bitRate = (call.argument<Number>("bitRate") ?: 3_500_000).toInt()
                    val normLeft = (call.argument<Number>("normLeft") ?: 0.08).toFloat()
                    val normTop = (call.argument<Number>("normTop") ?: 0.25).toFloat()
                    val normWidth = (call.argument<Number>("normWidth") ?: 0.84).toFloat()
                    val normHeight = (call.argument<Number>("normHeight") ?: 0.50).toFloat()
                    val fontSizePx = (call.argument<Number>("fontSizePx") ?: 36.0).toFloat()
                    val fgColor = (call.argument<Number>("fgColor") ?: -1).toInt()
                    val centered = call.argument<Boolean>("centered") ?: false
                    val extraBold = call.argument<Boolean>("extraBold") ?: true
                    val showQuotes = call.argument<Boolean>("showQuotes") ?: false
                    val wordSync = call.argument<Boolean>("wordSync") ?: false
                    val lineMoving = call.argument<Boolean>("lineMoving") ?: false
                    val startLineIndex = (call.argument<Number>("startLineIndex") ?: 0).toInt()
                    val selectedLineCount = (call.argument<Number>("selectedLineCount") ?: 3).toInt()
                    @Suppress("UNCHECKED_CAST")
                    val lines = call.argument<List<Map<String, Any?>>>("lines") ?: emptyList()

                    Thread {
                        try {
                            val out = LyricsVideoEncoder.exportAnimatedNative(
                                bgPngPath = bgPngPath,
                                audioPath = audioPath,
                                startMs = startMs,
                                durationMs = durationMs,
                                outputPath = outputPath,
                                fps = fps,
                                bitRate = bitRate,
                                normLeft = normLeft,
                                normTop = normTop,
                                normWidth = normWidth,
                                normHeight = normHeight,
                                fontSizePx = fontSizePx,
                                fgColor = fgColor,
                                centered = centered,
                                extraBold = extraBold,
                                showQuotes = showQuotes,
                                wordSync = wordSync,
                                lineMoving = lineMoving,
                                startLineIndex = startLineIndex,
                                selectedLineCount = selectedLineCount,
                                rawLines = lines,
                                callback = object : LyricsVideoEncoder.ProgressCallback {
                                    override fun onProgress(progress: Double, status: String) {
                                        mainHandler.post {
                                            videoExportChannel?.invokeMethod(
                                                "onProgress",
                                                mapOf("progress" to progress, "status" to status),
                                            )
                                        }
                                    }
                                },
                            )
                            mainHandler.post { result.success(out) }
                        } catch (t: Throwable) {
                            mainHandler.post {
                                result.error("VIDEO_EXPORT_FAILED", t.message ?: t.toString(), null)
                            }
                        }
                    }.start()
                }
                "finishAnimated" -> {
                    val session = activeAnimatedSession
                    activeAnimatedSession = null
                    if (session == null) {
                        result.error("VIDEO_EXPORT_FAILED", "No active animated session", null)
                    } else {
                        Thread {
                            try {
                                val out = session.finish(object : LyricsVideoEncoder.ProgressCallback {
                                    override fun onProgress(progress: Double, status: String) {
                                        mainHandler.post {
                                            videoExportChannel?.invokeMethod(
                                                "onProgress",
                                                mapOf("progress" to progress, "status" to status),
                                            )
                                        }
                                    }
                                })
                                mainHandler.post { result.success(out) }
                            } catch (t: Throwable) {
                                mainHandler.post {
                                    result.error("VIDEO_EXPORT_FAILED", t.message ?: t.toString(), null)
                                }
                            }
                        }.start()
                    }
                }
                "cancelAnimated" -> {
                    activeAnimatedSession?.cancel()
                    activeAnimatedSession = null
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isAndroidTvDevice(): Boolean {
        return try {
            val uiModeManager =
                getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
            if (uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) {
                return true
            }
            val pm = packageManager
            pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                pm.hasSystemFeature(PackageManager.FEATURE_TELEVISION)
        } catch (_: Exception) {
            false
        }
    }

    private fun applyHighRefreshRate(enabled: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return try {
            val lp = window.attributes
            if (!enabled) {
                lp.preferredDisplayModeId = 0
                window.attributes = lp
                return true
            }
            @Suppress("DEPRECATION")
            val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                this.display ?: windowManager.defaultDisplay
            } else {
                windowManager.defaultDisplay
            }
            val bestMode = display?.supportedModes?.maxByOrNull { it.refreshRate }
            if (bestMode != null) {
                lp.preferredDisplayModeId = bestMode.modeId
                window.attributes = lp
                true
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun openMediaOutputSwitcher(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            try {
                if (MediaRouter2.getInstance(this).showSystemOutputSwitcher()) {
                    return true
                }
            } catch (_: Exception) {
            }
        }
        val candidates = listOf(
            Intent("com.android.settings.panel.action.MEDIA_OUTPUT").apply {
                putExtra("com.android.settings.panel.extra.PACKAGE_NAME", packageName)
            },
            Intent(Settings.ACTION_CAST_SETTINGS),
            Intent(Settings.ACTION_SOUND_SETTINGS),
        )
        for (intent in candidates) {
            try {
                startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    override fun onDestroy() {
        BeatBossAutoBridge.isFlutterReady = false
        unregisterNetworkCallback()
        unregisterWidgetActionReceiver()
        unregisterAutoActionReceiver()
        discordAndroidIpc?.clearAndDispose(Process.myPid())
        discordAndroidIpc = null
        super.onDestroy()
    }

    private fun registerAutoActionReceiver() {
        if (autoActionReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val cmd = intent?.getStringExtra("command") ?: return
                val arg = intent.getStringExtra("arg")
                Handler(Looper.getMainLooper()).post {
                    autoChannel?.invokeMethod(
                        "onAutoCommand",
                        mapOf("command" to cmd, "arg" to arg),
                    )
                }
            }
        }
        val filter = IntentFilter(BeatBossAutoBridge.ACTION_AUTO_COMMAND)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        autoActionReceiver = receiver
    }

    private fun unregisterAutoActionReceiver() {
        val r = autoActionReceiver ?: return
        autoActionReceiver = null
        try {
            unregisterReceiver(r)
        } catch (_: Exception) {
        }
    }

    private fun registerWidgetActionReceiver() {
        if (widgetActionReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val cmd = intent?.getStringExtra("command") ?: return
                Handler(Looper.getMainLooper()).post {
                    widgetChannel?.invokeMethod("onWidgetCommand", cmd)
                }
            }
        }
        val filter = IntentFilter("com.beatboss.app.WIDGET_ACTION")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        widgetActionReceiver = receiver
    }

    private fun unregisterWidgetActionReceiver() {
        val r = widgetActionReceiver ?: return
        widgetActionReceiver = null
        try {
            unregisterReceiver(r)
        } catch (_: Exception) {
        }
    }

    private fun isOnCellular(): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val active = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(active) ?: return false
            isCellularCapabilities(caps)
        } else {
            @Suppress("DEPRECATION")
            val info = cm.activeNetworkInfo
            @Suppress("DEPRECATION")
            info != null && info.isConnected && info.type == ConnectivityManager.TYPE_MOBILE
        }
    }

    private fun isCellularCapabilities(caps: NetworkCapabilities): Boolean {
        val hasWifiOrEth = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        return !hasWifiOrEth && caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
    }

    private fun registerNetworkCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        val mainHandler = Handler(Looper.getMainLooper())
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                val cellular = isCellularCapabilities(caps)
                mainHandler.post {
                    networkChannel?.invokeMethod("onNetworkChanged", cellular)
                }
            }

            override fun onLost(network: Network) {
                mainHandler.post {
                    networkChannel?.invokeMethod("onNetworkChanged", isOnCellular())
                }
            }
        }
        try {
            cm.registerDefaultNetworkCallback(callback)
            networkCallback = callback
        } catch (_: Exception) {
        }
    }

    private fun unregisterNetworkCallback() {
        val cb = networkCallback ?: return
        networkCallback = null
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.unregisterNetworkCallback(cb)
        } catch (_: Exception) {
        }
    }

    private fun installApk(path: String, result: MethodChannel.Result) {
        try {
            val apkFile = File(path)
            if (!apkFile.exists()) {
                result.error("FILE_NOT_FOUND", "APK file does not exist: $path", null)
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(settingsIntent)
                result.success("needs_permission")
                return
            }

            val apkUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                FileProvider.getUriForFile(
                    this,
                    "$packageName.fileprovider",
                    apkFile
                )
            } else {
                Uri.fromFile(apkFile)
            }

            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(installIntent)
            result.success("launched")
        } catch (e: Exception) {
            result.error("INSTALL_FAILED", e.message ?: "Failed to launch APK installer", null)
        }
    }

    private fun downloadNotifId(id: String): Int =
        10000 + ((id.hashCode() and 0x7FFFFFFF) % 90000)

    private fun ensureDownloadChannel(): NotificationManager? {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            nm.getNotificationChannel(downloadNotifChannelId) == null
        ) {
            val ch = NotificationChannel(
                downloadNotifChannelId,
                "Downloads",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Track download progress"
                setShowBadge(false)
            }
            nm.createNotificationChannel(ch)
        }
        return nm
    }

    private fun showDownloadProgressNotification(
        id: String,
        title: String,
        subtitle: String,
        progress: Int,
    ) {
        val nm = ensureDownloadChannel() ?: return
        val pct = progress.coerceIn(0, 100)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, downloadNotifChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(if (subtitle.isNotEmpty()) "$subtitle · $pct%" else "$pct%")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, pct, pct <= 0)
            .build()
        try {
            nm.notify(downloadNotifId(id), notif)
        } catch (_: SecurityException) {
        }
    }

    private fun completeDownloadNotification(
        id: String,
        title: String,
        success: Boolean,
        message: String?,
    ) {
        val nm = ensureDownloadChannel() ?: return
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, downloadNotifChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setSmallIcon(
                if (success) android.R.drawable.stat_sys_download_done
                else android.R.drawable.stat_notify_error
            )
            .setContentTitle(title)
            .setContentText(message ?: if (success) "Download complete" else "Download failed")
            .setOngoing(false)
            .setAutoCancel(true)
            .setProgress(0, 0, false)
            .build()
        try {
            nm.notify(downloadNotifId(id), notif)
        } catch (_: SecurityException) {
        }
    }

    private fun extractDeepLink(intent: Intent?): String? {
        val data = intent?.dataString ?: return null
        return if (data.startsWith("beatboss://") ||
            data.startsWith("https://beatboss.thevolecitor.qzz.io/share")
        ) data else null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractDeepLink(intent) ?: return
        deepLinkChannel?.invokeMethod("onDeepLink", link)
    }

    private fun cancelDownloadNotification(id: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        nm.cancel(downloadNotifId(id))
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == safTreeRequestCode) {
            val cb = pendingSafTreeResult
            pendingSafTreeResult = null
            if (cb == null) return
            if (resultCode == Activity.RESULT_OK) {
                val uri = data?.data
                if (uri != null) {
                    try {
                        contentResolver.takePersistableUriPermission(
                            uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                        )
                    } catch (_: Exception) {
                    }
                    cb.success(uri.toString())
                    return
                }
            }
            cb.success(null)
        }
    }

    private fun exportAudioFileToDestination(
        sourcePath: String,
        destDir: String,
        fileName: String,
        mimeType: String
    ): String {
        val srcFile = File(sourcePath)
        if (!srcFile.exists()) throw IllegalStateException("Staged file missing: $sourcePath")

        if (destDir.startsWith("content://")) {
            val treeUri = Uri.parse(destDir)
            val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(
                treeUri,
                DocumentsContract.getTreeDocumentId(treeUri)
            )
            val docUri = DocumentsContract.createDocument(contentResolver, parentDocUri, mimeType, fileName)
                ?: throw IllegalStateException("Failed to create SAF document")
            contentResolver.openOutputStream(docUri)?.use { out ->
                srcFile.inputStream().use { input -> input.copyTo(out) }
            } ?: throw IllegalStateException("Failed to open SAF output stream")
            srcFile.delete()
            return docUri.toString()
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val rel = if (destDir.startsWith("/storage/emulated/0/")) {
                destDir.removePrefix("/storage/emulated/0/").trimEnd('/') + "/"
            } else {
                "Music/BeatBoss/"
            }
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
                put(MediaStore.Audio.Media.RELATIVE_PATH, rel)
                put(MediaStore.Audio.Media.IS_PENDING, 1)
            }
            val itemUri = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            try {
                contentResolver.openOutputStream(itemUri)?.use { out ->
                    srcFile.inputStream().use { input -> input.copyTo(out) }
                } ?: throw IllegalStateException("Failed to open MediaStore output stream")
                val done = ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) }
                contentResolver.update(itemUri, done, null, null)
                srcFile.delete()
            } catch (e: Exception) {
                try {
                    contentResolver.delete(itemUri, null, null)
                } catch (_: Exception) {
                }
                throw e
            }
            try {
                contentResolver.query(itemUri, arrayOf(MediaStore.Audio.Media.DATA), null, null, null)?.use { c ->
                    if (c.moveToFirst()) {
                        val idx = c.getColumnIndex(MediaStore.Audio.Media.DATA)
                        if (idx >= 0) {
                            val dataPath = c.getString(idx)
                            if (!dataPath.isNullOrEmpty() && File(dataPath).canRead()) {
                                return dataPath
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            }
            return itemUri.toString()
        }

        val dir = File(destDir)
        if (!dir.exists()) dir.mkdirs()
        val destFile = File(dir, fileName)
        srcFile.inputStream().use { input ->
            destFile.outputStream().use { out -> input.copyTo(out) }
        }
        srcFile.delete()
        return destFile.absolutePath
    }

    private fun deleteContentUri(uriStr: String): Boolean {
        if (!uriStr.startsWith("content://")) return false
        val uri = Uri.parse(uriStr)
        return try {
            DocumentsContract.deleteDocument(contentResolver, uri)
        } catch (_: Exception) {
            try {
                contentResolver.delete(uri, null, null) > 0
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun contentUriExists(uriStr: String): Boolean {
        if (!uriStr.startsWith("content://")) return false
        return try {
            contentResolver.openAssetFileDescriptor(Uri.parse(uriStr), "r")?.use { true } ?: false
        } catch (_: Exception) {
            false
        }
    }
}
