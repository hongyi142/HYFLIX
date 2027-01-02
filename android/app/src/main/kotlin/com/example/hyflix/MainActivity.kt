package com.example.hyflix

import android.app.ActivityManager
import android.app.UiModeManager
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hyflix/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "tv" -> result.success(isTv())
                "memoryMiB" -> {
                    val manager = getSystemService(ACTIVITY_SERVICE) as ActivityManager
                    val info = ActivityManager.MemoryInfo()
                    manager.getMemoryInfo(info)
                    result.success(if (manager.isLowRamDevice) 1 else info.totalMem shr 20)
                    if (android.os.Build.VERSION.SDK_INT >= 30) {
                        runCatching {
                            manager.getHistoricalProcessExitReasons(packageName, 0, 1).firstOrNull()?.let {
                                android.util.Log.i("HYFLIX", "Previous exit reason=${it.reason} status=${it.status} pssKiB=${it.pss}")
                            }
                        }
                    }
                }
                "install" -> try {
                    install(File(call.arguments as String))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install", e.message, null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Opens Android's own installer, which asks before it changes anything. */
    private fun install(apk: File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.update", apk)
        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }

    /** Projectors and cheap boxes often don't call themselves a TV, but have no touchscreen. */
    private fun isTv(): Boolean {
        val mode = (getSystemService(UI_MODE_SERVICE) as UiModeManager).currentModeType
        return mode == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN) && !packageManager.hasSystemFeature("android.hardware.type.pc")
    }
}
