package app.goldshop.gold_shop_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // «حماية الأجهزة»: this phone's id for this app, and its model.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.goldshop/device").setMethodCallHandler { call, result ->
            if (call.method == "wrap" || call.method == "unwrap") {
                // The key of the shop's files on this phone (sealed_store.dart).
                try {
                    val bytes = call.arguments as ByteArray
                    result.success(if (call.method == "wrap") KeyGuard.wrap(bytes) else KeyGuard.unwrap(bytes))
                } catch (e: Exception) {
                    result.error("keystore", e.javaClass.simpleName, null)
                }
            } else if (call.method == "info") {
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

/** An AES key made and kept inside the Android Keystore; it wraps the data key. */
private object KeyGuard {
    private const val ALIAS = "shop_files"
    private const val AES = "AES/GCM/NoPadding"

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply { init(spec) }.generateKey()
    }

    fun wrap(bytes: ByteArray): ByteArray {
        val c = Cipher.getInstance(AES).apply { init(Cipher.ENCRYPT_MODE, key()) }
        return c.iv + c.doFinal(bytes)
    }

    fun unwrap(bytes: ByteArray): ByteArray {
        val c = Cipher.getInstance(AES).apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12)) }
        return c.doFinal(bytes, 12, bytes.size - 12)
    }
}
