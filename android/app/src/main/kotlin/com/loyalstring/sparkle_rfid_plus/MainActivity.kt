package com.loyalstring.sparkle_rfid_plus

import android.Manifest
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.HapticFeedbackConstants
import android.view.Window
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Handheld firmware draws the activity label ("RFID") as a title bar.
        runCatching { requestWindowFeature(Window.FEATURE_NO_TITLE) }
        requestedOrientation = if (isTelevision()) {
            ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        } else {
            ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        super.onCreate(savedInstanceState)
        actionBar?.hide()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ScanSound(this, flutterEngine.dartExecutor.binaryMessenger).attach()
        BluetoothPrinter(this, flutterEngine.dartExecutor.binaryMessenger).attach()
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.loyalstring.sparkle_rfid_plus/permissions",
        ).setMethodCallHandler { call, result ->
            if (call.method == "isTelevision") {
                result.success(isTelevision())
                return@setMethodCallHandler
            }
            if (call.method == "haptic") {
                haptic(call.arguments as? String ?: "click")
                result.success(true)
                return@setMethodCallHandler
            }
            if (call.method != "requestScanPermissions") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val missing = scanPermissions.filter { permission ->
                ContextCompat.checkSelfPermission(this, permission) !=
                    PackageManager.PERMISSION_GRANTED
            }
            if (missing.isEmpty()) {
                result.success(true)
                return@setMethodCallHandler
            }
            pendingPermission?.success(false)
            pendingPermission = result
            requestPermissions(missing.toTypedArray(), scanPermissionRequest)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != scanPermissionRequest) return
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        pendingPermission?.success(granted)
        pendingPermission = null
    }

    private fun haptic(kind: String) {
        val vibrated = runCatching { vibrate(kind) }.getOrDefault(false)
        if (!vibrated) viewHaptic(kind)
    }

    private fun vibrate(kind: String): Boolean {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        } ?: return false
        if (!vibrator.hasVibrator()) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            vibrator.vibrate(if (kind == "click") 40 else 80)
            return true
        }
        // A custom amplitude throws on motors that only accept DEFAULT_AMPLITUDE.
        // Notification usage still runs when the system touch-haptic switch is off.
        val effect = when (kind) {
            "success" -> VibrationEffect.createWaveform(longArrayOf(0, 40, 50, 55), -1)
            "error" -> VibrationEffect.createOneShot(120, VibrationEffect.DEFAULT_AMPLITUDE)
            else -> VibrationEffect.createOneShot(70, VibrationEffect.DEFAULT_AMPLITUDE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(
                effect,
                VibrationAttributes.createForUsage(VibrationAttributes.USAGE_NOTIFICATION),
            )
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(effect)
        }
        return true
    }

    private fun viewHaptic(kind: String) {
        val view = window?.decorView ?: return
        view.isHapticFeedbackEnabled = true
        val constant = when {
            kind == "error" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                HapticFeedbackConstants.REJECT
            kind == "success" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                HapticFeedbackConstants.CONFIRM
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                HapticFeedbackConstants.CONTEXT_CLICK
            else -> HapticFeedbackConstants.VIRTUAL_KEY
        }
        var flags = HapticFeedbackConstants.FLAG_IGNORE_VIEW_SETTING
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            flags = flags or HapticFeedbackConstants.FLAG_IGNORE_GLOBAL_SETTING
        }
        view.performHapticFeedback(constant, flags)
    }

    private fun isTelevision(): Boolean {
        val uiMode = resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK
        val leanback = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        val television = packageManager.hasSystemFeature("android.hardware.type.television")
        return uiMode == Configuration.UI_MODE_TYPE_TELEVISION || leanback || television
    }

    private companion object {
        const val scanPermissionRequest = 4101
        val scanPermissions = arrayOf(
            Manifest.permission.CAMERA,
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        )
    }
}
