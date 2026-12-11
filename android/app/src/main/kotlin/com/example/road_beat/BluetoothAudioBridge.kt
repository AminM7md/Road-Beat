package com.example.road_beat

import android.Manifest
import android.bluetooth.BluetoothA2dp
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.browse.MediaBrowser
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.SystemClock
import android.provider.Settings
import android.view.KeyEvent
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.max

/**
 * Native Android Bluetooth A2DP Sink + AVRCP Controller bridge for car head units.
 *
 * Anti-stutter guarantees:
 * 1. Never buffers or re-routes PCM through Dart — phone audio renders directly on Android's
 *    native hardware `STREAM_MUSIC` / `A2dpSinkStreamHandler` pipeline.
 * 2. Cancels classic BT inquiry discovery (`cancelDiscovery()`) whenever connected/streaming so
 *    2.4 GHz radio time-slicing never drops A2DP packets.
 * 3. Keeps `AudioManager` out of low-bitrate HFP SCO mode during music streaming and yields
 *    Road Beat's local `MediaSession` when Bluetooth audio is active.
 * 4. Decodes and caches phone AVRCP cover art off the UI thread only when the artwork signature changes.
 */
class BluetoothAudioBridge(
    private val activity: MainActivity,
    private val mainHandler: Handler,
    private val onPushEvent: (Map<String, Any?>) -> Unit,
    private val onYieldLocalMediaSession: (Boolean) -> Unit,
    private val onHardwareVolumeChanged: () -> Unit,
) {
    companion object {
        private const val PROFILE_A2DP_SINK = 11
        private const val PROFILE_AVRCP_CONTROLLER = 12

        private const val ACTION_A2DP_SINK_CONNECTION =
            "android.bluetooth.a2dp-sink.profile.action.CONNECTION_STATE_CHANGED"
        private const val ACTION_A2DP_SINK_PLAYING =
            "android.bluetooth.a2dp-sink.profile.action.PLAYING_STATE_CHANGED"
        private const val ACTION_AVRCP_CONNECTION =
            "android.bluetooth.avrcp-controller.profile.action.CONNECTION_STATE_CHANGED"
        private const val ACTION_AVRCP_TRACK_EVENT =
            "android.bluetooth.avrcp-controller.profile.action.TRACK_EVENT"
        private const val ACTION_AVRCP_BROWSE_CONNECTION =
            "android.bluetooth.avrcp-controller.profile.action.BROWSE_CONNECTION_STATE_CHANGED"

        private val BT_PACKAGE_HINTS = listOf(
            "bluetooth",
            "avrcp",
            "a2dp",
            "btaudio",
            "btmusic",
            "btstack",
            "car.bt",
            "gocsdk",
            "blink",
            "syu.bt",
            "tw.bt",
            "ts.bt",
            "autochips",
            "microntek",
            "hzbhd",
            "xyauto",
            "haudio",
        )
    }

    val fytBridge = FytMcuAudioBridge(
        context = activity,
        mainHandler = mainHandler,
        onBtStateChanged = { pushBluetoothState(force = true) },
        onVolumeChanged = onHardwareVolumeChanged,
    )

    private val btExecutor = Executors.newSingleThreadExecutor()
    private val profileProxies = HashMap<Int, BluetoothProfile>()

    private var btReceiver: BroadcastReceiver? = null
    private var sessionManager: MediaSessionManager? = null
    private var activeSessionsListener: MediaSessionManager.OnActiveSessionsChangedListener? = null

    private var mediaBrowser: MediaBrowser? = null
    private var browserCandidateIndex = 0
    private var browserCandidates: List<ComponentName> = emptyList()
    private var browserConnecting = false

    private var activeController: MediaController? = null
    private var controllerCallback: MediaController.Callback? = null

    @Volatile
    private var bluetoothTabActive = false
    @Volatile
    private var localMediaPlaying = false
    @Volatile
    private var halBtChannelEntered = false
    @Volatile
    private var a2dpSinkStreaming = false
    @Volatile
    private var fallbackTitle: String? = null
    @Volatile
    private var fallbackArtist: String? = null
    @Volatile
    private var fallbackAlbum: String? = null
    @Volatile
    private var fallbackDurationMs: Long = 0L
    @Volatile
    private var fallbackPlaying: Boolean? = null

    @Volatile
    private var cachedArtSignature: String? = null
    @Volatile
    private var cachedArtPath: String? = null
    @Volatile
    private var shuffleEnabled: Boolean = false
    @Volatile
    private var repeatMode: String = "off" // "off", "all", "one"
    @Volatile
    private var lastPushedStateSig: String? = null

    private val bluetoothManager: BluetoothManager?
        get() = activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager

    private val bluetoothAdapter: BluetoothAdapter?
        get() = runCatching { bluetoothManager?.adapter }.getOrNull()

    private val audioManager: AudioManager
        get() = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    fun start() {
        fytBridge.start()
        registerBluetoothReceiver()
        openProfileProxies()
        registerMediaSessionWatcher()
        connectBluetoothMediaBrowser()
        pushBluetoothState(force = true)
    }

    fun stop() {
        stopA2dpAudioGateKeepAlive()
        exitHalBtChannelIfNeeded()
        fytBridge.stop()
        unregisterBluetoothReceiver()
        unregisterMediaSessionWatcher()
        detachActiveController()
        disconnectMediaBrowser()
        closeProfileProxies()
    }

    fun destroy() {
        stop()
        btExecutor.shutdownNow()
    }

    fun onResume() {
        fytBridge.start()
        registerMediaSessionWatcher()
        if (mediaBrowser?.isConnected != true) {
            connectBluetoothMediaBrowser()
        }
        refreshActiveController()
        if (!localMediaPlaying && (bluetoothTabActive || isCurrentlyPlaying())) {
            activateBluetoothAudioGate()
        }
        pushBluetoothState(force = true)
    }

    fun onLocalMediaPlayingChanged(playing: Boolean) {
        localMediaPlaying = playing
        fytBridge.onLocalMediaPlayingChanged(playing)
        if (playing) {
            bluetoothTabActive = false
            stopA2dpAudioGateKeepAlive()
            exitHalBtChannelIfNeeded()
        }
    }

    fun onNotificationListenerChanged() {
        mainHandler.post {
            registerMediaSessionWatcher()
            refreshActiveController()
            if (!localMediaPlaying && (bluetoothTabActive || isCurrentlyPlaying())) {
                activateBluetoothAudioGate()
            }
            pushBluetoothState(force = true)
        }
    }

    fun setBluetoothAudioActive(active: Boolean) {
        bluetoothTabActive = active
        fytBridge.setBluetoothTabActive(active)
        if (active) {
            localMediaPlaying = false
            cancelDiscoveryQuietly()
            onYieldLocalMediaSession(true)
            if (mediaBrowser?.isConnected != true) {
                connectBluetoothMediaBrowser()
            }
            refreshActiveController()
            activateBluetoothAudioGate()
            startA2dpAudioGateKeepAlive()
        } else if (!isCurrentlyPlaying()) {
            stopA2dpAudioGateKeepAlive()
            exitHalBtChannelIfNeeded()
            onYieldLocalMediaSession(false)
        }
        pushBluetoothState(force = true)
    }

    fun hasConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun hasScanPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return activity.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) ==
            PackageManager.PERMISSION_GRANTED
    }

    fun isNotificationListenerEnabled(): Boolean {
        return try {
            val flat = Settings.Secure.getString(
                activity.contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            val myComponent = ComponentName(activity, BluetoothMediaListenerService::class.java)
            flat.contains(myComponent.flattenToString()) ||
                flat.contains(myComponent.flattenToShortString())
        } catch (_: Throwable) {
            false
        }
    }

    private fun cancelDiscoveryQuietly() {
        try {
            val adapter = bluetoothAdapter ?: return
            if (hasScanPermission() && adapter.isDiscovering) {
                adapter.cancelDiscovery()
            }
        } catch (_: SecurityException) {
        } catch (_: Throwable) {
        }
    }

    private fun ensureCleanA2dpAudioRouting() {
        try {
            val am = audioManager
            if (am.mode != AudioManager.MODE_IN_CALL &&
                am.mode != AudioManager.MODE_IN_COMMUNICATION
            ) {
                if (am.mode != AudioManager.MODE_NORMAL) {
                    runCatching { am.mode = AudioManager.MODE_NORMAL }
                }
                @Suppress("DEPRECATION")
                if (am.isBluetoothScoOn) {
                    runCatching {
                        am.stopBluetoothSco()
                        am.isBluetoothScoOn = false
                    }
                }
            }
            // Ensure Road Beat's own UID holds zero competing AudioFocus so com.android.bluetooth's
            // A2dpSinkStreamHandler keeps AUDIOFOCUS_GAIN and informAudioTrackGain(1.0f).
            @Suppress("DEPRECATION")
            runCatching { am.abandonAudioFocus(null) }

            // Unmute STREAM_MUSIC if it was soft-muted while volume index > 0.
            if (am.isStreamMute(AudioManager.STREAM_MUSIC) &&
                am.getStreamVolume(AudioManager.STREAM_MUSIC) > 0
            ) {
                runCatching {
                    am.adjustStreamVolume(
                        AudioManager.STREAM_MUSIC,
                        AudioManager.ADJUST_UNMUTE,
                        0,
                    )
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun enterHalBtChannelIfSupported() {
        if (halBtChannelEntered || fytBridge.isConnectedToFytService) return
        try {
            val probe = audioManager.getParameters("av_channel")
            if (!probe.isNullOrBlank() && probe.contains("av_channel")) {
                audioManager.setParameters("av_channel_enter=bt")
                halBtChannelEntered = true
            }
        } catch (_: Throwable) {
        }
    }

    private fun exitHalBtChannelIfNeeded() {
        if (!halBtChannelEntered) return
        halBtChannelEntered = false
        runCatching { audioManager.setParameters("av_channel_exit=bt") }
    }

    /**
     * Opens and maintains the Bluetooth A2DP Sink audio output gate on both:
     * - Android 14 / RK3326S (`A2dpSinkStreamHandler`: `transportControls.prepare()` triggers
     *   `AvrcpControllerStateMachine.onPrepare()` -> `A2dpSinkService.requestAudioFocus(device, true)`
     *   -> `informAudioTrackGain(1.0f)` without toggling remote play/pause).
     * - FYT / UIS8581A (`com.syu.ms`: `MODULE_MAIN` `C_APP_ID = APP_ID_BTAV (3)` on `L6315` MCU).
     */
    private fun activateBluetoothAudioGate() {
        if (localMediaPlaying) return
        onYieldLocalMediaSession(true)
        ensureCleanA2dpAudioRouting()
        enterHalBtChannelIfSupported()
        fytBridge.claimBtavAudioChannel(forceRetryLoop = false)

        // 1. Trigger AvrcpControllerStateMachine.onPrepare() -> A2dpSinkService.requestAudioFocus(true)
        runCatching { activeController?.transportControls?.prepare() }

        // 2. Also invoke requestAudioFocus(device, true) on BluetoothA2dpSink profile proxy if exposed
        synchronized(profileProxies) {
            val sinkProxy = profileProxies[PROFILE_A2DP_SINK]
            if (sinkProxy != null && hasConnectPermission()) {
                runCatching {
                    val devices = sinkProxy.connectedDevices
                    val reqMethod = sinkProxy.javaClass.methods.firstOrNull {
                        it.name == "requestAudioFocus" && it.parameterTypes.size == 2
                    }
                    for (dev in devices) {
                        reqMethod?.invoke(sinkProxy, dev, true)
                    }
                }
            }
        }
    }

    private val a2dpGateKeepAliveRunnable = object : Runnable {
        override fun run() {
            if (localMediaPlaying) return
            val streaming = isCurrentlyPlaying()
            if (!bluetoothTabActive && !streaming) return
            if (streaming) {
                cancelDiscoveryQuietly()
                activateBluetoothAudioGate()
            } else if (bluetoothTabActive) {
                ensureCleanA2dpAudioRouting()
                fytBridge.claimBtavAudioChannel(forceRetryLoop = false)
            }
            mainHandler.postDelayed(this, 1400L)
        }
    }

    private fun startA2dpAudioGateKeepAlive() {
        mainHandler.removeCallbacks(a2dpGateKeepAliveRunnable)
        mainHandler.postDelayed(a2dpGateKeepAliveRunnable, 600L)
    }

    private fun stopA2dpAudioGateKeepAlive() {
        mainHandler.removeCallbacks(a2dpGateKeepAliveRunnable)
    }

    fun openBluetoothSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun openMediaAccessSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun connectDevice(address: String, onDone: (Boolean) -> Unit) {
        if (address.isBlank()) {
            onDone(false)
            return
        }
        if (fytBridge.hasHardwareBtControl && fytBridge.connectDevice(address)) {
            mainHandler.postDelayed({ pushBluetoothState(force = true) }, 2300L)
            onDone(true)
            return
        }
        if (!hasConnectPermission()) {
            onDone(false)
            return
        }
        runAsync {
            var initiated = false
            try {
                val adapter = bluetoothAdapter
                if (adapter != null && adapter.isEnabled) {
                    cancelDiscoveryQuietly()
                    val target = runCatching {
                        adapter.bondedDevices?.firstOrNull {
                            it.address.equals(address, ignoreCase = true)
                        } ?: adapter.getRemoteDevice(address)
                    }.getOrNull()

                    if (target != null) {
                        for (profileId in listOf(
                            PROFILE_A2DP_SINK,
                            PROFILE_AVRCP_CONTROLLER,
                            BluetoothProfile.A2DP,
                        )) {
                            val proxy = synchronized(profileProxies) { profileProxies[profileId] }
                                ?: continue
                            val ok = runCatching {
                                val m = proxy.javaClass.getMethod(
                                    "connect",
                                    BluetoothDevice::class.java,
                                )
                                (m.invoke(proxy, target) as? Boolean) ?: true
                            }.getOrDefault(false)
                            if (ok) initiated = true
                        }
                    }
                }
            } catch (_: Throwable) {
            }
            mainHandler.post {
                connectBluetoothMediaBrowser()
                refreshActiveController()
                pushBluetoothState(force = true)
                onDone(initiated)
            }
            mainHandler.postDelayed({ pushBluetoothState(force = true) }, 1600L)
        }
    }

    fun executeCommand(command: String, positionMs: Long = 0L) {
        cancelDiscoveryQuietly()
        localMediaPlaying = false
        ensureCleanA2dpAudioRouting()
        refreshActiveController()

        val controller = activeController
        val controls = controller?.transportControls

        when (command) {
            "play" -> {
                fallbackPlaying = true
                activateBluetoothAudioGate()
                startA2dpAudioGateKeepAlive()
                val handledByFyt = fytBridge.executeBtCommand("play")
                if (controls != null) {
                    runCatching { controls.prepare() }
                    runCatching { controls.play() }
                } else if (!handledByFyt) {
                    dispatchMediaKeyToBluetooth(KeyEvent.KEYCODE_MEDIA_PLAY)
                }
                // Re-verify A2DP Sink audio focus at 500ms, 1500ms, and 2600ms so neither
                // RK3326S A2dpSinkStreamHandler nor FYT com.syu.ms drops gain at the 2s mark.
                for (delay in longArrayOf(500L, 1500L, 2600L)) {
                    mainHandler.postDelayed({
                        if (!localMediaPlaying && (fallbackPlaying != false || isCurrentlyPlaying())) {
                            activateBluetoothAudioGate()
                        }
                    }, delay)
                }
            }
            "pause" -> {
                fallbackPlaying = false
                val handledByFyt = fytBridge.executeBtCommand("pause")
                if (controls != null) {
                    runCatching { controls.pause() }
                } else if (!handledByFyt) {
                    dispatchMediaKeyToBluetooth(KeyEvent.KEYCODE_MEDIA_PAUSE)
                }
            }
            "play_pause" -> {
                val playing = isCurrentlyPlaying()
                if (playing) {
                    executeCommand("pause")
                    return
                } else {
                    executeCommand("play")
                    return
                }
            }
            "next" -> {
                activateBluetoothAudioGate()
                val handledByFyt = fytBridge.executeBtCommand("next")
                if (controls != null) {
                    runCatching { controls.skipToNext() }
                } else if (!handledByFyt) {
                    dispatchMediaKeyToBluetooth(KeyEvent.KEYCODE_MEDIA_NEXT)
                }
            }
            "previous" -> {
                activateBluetoothAudioGate()
                val handledByFyt = fytBridge.executeBtCommand("previous")
                if (controls != null) {
                    runCatching { controls.skipToPrevious() }
                } else if (!handledByFyt) {
                    dispatchMediaKeyToBluetooth(KeyEvent.KEYCODE_MEDIA_PREVIOUS)
                }
            }
            "seek" -> {
                if (controls != null && positionMs >= 0L) {
                    runCatching { controls.seekTo(positionMs) }
                }
            }
            "toggle_shuffle" -> {
                shuffleEnabled = !shuffleEnabled
                sendCustomOrReflectedMode(controller, isShuffle = true)
            }
            "cycle_repeat" -> {
                repeatMode = when (repeatMode) {
                    "off" -> "all"
                    "all" -> "one"
                    else -> "off"
                }
                sendCustomOrReflectedMode(controller, isShuffle = false)
            }
        }
        pushBluetoothState(force = true)
        mainHandler.postDelayed({ pushBluetoothState(force = true) }, 350L)
    }

    private fun sendCustomOrReflectedMode(controller: MediaController?, isShuffle: Boolean) {
        val controls = controller?.transportControls ?: return
        try {
            val customActions = controller.playbackState?.customActions.orEmpty()
            val needle = if (isShuffle) "shuffle" else "repeat"
            val matched = customActions.firstOrNull {
                it.action.lowercase(Locale.ROOT).contains(needle) ||
                    it.name.toString().lowercase(Locale.ROOT).contains(needle)
            }
            if (matched != null) {
                controls.sendCustomAction(matched, matched.extras ?: Bundle())
                return
            }
            if (isShuffle) {
                val modeInt = if (shuffleEnabled) 1 else 0
                runCatching {
                    controls.javaClass
                        .getMethod("setShuffleMode", Int::class.javaPrimitiveType)
                        .invoke(controls, modeInt)
                }
            } else {
                val modeInt = when (repeatMode) {
                    "one" -> 1
                    "all" -> 2
                    else -> 0
                }
                runCatching {
                    controls.javaClass
                        .getMethod("setRepeatMode", Int::class.javaPrimitiveType)
                        .invoke(controls, modeInt)
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun dispatchMediaKeyToBluetooth(keyCode: Int) {
        try {
            // Yield RoadBeat's own MediaSession so Android routes the media key directly to the
            // Bluetooth AVRCP service instead of looping back into MainActivity.
            onYieldLocalMediaSession(true)
            val now = SystemClock.uptimeMillis()
            val down = KeyEvent(now, now, KeyEvent.ACTION_DOWN, keyCode, 0)
            val up = KeyEvent(now, now, KeyEvent.ACTION_UP, keyCode, 0)
            audioManager.dispatchMediaKeyEvent(down)
            audioManager.dispatchMediaKeyEvent(up)
        } catch (_: Throwable) {
        }
    }

    private fun isCurrentlyPlaying(): Boolean {
        if (fytBridge.hasHardwareBtControl && fytBridge.isStreamingNow()) {
            return true
        }
        val state = activeController?.playbackState?.state
        if (state == PlaybackState.STATE_PLAYING || state == PlaybackState.STATE_FAST_FORWARDING) {
            return true
        }
        if (state == PlaybackState.STATE_PAUSED || state == PlaybackState.STATE_STOPPED) {
            return false
        }
        return a2dpSinkStreaming || (fallbackPlaying == true)
    }

    fun readSnapshotSync(): Map<String, Any?> {
        val adapter = bluetoothAdapter
        val fytActive = fytBridge.hasHardwareBtControl
        val supported = adapter != null || fytActive
        val hasPerm = hasConnectPermission() || fytActive
        val enabled = fytActive || runCatching { adapter?.isEnabled == true }.getOrDefault(false)

        val pairedList = ArrayList<Map<String, Any?>>()
        var connectedName: String? = null
        var connectedAddress: String? = null

        if (fytActive) {
            if (fytBridge.phoneConnected) {
                connectedName = fytBridge.phoneName ?: "Bluetooth Phone"
            }
            for (entry in fytBridge.pairedDevicesList()) {
                pairedList.add(entry)
                if (connectedAddress == null && entry["connected"] == true) {
                    connectedAddress = entry["address"] as? String
                }
            }
        }

        if (adapter != null && enabled && hasConnectPermission()) {
            val profileConnected = HashSet<String>()
            synchronized(profileProxies) {
                for ((_, proxy) in profileProxies) {
                    runCatching {
                        for (dev in proxy.connectedDevices) {
                            dev.address?.uppercase(Locale.ROOT)?.let { profileConnected.add(it) }
                            if (connectedAddress == null) {
                                connectedAddress = dev.address
                                connectedName = connectedName ?: safeDeviceName(dev)
                            }
                        }
                    }
                }
            }

            val existingAddrs = pairedList.mapNotNull {
                (it["address"] as? String)?.uppercase(Locale.ROOT)
            }.toHashSet()

            val bonded = runCatching { adapter.bondedDevices.orEmpty() }.getOrDefault(emptySet())
            for (device in bonded) {
                val addr = device.address ?: continue
                val upper = addr.uppercase(Locale.ROOT)
                val connected = profileConnected.contains(upper) || isDeviceAclConnected(device)
                val name = safeDeviceName(device)
                if (connected && connectedAddress == null) {
                    connectedAddress = addr
                    connectedName = connectedName ?: name
                }
                if (!existingAddrs.contains(upper)) {
                    pairedList.add(
                        mapOf(
                            "name" to name,
                            "address" to addr,
                            "connected" to connected,
                        )
                    )
                }
            }
        }
        pairedList.sortByDescending { it["connected"] == true }

        val controller = activeController
        val metadata = controller?.metadata
        val pbState = controller?.playbackState

        val rawTitle = metadata?.getString(MediaMetadata.METADATA_KEY_TITLE)
            ?.takeIf { it.isNotBlank() }
            ?: metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
                ?.takeIf { it.isNotBlank() }
            ?: fytBridge.title?.takeIf { it.isNotBlank() }
            ?: fallbackTitle
        val rawArtist = metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST)
            ?.takeIf { it.isNotBlank() }
            ?: metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
                ?.takeIf { it.isNotBlank() }
            ?: metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
                ?.takeIf { it.isNotBlank() }
            ?: fytBridge.artist?.takeIf { it.isNotBlank() }
            ?: fallbackArtist
        val rawAlbum = metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM)
            ?.takeIf { it.isNotBlank() }
            ?: metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION)
                ?.takeIf { it.isNotBlank() }
            ?: fytBridge.album?.takeIf { it.isNotBlank() }
            ?: fallbackAlbum

        val metaDuration = metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L
        val durationMs = when {
            metaDuration > 0L -> metaDuration
            fytBridge.durationMs > 0L -> fytBridge.durationMs
            else -> fallbackDurationMs
        }

        val playing = isCurrentlyPlaying()
        val speed = pbState?.playbackSpeed?.toDouble() ?: if (playing) 1.0 else 0.0
        val basePos = when {
            pbState != null && pbState.position > 0L -> pbState.position
            fytBridge.positionMs > 0L -> fytBridge.positionMs
            else -> 0L
        }
        val lastUpdate = pbState?.lastPositionUpdateTime ?: 0L
        val computedPos = if (playing && pbState != null && lastUpdate > 0L && speed > 0.0) {
            val elapsed = (SystemClock.elapsedRealtime() - lastUpdate).coerceAtLeast(0L)
            val est = basePos + (elapsed * speed).toLong()
            if (durationMs > 0L) est.coerceAtMost(durationMs) else est
        } else {
            basePos
        }

        val artPath = extractAndCachePhoneArtwork(metadata, rawTitle, rawArtist)
        val isConnected = fytBridge.phoneConnected ||
            connectedAddress != null ||
            (enabled && (playing || rawTitle != null || mediaBrowser?.isConnected == true && controller != null))

        if (isConnected && playing && !localMediaPlaying) {
            cancelDiscoveryQuietly()
            mainHandler.post {
                activateBluetoothAudioGate()
                startA2dpAudioGateKeepAlive()
            }
        }

        return mapOf(
            "supported" to supported,
            "enabled" to enabled,
            "hasPermission" to hasPerm,
            "notificationAccess" to (isNotificationListenerEnabled() || controller != null || fytActive),
            "connected" to isConnected,
            "deviceName" to (connectedName ?: if (isConnected) "Bluetooth Phone" else null),
            "deviceAddress" to connectedAddress,
            "pairedDevices" to pairedList,
            "playing" to playing,
            "title" to rawTitle,
            "artist" to rawArtist,
            "album" to rawAlbum,
            "artworkPath" to artPath,
            "positionMs" to computedPos,
            "durationMs" to durationMs.coerceAtLeast(0L),
            "playbackSpeed" to speed,
            "shuffle" to shuffleEnabled,
            "repeatMode" to repeatMode,
        )
    }

    fun pushBluetoothState(force: Boolean = false) {
        runAsync {
            val snap = try {
                readSnapshotSync()
            } catch (_: Throwable) {
                return@runAsync
            }
            val sig = "${snap["enabled"]}|${snap["hasPermission"]}|${snap["notificationAccess"]}|" +
                "${snap["connected"]}|${snap["deviceName"]}|${snap["playing"]}|${snap["title"]}|" +
                "${snap["artist"]}|${snap["album"]}|${snap["artworkPath"]}|${snap["durationMs"]}|" +
                "${(snap["positionMs"] as? Long ?: 0L) / 1000L}|${snap["shuffle"]}|${snap["repeatMode"]}|" +
                "${(snap["pairedDevices"] as? List<*>)?.size ?: 0}"
            if (!force && sig == lastPushedStateSig) return@runAsync
            lastPushedStateSig = sig

            val payload = HashMap<String, Any?>(snap.size + 1)
            payload.putAll(snap)
            payload["type"] = "bluetooth"
            mainHandler.post {
                onPushEvent(payload)
            }
        }
    }

    private fun extractAndCachePhoneArtwork(
        metadata: MediaMetadata?,
        title: String?,
        artist: String?,
    ): String? {
        if (metadata == null) {
            if (title == null) {
                cachedArtSignature = null
                cachedArtPath = null
            }
            return cachedArtPath?.takeIf { File(it).isFile }
        }

        val bitmap: Bitmap? = runCatching {
            metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_ART)
                ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
        }.getOrNull()

        val artUriStr: String? = runCatching {
            metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI)?.takeIf { it.isNotBlank() }
                ?: metadata.getString(MediaMetadata.METADATA_KEY_ART_URI)?.takeIf { it.isNotBlank() }
                ?: metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI)?.takeIf { it.isNotBlank() }
        }.getOrNull()

        if (bitmap == null && artUriStr == null) {
            cachedArtSignature = null
            cachedArtPath = null
            return null
        }

        val sig = buildArtworkSignature(bitmap, artUriStr, title, artist)
        val existingPath = cachedArtPath
        if (sig == cachedArtSignature && existingPath != null && File(existingPath).isFile) {
            return existingPath
        }

        val dir = File(activity.filesDir, "bt_thumbs").apply { mkdirs() }
        val outFile = File(dir, "bt_${sha1Short(sig)}.jpg")
        if (outFile.isFile && outFile.length() > 0L) {
            cachedArtSignature = sig
            cachedArtPath = outFile.absolutePath
            return outFile.absolutePath
        }

        val resolvedBitmap = bitmap ?: decodeUriBitmap(artUriStr) ?: return null
        return try {
            val scaled = scaleDownIfNeeded(resolvedBitmap, maxSide = 600)
            FileOutputStream(outFile).use { fos ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 88, fos)
            }
            if (scaled !== resolvedBitmap && bitmap !== scaled) {
                runCatching { scaled.recycle() }
            }
            if (bitmap == null) {
                runCatching { resolvedBitmap.recycle() }
            }
            pruneOldBtThumbs(dir, keep = 16)
            cachedArtSignature = sig
            cachedArtPath = outFile.absolutePath
            outFile.absolutePath
        } catch (_: Throwable) {
            null
        }
    }

    private fun buildArtworkSignature(
        bmp: Bitmap?,
        uriStr: String?,
        title: String?,
        artist: String?,
    ): String {
        if (bmp != null && !bmp.isRecycled && bmp.width > 0 && bmp.height > 0) {
            val p1 = runCatching { bmp.getPixel(bmp.width / 2, bmp.height / 2) }.getOrDefault(0)
            val p2 = runCatching { bmp.getPixel(bmp.width / 4, bmp.height / 4) }.getOrDefault(0)
            val p3 = runCatching { bmp.getPixel((bmp.width * 3) / 4, (bmp.height * 3) / 4) }.getOrDefault(0)
            return "bmp:${bmp.width}x${bmp.height}:$p1:$p2:$p3:${title.orEmpty()}:${artist.orEmpty()}"
        }
        return "uri:${uriStr.orEmpty()}:${title.orEmpty()}:${artist.orEmpty()}"
    }

    private fun decodeUriBitmap(uriStr: String?): Bitmap? {
        if (uriStr.isNullOrBlank()) return null
        return try {
            val uri = Uri.parse(uriStr)
            when (uri.scheme?.lowercase(Locale.ROOT)) {
                "file" -> uri.path?.let { BitmapFactory.decodeFile(it) }
                "content", "android.resource" -> {
                    activity.contentResolver.openInputStream(uri)?.use { stream ->
                        BitmapFactory.decodeStream(stream)
                    }
                }
                else -> if (uriStr.startsWith("/")) BitmapFactory.decodeFile(uriStr) else null
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun scaleDownIfNeeded(src: Bitmap, maxSide: Int): Bitmap {
        val largest = max(src.width, src.height)
        if (largest <= maxSide || largest <= 0) return src
        val ratio = maxSide.toFloat() / largest.toFloat()
        val w = (src.width * ratio).toInt().coerceAtLeast(1)
        val h = (src.height * ratio).toInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(src, w, h, true)
    }

    private fun pruneOldBtThumbs(dir: File, keep: Int) {
        val files = dir.listFiles() ?: return
        if (files.size <= keep) return
        files.sortedByDescending { it.lastModified() }
            .drop(keep)
            .forEach { runCatching { it.delete() } }
    }

    private fun sha1Short(input: String): String {
        return try {
            val bytes = MessageDigest.getInstance("SHA-1").digest(input.toByteArray(Charsets.UTF_8))
            bytes.take(8).joinToString("") { "%02x".format(it) }
        } catch (_: Throwable) {
            input.hashCode().toUInt().toString(16)
        }
    }

    private fun safeDeviceName(device: BluetoothDevice): String {
        if (!hasConnectPermission()) return "Phone"
        return try {
            device.name?.takeIf { it.isNotBlank() } ?: device.address ?: "Phone"
        } catch (_: SecurityException) {
            "Phone"
        }
    }

    private fun isDeviceAclConnected(device: BluetoothDevice): Boolean {
        return try {
            val m = device.javaClass.getMethod("isConnected")
            (m.invoke(device) as? Boolean) == true
        } catch (_: Throwable) {
            false
        }
    }

    private fun openProfileProxies() {
        val adapter = bluetoothAdapter ?: return
        val listener = object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                synchronized(profileProxies) {
                    profileProxies[profile] = proxy
                }
                pushBluetoothState(force = true)
            }

            override fun onServiceDisconnected(profile: Int) {
                synchronized(profileProxies) {
                    profileProxies.remove(profile)
                }
                pushBluetoothState(force = true)
            }
        }
        for (profileId in listOf(BluetoothProfile.A2DP, PROFILE_A2DP_SINK, PROFILE_AVRCP_CONTROLLER)) {
            runCatching { adapter.getProfileProxy(activity, listener, profileId) }
        }
    }

    private fun closeProfileProxies() {
        val adapter = bluetoothAdapter
        val copy = synchronized(profileProxies) {
            val map = HashMap(profileProxies)
            profileProxies.clear()
            map
        }
        if (adapter != null) {
            for ((profile, proxy) in copy) {
                runCatching { adapter.closeProfileProxy(profile, proxy) }
            }
        }
    }

    private fun discoverBluetoothBrowserCandidates(): List<ComponentName> {
        val list = LinkedHashSet<ComponentName>()
        try {
            val intent = Intent("android.media.browse.MediaBrowserService")
            @Suppress("DEPRECATION")
            val services = activity.packageManager.queryIntentServices(intent, 0)
            for (ri in services) {
                val si = ri.serviceInfo ?: continue
                if (si.packageName == activity.packageName) continue
                val combined = "${si.packageName}/${si.name}".lowercase(Locale.ROOT)
                if (BT_PACKAGE_HINTS.any { combined.contains(it) }) {
                    list.add(ComponentName(si.packageName, si.name))
                }
            }
        } catch (_: Throwable) {
        }
        list.add(
            ComponentName(
                "com.android.bluetooth",
                "com.android.bluetooth.avrcpcontroller.BluetoothMediaBrowserService",
            )
        )
        list.add(
            ComponentName(
                "com.android.bluetooth",
                "com.android.bluetooth.a2dpsink.mbs.A2dpMediaBrowserService",
            )
        )
        return list.toList()
    }

    private fun connectBluetoothMediaBrowser() {
        mainHandler.post {
            if (browserConnecting || mediaBrowser?.isConnected == true) return@post
            if (browserCandidates.isEmpty()) {
                browserCandidates = discoverBluetoothBrowserCandidates()
                browserCandidateIndex = 0
            }
            tryNextBrowserCandidate()
        }
    }

    private fun tryNextBrowserCandidate() {
        disconnectMediaBrowser()
        if (browserCandidateIndex >= browserCandidates.size) {
            browserCandidateIndex = 0
            browserConnecting = false
            return
        }
        val candidate = browserCandidates[browserCandidateIndex++]
        browserConnecting = true
        try {
            lateinit var browserRef: MediaBrowser
            val callback = object : MediaBrowser.ConnectionCallback() {
                override fun onConnected() {
                    browserConnecting = false
                    try {
                        val rootId = runCatching { browserRef.root }.getOrNull()
                        if (!rootId.isNullOrBlank()) {
                            runCatching {
                                browserRef.subscribe(
                                    rootId,
                                    object : MediaBrowser.SubscriptionCallback() {},
                                )
                            }
                        }
                        val controller = MediaController(activity, browserRef.sessionToken)
                        attachActiveController(controller)
                        if (!localMediaPlaying && (bluetoothTabActive || isCurrentlyPlaying())) {
                            activateBluetoothAudioGate()
                            startA2dpAudioGateKeepAlive()
                        }
                        pushBluetoothState(force = true)
                    } catch (_: Throwable) {
                    }
                }

                override fun onConnectionSuspended() {
                    browserConnecting = false
                    refreshActiveController()
                    pushBluetoothState(force = true)
                }

                override fun onConnectionFailed() {
                    browserConnecting = false
                    if (browserCandidateIndex < browserCandidates.size) {
                        tryNextBrowserCandidate()
                    }
                }
            }
            browserRef = MediaBrowser(activity, candidate, callback, null)
            mediaBrowser = browserRef
            browserRef.connect()
        } catch (_: Throwable) {
            browserConnecting = false
            if (browserCandidateIndex < browserCandidates.size) {
                tryNextBrowserCandidate()
            }
        }
    }

    private fun disconnectMediaBrowser() {
        browserConnecting = false
        mediaBrowser?.let { browser ->
            runCatching { browser.disconnect() }
        }
        mediaBrowser = null
    }

    private fun registerMediaSessionWatcher() {
        try {
            val mgr = activity.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
                ?: return
            sessionManager = mgr
            unregisterMediaSessionWatcher()
            if (!isNotificationListenerEnabled()) return

            val component = ComponentName(activity, BluetoothMediaListenerService::class.java)
            val listener = MediaSessionManager.OnActiveSessionsChangedListener { controllers ->
                selectExternalBluetoothController(controllers.orEmpty())
                pushBluetoothState(force = true)
            }
            mgr.addOnActiveSessionsChangedListener(listener, component, mainHandler)
            activeSessionsListener = listener
            selectExternalBluetoothController(mgr.getActiveSessions(component))
        } catch (_: SecurityException) {
        } catch (_: Throwable) {
        }
    }

    private fun unregisterMediaSessionWatcher() {
        val listener = activeSessionsListener ?: return
        activeSessionsListener = null
        runCatching { sessionManager?.removeOnActiveSessionsChangedListener(listener) }
    }

    private fun refreshActiveController() {
        try {
            val browser = mediaBrowser
            if (browser != null && browser.isConnected) {
                val browserController = MediaController(activity, browser.sessionToken)
                if (browserController.metadata != null || browserController.playbackState != null) {
                    attachActiveController(browserController)
                    return
                }
            }
        } catch (_: Throwable) {
        }

        if (isNotificationListenerEnabled()) {
            try {
                val component = ComponentName(activity, BluetoothMediaListenerService::class.java)
                val controllers = sessionManager?.getActiveSessions(component).orEmpty()
                selectExternalBluetoothController(controllers)
            } catch (_: Throwable) {
            }
        }
    }

    private fun isBluetoothOrRemoteController(ctrl: MediaController): Boolean {
        val pkg = ctrl.packageName.lowercase(Locale.ROOT)
        if (BT_PACKAGE_HINTS.any { pkg.contains(it) }) return true
        return ctrl.playbackInfo?.playbackType ==
            MediaController.PlaybackInfo.PLAYBACK_TYPE_REMOTE
    }

    private fun selectExternalBluetoothController(controllers: List<MediaController>) {
        val external = controllers.filter {
            it.packageName != activity.packageName && isBluetoothOrRemoteController(it)
        }
        if (external.isEmpty()) return

        val chosen = external.firstOrNull { ctrl ->
            ctrl.playbackState?.state == PlaybackState.STATE_PLAYING
        } ?: external.first()

        attachActiveController(chosen)
    }

    private fun attachActiveController(controller: MediaController) {
        val current = activeController
        if (current != null && current.sessionToken == controller.sessionToken) {
            return
        }
        detachActiveController()
        val cb = object : MediaController.Callback() {
            override fun onPlaybackStateChanged(state: PlaybackState?) {
                syncModesFromPlaybackState(state)
                if (!localMediaPlaying &&
                    (state?.state == PlaybackState.STATE_PLAYING || bluetoothTabActive)
                ) {
                    activateBluetoothAudioGate()
                    startA2dpAudioGateKeepAlive()
                }
                pushBluetoothState()
            }

            override fun onMetadataChanged(metadata: MediaMetadata?) {
                pushBluetoothState(force = true)
            }

            override fun onSessionDestroyed() {
                detachActiveController()
                refreshActiveController()
                pushBluetoothState(force = true)
            }
        }
        try {
            controller.registerCallback(cb, mainHandler)
            activeController = controller
            controllerCallback = cb
            syncModesFromPlaybackState(controller.playbackState)
        } catch (_: Throwable) {
        }
    }

    private fun syncModesFromPlaybackState(state: PlaybackState?) {
        val extras = state?.extras ?: return
        for (key in extras.keySet()) {
            val lower = key.lowercase(Locale.ROOT)
            if (lower.contains("shuffle")) {
                when (val v = extras.get(key)) {
                    is Boolean -> shuffleEnabled = v
                    is Number -> shuffleEnabled = v.toInt() > 0
                    is String -> shuffleEnabled =
                        v.equals("on", true) || v.equals("all", true) || v == "1"
                }
            } else if (lower.contains("repeat")) {
                when (val v = extras.get(key)) {
                    is Number -> repeatMode = when (v.toInt()) {
                        1 -> "one"
                        2, 3 -> "all"
                        else -> "off"
                    }
                    is String -> repeatMode = when {
                        v.contains("one", true) || v.contains("single", true) -> "one"
                        v.contains("all", true) || v.contains("group", true) -> "all"
                        else -> "off"
                    }
                }
            }
        }
    }

    private fun detachActiveController() {
        val ctrl = activeController
        val cb = controllerCallback
        activeController = null
        controllerCallback = null
        if (ctrl != null && cb != null) {
            runCatching { ctrl.unregisterCallback(cb) }
        }
    }

    private fun registerBluetoothReceiver() {
        unregisterBluetoothReceiver()
        val filter = IntentFilter().apply {
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(BluetoothAdapter.ACTION_CONNECTION_STATE_CHANGED)
            addAction(BluetoothDevice.ACTION_ACL_CONNECTED)
            addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
            addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
            addAction(BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED)
            addAction(BluetoothA2dp.ACTION_PLAYING_STATE_CHANGED)
            addAction(ACTION_A2DP_SINK_CONNECTION)
            addAction(ACTION_A2DP_SINK_PLAYING)
            addAction(ACTION_AVRCP_CONNECTION)
            addAction(ACTION_AVRCP_TRACK_EVENT)
            addAction(ACTION_AVRCP_BROWSE_CONNECTION)
            addAction("com.android.music.metachanged")
            addAction("com.android.music.playstatechanged")
        }

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val action = intent?.action ?: return
                when (action) {
                    BluetoothDevice.ACTION_ACL_CONNECTED,
                    BluetoothAdapter.ACTION_CONNECTION_STATE_CHANGED,
                    BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED,
                    ACTION_A2DP_SINK_CONNECTION,
                    ACTION_AVRCP_CONNECTION,
                    ACTION_AVRCP_BROWSE_CONNECTION -> {
                        cancelDiscoveryQuietly()
                        browserCandidates = emptyList()
                        browserCandidateIndex = 0
                        connectBluetoothMediaBrowser()
                        mainHandler.postDelayed({
                            refreshActiveController()
                            pushBluetoothState(force = true)
                        }, 700L)
                    }
                    BluetoothDevice.ACTION_ACL_DISCONNECTED -> {
                        a2dpSinkStreaming = false
                        fallbackPlaying = false
                        mainHandler.postDelayed({ pushBluetoothState(force = true) }, 400L)
                    }
                    ACTION_A2DP_SINK_PLAYING,
                    BluetoothA2dp.ACTION_PLAYING_STATE_CHANGED -> {
                        val state = intent.getIntExtra(
                            BluetoothProfile.EXTRA_STATE,
                            BluetoothA2dp.STATE_NOT_PLAYING,
                        )
                        a2dpSinkStreaming = (state == BluetoothA2dp.STATE_PLAYING)
                        if (a2dpSinkStreaming && !localMediaPlaying) {
                            cancelDiscoveryQuietly()
                            activateBluetoothAudioGate()
                            startA2dpAudioGateKeepAlive()
                        }
                    }
                    ACTION_AVRCP_TRACK_EVENT,
                    "com.android.music.metachanged",
                    "com.android.music.playstatechanged" -> {
                        intent.getStringExtra("track")?.takeIf { it.isNotBlank() }?.let {
                            fallbackTitle = it
                        }
                        intent.getStringExtra("artist")?.takeIf { it.isNotBlank() }?.let {
                            fallbackArtist = it
                        }
                        intent.getStringExtra("album")?.takeIf { it.isNotBlank() }?.let {
                            fallbackAlbum = it
                        }
                        val dur = intent.getLongExtra("duration", -1L)
                        if (dur > 0L) fallbackDurationMs = dur
                        if (intent.hasExtra("playing")) {
                            fallbackPlaying = intent.getBooleanExtra("playing", false)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(
                                "android.bluetooth.avrcp-controller.profile.extra.METADATA",
                                MediaMetadata::class.java,
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra<MediaMetadata>(
                                "android.bluetooth.avrcp-controller.profile.extra.METADATA"
                            )
                        }?.let { meta ->
                            meta.getString(MediaMetadata.METADATA_KEY_TITLE)
                                ?.takeIf { it.isNotBlank() }
                                ?.let { fallbackTitle = it }
                            meta.getString(MediaMetadata.METADATA_KEY_ARTIST)
                                ?.takeIf { it.isNotBlank() }
                                ?.let { fallbackArtist = it }
                            meta.getString(MediaMetadata.METADATA_KEY_ALBUM)
                                ?.takeIf { it.isNotBlank() }
                                ?.let { fallbackAlbum = it }
                            val metaDur = meta.getLong(MediaMetadata.METADATA_KEY_DURATION)
                            if (metaDur > 0L) fallbackDurationMs = metaDur
                            extractAndCachePhoneArtwork(meta, fallbackTitle, fallbackArtist)
                        }
                    }
                }
                refreshActiveController()
                pushBluetoothState(force = true)
            }
        }

        btReceiver = receiver
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                activity.registerReceiver(receiver, filter)
            }
        } catch (_: Throwable) {
        }
    }

    private fun unregisterBluetoothReceiver() {
        val receiver = btReceiver ?: return
        btReceiver = null
        runCatching { activity.unregisterReceiver(receiver) }
    }

    private fun runAsync(block: () -> Unit) {
        try {
            if (!btExecutor.isShutdown) {
                btExecutor.execute(block)
            }
        } catch (_: Throwable) {
        }
    }
}
