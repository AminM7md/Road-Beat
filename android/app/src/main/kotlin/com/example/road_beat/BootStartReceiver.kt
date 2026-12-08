package com.example.road_beat

import android.app.ActivityOptions
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

class BootStartReceiver : BroadcastReceiver() {
    companion object {
        private val BOOT_ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_LOCKED_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON",
        )
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (!BOOT_ACTIONS.contains(action)) return

        PlaybackService.startForBoot(context)

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
            putExtra(PlaybackService.EXTRA_AUTO_RESUME, true)
        }

        try {
            context.startActivity(launchIntent)
            return
        } catch (_: Throwable) {
        }

        try {
            val creatorOptions = ActivityOptions.makeBasic()
            if (Build.VERSION.SDK_INT >= 35) {
                creatorOptions.pendingIntentCreatorBackgroundActivityStartMode =
                    ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
            }
            val launch = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                creatorOptions.toBundle(),
            )

            val senderOptions = ActivityOptions.makeBasic()
            if (Build.VERSION.SDK_INT >= 34) {
                senderOptions.pendingIntentBackgroundActivityStartMode =
                    ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
            }
            launch.send(
                context,
                0,
                null,
                null,
                null,
                null,
                senderOptions.toBundle(),
            )
        } catch (error: Throwable) {
            Log.e("RoadBeatBoot", "Could not open Road Beat after boot", error)
        }
    }
}
