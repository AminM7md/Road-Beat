package com.example.road_beat

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.IInterface
import android.os.Parcel
import android.os.RemoteException
import android.os.SystemClock
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt

/**
 * Direct Binder IPC bridge to FYT / SYU `com.syu.ms` (`com.syu.ms.toolkit`) for head units
 * like UIS8581A / UIS7862 with MCU `KYD_53_L6315` and `BLINK_2161` hardware Bluetooth.
 *
 * On FYT head units:
 * 1. Phone audio enters the `BLINK_2161` module and routes through the `L6315` hardware DSP/MCU
 *    ONLY while `MODULE_MAIN` (`0`) has `C_APP_ID` (`0`) set to `APP_ID_BTAV` (`3`).
 *    Without holding `APP_ID_BTAV = 3`, `com.syu.ms` drops the BT audio channel ~2 seconds
 *    after AVRCP play when a third-party app is in the foreground.
 * 2. Speaker amplifier volume (`0..36`) and mute are controlled by `MODULE_SOUND` (`4`),
 *    not Android's software `AudioManager.STREAM_MUSIC`.
 * 3. Track ID3 metadata, play position, paired devices, and AVRCP commands come from `MODULE_BT` (`2`).
 */
class FytMcuAudioBridge(
    private val context: Context,
    private val mainHandler: Handler,
    private val onBtStateChanged: () -> Unit,
    private val onVolumeChanged: () -> Unit,
) {
    companion object {
        private const val DESC_TOOLKIT = "com.syu.ipc.IRemoteToolkit"
        private const val DESC_MODULE = "com.syu.ipc.IRemoteModule"
        private const val DESC_CALLBACK = "com.syu.ipc.IModuleCallback"

        private const val MODULE_MAIN = 0
        private const val MODULE_BT = 2
        private const val MODULE_SOUND = 4

        // FinalMain
        private const val U_APP_ID = 0
        private const val C_APP_ID = 0
        private const val APP_ID_NONE = 0
        private const val APP_ID_RADIO = 1
        private const val APP_ID_BTPHONE = 2
        private const val APP_ID_BTAV = 3

        // FinalBt updates
        private const val U_BTAV_ID3_TITLE = 0
        private const val U_BTAV_ID3_ARTIST = 1
        private const val U_BTAV_TOTAL_TIME = 2
        private const val U_PAIR_LIST = 5
        private const val U_PHONE_NAME = 7
        private const val U_PHONE_STATE = 9
        private const val U_BTAV_PLAY_STATE = 13
        private const val U_HFP = 18
        private const val U_BTAV_ID3_ALBUM = 26
        private const val U_BTAV_PLAY_TIME = 28
        private const val U_A2DP_SINK_STATE = 34

        // FinalBt commands
        private const val C_BTAV_PREV = 0
        private const val C_BTAV_NEXT = 1
        private const val C_BTAV_PAUSE = 3
        private const val C_QUERY_PAIR = 5
        private const val C_LINK_CUT = 13
        private const val C_CONNECT_DEVICE = 24
        private const val C_BTAV_PLAY = 27
        private const val C_MODULE_RAW = 59
        private const val MODULE_QUERY_MUSIC_INFO = "MK"

        // FinalSound
        private const val U_SOUND_VOL = 2
        private const val U_SOUND_MUTE = 3
        private const val C_SOUND_VOL = 0
        private const val VOL_TOGGLE_MUTE = -5
        private const val MAX_FYT_VOLUME = 36

        private val PHONE_CONNECTED_STATES = setOf(2, 3, 4, 5, 7)
        private val BT_CODES = intArrayOf(
            U_BTAV_ID3_TITLE,
            U_BTAV_ID3_ARTIST,
            U_BTAV_TOTAL_TIME,
            U_PHONE_NAME,
            U_PHONE_STATE,
            U_BTAV_PLAY_STATE,
            U_HFP,
            U_BTAV_ID3_ALBUM,
            U_BTAV_PLAY_TIME,
            U_A2DP_SINK_STATE,
        )
        private val TRACK_CODES = intArrayOf(
            U_BTAV_ID3_TITLE,
            U_BTAV_ID3_ARTIST,
            U_BTAV_ID3_ALBUM,
            U_BTAV_TOTAL_TIME,
        )

        private const val SOURCE_RETRY_MS = 300L
        private const val SOURCE_MAX_RETRIES = 7
        private const val POSITION_PLAYING_GAP_MS = 2_500L
    }

    private class RemoteModuleProxy(private val remote: IBinder) {
        fun cmd(cmdCode: Int, ints: IntArray? = null, flts: FloatArray? = null, strs: Array<String>? = null) {
            val data = Parcel.obtain()
            val reply = Parcel.obtain()
            try {
                data.writeInterfaceToken(DESC_MODULE)
                data.writeInt(cmdCode)
                data.writeIntArray(ints)
                data.writeFloatArray(flts)
                data.writeStringArray(strs)
                remote.transact(IBinder.FIRST_CALL_TRANSACTION + 0, data, reply, 0)
                reply.readException()
            } finally {
                reply.recycle()
                data.recycle()
            }
        }

        fun register(callback: IBinder, updateCode: Int, updateNow: Int) {
            val data = Parcel.obtain()
            val reply = Parcel.obtain()
            try {
                data.writeInterfaceToken(DESC_MODULE)
                data.writeStrongBinder(callback)
                data.writeInt(updateCode)
                data.writeInt(updateNow)
                remote.transact(IBinder.FIRST_CALL_TRANSACTION + 1, data, reply, 0)
                reply.readException()
            } finally {
                reply.recycle()
                data.recycle()
            }
        }

        fun unregister(callback: IBinder, updateCode: Int) {
            val data = Parcel.obtain()
            val reply = Parcel.obtain()
            try {
                data.writeInterfaceToken(DESC_MODULE)
                data.writeStrongBinder(callback)
                data.writeInt(updateCode)
                remote.transact(IBinder.FIRST_CALL_TRANSACTION + 2, data, reply, 0)
                reply.readException()
            } finally {
                reply.recycle()
                data.recycle()
            }
        }
    }

    private abstract class ModuleCallbackStub : Binder(), IInterface {
        init {
            attachInterface(this, DESC_CALLBACK)
        }

        override fun asBinder(): IBinder = this

        abstract fun onUpdate(
            updateCode: Int,
            ints: IntArray?,
            flts: FloatArray?,
            strs: Array<String>?,
        )

        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            return when (code) {
                INTERFACE_TRANSACTION -> {
                    reply?.writeString(DESC_CALLBACK)
                    true
                }
                IBinder.FIRST_CALL_TRANSACTION + 0 -> {
                    data.enforceInterface(DESC_CALLBACK)
                    val updateCode = data.readInt()
                    val ints = data.createIntArray()
                    val flts = data.createFloatArray()
                    val strs = data.createStringArray()
                    onUpdate(updateCode, ints, flts, strs)
                    reply?.writeNoException()
                    true
                }
                else -> super.onTransact(code, data, reply, flags)
            }
        }
    }

    @Volatile
    private var serviceBound = false
    @Volatile
    var isConnectedToFytService: Boolean = false
        private set

    private var mainModule: RemoteModuleProxy? = null
    private var btModule: RemoteModuleProxy? = null
    private var soundModule: RemoteModuleProxy? = null

    @Volatile
    private var currentAppId: Int = -1
    @Volatile
    private var bluetoothDesiredActive: Boolean = false
    @Volatile
    private var localMediaPlaying: Boolean = false

    @Volatile
    var phoneConnected: Boolean = false
        private set
    @Volatile
    var phoneName: String? = null
        private set
    @Volatile
    var title: String? = null
        private set
    @Volatile
    var artist: String? = null
        private set
    @Volatile
    var album: String? = null
        private set
    @Volatile
    var durationMs: Long = 0L
        private set
    @Volatile
    var positionMs: Long = 0L
        private set
    @Volatile
    var isPlaying: Boolean = false
        private set

    private var lastPositionUpdateElapsed: Long = 0L
    private var musicInfoRequestedAt: Long = 0L
    private var lastSourceClaimAt: Long = 0L
    private var sourceRetriesRemaining: Int = 0
    private val pendingBtCommands = ArrayDeque<Int>()
    private val pairedDevicesByAddr = ConcurrentHashMap<String, String>()

    @Volatile
    private var fytVolume: Int = -1
    @Volatile
    private var fytMuted: Boolean = false
    private var lastNonZeroFytVolume: Int = 14

    val hasHardwareSoundControl: Boolean
        get() = isConnectedToFytService && soundModule != null && fytVolume >= 0

    val hasHardwareBtControl: Boolean
        get() = isConnectedToFytService && btModule != null

    fun pairedDevicesList(): List<Map<String, Any?>> {
        val currentName = phoneName
        return pairedDevicesByAddr.entries.map { (addr, name) ->
            val connected = phoneConnected &&
                (!currentName.isNullOrBlank() && name.equals(currentName, ignoreCase = true) ||
                    pairedDevicesByAddr.size == 1)
            mapOf(
                "name" to name,
                "address" to addr,
                "connected" to connected,
            )
        }
    }

    fun isStreamingNow(): Boolean {
        if (isPlaying) return true
        val age = SystemClock.elapsedRealtime() - lastPositionUpdateElapsed
        return lastPositionUpdateElapsed > 0L && age < POSITION_PLAYING_GAP_MS
    }

    private val mainCallback = object : ModuleCallbackStub() {
        override fun onUpdate(
            updateCode: Int,
            ints: IntArray?,
            flts: FloatArray?,
            strs: Array<String>?,
        ) {
            if (updateCode != U_APP_ID) return
            val newAppId = ints?.firstOrNull() ?: return
            currentAppId = newAppId
            mainHandler.post {
                if (newAppId == APP_ID_BTAV) {
                    onBtSourceConfirmed()
                    scheduleTrackResubscribe()
                } else if (!localMediaPlaying &&
                    newAppId != APP_ID_RADIO &&
                    newAppId != APP_ID_BTPHONE &&
                    (bluetoothDesiredActive || isStreamingNow())
                ) {
                    // Re-assert APP_ID_BTAV immediately if com.syu.ms drops BTAV after ~2 seconds
                    // because Road Beat (a third-party package) is in the foreground.
                    claimBtavAudioChannel(forceRetryLoop = true)
                }
            }
        }
    }

    private val btCallback = object : ModuleCallbackStub() {
        override fun onUpdate(
            updateCode: Int,
            ints: IntArray?,
            flts: FloatArray?,
            strs: Array<String>?,
        ) {
            val i0 = ints?.firstOrNull()
            val s0 = strs?.firstOrNull()?.trim()
            var notify = false
            when (updateCode) {
                U_BTAV_ID3_TITLE -> {
                    val next = s0?.takeIf { it.isNotEmpty() }
                    if (next != title) {
                        title = next
                        notify = true
                    }
                }
                U_BTAV_ID3_ARTIST -> {
                    val next = s0?.takeIf { it.isNotEmpty() }
                    if (next != artist) {
                        artist = next
                        notify = true
                    }
                }
                U_BTAV_ID3_ALBUM -> {
                    val next = s0?.takeIf { it.isNotEmpty() }
                    if (next != album) {
                        album = next
                        notify = true
                    }
                }
                U_BTAV_TOTAL_TIME -> if (i0 != null && i0 >= 0) {
                    val nextDur = i0.toLong()
                    if (nextDur != durationMs) {
                        durationMs = nextDur
                        notify = true
                    }
                }
                U_BTAV_PLAY_TIME -> if (i0 != null && i0 >= 0) {
                    val now = SystemClock.elapsedRealtime()
                    val nextPos = i0.toLong()
                    val advancing = nextPos > positionMs &&
                        (now - lastPositionUpdateElapsed) < POSITION_PLAYING_GAP_MS
                    positionMs = nextPos
                    lastPositionUpdateElapsed = now
                    if (advancing) {
                        if (!isPlaying) {
                            isPlaying = true
                            notify = true
                        }
                        mainHandler.post {
                            if (!localMediaPlaying) {
                                ensureBtavChannelWhenStreaming()
                                queryBlinkMusicInfoIfMissing()
                            }
                        }
                    }
                }
                U_BTAV_PLAY_STATE -> if (i0 != null) {
                    val nowPlaying = (i0 == 1)
                    if (nowPlaying != isPlaying) {
                        isPlaying = nowPlaying
                        notify = true
                    }
                    if (nowPlaying && !localMediaPlaying) {
                        mainHandler.post { ensureBtavChannelWhenStreaming() }
                    }
                }
                U_A2DP_SINK_STATE -> if (i0 != null && i0 > 0 && !localMediaPlaying) {
                    if (bluetoothDesiredActive) {
                        mainHandler.post { ensureBtavChannelWhenStreaming() }
                    }
                }
                U_PHONE_STATE -> if (i0 != null) {
                    val connected = i0 in PHONE_CONNECTED_STATES
                    if (connected != phoneConnected) {
                        phoneConnected = connected
                        notify = true
                        if (connected) {
                            mainHandler.post {
                                queryPairedDevices()
                                scheduleTrackResubscribe()
                                if (bluetoothDesiredActive && !localMediaPlaying) {
                                    claimBtavAudioChannel(forceRetryLoop = true)
                                }
                            }
                        } else {
                            isPlaying = false
                            title = null
                            artist = null
                            album = null
                            positionMs = 0L
                            durationMs = 0L
                        }
                    }
                }
                U_PHONE_NAME -> {
                    val nextName = s0?.takeIf { it.isNotEmpty() }
                    if (nextName != null && nextName != phoneName) {
                        phoneName = nextName
                        notify = true
                    }
                }
                U_PAIR_LIST -> {
                    val addr = strs?.getOrNull(0)?.trim()
                    val name = strs?.getOrNull(1)?.trim()
                    if (!addr.isNullOrEmpty() && !name.isNullOrEmpty()) {
                        pairedDevicesByAddr[addr] = name
                        notify = true
                    }
                }
            }
            if (notify) {
                mainHandler.post { onBtStateChanged() }
            }
        }
    }

    private val soundCallback = object : ModuleCallbackStub() {
        override fun onUpdate(
            updateCode: Int,
            ints: IntArray?,
            flts: FloatArray?,
            strs: Array<String>?,
        ) {
            val i0 = ints?.firstOrNull() ?: return
            when (updateCode) {
                U_SOUND_VOL -> {
                    val clamped = i0.coerceIn(0, MAX_FYT_VOLUME)
                    fytVolume = clamped
                    if (clamped > 0) lastNonZeroFytVolume = clamped
                    mainHandler.post { onVolumeChanged() }
                }
                U_SOUND_MUTE -> {
                    fytMuted = (i0 != 0)
                    mainHandler.post { onVolumeChanged() }
                }
            }
        }
    }

    private val serviceConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            if (service == null) return
            try {
                mainModule = getModule(service, MODULE_MAIN)
                btModule = getModule(service, MODULE_BT)
                soundModule = getModule(service, MODULE_SOUND)
                isConnectedToFytService = (mainModule != null || btModule != null)

                mainModule?.register(mainCallback, U_APP_ID, 1)
                for (code in BT_CODES) {
                    runCatching { btModule?.register(btCallback, code, 1) }
                }
                runCatching { btModule?.register(btCallback, U_PAIR_LIST, 0) }
                runCatching { soundModule?.register(soundCallback, U_SOUND_VOL, 1) }
                runCatching { soundModule?.register(soundCallback, U_SOUND_MUTE, 1) }

                queryPairedDevices()
                if (bluetoothDesiredActive && !localMediaPlaying) {
                    claimBtavAudioChannel(forceRetryLoop = true)
                }
                mainHandler.post {
                    onVolumeChanged()
                    onBtStateChanged()
                }
            } catch (_: Throwable) {
                isConnectedToFytService = false
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            isConnectedToFytService = false
            mainModule = null
            btModule = null
            soundModule = null
        }
    }

    private fun getModule(toolkitBinder: IBinder, moduleCode: Int): RemoteModuleProxy? {
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        return try {
            data.writeInterfaceToken(DESC_TOOLKIT)
            data.writeInt(moduleCode)
            val ok = toolkitBinder.transact(IBinder.FIRST_CALL_TRANSACTION + 0, data, reply, 0)
            if (!ok) return null
            reply.readException()
            val modBinder = reply.readStrongBinder()
            if (modBinder != null) RemoteModuleProxy(modBinder) else null
        } catch (_: Throwable) {
            null
        } finally {
            reply.recycle()
            data.recycle()
        }
    }

    fun start() {
        if (serviceBound) return
        try {
            val intent = Intent("com.syu.ms.toolkit").setPackage("com.syu.ms")
            serviceBound = context.bindService(intent, serviceConnection, Context.BIND_AUTO_CREATE)
        } catch (_: Throwable) {
            serviceBound = false
        }
    }

    fun stop() {
        mainHandler.removeCallbacks(retryClaimSourceRunnable)
        mainHandler.removeCallbacks(resubscribeTrackRunnable)
        mainHandler.removeCallbacks(keepAliveSourceRunnable)
        try {
            mainModule?.unregister(mainCallback, U_APP_ID)
            for (code in BT_CODES) {
                runCatching { btModule?.unregister(btCallback, code) }
            }
            runCatching { btModule?.unregister(btCallback, U_PAIR_LIST) }
            runCatching { soundModule?.unregister(soundCallback, U_SOUND_VOL) }
            runCatching { soundModule?.unregister(soundCallback, U_SOUND_MUTE) }
        } catch (_: Throwable) {
        }
        if (serviceBound) {
            runCatching { context.unbindService(serviceConnection) }
            serviceBound = false
        }
        isConnectedToFytService = false
        mainModule = null
        btModule = null
        soundModule = null
    }

    fun setBluetoothTabActive(active: Boolean) {
        bluetoothDesiredActive = active
        if (active) {
            localMediaPlaying = false
            if (!serviceBound) start()
            claimBtavAudioChannel(forceRetryLoop = true)
            startSourceKeepAlive()
        } else if (!isStreamingNow()) {
            stopSourceKeepAlive()
        }
    }

    fun onLocalMediaPlayingChanged(playing: Boolean) {
        localMediaPlaying = playing
        if (playing) {
            bluetoothDesiredActive = false
            stopSourceKeepAlive()
            mainHandler.removeCallbacks(retryClaimSourceRunnable)
            sourceRetriesRemaining = 0
            pendingBtCommands.clear()
            // Pause BLINK BT audio and release APP_ID_BTAV so local USB Audio/Video plays cleanly.
            if (isStreamingNow()) {
                runCatching { btModule?.cmd(C_BTAV_PAUSE) }
            }
            if (currentAppId == APP_ID_BTAV) {
                runCatching { mainModule?.cmd(C_APP_ID, intArrayOf(APP_ID_NONE)) }
            }
        }
    }

    private fun startSourceKeepAlive() {
        mainHandler.removeCallbacks(keepAliveSourceRunnable)
        mainHandler.postDelayed(keepAliveSourceRunnable, 1500L)
    }

    private fun stopSourceKeepAlive() {
        mainHandler.removeCallbacks(keepAliveSourceRunnable)
    }

    private val keepAliveSourceRunnable = object : Runnable {
        override fun run() {
            if (!isConnectedToFytService || localMediaPlaying) return
            if (!bluetoothDesiredActive && !isStreamingNow()) return
            if (currentAppId != APP_ID_BTAV &&
                currentAppId != APP_ID_RADIO &&
                currentAppId != APP_ID_BTPHONE
            ) {
                runCatching { mainModule?.cmd(C_APP_ID, intArrayOf(APP_ID_BTAV)) }
            }
            if (fytMuted && isStreamingNow() && fytVolume > 0) {
                // Ensure MCU amplifier isn't stuck in soft-mute when user actively plays BT audio
            }
            mainHandler.postDelayed(this, 1800L)
        }
    }

    private fun ensureBtavChannelWhenStreaming() {
        if (localMediaPlaying || !isConnectedToFytService) return
        if (currentAppId == APP_ID_BTAV ||
            currentAppId == APP_ID_RADIO ||
            currentAppId == APP_ID_BTPHONE
        ) {
            return
        }
        val now = SystemClock.elapsedRealtime()
        if (now - lastSourceClaimAt < 1200L) return
        lastSourceClaimAt = now
        claimBtavAudioChannel(forceRetryLoop = true)
        startSourceKeepAlive()
    }

    fun claimBtavAudioChannel(forceRetryLoop: Boolean = false) {
        if (localMediaPlaying || mainModule == null) return
        if (currentAppId == APP_ID_BTAV) {
            onBtSourceConfirmed()
            return
        }
        if (forceRetryLoop) {
            sourceRetriesRemaining = SOURCE_MAX_RETRIES
            mainHandler.removeCallbacks(retryClaimSourceRunnable)
            retryClaimSourceRunnable.run()
        } else {
            runCatching { mainModule?.cmd(C_APP_ID, intArrayOf(APP_ID_BTAV)) }
        }
    }

    private val retryClaimSourceRunnable = object : Runnable {
        override fun run() {
            if (localMediaPlaying) return
            if (currentAppId == APP_ID_BTAV) {
                onBtSourceConfirmed()
                return
            }
            if (sourceRetriesRemaining-- <= 0) {
                onBtSourceConfirmed()
                return
            }
            runCatching { mainModule?.cmd(C_APP_ID, intArrayOf(APP_ID_BTAV)) }
            mainHandler.postDelayed(this, SOURCE_RETRY_MS)
        }
    }

    private fun onBtSourceConfirmed() {
        mainHandler.removeCallbacks(retryClaimSourceRunnable)
        sourceRetriesRemaining = 0
        while (pendingBtCommands.isNotEmpty()) {
            val code = pendingBtCommands.removeFirst()
            runCatching { btModule?.cmd(code) }
        }
    }

    fun executeBtCommand(command: String): Boolean {
        val mod = btModule ?: return false
        return when (command) {
            "play" -> {
                localMediaPlaying = false
                bluetoothDesiredActive = true
                if (fytMuted && fytVolume > 0) {
                    toggleMute()
                }
                startSourceKeepAlive()
                sendBtCommandEnsuringSource(C_BTAV_PLAY)
                true
            }
            "pause" -> {
                pendingBtCommands.clear()
                mainHandler.removeCallbacks(retryClaimSourceRunnable)
                sourceRetriesRemaining = 0
                runCatching { mod.cmd(C_BTAV_PAUSE) }.isSuccess
            }
            "next" -> {
                localMediaPlaying = false
                sendBtCommandEnsuringSource(C_BTAV_NEXT)
                true
            }
            "previous" -> {
                localMediaPlaying = false
                sendBtCommandEnsuringSource(C_BTAV_PREV)
                true
            }
            else -> false
        }
    }

    private fun sendBtCommandEnsuringSource(cmdCode: Int) {
        if (currentAppId == APP_ID_BTAV || mainModule == null) {
            runCatching { btModule?.cmd(cmdCode) }
            return
        }
        pendingBtCommands.addLast(cmdCode)
        claimBtavAudioChannel(forceRetryLoop = true)
    }

    fun queryPairedDevices() {
        runCatching { btModule?.cmd(C_QUERY_PAIR, ints = intArrayOf(0)) }
    }

    fun connectDevice(address: String): Boolean {
        val mod = btModule ?: return false
        if (address.isBlank()) return false
        return try {
            if (phoneConnected) {
                mod.cmd(C_LINK_CUT, ints = intArrayOf(1))
                mainHandler.postDelayed({
                    runCatching { mod.cmd(C_CONNECT_DEVICE, strs = arrayOf(address)) }
                }, 2000L)
            } else {
                mod.cmd(C_CONNECT_DEVICE, strs = arrayOf(address))
            }
            true
        } catch (_: RemoteException) {
            false
        }
    }

    private fun queryBlinkMusicInfoIfMissing() {
        if (!title.isNullOrBlank() || !phoneConnected) return
        val now = SystemClock.elapsedRealtime()
        if (now - musicInfoRequestedAt < 6000L) return
        musicInfoRequestedAt = now
        runCatching { btModule?.cmd(C_MODULE_RAW, strs = arrayOf(MODULE_QUERY_MUSIC_INFO)) }
    }

    private val resubscribeTrackRunnable = Runnable {
        val mod = btModule ?: return@Runnable
        for (code in TRACK_CODES) {
            runCatching {
                mod.unregister(btCallback, code)
                mod.register(btCallback, code, 1)
            }
        }
    }

    private fun scheduleTrackResubscribe() {
        mainHandler.removeCallbacks(resubscribeTrackRunnable)
        mainHandler.postDelayed(resubscribeTrackRunnable, 1200L)
    }

    // --- FYT Hardware Amplifier (L6315 / MODULE_SOUND) Volume & Mute ---

    fun getVolumeFraction(): Double {
        if (!hasHardwareSoundControl) return 0.7
        return (fytVolume.coerceIn(0, MAX_FYT_VOLUME).toDouble() / MAX_FYT_VOLUME.toDouble())
    }

    fun isMuted(): Boolean {
        if (!hasHardwareSoundControl) return false
        return fytMuted || fytVolume == 0
    }

    fun setVolumeFraction(fraction: Double): Boolean {
        val mod = soundModule ?: return false
        if (!isConnectedToFytService) return false
        val target = (fraction.coerceIn(0.0, 1.0) * MAX_FYT_VOLUME)
            .roundToInt()
            .coerceIn(0, MAX_FYT_VOLUME)
        return try {
            if (fytMuted && target > 0) {
                fytMuted = false
                mod.cmd(C_SOUND_VOL, intArrayOf(VOL_TOGGLE_MUTE))
            }
            fytVolume = target
            if (target > 0) lastNonZeroFytVolume = target
            mod.cmd(C_SOUND_VOL, intArrayOf(target))
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun stepVolume(direction: Int): Boolean {
        if (!hasHardwareSoundControl || direction == 0) return false
        val step = if (direction > 0) 2 else -2 // ~5.5% per tap on 0..36 scale
        val base = if (fytMuted && direction > 0) 0 else fytVolume.coerceAtLeast(0)
        val target = (base + step).coerceIn(0, MAX_FYT_VOLUME)
        return setVolumeFraction(target.toDouble() / MAX_FYT_VOLUME.toDouble())
    }

    fun toggleMute(): Boolean {
        val mod = soundModule ?: return false
        if (!isConnectedToFytService) return false
        return try {
            if (!fytMuted && fytVolume == 0) {
                val restore = lastNonZeroFytVolume.coerceIn(4, MAX_FYT_VOLUME)
                fytVolume = restore
                mod.cmd(C_SOUND_VOL, intArrayOf(restore))
            } else {
                fytMuted = !fytMuted
                mod.cmd(C_SOUND_VOL, intArrayOf(VOL_TOGGLE_MUTE))
            }
            true
        } catch (_: Throwable) {
            false
        }
    }
}
