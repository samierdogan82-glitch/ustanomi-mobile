package com.ustanomi.ustanomi_flutter

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The channel pushes use (includes/push.php "ustanomi_default"). Creating
        // an existing channel is a no-op, so this is safe on every start.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "ustanomi_default",
                "Bildirimler",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply { description = "Mesajlar, teklifler ve iş durumu" }
            getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
        }
    }
}
