package com.fourandhalf.fitness_tracker

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.fourandhalf.fitness_tracker/connectivity/methods"
        private const val EVENT_CHANNEL = "com.fourandhalf.fitness_tracker/connectivity/events"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var eventSink: EventChannel.EventSink? = null
    private var lastEmittedOnline: Boolean? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        connectivityManager =
            applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getIsOnline") {
                    result.success(isCurrentlyOnline())
                } else {
                    result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    lastEmittedOnline = null
                    registerNetworkMonitor()
                    emitOnlineState(isCurrentlyOnline())
                }

                override fun onCancel(arguments: Any?) {
                    unregisterNetworkMonitor()
                    eventSink = null
                    lastEmittedOnline = null
                }
            })
    }

    override fun onDestroy() {
        unregisterNetworkMonitor()
        eventSink = null
        lastEmittedOnline = null
        super.onDestroy()
    }

    private fun isCurrentlyOnline(): Boolean {
        val cm = connectivityManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val active = cm.activeNetwork ?: return false
            val capabilities = cm.getNetworkCapabilities(active) ?: return false
            hasUsableInternet(capabilities)
        } else {
            @Suppress("DEPRECATION")
            val activeInfo = cm.activeNetworkInfo
            @Suppress("DEPRECATION")
            activeInfo != null && activeInfo.isConnected
        }
    }

    private fun hasUsableInternet(capabilities: NetworkCapabilities): Boolean {
        if (!capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
            return false
        }
        return capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
    }

    private fun registerNetworkMonitor() {
        val cm = connectivityManager ?: return
        unregisterNetworkMonitor()

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                emitOnlineState(isCurrentlyOnline())
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities
            ) {
                emitOnlineState(hasUsableInternet(networkCapabilities) || isCurrentlyOnline())
            }

            override fun onLost(network: Network) {
                // Re-query activeNetwork capabilities so Wi-Fi <-> cellular handoffs
                // do not emit a false offline transition.
                emitOnlineState(isCurrentlyOnline())
            }

            override fun onUnavailable() {
                emitOnlineState(isCurrentlyOnline())
            }
        }

        networkCallback = callback
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                cm.registerDefaultNetworkCallback(callback)
            } else {
                val request = NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .build()
                cm.registerNetworkCallback(request, callback)
            }
        } catch (_: Exception) {
            networkCallback = null
        }
    }

    private fun unregisterNetworkMonitor() {
        val cm = connectivityManager
        val callback = networkCallback
        networkCallback = null
        if (cm != null && callback != null) {
            try {
                cm.unregisterNetworkCallback(callback)
            } catch (_: Exception) {
                // Ignore if already unregistered or never registered.
            }
        }
    }

    private fun emitOnlineState(online: Boolean) {
        mainHandler.post {
            val sink = eventSink ?: return@post
            if (lastEmittedOnline == online) return@post
            lastEmittedOnline = online
            sink.success(online)
        }
    }
}
