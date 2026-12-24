package app.goldshop.gold_shop_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // «حماية الأجهزة»: this phone's id for this app, and its model.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.goldshop/device").setMethodCallHandler { call, result ->
            if (call.method == "info") {
                result.success(mapOf(
                    "id" to (Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""),
                    "model" to (Build.MODEL ?: "")
                ))
            } else {
                result.notImplemented()
            }
        }
        // In-app updater: «install unknown apps» permission (Android 8+).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.goldshop/updater").setMethodCallHandler { call, result ->
            when (call.method) {
                "canInstallPackages" -> result.success(
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) packageManager.canRequestPackageInstalls() else true
                )
                "openInstallSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
