package com.thevolecitor.beatboss

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import android.util.Log
import com.discord.socialsdk.rpc.IDiscordRpcCallback
import com.discord.socialsdk.rpc.IDiscordRpcConnection
import com.discord.socialsdk.rpc.IDiscordRpcService
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/**
 * Native Android AIDL transport for Discord Rich Presence (`IDiscordRpcService`).
 * No user token required.
 */
class DiscordAndroidIpc(private val context: Context) {
    companion object {
        private const val TAG = "DiscordAndroidIpc"
        private const val APP_ID = 1466686438450925786L
        private const val RPC_ACTION = "com.discord.socialsdk.rpc.IDiscordRpcService"
        private const val RPC_VERSION = "1"
        private val DISCORD_PACKAGES = listOf(
            "com.discord",
            "com.discord.canary",
            "com.discord.ptb",
            "com.discord.debug",
        )
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val appContext = context.applicationContext

    @Volatile
    private var serviceConnection: ServiceConnection? = null

    @Volatile
    private var rpcConnection: IDiscordRpcConnection? = null

    private fun isConnected(): Boolean {
        val conn = rpcConnection ?: return false
        return runCatching { conn.asBinder().isBinderAlive }.getOrDefault(false)
    }

    fun sendFrameAsync(frame: String, onResult: (Boolean) -> Unit) {
        executor.execute {
            val ok = sendFrameBlocking(frame)
            onResult(ok)
        }
    }

    private fun sendFrameBlocking(frame: String): Boolean {
        if (!isConnected()) {
            disconnectBlocking()
            if (!connectBlocking()) {
                return false
            }
        }
        val conn = rpcConnection ?: return false
        return try {
            conn.sendFrame(frame)
            true
        } catch (t: Throwable) {
            Log.w(TAG, "sendFrame failed, dropping connection: ${t.message}")
            disconnectBlocking()
            false
        }
    }

    private fun findRpcComponent(): ComponentName? {
        val pm = appContext.packageManager
        for (pkg in DISCORD_PACKAGES) {
            // 1. Enumerate exported services containing "rpc"
            runCatching {
                val services = if (Build.VERSION.SDK_INT >= 33) {
                    pm.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0)).services
                } else {
                    @Suppress("DEPRECATION")
                    pm.getPackageInfo(pkg, PackageManager.GET_SERVICES).services
                }
                services?.firstOrNull {
                    it.exported && (it.name?.contains("rpc", ignoreCase = true) == true)
                }?.let { return ComponentName(pkg, it.name) }
            }
            // 2. Fallback to queryIntentServices
            runCatching {
                val intent = Intent(RPC_ACTION).setPackage(pkg)
                val queried = if (Build.VERSION.SDK_INT >= 33) {
                    pm.queryIntentServices(
                        intent,
                        PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_ALL.toLong()),
                    )
                } else {
                    @Suppress("DEPRECATION")
                    pm.queryIntentServices(intent, PackageManager.MATCH_ALL)
                }
                queried.firstOrNull()?.serviceInfo?.let {
                    return ComponentName(it.packageName, it.name)
                }
            }
        }
        return null
    }

    private fun connectBlocking(): Boolean {
        val component = findRpcComponent()
        if (component == null) {
            Log.w(TAG, "Discord RPC service not found on device")
            return false
        }

        val latch = CountDownLatch(1)
        val binderRef = AtomicReference<IBinder?>(null)
        val sc = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                binderRef.set(service)
                latch.countDown()
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                Log.d(TAG, "Discord RPC service disconnected")
                rpcConnection = null
            }

            override fun onBindingDied(name: ComponentName?) {
                Log.w(TAG, "Discord RPC binding died")
                rpcConnection = null
                latch.countDown()
            }

            override fun onNullBinding(name: ComponentName?) {
                Log.w(TAG, "Discord RPC null binding")
                latch.countDown()
            }
        }

        val bound = runCatching {
            appContext.bindService(
                Intent(RPC_ACTION).setComponent(component),
                sc,
                Context.BIND_AUTO_CREATE,
            )
        }.onFailure {
            Log.w(TAG, "bindService failed for $component: ${it.message}")
        }.getOrDefault(false)

        if (!bound) {
            return false
        }

        if (!latch.await(3, TimeUnit.SECONDS)) {
            Log.w(TAG, "bindService timed out for $component")
            runCatching { appContext.unbindService(sc) }
            return false
        }

        val binder = binderRef.get()
        if (binder == null) {
            runCatching { appContext.unbindService(sc) }
            return false
        }

        val service = IDiscordRpcService.Stub.asInterface(binder)
        val callback = object : IDiscordRpcCallback.Stub() {
            override fun onFrame(frame: String?) {}
            override fun onClose(code: Int, message: String?) {
                Log.d(TAG, "Discord RPC closed: $code - $message")
                rpcConnection = null
            }
        }

        val conn = runCatching {
            service.connect(APP_ID, RPC_VERSION, callback)
        }.onFailure {
            Log.w(TAG, "IDiscordRpcService.connect() failed: ${it.message}")
        }.getOrNull()

        if (conn == null) {
            runCatching { appContext.unbindService(sc) }
            return false
        }

        serviceConnection = sc
        rpcConnection = conn
        Log.d(TAG, "Connected to Discord Android IPC via $component")
        return true
    }

    private fun disconnectBlocking() {
        val conn = rpcConnection
        rpcConnection = null
        if (conn != null) {
            runCatching { conn.disconnect() }
        }
        val sc = serviceConnection
        serviceConnection = null
        if (sc != null) {
            runCatching { appContext.unbindService(sc) }
        }
    }

    fun clearAndDispose(pid: Int) {
        val latch = CountDownLatch(1)
        try {
            executor.execute {
                try {
                    val conn = rpcConnection
                    if (conn != null && isConnected()) {
                        val clearFrame =
                            """{"cmd":"SET_ACTIVITY","args":{"pid":$pid},"nonce":"bb-exit-${System.currentTimeMillis()}"}"""
                        runCatching { conn.sendFrame(clearFrame) }
                    }
                    disconnectBlocking()
                } finally {
                    latch.countDown()
                }
            }
            latch.await(600, TimeUnit.MILLISECONDS)
        } catch (_: Throwable) {
        } finally {
            executor.shutdownNow()
        }
    }

    fun dispose() {
        executor.execute { disconnectBlocking() }
        executor.shutdown()
    }
}

