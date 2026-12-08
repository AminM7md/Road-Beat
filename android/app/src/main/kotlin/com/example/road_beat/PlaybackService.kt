package com.example.road_beat

import android.app.ActivityOptions
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps Road Beat alive when the driver switches to the car launcher or navigation app
 * (allowing both Music and Video audio to continue playing smoothly in the background),
 * and listens for Car Screen Off / On (ACC standby / wake) so Road Beat automatically
 * re-opens and resumes the last played music or video when the car screen turns back on.
 */
class PlaybackService : Service() {
    companion object {
        private const val CHANNEL_ID = "road_beat_playback_channel"
        private const val NOTIFICATION_ID = 4401

        const val EXTRA_AUTO_RESUME = "road_beat_extra_auto_resume"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_SUBTITLE = "subtitle"
        private const val EXTRA_PLAYING = "playing"

        const val ACTION_ENSURE = "com.example.road_beat.action.ENSURE"
        const val ACTION_UPDATE = "com.example.road_beat.action.UPDATE"
        const val ACTION_MEDIA_PREV = "com.example.road_beat.action.MEDIA_PREV"
        const val ACTION_MEDIA_PLAY_PAUSE = "com.example.road_beat.action.MEDIA_PLAY_PAUSE"
        const val ACTION_MEDIA_NEXT = "com.example.road_beat.action.MEDIA_NEXT"

        private val ACC_WAKE_ACTIONS = listOf(
            "com.microntek.acc",
            "com.rockchip.WakeUp",
            "android.intent.action.ACC_ON",
            "com.glsx.boot.ACCON",
            "com.ts.acc.ON",
        )
        private val ACC_SLEEP_ACTIONS = listOf(
            "com.rockchip.sleep",
            "android.intent.action.ACC_OFF",
            "com.glsx.boot.ACCOFF",
            "com.ts.acc.OFF",
        )

        fun ensureRunning(context: Context) {
            try {
                val intent = Intent(context.applicationContext, PlaybackService::class.java).apply {
                    action = ACTION_ENSURE
                }
                context.applicationContext.startService(intent)
            } catch (_: Throwable) {
            }
        }

        fun startForBoot(context: Context) {
            try {
                val appCtx = context.applicationContext
                val intent = Intent(appCtx, PlaybackService::class.java).apply {
                    action = ACTION_UPDATE
                    putExtra(EXTRA_TITLE, "Road Beat")
                    putExtra(EXTRA_SUBTITLE, "Resuming car media...")
                    putExtra(EXTRA_PLAYING, true)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    appCtx.startForegroundService(intent)
                } else {
                    appCtx.startService(intent)
                }
            } catch (_: Throwable) {
            }
        }

        fun update(context: Context, title: String?, subtitle: String?, playing: Boolean) {
            try {
                val appCtx = context.applicationContext
                val intent = Intent(appCtx, PlaybackService::class.java).apply {
                    action = ACTION_UPDATE
                    putExtra(EXTRA_TITLE, title)
                    putExtra(EXTRA_SUBTITLE, subtitle)
                    putExtra(EXTRA_PLAYING, playing)
                }
                if (playing && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    appCtx.startForegroundService(intent)
                } else {
                    appCtx.startService(intent)
                }
            } catch (_: Throwable) {
            }
        }
    }

    private var currentTitle: String = "Road Beat"
    private var currentSubtitle: String = "Ready on board"
    private var isPlaying: Boolean = false
    private var isInForeground: Boolean = false
    private var wakeLock: PowerManager.WakeLock? = null
    private var screenReceiver: BroadcastReceiver? = null

    override fun onCreate() {
        super.onCreate()
        ensureNotificationChannel()
        registerScreenPowerReceiver()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_MEDIA_PREV -> MainActivity.dispatchExternalEvent(
                mapOf("type" to "media_key", "command" to "previous")
            )
            ACTION_MEDIA_PLAY_PAUSE -> MainActivity.dispatchExternalEvent(
                mapOf("type" to "media_key", "command" to "play_pause")
            )
            ACTION_MEDIA_NEXT -> MainActivity.dispatchExternalEvent(
                mapOf("type" to "media_key", "command" to "next")
            )
            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
                    ?: currentTitle
                currentSubtitle = intent.getStringExtra(EXTRA_SUBTITLE)?.takeIf { it.isNotBlank() }
                    ?: "Road Beat Drive"
                isPlaying = intent.getBooleanExtra(EXTRA_PLAYING, false)
                updateForegroundAndWakeLock()
            }
            else -> {
                if (isInForeground) {
                    refreshNotification()
                }
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        unregisterScreenPowerReceiver()
        releaseWakeLock()
        super.onDestroy()
    }

    private fun updateForegroundAndWakeLock() {
        val notification = buildMediaNotification()
        if (isPlaying) {
            acquireWakeLock()
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                    )
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                isInForeground = true
            } catch (_: Throwable) {
                refreshNotification(notification)
            }
        } else {
            releaseWakeLock()
            if (isInForeground) {
                refreshNotification(notification)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        stopForeground(STOP_FOREGROUND_DETACH)
                    } else {
                        @Suppress("DEPRECATION")
                        stopForeground(false)
                    }
                } catch (_: Throwable) {
                }
                isInForeground = false
            }
        }
    }

    private fun refreshNotification(prebuilt: Notification? = null) {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            nm.notify(NOTIFICATION_ID, prebuilt ?: buildMediaNotification())
        } catch (_: Throwable) {
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Road Beat Playback",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Background car music and video audio playback"
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(channel)
            } catch (_: Throwable) {
            }
        }
    }

    private fun buildMediaNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            this,
            100,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        fun serviceAction(reqCode: Int, actionStr: String): PendingIntent {
            val i = Intent(this, PlaybackService::class.java).apply { action = actionStr }
            return PendingIntent.getService(
                this,
                reqCode,
                i,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(currentTitle)
            .setContentText(currentSubtitle)
            .setContentIntent(contentPending)
            .setOngoing(isPlaying)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_previous,
                    "Previous",
                    serviceAction(101, ACTION_MEDIA_PREV),
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    if (isPlaying) "Pause" else "Play",
                    serviceAction(102, ACTION_MEDIA_PLAY_PAUSE),
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_next,
                    "Next",
                    serviceAction(103, ACTION_MEDIA_NEXT),
                ).build()
            )

        val mediaStyle = Notification.MediaStyle().setShowActionsInCompactView(0, 1, 2)
        MainActivity.currentMediaSessionToken()?.let { token ->
            mediaStyle.setMediaSession(token)
        }
        builder.setStyle(mediaStyle)
        return builder.build()
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            wakeLock = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "RoadBeat::BackgroundPlaybackLock",
            ).apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Throwable) {
        }
        wakeLock = null
    }

    private fun registerScreenPowerReceiver() {
        unregisterScreenPowerReceiver()
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
            ACC_WAKE_ACTIONS.forEach { addAction(it) }
            ACC_SLEEP_ACTIONS.forEach { addAction(it) }
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val act = intent?.action ?: return
                if (act == Intent.ACTION_SCREEN_OFF || ACC_SLEEP_ACTIONS.contains(act)) {
                    MainActivity.dispatchExternalEvent(mapOf("type" to "screen_off"))
                } else if (act == Intent.ACTION_SCREEN_ON ||
                    act == Intent.ACTION_USER_PRESENT ||
                    ACC_WAKE_ACTIONS.contains(act)
                ) {
                    bringAppToFrontAndResume()
                }
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                registerReceiver(receiver, filter)
            }
            screenReceiver = receiver
        } catch (_: Throwable) {
        }
    }

    private fun unregisterScreenPowerReceiver() {
        screenReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Throwable) {
            }
        }
        screenReceiver = null
    }

    private fun bringAppToFrontAndResume() {
        MainActivity.dispatchExternalEvent(mapOf("type" to "auto_resume"))

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            )
            putExtra(EXTRA_AUTO_RESUME, true)
        }

        // Direct launch works on most Rockchip / OEM car head-unit firmwares.
        var launched = false
        try {
            startActivity(launchIntent)
            launched = true
        } catch (_: Throwable) {
        }

        // PendingIntent BAL opt-in fallback for strict Android 14+ firmwares.
        if (!launched) {
            try {
                val creatorOptions = ActivityOptions.makeBasic()
                if (Build.VERSION.SDK_INT >= 35) {
                    creatorOptions.pendingIntentCreatorBackgroundActivityStartMode =
                        ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                }
                val pi = PendingIntent.getActivity(
                    this,
                    204,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    creatorOptions.toBundle(),
                )
                val senderOptions = ActivityOptions.makeBasic()
                if (Build.VERSION.SDK_INT >= 34) {
                    senderOptions.pendingIntentBackgroundActivityStartMode =
                        ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                }
                pi.send(this, 0, null, null, null, null, senderOptions.toBundle())
            } catch (_: Throwable) {
            }
        }
    }
}
