package com.example.road_beat

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.ContentObserver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.hardware.usb.UsbManager
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.media.ThumbnailUtils
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.os.storage.StorageManager
import android.os.storage.StorageVolume
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.util.Size
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Callable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "road_beat/system_methods"
        private const val EVENT_CHANNEL = "road_beat/system_events"
        private const val ACTION_VOLUME_CHANGED = "android.media.VOLUME_CHANGED_ACTION"
        private const val REQ_USB_DOCUMENT_TREE = 4091
        private const val META_CACHE_FILE = "media_meta_v8.tsv"

        @Volatile
        private var activeInstance: MainActivity? = null

        fun dispatchExternalEvent(payload: Map<String, Any>) {
            val activity = activeInstance ?: return
            activity.mainHandler.post {
                runCatching { activity.eventSink?.success(payload) }
            }
        }

        fun currentMediaSessionToken(): MediaSession.Token? =
            activeInstance?.mediaSession?.sessionToken

        fun notifyBluetoothSessionRefresh() {
            activeInstance?.bluetoothBridge?.onNotificationListenerChanged()
        }

        private val AUDIO_EXTENSIONS = setOf(
            "mp3", "flac", "wav", "m4a", "aac", "ogg", "opus", "wma"
        )
        private val VIDEO_EXTENSIONS = setOf(
            "mp4", "mkv", "mov", "avi", "webm", "m4v", "3gp", "ts"
        )
        private val SIDECAR_IMAGE_EXTENSIONS = listOf("jpg", "jpeg", "png", "webp")

        // Covers standard Android OTG + Chinese/OEM Android Car Head Units
        // (FYT, TS10/TS18, Topway, Rockchip PX5/PX6, Allwinner T3/T8, MTK 8227L, Qualcomm).
        private val KNOWN_USB_PARENT_DIRS = listOf(
            "/storage/udisk",
            "/storage/udisk0",
            "/storage/udisk1",
            "/storage/udisk2",
            "/storage/udisk3",
            "/storage/usbotg",
            "/storage/usb",
            "/storage/usb0",
            "/storage/usb1",
            "/storage/usb2",
            "/storage/usbdisk",
            "/storage/usbdisk1",
            "/storage/usbdisk2",
            "/mnt/usb_storage",
            "/mnt/usb_storage1",
            "/mnt/usb_storage2",
            "/mnt/usbotg",
            "/mnt/usb",
            "/mnt/udisk",
            "/mnt/udisk1",
            "/mnt/udisk2",
            "/mnt/usbhost",
            "/mnt/usbhost0",
            "/mnt/usbhost1",
            "/mnt/media_rw",
            "/mnt/sdcard/usbStorage",
            "/mnt/external_sd",
        )

        private val USB_FILESYSTEM_TYPES = setOf(
            "vfat", "exfat", "texfat", "sdfat", "ntfs", "fuseblk", "ufsd", "msdos", "iso9660"
        )

        private val IGNORED_STORAGE_NAMES = setOf(
            "emulated", "self", "enc_emulated", "runtime", "asec",
            "obb", "secure", "pass_through", "knox-emulated", "sdcard0"
        )

        private val SKIP_TOP_DIRS = setOf(
            "android",
            "lost.dir",
            "system volume information",
            "\$recycle.bin",
            ".trashes",
            ".spotlight-v100",
            ".fseventsd",
            "found.000",
        )
    }

    private data class UsbSnapshot(
        val connected: Boolean,
        val names: List<String>,
        val paths: List<String>,
        val mediaStoreVolumes: List<String>,
        val mountedRemovableUuids: Map<String, String>,
        val needsAccess: Boolean,
    )

    private data class CachedMediaMeta(
        val thumbStatus: Int, // 1 = own thumb saved, -1 = checked & none exists
        val durationMs: Long,
        val title: String?,
        val artist: String?,
        val album: String?,
        val year: Int?,
        val resolutionLabel: String?,
    )

    private data class UnifiedScanCache(
        val timestampElapsedMs: Long,
        val signature: String,
        val audioEntries: List<Map<String, Any?>>,
        val videoEntries: List<Map<String, Any?>>,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val scanExecutor = Executors.newSingleThreadExecutor()
    // Dedicated fast lane for currently playing / up-next / tapped items so they never queue behind 1,700+ USB batch items.
    private val priorityMetadataExecutor = Executors.newFixedThreadPool(2)
    // 2-3 workers: parallel enough for USB thumbnails, light enough to keep the UI at 60fps on a quad-core A35.
    private val metadataExecutor = Executors.newFixedThreadPool(
        Runtime.getRuntime().availableProcessors().coerceIn(2, 3)
    )
    // Waits for batches of metadata tasks without ever blocking the scan thread or a worker.
    private val batchCoordinator = Executors.newCachedThreadPool()
    private val watchdogExecutor = Executors.newSingleThreadScheduledExecutor()

    private val scanLock = Any()
    @Volatile
    private var unifiedScanCache: UnifiedScanCache? = null

    private val metaCache = ConcurrentHashMap<String, CachedMediaMeta>()
    @Volatile
    private var metaCacheLoaded = false
    @Volatile
    private var metaCacheSaveScheduled = false

    private val pendingUsbChecks = mutableListOf<Runnable>()
    private val promptedUsbUuids = HashSet<String>()
    private val indexedUsbRoots = ConcurrentHashMap.newKeySet<String>()
    private var watchdogFuture: ScheduledFuture<*>? = null
    private var lastWatchdogMountSig: String? = null
    private var mediaChangeDebounceTask: Runnable? = null
    private var isRequestingUsbTree: Boolean = false
    private var pendingUsbAccessResult: MethodChannel.Result? = null
    private var lastPushedUsbSignature: String? = null

    private var eventSink: EventChannel.EventSink? = null
    private var mediaSession: MediaSession? = null
    private var bluetoothBridge: BluetoothAudioBridge? = null
    private var yieldingMediaSessionToBluetooth: Boolean = false
    private var systemReceiver: BroadcastReceiver? = null
    private var mediaReceiver: BroadcastReceiver? = null
    private var volumeObserver: ContentObserver? = null
    private var audioMediaObserver: ContentObserver? = null
    private var videoMediaObserver: ContentObserver? = null
    private var storageVolumeCallback: Any? = null

    private var lastNonZeroVolumeIndex: Int = -1
    private var lastReportedVolumeIndex: Int = -1
    private var lastReportedMuted: Boolean = false

    private val audioManager: AudioManager
        get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            val command = when (event.keyCode) {
                KeyEvent.KEYCODE_MEDIA_NEXT -> "next"
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> "previous"
                KeyEvent.KEYCODE_MEDIA_PLAY -> "play"
                KeyEvent.KEYCODE_MEDIA_PAUSE -> "pause"
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                KeyEvent.KEYCODE_HEADSETHOOK -> "play_pause"
                KeyEvent.KEYCODE_DPAD_RIGHT -> "next"
                KeyEvent.KEYCODE_DPAD_LEFT -> "previous"
                else -> null
            }
            if (command != null) {
                pushMediaKey(command)
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        scanExecutor.execute {
            migrateLegacyCaches()
            ensureMetaCacheLoaded()
            pruneThumbCache()
        }
        configureMediaSession()
        bluetoothBridge = BluetoothAudioBridge(
            activity = this,
            mainHandler = mainHandler,
            onPushEvent = { payload ->
                runCatching { eventSink?.success(payload) }
            },
            onYieldLocalMediaSession = { yieldToBt ->
                yieldingMediaSessionToBluetooth = yieldToBt
                runCatching { mediaSession?.isActive = !yieldToBt }
                if (yieldToBt) {
                    PlaybackService.update(this, "Road Beat", "Bluetooth Audio", false)
                }
            },
            onHardwareVolumeChanged = {
                pushVolumeState(force = true)
            },
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isUsbConnected" -> {
                        val connected = runCatching { readUsbSnapshot().connected }.getOrDefault(false)
                        result.success(connected)
                    }
                    "getUsbStatus" -> {
                        val map = runCatching { usbSnapshotToMap(readUsbSnapshot()) }.getOrElse {
                            mapOf(
                                "connected" to false,
                                "names" to emptyList<String>(),
                                "paths" to emptyList<String>(),
                                "needsAccess" to false,
                                "forceRescan" to false,
                            )
                        }
                        result.success(map)
                    }
                    "requestUsbAccessIfNeeded" -> {
                        val force = call.argument<Boolean>("force") ?: false
                        // Only launch interactive SAF picker when explicitly requested by user tap (`force == true`),
                        // because Android Go / rk3326s head units often disable DocumentsUI or auto-mount directly.
                        if (!force) {
                            result.success(false)
                        } else {
                            requestUsbDocumentTreeAccessAsync(force = true, channelResult = result)
                        }
                    }
                    "scanNativeMedia" -> {
                        val isVideo = call.argument<Boolean>("isVideo") ?: false
                        val forceRefresh = call.argument<Boolean>("forceRefresh") ?: false
                        safeExecute(scanExecutor, onRejected = { result.success(emptyList<Map<String, Any?>>()) }) {
                            val entries = try {
                                val scanResult = getOrRunUnifiedScan(forceRefresh = forceRefresh)
                                if (isVideo) scanResult.videoEntries else scanResult.audioEntries
                            } catch (_: Throwable) {
                                emptyList()
                            }
                            mainHandler.post { runCatching { result.success(entries) } }
                        }
                    }
                    "extractMediaDetails" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        val mediaStoreUri = call.argument<String>("mediaStoreUri")
                        val isVideo = call.argument<Boolean>("isVideo") ?: false
                        if (uri.isBlank()) {
                            result.success(null)
                        } else {
                            safeExecute(priorityMetadataExecutor, onRejected = { result.success(null) }) {
                                val details = try {
                                    extractNativeMediaDetails(
                                        uriOrPath = uri,
                                        mediaStoreUri = mediaStoreUri,
                                        isVideo = isVideo,
                                    )
                                } catch (_: Throwable) {
                                    null
                                }
                                mainHandler.post { runCatching { result.success(details) } }
                            }
                        }
                    }
                    "extractMediaDetailsBatch" -> {
                        @Suppress("UNCHECKED_CAST")
                        val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        if (items.isEmpty()) {
                            result.success(emptyMap<String, Map<String, Any?>>())
                        } else {
                            safeExecute(batchCoordinator, onRejected = {
                                result.success(emptyMap<String, Map<String, Any?>>())
                            }) {
                                val tasks = ArrayList<Callable<Pair<String, Map<String, Any?>?>>>(items.size)
                                for (item in items) {
                                    val id = item["id"] as? String ?: continue
                                    val uri = item["uri"] as? String ?: continue
                                    if (uri.isBlank()) continue
                                    val mediaStoreUri = item["mediaStoreUri"] as? String
                                    val isVideo = item["isVideo"] == true
                                    tasks.add(Callable<Pair<String, Map<String, Any?>?>> {
                                        val details = try {
                                            extractNativeMediaDetails(
                                                uriOrPath = uri,
                                                mediaStoreUri = mediaStoreUri,
                                                isVideo = isVideo,
                                            )
                                        } catch (_: Throwable) {
                                            null
                                        }
                                        Pair(id, details)
                                    })
                                }
                                val out = HashMap<String, Map<String, Any?>>(tasks.size)
                                try {
                                    // Items of one batch run in parallel on the worker pool.
                                    for (future in metadataExecutor.invokeAll(tasks, 90, TimeUnit.SECONDS)) {
                                        try {
                                            val (id, details) = future.get()
                                            if (details != null) out[id] = details
                                        } catch (_: Throwable) {
                                        }
                                    }
                                } catch (_: Throwable) {
                                }
                                mainHandler.post { runCatching { result.success(out) } }
                            }
                        }
                    }
                    "getPersistentDir" -> result.success(filesDir.absolutePath)
                    "updatePlaybackState" -> {
                        updatePlaybackState(
                            call.argument<String>("title"),
                            call.argument<String>("subtitle"),
                            call.argument<Boolean>("playing") ?: false,
                        )
                        result.success(true)
                    }
                    "moveToBackground" -> {
                        val moved = runCatching { moveTaskToBack(true) }.getOrDefault(false)
                        result.success(moved)
                    }
                    "getSystemVolume" -> result.success(readVolumeSnapshot())
                    "setSystemVolume" -> {
                        val vol = (call.argument<Number>("volume")?.toDouble() ?: 0.5)
                            .coerceIn(0.0, 1.0)
                        setSystemMediaVolume(vol)
                        result.success(readVolumeSnapshot())
                    }
                    "stepSystemVolume" -> {
                        val dir = call.argument<Int>("direction") ?: 0
                        stepSystemMediaVolume(dir)
                        result.success(readVolumeSnapshot())
                    }
                    "toggleSystemMute" -> {
                        toggleSystemMediaMute()
                        result.success(readVolumeSnapshot())
                    }
                    "getBluetoothStatus" -> {
                        val bridge = bluetoothBridge
                        if (bridge == null) {
                            result.success(emptyMap<String, Any?>())
                        } else {
                            safeExecute(scanExecutor, onRejected = {
                                result.success(emptyMap<String, Any?>())
                            }) {
                                val snap = runCatching { bridge.readSnapshotSync() }
                                    .getOrDefault(emptyMap())
                                mainHandler.post { runCatching { result.success(snap) } }
                            }
                        }
                    }
                    "bluetoothCommand" -> {
                        val cmd = call.argument<String>("command") ?: ""
                        val pos = (call.argument<Number>("positionMs")?.toLong() ?: 0L)
                        bluetoothBridge?.executeCommand(cmd, pos)
                        result.success(true)
                    }
                    "connectBluetoothDevice" -> {
                        val address = call.argument<String>("address") ?: ""
                        val bridge = bluetoothBridge
                        if (bridge == null) {
                            result.success(false)
                        } else {
                            bridge.connectDevice(address) { ok ->
                                runCatching { result.success(ok) }
                            }
                        }
                    }
                    "setBluetoothAudioActive" -> {
                        val active = call.argument<Boolean>("active") ?: false
                        bluetoothBridge?.setBluetoothAudioActive(active)
                        result.success(true)
                    }
                    "openBluetoothSettings" -> {
                        result.success(bluetoothBridge?.openBluetoothSettings() ?: false)
                    }
                    "openMediaAccessSettings" -> {
                        result.success(bluetoothBridge?.openMediaAccessSettings() ?: false)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    lastPushedUsbSignature = null
                    registerSystemListeners()
                    startUsbMountWatchdog()
                    bluetoothBridge?.start()
                    pushUsbState(forceRescan = false, onlyIfChanged = false)
                    pushVolumeState(force = true)
                    if (pendingAutoResumeFromIntent) {
                        pendingAutoResumeFromIntent = false
                        mainHandler.post {
                            runCatching { events?.success(mapOf("type" to "auto_resume")) }
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    stopUsbMountWatchdog()
                    bluetoothBridge?.stop()
                    unregisterSystemListeners()
                    eventSink = null
                }
            })
    }

    private fun pushMediaKey(command: String) {
        mainHandler.post {
            runCatching {
                eventSink?.success(mapOf("type" to "media_key", "command" to command))
            }
        }
    }

    private fun configureMediaSession() {
        mediaSession?.release()
        mediaSession = MediaSession(this, "RoadBeatMediaSession").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onSkipToNext() = pushMediaKey("next")
                override fun onSkipToPrevious() = pushMediaKey("previous")
                override fun onPlay() = pushMediaKey("play")
                override fun onPause() = pushMediaKey("pause")
                override fun onStop() = pushMediaKey("pause")
                override fun onFastForward() = pushMediaKey("next")
                override fun onRewind() = pushMediaKey("previous")
            })
            setFlags(
                MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
            )
            setPlaybackState(
                PlaybackState.Builder()
                    .setActions(
                        PlaybackState.ACTION_PLAY or
                            PlaybackState.ACTION_PAUSE or
                            PlaybackState.ACTION_STOP or
                            PlaybackState.ACTION_PLAY_PAUSE or
                            PlaybackState.ACTION_SKIP_TO_NEXT or
                            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                            PlaybackState.ACTION_FAST_FORWARD or
                            PlaybackState.ACTION_REWIND
                    )
                    .setState(PlaybackState.STATE_PAUSED, 0L, 0f)
                    .build()
            )
            isActive = true
        }
    }

    private fun safeExecute(
        executor: java.util.concurrent.ExecutorService,
        onRejected: (() -> Unit)? = null,
        block: () -> Unit,
    ) {
        try {
            if (!executor.isShutdown) {
                executor.execute(block)
            } else {
                onRejected?.invoke()
            }
        } catch (_: Throwable) {
            onRejected?.invoke()
        }
    }

    private var pendingAutoResumeFromIntent: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activeInstance = this
        if (intent?.getBooleanExtra(PlaybackService.EXTRA_AUTO_RESUME, false) == true) {
            pendingAutoResumeFromIntent = true
        }
        // Keeps the process (and the audio/video players) alive while the user is on the car's home screen.
        PlaybackService.ensureRunning(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra(PlaybackService.EXTRA_AUTO_RESUME, false)) {
            if (eventSink != null) {
                mainHandler.post {
                    runCatching { eventSink?.success(mapOf("type" to "auto_resume")) }
                }
            } else {
                pendingAutoResumeFromIntent = true
            }
        }
    }

    private fun updatePlaybackState(title: String?, subtitle: String?, playing: Boolean) {
        bluetoothBridge?.onLocalMediaPlayingChanged(playing)
        mediaSession?.let { session ->
            runCatching {
                session.setMetadata(
                    MediaMetadata.Builder()
                        .putString(MediaMetadata.METADATA_KEY_TITLE, title ?: "Road Beat")
                        .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle ?: "")
                        .build()
                )
                session.setPlaybackState(
                    PlaybackState.Builder()
                        .setActions(
                            PlaybackState.ACTION_PLAY or
                                PlaybackState.ACTION_PAUSE or
                                PlaybackState.ACTION_STOP or
                                PlaybackState.ACTION_PLAY_PAUSE or
                                PlaybackState.ACTION_SKIP_TO_NEXT or
                                PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                                PlaybackState.ACTION_FAST_FORWARD or
                                PlaybackState.ACTION_REWIND
                        )
                        .setState(
                            if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                            PlaybackState.PLAYBACK_POSITION_UNKNOWN,
                            if (playing) 1f else 0f,
                        )
                        .build()
                )
                if (playing) {
                    yieldingMediaSessionToBluetooth = false
                }
                session.isActive = playing || !yieldingMediaSessionToBluetooth
            }
        }
        PlaybackService.update(this, title, subtitle, playing)
    }

    override fun onResume() {
        super.onResume()
        if (!yieldingMediaSessionToBluetooth) {
            mediaSession?.isActive = true
        }
        bluetoothBridge?.onResume()
        if (eventSink != null) {
            startUsbMountWatchdog()
        }
        pushUsbState(forceRescan = true, onlyIfChanged = true)
        pushVolumeState(force = true)
    }

    override fun onPause() {
        stopUsbMountWatchdog()
        flushMetaCacheSync()
        super.onPause()
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_USB_DOCUMENT_TREE) {
            isRequestingUsbTree = false
            val treeUri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (treeUri != null) {
                try {
                    val takeFlags = (data?.flags ?: 0) and
                        (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    val grantFlags = if (takeFlags != 0) takeFlags else Intent.FLAG_GRANT_READ_URI_PERMISSION
                    contentResolver.takePersistableUriPermission(treeUri, grantFlags)
                } catch (_: Exception) {
                    try {
                        contentResolver.takePersistableUriPermission(
                            treeUri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    } catch (_: Exception) {
                    }
                }
            }

            val startedAnother = if (treeUri != null) {
                requestUsbDocumentTreeAccessIfNeeded(force = false)
            } else {
                false
            }
            if (!startedAnother) {
                invalidateUnifiedScanCache()
                val callback = pendingUsbAccessResult
                pendingUsbAccessResult = null
                callback?.success(treeUri != null)
                pushUsbState(forceRescan = true)
                val sink = eventSink
                if (sink != null) {
                    mainHandler.post { sink.success(mapOf("type" to "media_changed")) }
                }
            }
        }
    }

    override fun onDestroy() {
        if (activeInstance === this) {
            activeInstance = null
        }
        mediaSession?.let { session ->
            runCatching {
                session.isActive = false
                session.release()
            }
        }
        mediaSession = null
        pendingUsbAccessResult?.success(false)
        pendingUsbAccessResult = null
        stopUsbMountWatchdog()
        bluetoothBridge?.destroy()
        bluetoothBridge = null
        unregisterSystemListeners()
        flushMetaCacheSync()
        watchdogExecutor.shutdownNow()
        scanExecutor.shutdownNow()
        priorityMetadataExecutor.shutdownNow()
        metadataExecutor.shutdownNow()
        batchCoordinator.shutdownNow()
        super.onDestroy()
    }

    private fun invalidateUnifiedScanCache() {
        unifiedScanCache = null
    }

    private fun ensureMetaCacheLoaded() {
        if (metaCacheLoaded) return
        synchronized(metaCache) {
            if (metaCacheLoaded) return
            try {
                val file = File(filesDir, META_CACHE_FILE)
                if (file.exists() && file.isFile) {
                    file.forEachLine(Charsets.UTF_8) { line ->
                        if (line.isBlank()) return@forEachLine
                        val parts = line.split('\t')
                        if (parts.size < 8) return@forEachLine
                        val key = parts[0]
                        val thumbStatus = parts[1].toIntOrNull() ?: 0
                        val dur = parts[2].toLongOrNull() ?: 0L
                        val title = parts[3].takeIf { it.isNotEmpty() }
                        val artist = parts[4].takeIf { it.isNotEmpty() }
                        val album = parts[5].takeIf { it.isNotEmpty() }
                        val year = parts[6].toIntOrNull()
                        val res = parts[7].takeIf { it.isNotEmpty() }
                        metaCache[key] = CachedMediaMeta(
                            thumbStatus = thumbStatus,
                            durationMs = dur,
                            title = title,
                            artist = artist,
                            album = album,
                            year = year,
                            resolutionLabel = res,
                        )
                    }
                }
            } catch (_: Exception) {
            }
            metaCacheLoaded = true
        }
    }

    private fun sanitizeTsvField(value: String?): String {
        if (value.isNullOrEmpty()) return ""
        return value.replace('\t', ' ').replace('\n', ' ').replace('\r', ' ').trim()
    }

    private fun scheduleMetaCacheFlush() {
        if (metaCacheSaveScheduled) return
        metaCacheSaveScheduled = true
        watchdogExecutor.schedule({
            metaCacheSaveScheduled = false
            flushMetaCacheSync()
        }, 2500L, TimeUnit.MILLISECONDS)
    }

    private fun flushMetaCacheSync() {
        if (!metaCacheLoaded || metaCache.isEmpty()) return
        synchronized(metaCache) {
            try {
                val tmpFile = File(filesDir, "$META_CACHE_FILE.tmp")
                val targetFile = File(filesDir, META_CACHE_FILE)
                tmpFile.bufferedWriter(Charsets.UTF_8).use { writer ->
                    for ((key, meta) in metaCache) {
                        writer.write(sanitizeTsvField(key))
                        writer.write("\t")
                        writer.write(meta.thumbStatus.toString())
                        writer.write("\t")
                        writer.write(meta.durationMs.toString())
                        writer.write("\t")
                        writer.write(sanitizeTsvField(meta.title))
                        writer.write("\t")
                        writer.write(sanitizeTsvField(meta.artist))
                        writer.write("\t")
                        writer.write(sanitizeTsvField(meta.album))
                        writer.write("\t")
                        writer.write(meta.year?.toString() ?: "")
                        writer.write("\t")
                        writer.write(sanitizeTsvField(meta.resolutionLabel))
                        writer.newLine()
                    }
                }
                if (!tmpFile.renameTo(targetFile)) {
                    tmpFile.copyTo(targetFile, overwrite = true)
                    tmpFile.delete()
                }
            } catch (_: Exception) {
            }
        }
    }

    // Thumbnails live in filesDir (not cacheDir) so Android never evicts them: each image is
    // generated exactly once and survives reboots, USB re-plugs and low-storage cleanups.
    private fun thumbDir(): File = File(filesDir, "media_thumbs")

    private fun thumbFileFor(isVideo: Boolean, uriOrPath: String): File {
        val dir = thumbDir()
        val v8 = File(dir, "${sha1Hex("v8:$isVideo:$uriOrPath")}.jpg")
        if (!v8.exists()) {
            for (ver in listOf("v7", "v6")) {
                val old = File(dir, "${sha1Hex("$ver:$isVideo:$uriOrPath")}.jpg")
                if (old.isFile && old.length() > 0L) {
                    runCatching { old.renameTo(v8) }
                    if (v8.exists()) break
                }
            }
        }
        return v8
    }

    /** One-time move of caches written by older builds into the persistent directory, purging poisoned v6/v7 misses. */
    private fun migrateLegacyCaches() {
        try {
            val oldDir = File(cacheDir, "media_thumbs")
            if (oldDir.isDirectory) {
                val newDir = thumbDir()
                newDir.mkdirs()
                oldDir.listFiles()?.forEach { f ->
                    val target = File(newDir, f.name)
                    if (!target.exists() && f.length() > 0L) f.renameTo(target) else f.delete()
                }
                oldDir.delete()
            }
            for (stale in listOf("media_meta_v7.tsv", "media_meta_v6.tsv")) {
                runCatching { File(filesDir, stale).delete() }
                runCatching { File(cacheDir, stale).delete() }
            }
            val oldMeta = File(cacheDir, META_CACHE_FILE)
            val newMeta = File(filesDir, META_CACHE_FILE)
            if (oldMeta.isFile && !newMeta.exists()) oldMeta.renameTo(newMeta)
        } catch (_: Throwable) {
        }
    }

    /** Keeps the persistent thumbnail store bounded (oldest files go first). */
    private fun pruneThumbCache() {
        try {
            val maxBytes = 160L * 1024L * 1024L
            val maxFiles = 6000
            val files = thumbDir().listFiles() ?: return
            var total = 0L
            for (f in files) total += f.length()
            if (files.size <= maxFiles && total <= maxBytes) return
            var count = files.size
            for (f in files.sortedBy { it.lastModified() }) {
                if (count <= maxFiles * 8 / 10 && total <= maxBytes * 8 / 10) break
                val len = f.length()
                if (f.delete()) {
                    total -= len
                    count--
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun metaCacheKey(isVideo: Boolean, uriOrPath: String): String =
        "v8:$isVideo:$uriOrPath"

    private fun canonicalKeyPath(path: String): String {
        return try {
            File(path).canonicalPath
        } catch (_: Exception) {
            File(path).absolutePath
        }
    }

    private fun resolveVolumePath(volume: StorageVolume): String? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            volume.directory?.absolutePath?.let { return it }
        }
        try {
            val method = StorageVolume::class.java.getMethod("getPath")
            val path = method.invoke(volume) as? String
            if (!path.isNullOrBlank()) return path
        } catch (_: Exception) {
        }
        val uuid = volume.uuid
        if (!uuid.isNullOrBlank()) {
            for (candidatePath in listOf("/storage/$uuid", "/mnt/media_rw/$uuid")) {
                val candidate = File(candidatePath)
                if (candidate.exists()) return candidate.absolutePath
            }
        }
        return null
    }

    private fun resolveMediaStoreVolumeName(volume: StorageVolume): String? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            volume.mediaStoreVolumeName?.let { if (it.isNotBlank()) return it }
        }
        val uuid = volume.uuid
        if (!uuid.isNullOrBlank()) {
            return uuid.lowercase(Locale.ROOT)
        }
        return null
    }

    /**
     * Parses `/proc/mounts` in <0.5ms to detect external USB sticks on any Android car head unit,
     * including OEM units (FYT, TS10, Topway, Rockchip, Allwinner) that mount under custom paths
     * without emitting standard Android StorageVolume callbacks.
     */
    private fun discoverProcMountUsbPaths(): List<String> {
        val discovered = LinkedHashSet<String>()
        try {
            val mountsFile = File("/proc/mounts")
            if (!mountsFile.canRead()) return emptyList()
            mountsFile.forEachLine { line ->
                val cols = line.split(' ')
                if (cols.size < 3) return@forEachLine
                val dev = cols[0]
                val mountPoint = cols[1].replace("\\040", " ")
                val fsType = cols[2].lowercase(Locale.ROOT)

                val isExternalMountTree = mountPoint.startsWith("/storage/") ||
                    mountPoint.startsWith("/mnt/")
                if (!isExternalMountTree) return@forEachLine

                val lowerMount = mountPoint.lowercase(Locale.ROOT)
                if (IGNORED_STORAGE_NAMES.any { token ->
                        lowerMount == "/storage/$token" ||
                            lowerMount.startsWith("/storage/$token/") ||
                            lowerMount.startsWith("/mnt/runtime/") ||
                            lowerMount.startsWith("/mnt/pass_through/") ||
                            lowerMount.startsWith("/mnt/asec") ||
                            lowerMount.startsWith("/mnt/obb") ||
                            lowerMount.startsWith("/mnt/user/") ||
                            lowerMount.startsWith("/mnt/installer/") ||
                            lowerMount.startsWith("/mnt/androidwritable/")
                    }
                ) {
                    return@forEachLine
                }

                val isUsbBlockOrFs = USB_FILESYSTEM_TYPES.contains(fsType) ||
                    dev.startsWith("/dev/block/vold/public:") ||
                    dev.startsWith("/dev/block/sd") ||
                    lowerMount.contains("usb") ||
                    lowerMount.contains("udisk") ||
                    lowerMount.contains("otg")
                if (!isUsbBlockOrFs) return@forEachLine

                // If mounted at /mnt/media_rw/<UUID>, also check public /storage/<UUID> mirror.
                if (mountPoint.startsWith("/mnt/media_rw/")) {
                    val leaf = mountPoint.removePrefix("/mnt/media_rw/").trim('/')
                    if (leaf.isNotEmpty() && !IGNORED_STORAGE_NAMES.contains(leaf.lowercase(Locale.ROOT))) {
                        val storageMirror = File("/storage/$leaf")
                        if (isDirectPathReadable(storageMirror.absolutePath)) {
                            discovered.add(storageMirror.absolutePath)
                            return@forEachLine
                        }
                    }
                }

                if (isDirectPathReadable(mountPoint)) {
                    discovered.add(mountPoint)
                }
            }
        } catch (_: Exception) {
        }
        return discovered.toList()
    }

    private fun getPersistedUsbTreeUris(): Map<String, Uri> {
        val result = LinkedHashMap<String, Uri>()
        try {
            for (perm in contentResolver.persistedUriPermissions) {
                if (!perm.isReadPermission) continue
                val uri = perm.uri
                if (!DocumentsContract.isTreeUri(uri)) continue
                val treeDocId = try {
                    DocumentsContract.getTreeDocumentId(uri)
                } catch (_: Exception) {
                    null
                } ?: continue
                val uuid = treeDocId.substringBefore(':').lowercase(Locale.ROOT)
                if (uuid.isEmpty() || uuid == "primary") continue
                result[uuid] = uri
            }
        } catch (_: Exception) {
        }
        return result
    }

    private fun isDirectPathReadable(path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        return try {
            val dir = File(path)
            dir.exists() && dir.isDirectory && dir.canRead() && dir.list() != null
        } catch (_: Exception) {
            false
        }
    }

    private fun requestUsbDocumentTreeAccessAsync(
        force: Boolean,
        channelResult: MethodChannel.Result,
    ) {
        if (pendingUsbAccessResult != null) {
            channelResult.success(false)
            return
        }
        val launched = requestUsbDocumentTreeAccessIfNeeded(force = force)
        if (launched) {
            pendingUsbAccessResult = channelResult
        } else {
            channelResult.success(false)
        }
    }

    @Suppress("DEPRECATION")
    private fun requestUsbDocumentTreeAccessIfNeeded(force: Boolean = false): Boolean {
        if (!force) return false
        if (isRequestingUsbTree) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false

        val pm = packageManager
        val storageManager = getSystemService(Context.STORAGE_SERVICE) as? StorageManager ?: return false
        val persisted = getPersistedUsbTreeUris()

        val currentlyMountedUuids = HashSet<String>()
        for (vol in storageManager.storageVolumes) {
            if (vol.isRemovable && vol.state == Environment.MEDIA_MOUNTED) {
                vol.uuid?.lowercase(Locale.ROOT)?.let { currentlyMountedUuids.add(it) }
            }
        }
        promptedUsbUuids.retainAll(currentlyMountedUuids)
        if (force) {
            promptedUsbUuids.clear()
        }

        for (vol in storageManager.storageVolumes) {
            if (!vol.isRemovable || vol.state != Environment.MEDIA_MOUNTED) continue
            val uuid = vol.uuid?.lowercase(Locale.ROOT) ?: continue
            if (isDirectPathReadable(resolveVolumePath(vol))) continue
            if (persisted.containsKey(uuid)) continue
            if (promptedUsbUuids.contains(uuid)) continue

            try {
                val intent = vol.createOpenDocumentTreeIntent()
                if (intent.resolveActivity(pm) == null) {
                    continue
                }
                promptedUsbUuids.add(uuid)
                isRequestingUsbTree = true
                startActivityForResult(intent, REQ_USB_DOCUMENT_TREE)
                return true
            } catch (_: Throwable) {
                isRequestingUsbTree = false
            }
        }

        // Some car-head-unit firmware exposes the USB disk through UsbManager
        // before StorageManager publishes a removable StorageVolume. In that
        // case let the driver select the mounted USB folder through SAF.
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
                )
            }
            if (intent.resolveActivity(pm) != null) {
                isRequestingUsbTree = true
                startActivityForResult(intent, REQ_USB_DOCUMENT_TREE)
                return true
            }
        } catch (_: Throwable) {
            isRequestingUsbTree = false
        }
        return false
    }

    private fun readUsbSnapshot(): UsbSnapshot {
        val names = mutableListOf<String>()
        val nameCounts = HashMap<String, Int>()
        val uniquePaths = LinkedHashMap<String, String>() // canonicalPath -> original readable path
        val mediaStoreVolumes = LinkedHashSet<String>()
        val mountedRemovableUuids = LinkedHashMap<String, String>()
        val persisted = getPersistedUsbTreeUris()
        var needsAccess = false

        fun addUniqueUsbLabel(raw: String): String {
            val cleaned = raw.trim().ifEmpty { "USB Drive" }
            val count = (nameCounts[cleaned] ?: 0) + 1
            nameCounts[cleaned] = count
            val label = if (count == 1) cleaned else "$cleaned ($count)"
            names.add(label)
            return label
        }

        fun addReadableUsbPath(candidatePath: String?) {
            if (candidatePath.isNullOrBlank()) return
            if (!isDirectPathReadable(candidatePath)) return
            val canonical = canonicalKeyPath(candidatePath)
            // Skip nested path if parent mount root is already registered, or vice versa.
            val coveredByParent = uniquePaths.keys.any { existing ->
                canonical == existing || canonical.startsWith("$existing/")
            }
            if (!coveredByParent) {
                val redundantChildren = uniquePaths.keys.filter { existing ->
                    existing.startsWith("$canonical/")
                }
                redundantChildren.forEach { uniquePaths.remove(it) }
                uniquePaths[canonical] = candidatePath
            }
        }

        // 1. Official StorageManager removable volumes
        try {
            val storageManager = getSystemService(Context.STORAGE_SERVICE) as? StorageManager
            if (storageManager != null) {
                for (volume in storageManager.storageVolumes) {
                    if (volume.isRemovable && volume.state == Environment.MEDIA_MOUNTED) {
                        val desc = volume.getDescription(this)?.trim()
                        val baseLabel = if (!desc.isNullOrEmpty()) desc else "USB Drive"
                        val label = addUniqueUsbLabel(baseLabel)
                        val uuid = volume.uuid?.lowercase(Locale.ROOT)
                        val volPath = resolveVolumePath(volume)
                        val directReadable = isDirectPathReadable(volPath)
                        if (uuid != null) {
                            mountedRemovableUuids[uuid] = label
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                            !directReadable &&
                            (uuid == null || !persisted.containsKey(uuid))
                        ) {
                            needsAccess = true
                        }
                        if (directReadable) {
                            addReadableUsbPath(volPath)
                        }
                        resolveMediaStoreVolumeName(volume)?.let { mediaStoreVolumes.add(it) }
                    }
                }
            }
        } catch (_: Exception) {
        }

        // 2. Non-primary MediaStore external volumes (Android 10+)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                for (volName in MediaStore.getExternalVolumeNames(this)) {
                    if (volName != MediaStore.VOLUME_EXTERNAL_PRIMARY) {
                        mediaStoreVolumes.add(volName)
                        addReadableUsbPath("/storage/${volName.uppercase(Locale.ROOT)}")
                        addReadableUsbPath("/storage/$volName")
                    }
                }
            } catch (_: Exception) {
            }
        }

        // 3. Live /proc/mounts kernel USB discovery (essential for Android car screens)
        for (procPath in discoverProcMountUsbPaths()) {
            addReadableUsbPath(procPath)
        }

        // 4. Direct scan of /storage/* and OEM head-unit mount roots
        try {
            File("/storage").listFiles()?.forEach { child ->
                if (child.isDirectory) {
                    val lower = child.name.lowercase(Locale.ROOT)
                    if (!IGNORED_STORAGE_NAMES.contains(lower)) {
                        addReadableUsbPath(child.absolutePath)
                    }
                }
            }
        } catch (_: Exception) {
        }

        for (root in KNOWN_USB_PARENT_DIRS) {
            try {
                val dir = File(root)
                if (!dir.exists() || !dir.isDirectory || !dir.canRead()) continue
                val children = dir.listFiles() ?: continue
                if (children.isEmpty()) continue
                // Rockchip rk3326s mounts USB sticks either directly or 1-2 levels under
                // /mnt/usb_storage/USB_DISK0/udisk0 -> register actual partition roots cleanly.
                val hasMediaDirectly = children.any { f ->
                    f.isFile && (AUDIO_EXTENSIONS.contains(f.extension.lowercase(Locale.ROOT)) ||
                        VIDEO_EXTENSIONS.contains(f.extension.lowercase(Locale.ROOT)))
                }
                if (hasMediaDirectly) {
                    addReadableUsbPath(dir.absolutePath)
                } else {
                    for (sub in children) {
                        if (!sub.isDirectory || sub.name.startsWith(".")) continue
                        val subChildren = try { sub.listFiles() } catch (_: Throwable) { null }
                        if (subChildren != null && subChildren.size == 1 &&
                            subChildren[0].isDirectory &&
                            subChildren[0].name.lowercase(Locale.ROOT).startsWith("udisk")
                        ) {
                            addReadableUsbPath(subChildren[0].absolutePath)
                        } else {
                            addReadableUsbPath(sub.absolutePath)
                        }
                    }
                }
            } catch (_: Throwable) {
            }
        }

        // 5. Direct UsbManager hardware check (identifies mass-storage devices while mounting)
        var hasMassStorageUsbDevice = false
        try {
            val usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager
            if (usbManager != null && usbManager.deviceList.isNotEmpty()) {
                for (device in usbManager.deviceList.values) {
                    var isStorage = device.deviceClass == 8 // USB_CLASS_MASS_STORAGE
                    for (i in 0 until device.interfaceCount) {
                        if (device.getInterface(i).interfaceClass == 8) {
                            isStorage = true
                            break
                        }
                    }
                    if (!isStorage && mountedRemovableUuids.isEmpty() && uniquePaths.isEmpty()) {
                        // Ignore internal car head-unit Wi-Fi/Touch/Camera dongles.
                        continue
                    }
                    hasMassStorageUsbDevice = true
                    if (names.isEmpty()) {
                        val product = device.productName?.trim()
                        val manufacturer = device.manufacturerName?.trim()
                        val friendly = when {
                            !product.isNullOrEmpty() && !manufacturer.isNullOrEmpty() &&
                                !product.contains(manufacturer, ignoreCase = true) ->
                                "$manufacturer $product"
                            !product.isNullOrEmpty() -> product
                            !manufacturer.isNullOrEmpty() -> manufacturer
                            else -> null
                        }
                        if (!friendly.isNullOrEmpty()) {
                            addUniqueUsbLabel(friendly)
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }

        val pathsList = uniquePaths.values.toList()
        if (names.isEmpty() && pathsList.isNotEmpty()) {
            for (path in pathsList) {
                val leaf = File(path).name.takeIf { it.isNotBlank() } ?: "USB Drive"
                addUniqueUsbLabel(leaf)
            }
        }

        val connected = mountedRemovableUuids.isNotEmpty() ||
            pathsList.isNotEmpty() ||
            mediaStoreVolumes.isNotEmpty() ||
            hasMassStorageUsbDevice
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            hasMassStorageUsbDevice && pathsList.isEmpty() && persisted.isEmpty()
        ) {
            // Some Rockchip head units report the USB mass-storage device before
            // publishing its mount through StorageManager. Offer the SAF grant path.
            needsAccess = true
        }
        if (connected && names.isEmpty()) {
            names.add("USB Drive")
        }

        // Trigger background MediaScanner indexing once per newly mounted USB root.
        for (usbRoot in pathsList) {
            if (indexedUsbRoots.add(usbRoot)) {
                triggerBackgroundMediaScan(usbRoot)
            }
        }
        indexedUsbRoots.retainAll(pathsList.toSet())

        return UsbSnapshot(
            connected = connected,
            names = names,
            paths = pathsList,
            mediaStoreVolumes = mediaStoreVolumes.toList(),
            mountedRemovableUuids = mountedRemovableUuids,
            needsAccess = needsAccess,
        )
    }

    private fun triggerBackgroundMediaScan(usbRootPath: String) {
        try {
            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(usbRootPath),
                null,
            ) { _, _ ->
                scheduleMediaChangedNotification()
            }
        } catch (_: Exception) {
        }
    }

    private fun usbSnapshotToMap(
        snapshot: UsbSnapshot,
        forceRescan: Boolean = false,
    ): Map<String, Any> {
        return mapOf(
            "connected" to snapshot.connected,
            "names" to snapshot.names,
            "paths" to snapshot.paths,
            "needsAccess" to snapshot.needsAccess,
            "forceRescan" to forceRescan,
        )
    }

    private fun enrichEntryFromMetaCache(
        rawEntry: Map<String, Any?>,
        isVideo: Boolean,
    ): Map<String, Any?> {
        val uri = rawEntry["uri"] as? String ?: return rawEntry
        val thumbFile = thumbFileFor(isVideo, uri)
        val cached = metaCache[metaCacheKey(isVideo, uri)]
        val diskThumbExists = thumbFile.exists() && thumbFile.length() > 0L

        if (cached == null && !diskThumbExists) {
            return rawEntry
        }

        val mutable = LinkedHashMap<String, Any?>(rawEntry)
        if (diskThumbExists) {
            mutable["cachedThumbPath"] = thumbFile.absolutePath
            mutable["artworkChecked"] = true
        } else if (cached != null && cached.thumbStatus == -1) {
            mutable["cachedThumbPath"] = null
            mutable["artworkChecked"] = true
        }

        if (cached != null) {
            val curDur = (mutable["durationMs"] as? Number)?.toLong() ?: 0L
            if (curDur <= 0L && cached.durationMs > 0L) {
                mutable["durationMs"] = cached.durationMs
            }
            if (!isVideo) {
                if (!cached.title.isNullOrBlank()) {
                    mutable["title"] = cached.title
                }
                if (mutable["artist"] == null && !cached.artist.isNullOrBlank()) {
                    mutable["artist"] = cached.artist
                }
                if (!cached.album.isNullOrBlank()) {
                    mutable["album"] = cached.album
                }
                if (cached.year != null) {
                    mutable["year"] = cached.year
                }
            } else if (!cached.resolutionLabel.isNullOrBlank()) {
                mutable["resolutionLabel"] = cached.resolutionLabel
            }
        }
        return mutable
    }

    /**
     * Walks connected USB drives (SAF + direct mounts) and MediaStore in ONE shared pass
     * for both audio and video, preventing concurrent MusicCubit + VideoCubit scans from
     * doubling USB 2.0 flash drive I/O on car head units.
     */
    private fun getOrRunUnifiedScan(forceRefresh: Boolean): UnifiedScanCache {
        ensureMetaCacheLoaded()
        synchronized(scanLock) {
            val snapshot = readUsbSnapshot()
            val persistedTrees = getPersistedUsbTreeUris()
            val sig = "${snapshot.connected}|${snapshot.paths.joinToString(",")}|${snapshot.mediaStoreVolumes.joinToString(",")}|${persistedTrees.keys.sorted().joinToString(",")}"
            val nowElapsed = SystemClock.elapsedRealtime()
            val existing = unifiedScanCache
            if (!forceRefresh &&
                existing != null &&
                existing.signature == sig &&
                nowElapsed - existing.timestampElapsedMs < 45_000L
            ) {
                return existing
            }

            val audioByKey = LinkedHashMap<String, Map<String, Any?>>()
            val videoByKey = LinkedHashMap<String, Map<String, Any?>>()

            // 1. Single-pass SAF DocumentTree walk (collects both audio & video together)
            val multiUsb = snapshot.mountedRemovableUuids.size > 1
            for ((uuid, treeUri) in persistedTrees) {
                val usbLabel = snapshot.mountedRemovableUuids[uuid]
                    ?: if (snapshot.connected && snapshot.mountedRemovableUuids.isEmpty()) {
                        snapshot.names.firstOrNull() ?: "USB Drive"
                    } else {
                        continue
                    }
                val rootDocId = try {
                    DocumentsContract.getTreeDocumentId(treeUri)
                } catch (_: Exception) {
                    continue
                }
                collectDocumentTreeUnified(
                    treeUri = treeUri,
                    parentDocId = rootDocId,
                    usbLabel = usbLabel,
                    multiUsb = multiUsb,
                    currentFolderName = usbLabel,
                    currentFolderPath = "usb://$uuid/$usbLabel",
                    audioByKey = audioByKey,
                    videoByKey = videoByKey,
                    maxDepth = 8,
                    depth = 0,
                )
            }

            // 2. Single-pass direct filesystem walk across all connected USB mount roots
            for ((idx, rootPath) in snapshot.paths.withIndex()) {
                val usbLabel = snapshot.names.getOrNull(idx)
                    ?: File(rootPath).name.takeIf { it.isNotBlank() }
                    ?: "USB Drive"
                collectFilesUnified(
                    dir = File(rootPath),
                    storageLabel = "USB · $usbLabel",
                    audioByKey = audioByKey,
                    videoByKey = videoByKey,
                    fromUsb = true,
                    visitedCanonicals = HashSet(),
                    maxDepth = 8,
                    depth = 0,
                )
            }

            // 3. MediaStore queries across all external & USB volumes
            val queriedVolumeNames = LinkedHashSet<String>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                queriedVolumeNames.addAll(snapshot.mediaStoreVolumes)
                try {
                    queriedVolumeNames.addAll(MediaStore.getExternalVolumeNames(this))
                } catch (_: Exception) {
                }
                for (volName in queriedVolumeNames) {
                    val isUsbVolume = volName != MediaStore.VOLUME_EXTERNAL_PRIMARY
                    queryTypedMediaStore(
                        uri = MediaStore.Audio.Media.getContentUri(volName),
                        isVideo = false,
                        isUsbVolume = isUsbVolume,
                        usbPaths = snapshot.paths,
                        entriesByKey = audioByKey,
                    )
                    queryTypedMediaStore(
                        uri = MediaStore.Video.Media.getContentUri(volName),
                        isVideo = true,
                        isUsbVolume = isUsbVolume,
                        usbPaths = snapshot.paths,
                        entriesByKey = videoByKey,
                    )
                    if (isUsbVolume) {
                        queryFilesMediaStoreUnified(
                            uri = MediaStore.Files.getContentUri(volName),
                            audioByKey = audioByKey,
                            videoByKey = videoByKey,
                        )
                    }
                }
            }

            // 4. Universal EXTERNAL_CONTENT_URI fallback + standard internal media folders
            queryTypedMediaStore(
                uri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                isVideo = false,
                isUsbVolume = false,
                usbPaths = snapshot.paths,
                entriesByKey = audioByKey,
            )
            queryTypedMediaStore(
                uri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                isVideo = true,
                isUsbVolume = false,
                usbPaths = snapshot.paths,
                entriesByKey = videoByKey,
            )

            for (internalDir in listOf(
                "/storage/emulated/0/Music",
                "/storage/emulated/0/Download",
                "/storage/emulated/0/Podcasts",
                "/storage/emulated/0/Movies",
                "/storage/emulated/0/DCIM/Camera",
            )) {
                val f = File(internalDir)
                if (f.exists() && f.isDirectory && f.canRead()) {
                    collectFilesUnified(
                        dir = f,
                        storageLabel = "On Device",
                        audioByKey = audioByKey,
                        videoByKey = videoByKey,
                        fromUsb = false,
                        visitedCanonicals = HashSet(),
                        maxDepth = 4,
                        depth = 0,
                    )
                }
            }

            val enrichedAudio = audioByKey.values.map { enrichEntryFromMetaCache(it, isVideo = false) }
            val enrichedVideo = videoByKey.values.map { enrichEntryFromMetaCache(it, isVideo = true) }

            val built = UnifiedScanCache(
                timestampElapsedMs = SystemClock.elapsedRealtime(),
                signature = sig,
                audioEntries = enrichedAudio,
                videoEntries = enrichedVideo,
            )
            unifiedScanCache = built
            return built
        }
    }

    private fun collectDocumentTreeUnified(
        treeUri: Uri,
        parentDocId: String,
        usbLabel: String,
        multiUsb: Boolean,
        currentFolderName: String,
        currentFolderPath: String,
        audioByKey: MutableMap<String, Map<String, Any?>>,
        videoByKey: MutableMap<String, Map<String, Any?>>,
        maxDepth: Int,
        depth: Int,
    ) {
        if (depth > maxDepth) return
        val childrenUri = try {
            DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        } catch (_: Exception) {
            return
        }
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        try {
            contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)

                while (cursor.moveToNext()) {
                    if (idIdx < 0) continue
                    val docId = cursor.getString(idIdx) ?: continue
                    val name = (if (nameIdx >= 0) cursor.getString(nameIdx) else null)?.trim()
                    if (name.isNullOrEmpty() || name.startsWith(".")) continue
                    val mime = if (mimeIdx >= 0) cursor.getString(mimeIdx) else null

                    if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                        if (depth == 0 && SKIP_TOP_DIRS.contains(name.lowercase(Locale.ROOT))) {
                            continue
                        }
                        if (depth < maxDepth) {
                            val childLabel = if (multiUsb) "$usbLabel / $name" else name
                            collectDocumentTreeUnified(
                                treeUri = treeUri,
                                parentDocId = docId,
                                usbLabel = usbLabel,
                                multiUsb = multiUsb,
                                currentFolderName = childLabel,
                                currentFolderPath = "$currentFolderPath/$name",
                                audioByKey = audioByKey,
                                videoByKey = videoByKey,
                                maxDepth = maxDepth,
                                depth = depth + 1,
                            )
                        }
                        continue
                    }

                    val ext = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
                    val isAudio = AUDIO_EXTENSIONS.contains(ext) ||
                        mime?.startsWith("audio/", ignoreCase = true) == true
                    val isVideo = !isAudio && (VIDEO_EXTENSIONS.contains(ext) ||
                        mime?.startsWith("video/", ignoreCase = true) == true)
                    if (!isAudio && !isVideo) continue

                    val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId).toString()
                    val baseTitle = name.substringBeforeLast('.', name)
                    var artist: String? = null
                    var title = baseTitle
                    if (isAudio && baseTitle.contains(" - ")) {
                        val parts = baseTitle.split(" - ", limit = 2)
                        artist = parts[0].trim().takeIf { it.isNotEmpty() }
                        title = parts[1].trim().takeIf { it.isNotEmpty() } ?: baseTitle
                    }

                    val mapEntry = mapOf(
                        "id" to docUri,
                        "uri" to docUri,
                        "mediaStoreUri" to docUri,
                        "path" to null,
                        "title" to title,
                        "artist" to artist,
                        "album" to currentFolderName,
                        "folderName" to currentFolderName,
                        "folderPath" to currentFolderPath,
                        "storageLabel" to "USB · $usbLabel",
                        "durationMs" to 0L,
                        "extension" to ext.uppercase(Locale.ROOT),
                        "fromUsb" to true,
                    )
                    if (isAudio) {
                        audioByKey.putIfAbsent(docUri, mapEntry)
                    } else {
                        videoByKey.putIfAbsent(docUri, mapEntry)
                    }
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun collectFilesUnified(
        dir: File,
        storageLabel: String,
        audioByKey: MutableMap<String, Map<String, Any?>>,
        videoByKey: MutableMap<String, Map<String, Any?>>,
        fromUsb: Boolean,
        visitedCanonicals: MutableSet<String>,
        maxDepth: Int,
        depth: Int,
    ) {
        if (depth > maxDepth || !dir.exists() || !dir.isDirectory) return
        val canonicalDir = canonicalKeyPath(dir.absolutePath)
        if (!visitedCanonicals.add(canonicalDir)) return

        val children = try {
            dir.listFiles()
        } catch (_: Exception) {
            null
        } ?: return

        val folderName = dir.name.takeIf { it.isNotBlank() }
            ?: if (fromUsb) "USB Drive" else "On Device"
        val folderPath = dir.absolutePath

        for (child in children) {
            val name = child.name
            if (name.isEmpty() || name.startsWith(".")) continue
            val dotIdx = name.lastIndexOf('.')
            val ext = if (dotIdx > 0 && dotIdx < name.length - 1) {
                name.substring(dotIdx + 1).lowercase(Locale.ROOT)
            } else {
                ""
            }
            val isAudio = ext.isNotEmpty() && AUDIO_EXTENSIONS.contains(ext)
            val isVideo = !isAudio && ext.isNotEmpty() && VIDEO_EXTENSIONS.contains(ext)

            if ((isAudio || isVideo) && !child.isDirectory) {
                val absPath = child.absolutePath
                val dedupKey = "$canonicalDir/$name"
                val baseTitle = if (dotIdx > 0) name.substring(0, dotIdx) else name
                var artist: String? = null
                var title = baseTitle
                if (isAudio && baseTitle.contains(" - ")) {
                    val parts = baseTitle.split(" - ", limit = 2)
                    artist = parts[0].trim().takeIf { it.isNotEmpty() }
                    title = parts[1].trim().takeIf { it.isNotEmpty() } ?: baseTitle
                }

                val mapEntry = mapOf(
                    "id" to absPath,
                    "uri" to absPath,
                    "mediaStoreUri" to null,
                    "path" to absPath,
                    "title" to title,
                    "artist" to artist,
                    "album" to folderName,
                    "folderName" to folderName,
                    "folderPath" to folderPath,
                    "storageLabel" to storageLabel,
                    "durationMs" to 0L,
                    "extension" to ext.uppercase(Locale.ROOT),
                    "fromUsb" to fromUsb,
                )
                if (isAudio) {
                    audioByKey.putIfAbsent(dedupKey, mapEntry)
                } else {
                    videoByKey.putIfAbsent(dedupKey, mapEntry)
                }
            } else if (depth < maxDepth && child.isDirectory) {
                if (depth == 0 && SKIP_TOP_DIRS.contains(name.lowercase(Locale.ROOT))) {
                    continue
                }
                collectFilesUnified(
                    dir = child,
                    storageLabel = storageLabel,
                    audioByKey = audioByKey,
                    videoByKey = videoByKey,
                    fromUsb = fromUsb,
                    visitedCanonicals = visitedCanonicals,
                    maxDepth = maxDepth,
                    depth = depth + 1,
                )
            }
        }
    }

    private fun queryTypedMediaStore(
        uri: Uri,
        isVideo: Boolean,
        isUsbVolume: Boolean,
        usbPaths: List<String>,
        entriesByKey: MutableMap<String, Map<String, Any?>>,
    ) {
        try {
            val cols = mutableListOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.TITLE,
                @Suppress("DEPRECATION")
                MediaStore.MediaColumns.DATA,
            )
            if (isVideo) {
                cols.add(MediaStore.Video.VideoColumns.DURATION)
                cols.add(MediaStore.Video.VideoColumns.BUCKET_DISPLAY_NAME)
            } else {
                cols.add(MediaStore.Audio.AudioColumns.DURATION)
                cols.add(MediaStore.Audio.AudioColumns.ARTIST)
                cols.add(MediaStore.Audio.AudioColumns.ALBUM)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                cols.add(MediaStore.MediaColumns.RELATIVE_PATH)
                if (!isVideo) {
                    cols.add(MediaStore.MediaColumns.BUCKET_DISPLAY_NAME)
                }
            }

            contentResolver.query(uri, cols.toTypedArray(), null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndex(MediaStore.MediaColumns._ID)
                val nameIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                val titleIdx = cursor.getColumnIndex(MediaStore.MediaColumns.TITLE)
                @Suppress("DEPRECATION")
                val dataIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                val durationIdx = cursor.getColumnIndex(
                    if (isVideo) MediaStore.Video.VideoColumns.DURATION
                    else MediaStore.Audio.AudioColumns.DURATION
                )
                val artistIdx = if (isVideo) -1 else cursor.getColumnIndex(MediaStore.Audio.AudioColumns.ARTIST)
                val albumIdx = if (isVideo) -1 else cursor.getColumnIndex(MediaStore.Audio.AudioColumns.ALBUM)
                val bucketIdx = cursor.getColumnIndex(MediaStore.MediaColumns.BUCKET_DISPLAY_NAME)
                val relPathIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH)
                } else -1

                while (cursor.moveToNext()) {
                    if (idIdx < 0) continue
                    val id = cursor.getLong(idIdx)
                    val contentUri = ContentUris.withAppendedId(uri, id).toString()
                    val displayName = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                    val dataPath = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                    val relPath = if (relPathIdx >= 0) cursor.getString(relPathIdx) else null
                    val bucket = if (bucketIdx >= 0) cursor.getString(bucketIdx) else null

                    val readableFile = dataPath?.let { path ->
                        val f = File(path)
                        if (f.exists() && f.isFile && f.canRead()) f else null
                    }
                    val playbackUri = readableFile?.absolutePath ?: contentUri
                    val dedupKey = dataPath?.takeIf { it.isNotBlank() }?.let { canonicalKeyPath(it) }
                        ?: contentUri

                    val extSource = displayName ?: dataPath ?: ""
                    val ext = extSource.substringAfterLast('.', "").uppercase(Locale.ROOT)
                    val rawTitle = if (titleIdx >= 0) cursor.getString(titleIdx)?.trim() else null
                    val fallbackTitle = (displayName ?: dataPath?.substringAfterLast('/') ?: "Media")
                        .substringBeforeLast('.')
                    val title = rawTitle?.takeIf { it.isNotEmpty() } ?: fallbackTitle

                    val artist = if (artistIdx >= 0) {
                        cursor.getString(artistIdx)?.trim()?.takeUnless {
                            it.isEmpty() || it.equals("<unknown>", ignoreCase = true)
                        }
                    } else null
                    val album = if (albumIdx >= 0) {
                        cursor.getString(albumIdx)?.trim()?.takeUnless {
                            it.isEmpty() || it.equals("<unknown>", ignoreCase = true)
                        }
                    } else null
                    val durationMs = if (durationIdx >= 0) cursor.getLong(durationIdx).coerceAtLeast(0L) else 0L

                    val fromUsb = isUsbVolume || (dataPath != null && (
                        usbPaths.any { prefix -> dataPath.startsWith(prefix) } ||
                            (!dataPath.startsWith("/storage/emulated") &&
                                dataPath.startsWith("/storage/"))
                        ))

                    val parentDir = dataPath?.let { File(it).parentFile }
                    val folderPath = parentDir?.absolutePath
                        ?: relPath?.trimEnd('/')?.takeIf { it.isNotEmpty() }
                        ?: (if (fromUsb) "/usb/${bucket ?: "USB"}" else "/local/${bucket ?: "Media"}")
                    val folderName = bucket?.takeIf { it.isNotBlank() }
                        ?: parentDir?.name?.takeIf { it.isNotBlank() }
                        ?: relPath?.trim('/')?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
                        ?: (if (fromUsb) "USB Drive" else if (isVideo) "Videos" else "Music")

                    entriesByKey[dedupKey] = mapOf(
                        "id" to playbackUri,
                        "uri" to playbackUri,
                        "mediaStoreUri" to contentUri,
                        "path" to dataPath,
                        "title" to title,
                        "artist" to artist,
                        "album" to album,
                        "folderName" to folderName,
                        "folderPath" to folderPath,
                        "storageLabel" to if (fromUsb) "External USB" else "On Device",
                        "durationMs" to durationMs,
                        "extension" to ext,
                        "fromUsb" to fromUsb,
                    )
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun queryFilesMediaStoreUnified(
        uri: Uri,
        audioByKey: MutableMap<String, Map<String, Any?>>,
        videoByKey: MutableMap<String, Map<String, Any?>>,
    ) {
        try {
            val cols = mutableListOf(
                MediaStore.Files.FileColumns._ID,
                MediaStore.Files.FileColumns.DISPLAY_NAME,
                @Suppress("DEPRECATION")
                MediaStore.Files.FileColumns.DATA,
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                cols.add(MediaStore.Files.FileColumns.RELATIVE_PATH)
                cols.add(MediaStore.Files.FileColumns.BUCKET_DISPLAY_NAME)
            }
            contentResolver.query(uri, cols.toTypedArray(), null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns._ID)
                val nameIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DISPLAY_NAME)
                @Suppress("DEPRECATION")
                val dataIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATA)
                val relPathIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.Files.FileColumns.RELATIVE_PATH)
                } else -1
                val bucketIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.Files.FileColumns.BUCKET_DISPLAY_NAME)
                } else -1

                while (cursor.moveToNext()) {
                    if (idIdx < 0) continue
                    val displayName = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                    val dataPath = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                    val sourceName = displayName ?: dataPath ?: continue
                    val ext = sourceName.substringAfterLast('.', "").lowercase(Locale.ROOT)
                    val isAudio = AUDIO_EXTENSIONS.contains(ext)
                    val isVideo = !isAudio && VIDEO_EXTENSIONS.contains(ext)
                    if (!isAudio && !isVideo) continue

                    val id = cursor.getLong(idIdx)
                    val contentUri = ContentUris.withAppendedId(uri, id).toString()
                    val dedupKey = dataPath?.takeIf { it.isNotBlank() }?.let { canonicalKeyPath(it) }
                        ?: contentUri
                    val targetMap = if (isAudio) audioByKey else videoByKey
                    if (targetMap.containsKey(dedupKey)) continue

                    val readableFile = dataPath?.let { path ->
                        val f = File(path)
                        if (f.exists() && f.isFile && f.canRead()) f else null
                    }
                    val playbackUri = readableFile?.absolutePath ?: contentUri
                    val relPath = if (relPathIdx >= 0) cursor.getString(relPathIdx) else null
                    val bucket = if (bucketIdx >= 0) cursor.getString(bucketIdx) else null
                    val parentDir = dataPath?.let { File(it).parentFile }
                    val folderPath = parentDir?.absolutePath
                        ?: relPath?.trimEnd('/')?.takeIf { it.isNotEmpty() }
                        ?: "/usb/${bucket ?: "USB"}"
                    val folderName = bucket?.takeIf { it.isNotBlank() }
                        ?: parentDir?.name?.takeIf { it.isNotBlank() }
                        ?: if (isVideo) "USB Videos" else "USB Music"

                    targetMap[dedupKey] = mapOf(
                        "id" to playbackUri,
                        "uri" to playbackUri,
                        "mediaStoreUri" to contentUri,
                        "path" to dataPath,
                        "title" to (displayName ?: sourceName.substringAfterLast('/')).substringBeforeLast('.'),
                        "artist" to null,
                        "album" to null,
                        "folderName" to folderName,
                        "folderPath" to folderPath,
                        "storageLabel" to "External USB",
                        "durationMs" to 0L,
                        "extension" to ext.uppercase(Locale.ROOT),
                        "fromUsb" to true,
                    )
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun sha1Hex(input: String): String {
        val bytes = MessageDigest.getInstance("SHA-1").digest(input.toByteArray(Charsets.UTF_8))
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            sb.append(String.format(Locale.ROOT, "%02x", b))
        }
        return sb.toString()
    }

    private fun calculateInSampleSize(width: Int, height: Int, maxDim: Int): Int {
        var sample = 1
        var largest = max(width, height)
        while (largest / 2 >= maxDim) {
            largest /= 2
            sample *= 2
        }
        return sample
    }

    private fun decodeSampledByteArray(bytes: ByteArray, maxDim: Int): Bitmap? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            val opts = BitmapFactory.Options().apply {
                inSampleSize = calculateInSampleSize(bounds.outWidth, bounds.outHeight, maxDim)
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        } catch (_: Throwable) {
            null
        }
    }

    private fun decodeSampledFile(file: File, maxDim: Int): Bitmap? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            val opts = BitmapFactory.Options().apply {
                inSampleSize = calculateInSampleSize(bounds.outWidth, bounds.outHeight, maxDim)
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            BitmapFactory.decodeFile(file.absolutePath, opts)
        } catch (_: Throwable) {
            null
        }
    }

    private fun saveScaledBitmapToCache(bitmap: Bitmap, outFile: File, maxDim: Int): Boolean {
        var swBitmap: Bitmap? = null
        var scaled: Bitmap? = null
        return try {
            // Hardware-decoded video frames on Android 10-14 (e.g. Rockchip rk3326s) arrive with
            // Bitmap.Config.HARDWARE, which throws on createScaledBitmap unless copied to software first.
            val usable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                bitmap.config == Bitmap.Config.HARDWARE
            ) {
                bitmap.copy(Bitmap.Config.ARGB_8888, false)?.also { swBitmap = it } ?: return false
            } else {
                bitmap
            }

            val w = usable.width
            val h = usable.height
            if (w <= 0 || h <= 0) return false
            val largest = max(w, h)
            val targetBmp = if (largest > maxDim) {
                val ratio = maxDim.toFloat() / largest.toFloat()
                Bitmap.createScaledBitmap(
                    usable,
                    (w * ratio).roundToInt().coerceAtLeast(1),
                    (h * ratio).roundToInt().coerceAtLeast(1),
                    true,
                ).also { if (it !== usable) scaled = it }
            } else {
                usable
            }

            outFile.parentFile?.mkdirs()
            val tmpFile = File(outFile.parentFile, "${outFile.name}.tmp")
            FileOutputStream(tmpFile).use { fos ->
                targetBmp.compress(Bitmap.CompressFormat.JPEG, 84, fos)
                fos.flush()
            }
            if (tmpFile.length() > 0L) {
                if (outFile.exists()) outFile.delete()
                if (!tmpFile.renameTo(outFile)) {
                    tmpFile.copyTo(outFile, overwrite = true)
                    tmpFile.delete()
                }
            } else {
                tmpFile.delete()
            }
            outFile.exists() && outFile.length() > 0L
        } catch (_: Throwable) {
            false
        } finally {
            if (scaled != null && scaled !== bitmap && scaled !== swBitmap) {
                runCatching { scaled?.recycle() }
            }
            if (swBitmap != null && swBitmap !== bitmap) {
                runCatching { swBitmap?.recycle() }
            }
        }
    }

    /**
     * Pure-Kotlin header-only fallback extractor for embedded ID3v2 (`APIC`/`PIC`, including
     * unsynchronised tags and WebP/JPEG/PNG/BMP/GIF payloads), FLAC (`METADATA_BLOCK_PICTURE`),
     * and MP4/M4A (`covr` atom) cover images when Rockchip Stagefright's `embeddedPicture`
     * returns null on valid MP3/FLAC/M4A files on external USB sticks.
     */
    private fun extractEmbeddedAudioArtworkFromHeader(
        uriOrPath: String,
        candidateContentUri: String?,
    ): ByteArray? {
        fun openAudioStream(): InputStream? {
            if (!uriOrPath.startsWith("content://")) {
                val f = File(uriOrPath)
                if (f.isFile && f.canRead()) {
                    return runCatching { FileInputStream(f) }.getOrNull()
                }
            }
            val u = candidateContentUri ?: uriOrPath.takeIf { it.startsWith("content://") }
            return u?.let { runCatching { contentResolver.openInputStream(Uri.parse(it)) }.getOrNull() }
        }

        fun readExact(stream: InputStream, count: Int): ByteArray? {
            if (count <= 0 || count > 16 * 1024 * 1024) return null
            val buf = ByteArray(count)
            var off = 0
            while (off < count) {
                val r = stream.read(buf, off, count - off)
                if (r <= 0) return null
                off += r
            }
            return buf
        }

        fun readUpTo(stream: InputStream, maxBytes: Int): ByteArray {
            val out = ByteArrayOutputStream(min(maxBytes, 256 * 1024))
            val chunk = ByteArray(16 * 1024)
            var total = 0
            while (total < maxBytes) {
                val r = stream.read(chunk, 0, min(chunk.size, maxBytes - total))
                if (r <= 0) break
                out.write(chunk, 0, r)
                total += r
            }
            return out.toByteArray()
        }

        fun skipExact(stream: InputStream, count: Long): Boolean {
            var rem = count
            while (rem > 0L) {
                val s = stream.skip(rem)
                if (s > 0L) {
                    rem -= s
                } else {
                    if (stream.read() < 0) return false
                    rem--
                }
            }
            return true
        }

        fun deUnsynchroniseId3(raw: ByteArray): ByteArray {
            var hasUnsync = false
            for (i in 0 until raw.size - 1) {
                if ((raw[i].toInt() and 0xFF) == 0xFF && raw[i + 1].toInt() == 0x00) {
                    hasUnsync = true
                    break
                }
            }
            if (!hasUnsync) return raw
            val out = ByteArrayOutputStream(raw.size)
            var i = 0
            while (i < raw.size) {
                val b = raw[i].toInt() and 0xFF
                out.write(b)
                if (b == 0xFF && i + 1 < raw.size && raw[i + 1].toInt() == 0x00) {
                    i += 2
                } else {
                    i++
                }
            }
            return out.toByteArray()
        }

        fun findImageHeaderOffset(data: ByteArray, start: Int = 0): Int {
            val end = data.size - 12
            if (end < 0) return -1
            for (i in start.coerceAtLeast(0)..end) {
                val b0 = data[i].toInt() and 0xFF
                // JPEG SOI: FF D8 FF
                if (b0 == 0xFF &&
                    (data[i + 1].toInt() and 0xFF) == 0xD8 &&
                    (data[i + 2].toInt() and 0xFF) == 0xFF
                ) {
                    return i
                }
                // PNG: 89 50 4E 47
                if (b0 == 0x89 &&
                    data[i + 1] == 0x50.toByte() &&
                    data[i + 2] == 0x4E.toByte() &&
                    data[i + 3] == 0x47.toByte()
                ) {
                    return i
                }
                // WebP: "RIFF" .... "WEBP" (common in SnapTube / VidMate / YouTube MP3_320K tags!)
                if (b0 == 0x52 &&
                    data[i + 1] == 0x49.toByte() &&
                    data[i + 2] == 0x46.toByte() &&
                    data[i + 3] == 0x46.toByte() &&
                    data[i + 8] == 0x57.toByte() &&
                    data[i + 9] == 0x45.toByte() &&
                    data[i + 10] == 0x42.toByte() &&
                    data[i + 11] == 0x50.toByte()
                ) {
                    return i
                }
                // GIF: "GIF8"
                if (b0 == 0x47 &&
                    data[i + 1] == 0x49.toByte() &&
                    data[i + 2] == 0x46.toByte() &&
                    data[i + 3] == 0x38.toByte()
                ) {
                    return i
                }
            }
            return -1
        }

        return try {
            openAudioStream()?.use { rawStream ->
                val stream = rawStream.buffered(32 * 1024)
                val magic = readExact(stream, 4) ?: return null

                // 1) FLAC: "fLaC" followed by metadata blocks (type 6 = PICTURE)
                if (magic[0] == 'f'.code.toByte() &&
                    magic[1] == 'L'.code.toByte() &&
                    magic[2] == 'a'.code.toByte() &&
                    magic[3] == 'C'.code.toByte()
                ) {
                    var isLast = false
                    while (!isLast) {
                        val hdr = readExact(stream, 4) ?: return null
                        isLast = (hdr[0].toInt() and 0x80) != 0
                        val blockType = hdr[0].toInt() and 0x7F
                        val len = ((hdr[1].toInt() and 0xFF) shl 16) or
                            ((hdr[2].toInt() and 0xFF) shl 8) or
                            (hdr[3].toInt() and 0xFF)
                        if (blockType == 6 && len in 32..(14 * 1024 * 1024)) {
                            val block = readExact(stream, len) ?: return null
                            val imgStart = findImageHeaderOffset(block, 16)
                            if (imgStart >= 0) {
                                return block.copyOfRange(imgStart, block.size)
                            }
                        } else {
                            if (!skipExact(stream, len.toLong())) return null
                        }
                    }
                    return null
                }

                // 2) ID3v2.2 / v2.3 / v2.4: "ID3"
                if (magic[0] == 'I'.code.toByte() &&
                    magic[1] == 'D'.code.toByte() &&
                    magic[2] == '3'.code.toByte()
                ) {
                    val verMajor = magic[3].toInt() and 0xFF
                    val restHdr = readExact(stream, 6) ?: return null
                    val flags = restHdr[1].toInt() and 0xFF
                    val tagUnsync = (flags and 0x80) != 0
                    val tagSize = ((restHdr[2].toInt() and 0x7F) shl 21) or
                        ((restHdr[3].toInt() and 0x7F) shl 14) or
                        ((restHdr[4].toInt() and 0x7F) shl 7) or
                        (restHdr[5].toInt() and 0x7F)
                    if (tagSize <= 0 || tagSize > 24 * 1024 * 1024) return null

                    var consumed = 0
                    if ((flags and 0x40) != 0 && verMajor >= 3) {
                        val extHdr = readExact(stream, 4) ?: return null
                        val extSize = if (verMajor == 4) {
                            ((extHdr[0].toInt() and 0x7F) shl 21) or
                                ((extHdr[1].toInt() and 0x7F) shl 14) or
                                ((extHdr[2].toInt() and 0x7F) shl 7) or
                                (extHdr[3].toInt() and 0x7F)
                        } else {
                            ((extHdr[0].toInt() and 0xFF) shl 24) or
                                ((extHdr[1].toInt() and 0xFF) shl 16) or
                                ((extHdr[2].toInt() and 0xFF) shl 8) or
                                (extHdr[3].toInt() and 0xFF)
                        }
                        val toSkip = if (verMajor == 4) extSize - 4 else extSize
                        if (toSkip > 0 && !skipExact(stream, toSkip.toLong())) return null
                        consumed += 4 + max(0, toSkip)
                    }

                    val headerLen = if (verMajor == 2) 6 else 10
                    while (consumed + headerLen < tagSize) {
                        val fh = readExact(stream, headerLen) ?: break
                        consumed += headerLen
                        if (fh[0].toInt() == 0) break

                        val frameId: String
                        val frameSize: Int
                        var frameUnsync = tagUnsync
                        if (verMajor == 2) {
                            frameId = String(fh, 0, 3, Charsets.ISO_8859_1)
                            frameSize = ((fh[3].toInt() and 0xFF) shl 16) or
                                ((fh[4].toInt() and 0xFF) shl 8) or
                                (fh[5].toInt() and 0xFF)
                        } else {
                            frameId = String(fh, 0, 4, Charsets.ISO_8859_1)
                            val flagByte2 = fh[9].toInt() and 0xFF
                            if (verMajor == 4 && (flagByte2 and 0x02) != 0) {
                                frameUnsync = true
                            }
                            val syncSafeCandidate = ((fh[4].toInt() and 0x7F) shl 21) or
                                ((fh[5].toInt() and 0x7F) shl 14) or
                                ((fh[6].toInt() and 0x7F) shl 7) or
                                (fh[7].toInt() and 0x7F)
                            val rawIntCandidate = ((fh[4].toInt() and 0xFF) shl 24) or
                                ((fh[5].toInt() and 0xFF) shl 16) or
                                ((fh[6].toInt() and 0xFF) shl 8) or
                                (fh[7].toInt() and 0xFF)
                            // Some encoders write non-syncsafe sizes in ID3v2.4 frames; handle both safely.
                            frameSize = if (verMajor == 4) {
                                val hasHighBit = ((fh[4].toInt() or fh[5].toInt() or fh[6].toInt() or fh[7].toInt()) and 0x80) != 0
                                if (hasHighBit && rawIntCandidate in 1..(tagSize - consumed + 16)) {
                                    rawIntCandidate
                                } else {
                                    syncSafeCandidate
                                }
                            } else {
                                rawIntCandidate
                            }
                        }

                        if (frameSize <= 0 || frameSize > 16 * 1024 * 1024 || consumed + frameSize > tagSize + 64) break
                        if (frameId == "APIC" || frameId == "PIC") {
                            val rawPayload = readExact(stream, frameSize) ?: return null
                            val payload = if (frameUnsync) deUnsynchroniseId3(rawPayload) else rawPayload
                            val imgStart = findImageHeaderOffset(payload, 1)
                            if (imgStart >= 0) {
                                return payload.copyOfRange(imgStart, payload.size)
                            }
                            // Even if unsync flag wasn't set properly by encoder, try de-unsyncing once.
                            val fallbackCleaned = deUnsynchroniseId3(rawPayload)
                            val fallbackStart = findImageHeaderOffset(fallbackCleaned, 1)
                            if (fallbackStart >= 0) {
                                return fallbackCleaned.copyOfRange(fallbackStart, fallbackCleaned.size)
                            }
                            consumed += frameSize
                        } else {
                            if (!skipExact(stream, frameSize.toLong())) break
                            consumed += frameSize
                        }
                    }
                    return null
                }

                // 3) MP4 / M4A container (`....ftyp`): scan initial metadata region for `covr` box
                val nextFour = readExact(stream, 4)
                if (nextFour != null &&
                    nextFour[0] == 'f'.code.toByte() &&
                    nextFour[1] == 't'.code.toByte() &&
                    nextFour[2] == 'y'.code.toByte() &&
                    nextFour[3] == 'p'.code.toByte()
                ) {
                    val head = readUpTo(stream, 3 * 1024 * 1024)
                    val end = head.size - 24
                    for (i in 0..end) {
                        if (head[i] == 'c'.code.toByte() &&
                            head[i + 1] == 'o'.code.toByte() &&
                            head[i + 2] == 'v'.code.toByte() &&
                            head[i + 3] == 'r'.code.toByte() &&
                            i >= 4
                        ) {
                            val covrSize = (((head[i - 4].toInt() and 0xFF) shl 24) or
                                ((head[i - 3].toInt() and 0xFF) shl 16) or
                                ((head[i - 2].toInt() and 0xFF) shl 8) or
                                (head[i - 1].toInt() and 0xFF))
                            if (covrSize in 24..(3 * 1024 * 1024)) {
                                val boxEnd = min(head.size, i - 4 + covrSize)
                                val slice = head.copyOfRange(i + 4, boxEnd)
                                val imgStart = findImageHeaderOffset(slice, 0)
                                if (imgStart >= 0) {
                                    return slice.copyOfRange(imgStart, slice.size)
                                }
                            }
                        }
                    }
                }
                null
            }
        } catch (_: Throwable) {
            null
        }
    }

    /**
     * Requests CPU-readable software bitmaps (`BitmapParams.preferredConfig = ARGB_8888`/`RGB_565`)
     * on API 28+ so Rockchip rk3326s / Mali-G31 never fails on non-CPU-readable `Bitmap.Config.HARDWARE`
     * gralloc buffers, using `OPTION_CLOSEST_SYNC` at ~10% duration for fast non-black thumbnails.
     */
    private fun extractVideoFrameBitmap(
        retriever: MediaMetadataRetriever,
        durationMs: Long,
    ): Bitmap? {
        val targetUs = if (durationMs > 2_500L) {
            min(max(durationMs * 100L, 1_000_000L), 15_000_000L)
        } else {
            0L
        }
        val attempts = ArrayList<() -> Bitmap?>(8)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val argbParams = MediaMetadataRetriever.BitmapParams().apply {
                preferredConfig = Bitmap.Config.ARGB_8888
            }
            val rgb565Params = MediaMetadataRetriever.BitmapParams().apply {
                preferredConfig = Bitmap.Config.RGB_565
            }
            attempts.add {
                retriever.getScaledFrameAtTime(
                    targetUs,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    480,
                    270,
                    argbParams,
                )
            }
            if (targetUs > 0L) {
                attempts.add {
                    retriever.getScaledFrameAtTime(
                        0L,
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                        480,
                        270,
                        argbParams,
                    )
                }
            }
            attempts.add {
                retriever.getScaledFrameAtTime(
                    targetUs,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    480,
                    270,
                    rgb565Params,
                )
            }
            attempts.add {
                retriever.getFrameAtTime(
                    targetUs,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    argbParams,
                )
            }
            attempts.add {
                retriever.getFrameAtTime(
                    -1L,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    argbParams,
                )
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            attempts.add {
                retriever.getScaledFrameAtTime(
                    targetUs,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    480,
                    270,
                )
            }
        }
        attempts.add { retriever.getFrameAtTime(targetUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) }
        attempts.add { retriever.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) }
        attempts.add { retriever.getFrameAtTime(-1L) }

        for (attempt in attempts) {
            try {
                val bmp = attempt()
                if (bmp != null && bmp.width > 0 && bmp.height > 0) {
                    return bmp
                }
                bmp?.recycle()
            } catch (_: Throwable) {
            }
        }
        return null
    }

    /**
     * Finds a matching image file next to the media file on disk:
     * 1. Exact same basename (case-insensitive, e.g. `Song.JPG`, `Video.webp`).
     * 2. For audio files inside a dedicated artist/album subfolder (not a root storage mount),
     *    looks for a standard album/artist cover (`cover.*`, `folder.*`, `album.*`, `front.*`,
     *    `artwork.*`, `<folderName>.*`, or a single image in that album folder).
     */
    private fun findCompanionImageFile(mediaFile: File, isVideo: Boolean): File? {
        val parent = mediaFile.parentFile ?: return null
        if (!parent.isDirectory) return null
        val baseName = mediaFile.nameWithoutExtension.trim()
        val siblings = try {
            parent.listFiles()
        } catch (_: Throwable) {
            null
        } ?: return null

        val imageSiblings = ArrayList<File>(4)
        for (f in siblings) {
            val n = f.name
            if (n.isEmpty() || n.startsWith(".")) continue
            val dot = n.lastIndexOf('.')
            if (dot <= 0 || dot >= n.length - 1) continue
            val ext = n.substring(dot + 1).lowercase(Locale.ROOT)
            if (!SIDECAR_IMAGE_EXTENSIONS.contains(ext)) continue
            if (!f.isDirectory) {
                val fBase = n.substring(0, dot).trim()
                if (baseName.isNotEmpty() && fBase.equals(baseName, ignoreCase = true)) {
                    return f
                }
                imageSiblings.add(f)
            }
        }

        if (isVideo || imageSiblings.isEmpty()) return null

        // Do not borrow loose images from top-level USB or emulated root directories.
        val parentPathNorm = parent.absolutePath.trimEnd('/')
        val parentDepth = parentPathNorm.count { it == '/' }
        if (parentDepth <= 2 ||
            KNOWN_USB_PARENT_DIRS.any { it.equals(parentPathNorm, ignoreCase = true) } ||
            parentPathNorm.equals("/storage/emulated/0", ignoreCase = true)
        ) {
            return null
        }

        val folderTitle = parent.name.trim()
        val preferredNames = setOf(
            "cover", "folder", "album", "albumart", "albumartsmall",
            "front", "art", "artwork", "thumb", "poster",
            folderTitle.lowercase(Locale.ROOT),
        )
        for (img in imageSiblings) {
            val stem = img.nameWithoutExtension.trim().lowercase(Locale.ROOT)
            if (preferredNames.contains(stem)) {
                return img
            }
        }
        return if (imageSiblings.size == 1) imageSiblings[0] else null
    }

    /**
     * Extracts metadata and artwork / video frame to permanent `filesDir/media_thumbs`,
     * keeping open `FileInputStream` / `ParcelFileDescriptor` descriptors alive across
     * the entire `MediaMetadataRetriever` session.
     */
    private fun extractNativeMediaDetails(
        uriOrPath: String,
        mediaStoreUri: String?,
        isVideo: Boolean,
    ): Map<String, Any?>? {
        ensureMetaCacheLoaded()
        val cacheKey = metaCacheKey(isVideo, uriOrPath)
        val thumbFile = thumbFileFor(isVideo, uriOrPath)
        var hasThumb = thumbFile.exists() && thumbFile.length() > 0L

        val existingCache = metaCache[cacheKey]
        if (existingCache != null && (hasThumb || (!isVideo && existingCache.thumbStatus == -1))) {
            return mapOf(
                "thumbPath" to if (hasThumb) thumbFile.absolutePath else null,
                "artworkChecked" to true,
                "durationMs" to existingCache.durationMs,
                "title" to existingCache.title,
                "artist" to existingCache.artist,
                "album" to existingCache.album,
                "year" to existingCache.year,
                "resolutionLabel" to existingCache.resolutionLabel,
            )
        }

        var durationMs = existingCache?.durationMs ?: 0L
        var title: String? = existingCache?.title
        var artist: String? = existingCache?.artist
        var album: String? = existingCache?.album
        var year: Int? = existingCache?.year
        var resolutionLabel: String? = existingCache?.resolutionLabel

        val candidateContentUri = when {
            !mediaStoreUri.isNullOrBlank() && mediaStoreUri.startsWith("content://") -> mediaStoreUri
            uriOrPath.startsWith("content://") -> uriOrPath
            else -> null
        }

        // 1. MediaMetadataRetriever with KEPT-ALIVE FileDescriptor (never closed before frame/art read!)
        var sourceOpened = false
        val retriever = MediaMetadataRetriever()
        var openFis: FileInputStream? = null
        var openPfd: ParcelFileDescriptor? = null
        try {
            var sourceSet = false
            val targetUri = when {
                uriOrPath.startsWith("content://") -> uriOrPath
                candidateContentUri != null && !File(uriOrPath).canRead() -> candidateContentUri
                else -> null
            }
            if (targetUri != null) {
                try {
                    val pfd = contentResolver.openFileDescriptor(Uri.parse(targetUri), "r")
                    if (pfd != null) {
                        openPfd = pfd
                        retriever.setDataSource(pfd.fileDescriptor)
                        sourceSet = true
                    }
                } catch (_: Exception) {
                    runCatching { openPfd?.close() }
                    openPfd = null
                }
                if (!sourceSet) {
                    try {
                        retriever.setDataSource(this, Uri.parse(targetUri))
                        sourceSet = true
                    } catch (_: Exception) {
                    }
                }
            }
            if (!sourceSet && !uriOrPath.startsWith("content://")) {
                try {
                    val f = File(uriOrPath)
                    if (f.isFile && f.canRead()) {
                        val fis = FileInputStream(f)
                        openFis = fis
                        retriever.setDataSource(fis.fd)
                        sourceSet = true
                    }
                } catch (_: Throwable) {
                    runCatching { openFis?.close() }
                    openFis = null
                }
                if (!sourceSet) {
                    try {
                        retriever.setDataSource(uriOrPath)
                        sourceSet = true
                    } catch (_: Exception) {
                        if (candidateContentUri != null) {
                            try {
                                val pfd = contentResolver.openFileDescriptor(Uri.parse(candidateContentUri), "r")
                                if (pfd != null) {
                                    openPfd = pfd
                                    retriever.setDataSource(pfd.fileDescriptor)
                                    sourceSet = true
                                }
                            } catch (_: Exception) {
                                runCatching { openPfd?.close() }
                                openPfd = null
                            }
                        }
                    }
                }
            }

            if (sourceSet) {
                sourceOpened = true
                val extractedDur = try {
                    retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                        ?.toLongOrNull()?.coerceAtLeast(0L) ?: 0L
                } catch (_: Exception) {
                    0L
                }
                if (extractedDur > 0L) durationMs = extractedDur

                if (isVideo) {
                    val videoH = try {
                        retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                            ?.toIntOrNull() ?: 0
                    } catch (_: Exception) {
                        0
                    }
                    if (videoH > 0) {
                        resolutionLabel = when {
                            videoH >= 2160 -> "4K"
                            videoH >= 1080 -> "1080p"
                            videoH >= 720 -> "720p"
                            else -> "${videoH}p"
                        }
                    }
                    if (!hasThumb) {
                        val embedded = try { retriever.embeddedPicture } catch (_: Exception) { null }
                        if (embedded != null && embedded.isNotEmpty()) {
                            val bmp = decodeSampledByteArray(embedded, maxDim = 480)
                            if (bmp != null) {
                                hasThumb = saveScaledBitmapToCache(bmp, thumbFile, maxDim = 480)
                                bmp.recycle()
                            }
                        }
                    }
                    if (!hasThumb) {
                        val frame = extractVideoFrameBitmap(retriever, durationMs)
                        if (frame != null) {
                            hasThumb = saveScaledBitmapToCache(frame, thumbFile, maxDim = 480)
                            frame.recycle()
                        }
                    }
                } else {
                    title = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
                        ?.trim()?.takeIf { it.isNotEmpty() } ?: title
                    artist = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                        ?.trim()?.takeUnless { it.isEmpty() || it.equals("<unknown>", ignoreCase = true) }
                        ?: artist
                    album = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM)
                        ?.trim()?.takeUnless { it.isEmpty() || it.equals("<unknown>", ignoreCase = true) }
                        ?: album
                    year = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR)
                        ?.trim()?.take(4)?.toIntOrNull()?.takeIf { it > 1900 }
                        ?: year

                    if (!hasThumb) {
                        val rawArt = try { retriever.embeddedPicture } catch (_: Exception) { null }
                        if (rawArt != null && rawArt.isNotEmpty()) {
                            val decoded = decodeSampledByteArray(rawArt, maxDim = 384)
                            if (decoded != null) {
                                hasThumb = saveScaledBitmapToCache(decoded, thumbFile, maxDim = 384)
                                decoded.recycle()
                            }
                        }
                    }
                }
            }
        } catch (_: Throwable) {
        } finally {
            runCatching { retriever.release() }
            runCatching { openFis?.close() }
            runCatching { openPfd?.close() }
        }

        // 2. Pure-Kotlin ID3v2 / WebP / FLAC / M4A header parser fallback for audio
        if (!hasThumb && !isVideo) {
            val headerArt = extractEmbeddedAudioArtworkFromHeader(uriOrPath, candidateContentUri)
            if (headerArt != null && headerArt.isNotEmpty()) {
                sourceOpened = true
                val decoded = decodeSampledByteArray(headerArt, maxDim = 384)
                if (decoded != null) {
                    hasThumb = saveScaledBitmapToCache(decoded, thumbFile, maxDim = 384)
                    decoded.recycle()
                }
            }
        }

        // 3. OS ContentResolver / MediaStore album-art & thumbnail fallbacks
        if (!hasThumb && candidateContentUri != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                try {
                    val targetSize = if (isVideo) Size(480, 270) else Size(384, 384)
                    val bmp = contentResolver.loadThumbnail(Uri.parse(candidateContentUri), targetSize, null)
                    hasThumb = saveScaledBitmapToCache(bmp, thumbFile, maxDim = if (isVideo) 480 else 384)
                    bmp.recycle()
                } catch (_: Throwable) {
                }
            }
            if (!hasThumb && !isVideo && candidateContentUri.contains("/audio/media")) {
                try {
                    contentResolver.query(
                        Uri.parse(candidateContentUri),
                        arrayOf(MediaStore.Audio.AudioColumns.ALBUM_ID),
                        null,
                        null,
                        null,
                    )?.use { c ->
                        if (c.moveToFirst()) {
                            val albumId = c.getLong(0)
                            if (albumId > 0L) {
                                val artUri = ContentUris.withAppendedId(
                                    Uri.parse("content://media/external/audio/albumart"),
                                    albumId,
                                )
                                contentResolver.openInputStream(artUri)?.use { s ->
                                    val bytes = s.readBytes()
                                    val decoded = decodeSampledByteArray(bytes, maxDim = 384)
                                    if (decoded != null) {
                                        hasThumb = saveScaledBitmapToCache(decoded, thumbFile, maxDim = 384)
                                        decoded.recycle()
                                    }
                                }
                            }
                        }
                    }
                } catch (_: Throwable) {
                }
            }
        }

        // 4. Case-insensitive companion image check + legacy video thumbnail fallback
        if (!hasThumb && !uriOrPath.startsWith("content://")) {
            val mediaFile = File(uriOrPath)
            val companion = findCompanionImageFile(mediaFile, isVideo = isVideo)
            if (companion != null) {
                val maxDim = if (isVideo) 480 else 384
                val bmp = decodeSampledFile(companion, maxDim = maxDim)
                if (bmp != null) {
                    hasThumb = saveScaledBitmapToCache(bmp, thumbFile, maxDim = maxDim)
                    bmp.recycle()
                }
            }
            if (!hasThumb && isVideo) {
                try {
                    @Suppress("DEPRECATION")
                    val bmp = ThumbnailUtils.createVideoThumbnail(
                        uriOrPath,
                        MediaStore.Images.Thumbnails.MINI_KIND,
                    )
                    if (bmp != null) {
                        hasThumb = saveScaledBitmapToCache(bmp, thumbFile, maxDim = 480)
                        bmp.recycle()
                    }
                } catch (_: Throwable) {
                }
            }
        }

        // Videos should only cache thumbStatus = 1 (never -1, so temporary codec contention never
        // permanently hides a video frame). Audio caches -1 only when the file was genuinely readable.
        val conclusive = if (isVideo) hasThumb else (hasThumb || sourceOpened)
        if (conclusive || (isVideo && durationMs > 0L)) {
            metaCache[cacheKey] = CachedMediaMeta(
                thumbStatus = if (hasThumb) 1 else (if (isVideo) 0 else -1),
                durationMs = durationMs,
                title = title,
                artist = artist,
                album = album,
                year = year,
                resolutionLabel = resolutionLabel,
            )
            scheduleMetaCacheFlush()
        }

        return mapOf(
            "thumbPath" to if (hasThumb) thumbFile.absolutePath else null,
            "artworkChecked" to conclusive,
            "durationMs" to durationMs,
            "title" to title,
            "artist" to artist,
            "album" to album,
            "year" to year,
            "resolutionLabel" to resolutionLabel,
        )
    }

    private fun readVolumeSnapshot(): Map<String, Any> {
        val fyt = bluetoothBridge?.fytBridge
        if (fyt != null && fyt.hasHardwareSoundControl) {
            return mapOf(
                "volume" to fyt.getVolumeFraction(),
                "muted" to fyt.isMuted(),
            )
        }
        return try {
            val am = audioManager
            val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            val current = am.getStreamVolume(AudioManager.STREAM_MUSIC).coerceIn(0, maxVol)
            val muted = am.isStreamMute(AudioManager.STREAM_MUSIC) || current == 0
            if (current > 0) {
                lastNonZeroVolumeIndex = current
            }
            mapOf(
                "volume" to (current.toDouble() / maxVol.toDouble()),
                "muted" to muted,
            )
        } catch (_: Throwable) {
            mapOf("volume" to 0.7, "muted" to false)
        }
    }

    private fun setSystemMediaVolume(fraction: Double) {
        val fyt = bluetoothBridge?.fytBridge
        val handledByFyt = fyt?.setVolumeFraction(fraction) == true
        try {
            val am = audioManager
            if (!am.isVolumeFixed) {
                val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val targetIndex = (fraction * maxVol).roundToInt().coerceIn(0, maxVol)
                if (targetIndex > 0 && am.isStreamMute(AudioManager.STREAM_MUSIC)) {
                    runCatching { am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0) }
                }
                runCatching { am.setStreamVolume(AudioManager.STREAM_MUSIC, targetIndex, 0) }
                if (targetIndex > 0) {
                    lastNonZeroVolumeIndex = targetIndex
                }
            }
        } catch (_: Throwable) {
        }
        if (handledByFyt || !audioManager.isVolumeFixed) {
            pushVolumeState(force = true)
        }
    }

    private fun stepSystemMediaVolume(direction: Int) {
        if (direction == 0) return
        val fyt = bluetoothBridge?.fytBridge
        if (fyt != null && fyt.stepVolume(direction)) {
            pushVolumeState(force = true)
            return
        }
        try {
            val am = audioManager
            if (am.isVolumeFixed) return
            val adjust = if (direction > 0) {
                AudioManager.ADJUST_RAISE
            } else {
                AudioManager.ADJUST_LOWER
            }
            if (direction > 0 && am.isStreamMute(AudioManager.STREAM_MUSIC)) {
                runCatching { am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0) }
            }
            runCatching { am.adjustStreamVolume(AudioManager.STREAM_MUSIC, adjust, 0) }
            pushVolumeState(force = true)
        } catch (_: Throwable) {
        }
    }

    private fun toggleSystemMediaMute() {
        val fyt = bluetoothBridge?.fytBridge
        if (fyt != null && fyt.toggleMute()) {
            pushVolumeState(force = true)
            return
        }
        try {
            val am = audioManager
            if (am.isVolumeFixed) return
            val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            val current = am.getStreamVolume(AudioManager.STREAM_MUSIC)
            val isMuted = am.isStreamMute(AudioManager.STREAM_MUSIC) || current == 0

            if (isMuted) {
                runCatching { am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0) }
                if (am.getStreamVolume(AudioManager.STREAM_MUSIC) == 0) {
                    val restore = if (lastNonZeroVolumeIndex > 0) {
                        lastNonZeroVolumeIndex
                    } else {
                        (maxVol * 0.35).roundToInt().coerceAtLeast(1)
                    }
                    runCatching { am.setStreamVolume(AudioManager.STREAM_MUSIC, restore, 0) }
                }
            } else {
                if (current > 0) {
                    lastNonZeroVolumeIndex = current
                }
                runCatching { am.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0) }
            }
            pushVolumeState(force = true)
        } catch (_: Throwable) {
        }
    }

    private fun startUsbMountWatchdog() {
        if (watchdogFuture != null && watchdogFuture?.isCancelled == false) return
        try {
            watchdogFuture = watchdogExecutor.scheduleWithFixedDelay({
                try {
                    if (eventSink == null) return@scheduleWithFixedDelay
                    val procPaths = discoverProcMountUsbPaths().joinToString(",")
                    val smStates = (getSystemService(Context.STORAGE_SERVICE) as? StorageManager)
                        ?.storageVolumes
                        ?.filter { it.isRemovable }
                        ?.joinToString(",") { "${it.uuid}:${it.state}" }
                        ?: ""
                    val sig = "$procPaths|$smStates"
                    val prev = lastWatchdogMountSig
                    lastWatchdogMountSig = sig
                    if (prev != null && prev != sig) {
                        invalidateUnifiedScanCache()
                        pushUsbState(forceRescan = true, onlyIfChanged = true)
                    }
                } catch (_: Throwable) {
                }
            }, 2000L, 2500L, TimeUnit.MILLISECONDS)
        } catch (_: Throwable) {
        }
    }

    private fun stopUsbMountWatchdog() {
        watchdogFuture?.cancel(false)
        watchdogFuture = null
    }

    private fun pushUsbState(forceRescan: Boolean = false, onlyIfChanged: Boolean = false) {
        if (eventSink == null) return
        safeExecute(scanExecutor) {
            try {
                val snapshot = readUsbSnapshot()
                val persistedKeys = getPersistedUsbTreeUris().keys.sorted().joinToString(",")
                val sig = "${snapshot.connected}|${snapshot.names.joinToString(",")}|${snapshot.paths.joinToString(",")}|${snapshot.needsAccess}|$persistedKeys"
                if (onlyIfChanged && sig == lastPushedUsbSignature) {
                    return@safeExecute
                }
                // The very first push after attaching is not a change: keep the scan that already ran
                // during the splash screen instead of throwing it away.
                if (forceRescan || (lastPushedUsbSignature != null && sig != lastPushedUsbSignature)) {
                    invalidateUnifiedScanCache()
                }
                lastPushedUsbSignature = sig
                val payload = HashMap(usbSnapshotToMap(snapshot, forceRescan = forceRescan))
                payload["type"] = "usb"
                mainHandler.post {
                    runCatching { eventSink?.success(payload) }
                }
            } catch (_: Throwable) {
            }
        }
    }

    private fun scheduleMediaChangedNotification() {
        mediaChangeDebounceTask?.let { mainHandler.removeCallbacks(it) }
        val task = Runnable {
            invalidateUnifiedScanCache()
            val sink = eventSink ?: return@Runnable
            sink.success(mapOf("type" to "media_changed"))
            pushUsbState(forceRescan = true, onlyIfChanged = true)
        }
        mediaChangeDebounceTask = task
        mainHandler.postDelayed(task, 900L)
    }

    private fun scheduleDelayedUsbChecks(delaysMs: LongArray, forceRescan: Boolean) {
        for (delay in delaysMs) {
            val task = Runnable {
                pushUsbState(forceRescan = forceRescan, onlyIfChanged = true)
                requestUsbDocumentTreeAccessIfNeeded()
            }
            pendingUsbChecks.add(task)
            mainHandler.postDelayed(task, delay)
        }
    }

    private fun cancelPendingUsbChecks() {
        for (task in pendingUsbChecks) {
            mainHandler.removeCallbacks(task)
        }
        pendingUsbChecks.clear()
        mediaChangeDebounceTask?.let { mainHandler.removeCallbacks(it) }
        mediaChangeDebounceTask = null
    }

    private fun pushVolumeState(force: Boolean = false) {
        if (eventSink == null) return
        val fyt = bluetoothBridge?.fytBridge
        if (fyt != null && fyt.hasHardwareSoundControl) {
            val frac = fyt.getVolumeFraction()
            val muted = fyt.isMuted()
            val pseudoIdx = (frac * 36.0).roundToInt()
            if (!force && pseudoIdx == lastReportedVolumeIndex && muted == lastReportedMuted) {
                return
            }
            lastReportedVolumeIndex = pseudoIdx
            lastReportedMuted = muted
            mainHandler.post {
                runCatching {
                    eventSink?.success(
                        mapOf(
                            "type" to "volume",
                            "volume" to frac,
                            "muted" to muted,
                        )
                    )
                }
            }
            return
        }
        try {
            val am = audioManager
            val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            val current = am.getStreamVolume(AudioManager.STREAM_MUSIC).coerceIn(0, maxVol)
            val muted = am.isStreamMute(AudioManager.STREAM_MUSIC) || current == 0
            if (!force && current == lastReportedVolumeIndex && muted == lastReportedMuted) {
                return
            }
            lastReportedVolumeIndex = current
            lastReportedMuted = muted
            if (current > 0) {
                lastNonZeroVolumeIndex = current
            }

            mainHandler.post {
                runCatching {
                    eventSink?.success(
                        mapOf(
                            "type" to "volume",
                            "volume" to (current.toDouble() / maxVol.toDouble()),
                            "muted" to muted,
                        )
                    )
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun registerSystemListeners() {
        unregisterSystemListeners()

        val sysFilter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
            addAction(ACTION_VOLUME_CHANGED)
        }
        systemReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    UsbManager.ACTION_USB_DEVICE_ATTACHED -> {
                        invalidateUnifiedScanCache()
                        pushUsbState(forceRescan = true)
                        scheduleDelayedUsbChecks(
                            longArrayOf(800L, 2000L, 4500L, 8000L),
                            forceRescan = true
                        )
                    }
                    UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                        cancelPendingUsbChecks()
                        promptedUsbUuids.clear()
                        invalidateUnifiedScanCache()
                        pushUsbState(forceRescan = true)
                    }
                    ACTION_VOLUME_CHANGED -> pushVolumeState()
                }
            }
        }
        registerCompatReceiver(systemReceiver!!, sysFilter)

        val mediaFilter = IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED)
            addAction(Intent.ACTION_MEDIA_SCANNER_FINISHED)
            addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addAction(Intent.ACTION_MEDIA_REMOVED)
            addAction(Intent.ACTION_MEDIA_EJECT)
            addAction(Intent.ACTION_MEDIA_BAD_REMOVAL)
            addDataScheme("file")
        }
        mediaReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    Intent.ACTION_MEDIA_MOUNTED -> {
                        invalidateUnifiedScanCache()
                        pushUsbState(forceRescan = true)
                        scheduleDelayedUsbChecks(longArrayOf(1200L, 3500L), forceRescan = true)
                    }
                    Intent.ACTION_MEDIA_SCANNER_FINISHED -> {
                        invalidateUnifiedScanCache()
                        pushUsbState(forceRescan = true)
                    }
                    else -> {
                        cancelPendingUsbChecks()
                        promptedUsbUuids.clear()
                        invalidateUnifiedScanCache()
                        pushUsbState(forceRescan = true)
                    }
                }
            }
        }
        registerCompatReceiver(mediaReceiver!!, mediaFilter)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val storageManager = getSystemService(Context.STORAGE_SERVICE) as? StorageManager
                if (storageManager != null) {
                    val cb = object : StorageManager.StorageVolumeCallback() {
                        override fun onStateChanged(volume: StorageVolume) {
                            invalidateUnifiedScanCache()
                            pushUsbState(forceRescan = true)
                            if (volume.state == Environment.MEDIA_MOUNTED) {
                                scheduleDelayedUsbChecks(longArrayOf(1000L, 3000L), forceRescan = true)
                            } else {
                                volume.uuid?.lowercase(Locale.ROOT)?.let { promptedUsbUuids.remove(it) }
                            }
                        }
                    }
                    storageManager.registerStorageVolumeCallback(mainExecutor, cb)
                    storageVolumeCallback = cb
                }
            } catch (_: Throwable) {
            }
        }

        audioMediaObserver = object : ContentObserver(mainHandler) {
            override fun onChange(selfChange: Boolean) {
                super.onChange(selfChange)
                scheduleMediaChangedNotification()
            }
        }
        videoMediaObserver = object : ContentObserver(mainHandler) {
            override fun onChange(selfChange: Boolean) {
                super.onChange(selfChange)
                scheduleMediaChangedNotification()
            }
        }
        try {
            contentResolver.registerContentObserver(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                true,
                audioMediaObserver!!
            )
            contentResolver.registerContentObserver(
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                true,
                videoMediaObserver!!
            )
        } catch (_: Throwable) {
        }

        volumeObserver = object : ContentObserver(mainHandler) {
            override fun onChange(selfChange: Boolean) {
                super.onChange(selfChange)
                pushVolumeState()
            }
        }
        try {
            contentResolver.registerContentObserver(
                Settings.System.CONTENT_URI,
                true,
                volumeObserver!!
            )
        } catch (_: Throwable) {
        }
    }

    private fun registerCompatReceiver(receiver: BroadcastReceiver, filter: IntentFilter) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                registerReceiver(receiver, filter)
            }
        } catch (_: Throwable) {
        }
    }

    private fun unregisterSystemListeners() {
        cancelPendingUsbChecks()
        systemReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
            systemReceiver = null
        }
        mediaReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
            mediaReceiver = null
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            (storageVolumeCallback as? StorageManager.StorageVolumeCallback)?.let { cb ->
                try {
                    val sm = getSystemService(Context.STORAGE_SERVICE) as? StorageManager
                    sm?.unregisterStorageVolumeCallback(cb)
                } catch (_: Exception) {
                }
            }
            storageVolumeCallback = null
        }
        audioMediaObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {
            }
            audioMediaObserver = null
        }
        videoMediaObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {
            }
            videoMediaObserver = null
        }
        volumeObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {
            }
            volumeObserver = null
        }
    }
}
