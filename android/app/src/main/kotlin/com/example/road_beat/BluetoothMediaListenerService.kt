package com.example.road_beat

import android.service.notification.NotificationListenerService

/**
 * Allows [android.media.session.MediaSessionManager.getActiveSessions] to read external
 * Bluetooth AVRCP / A2DP Sink media metadata, cover art bitmaps, and transport controls.
 */
class BluetoothMediaListenerService : NotificationListenerService() {
    override fun onListenerConnected() {
        super.onListenerConnected()
        MainActivity.notifyBluetoothSessionRefresh()
    }

    override fun onListenerDisconnected() {
        MainActivity.notifyBluetoothSessionRefresh()
        super.onListenerDisconnected()
    }
}
