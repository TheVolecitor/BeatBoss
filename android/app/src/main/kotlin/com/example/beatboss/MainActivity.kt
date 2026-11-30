package com.example.beatboss

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.MediaRouter2
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val networkChannelName = "com.beatboss.app/network"
    private val widgetChannelName = "com.beatboss.app/home_widget"
    private val castChannelName = "com.beatboss.app/cast"
    private var networkChannel: MethodChannel? = null
    private var widgetChannel: MethodChannel? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var widgetActionReceiver: BroadcastReceiver? = null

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
        registerWidgetActionReceiver()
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
        unregisterNetworkCallback()
        unregisterWidgetActionReceiver()
        super.onDestroy()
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
}
