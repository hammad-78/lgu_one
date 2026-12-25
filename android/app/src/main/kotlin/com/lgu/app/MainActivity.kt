package com.lgu.app

import android.Manifest
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val notificationPermissionRequestCode = 1001
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null

    private val notifications
        get() = getSystemService(NotificationManager::class.java)

    override fun onCreate(savedInstanceState: Bundle?) {
        if (isRingingAlarm(intent)) showOverLockScreen(true)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        if (isRingingAlarm(intent)) showOverLockScreen(true)
        super.onNewIntent(intent)
    }

    /** True when a class alarm (class_alarms.dart) that still rings opened the app. */
    private fun isRingingAlarm(intent: Intent?): Boolean =
        intent?.getStringExtra("payload")?.contains("\"class_alarm\"") == true &&
            isActive(intent.getIntExtra("notificationId", 0))

    private fun isActive(notificationId: Int): Boolean =
        notifications.activeNotifications.any { it.id == notificationId }

    /** Only while an alarm rings, so the rest of the app stays behind the lock. */
    private fun showOverLockScreen(show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(show)
            setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) window.addFlags(flags) else window.clearFlags(flags)
        }
        val keepOn = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (show) window.addFlags(keepOn) else window.clearFlags(keepOn)
    }

    private fun configureAlarms(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "lgu_one/alarm",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isRinging" -> result.success(isActive(call.arguments as Int))
                "stop" -> {
                    notifications.cancel(call.arguments as Int)
                    showOverLockScreen(false)
                    val keyguard = getSystemService(KeyguardManager::class.java)
                    if (keyguard.isKeyguardLocked) moveTaskToBack(true)
                    result.success(null)
                }
                "canShowFullScreen" -> result.success(
                    Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
                        notifications.canUseFullScreenIntent(),
                )
                else -> result.notImplemented()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        configureAlarms(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "lgu_one/notifications",
        ).setMethodCallHandler { call, result ->
            if (call.method != "requestNotificationPermission") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED
            ) {
                result.success(true)
                return@setMethodCallHandler
            }

            pendingNotificationPermissionResult = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                notificationPermissionRequestCode,
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationPermissionRequestCode) {
            pendingNotificationPermissionResult?.success(
                grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED,
            )
            pendingNotificationPermissionResult = null
        }
    }
}
