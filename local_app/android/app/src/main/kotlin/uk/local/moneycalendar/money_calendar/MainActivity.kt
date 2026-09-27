package uk.local.moneycalendar.money_calendar

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "money_calendar/privacy",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "money_calendar/apk",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "currentSigningSha256" -> {
                        val info = packageInfo(packageName)
                        result.success(info?.let(::signingSha256))
                    }
                    "inspectApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("invalid_path", "APK path is missing.", null)
                        } else {
                            val info = archivePackageInfo(path)
                            if (info == null) {
                                result.error("invalid_apk", "Android could not inspect this APK.", null)
                            } else {
                                result.success(
                                    mapOf(
                                        "packageName" to info.packageName,
                                        "versionName" to (info.versionName ?: ""),
                                        "versionCode" to versionCode(info),
                                        "signingSha256" to signingSha256(info),
                                    ),
                                )
                            }
                        }
                    }
                    "installApk" -> {
                        val rawPath = call.argument<String>("path")
                        if (rawPath.isNullOrBlank()) {
                            result.error("invalid_path", "APK path is missing.", null)
                        } else {
                            val apk = File(rawPath).canonicalFile
                            val allowedRoot = File(cacheDir, "verified_updates").canonicalFile
                            val allowedPrefix = allowedRoot.path + File.separator
                            if (!apk.path.startsWith(allowedPrefix) || !apk.isFile) {
                                result.error(
                                    "invalid_install_path",
                                    "Only verified app-cache APKs may be installed.",
                                    null,
                                )
                            } else {
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.verified_apk_provider",
                                    apk,
                                )
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(
                                        uri,
                                        "application/vnd.android.package-archive",
                                    )
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(intent)
                                result.success(null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("apk_inspection_failed", error.message, null)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun packageInfo(packageName: String): PackageInfo? =
        packageManager.getPackageInfo(packageName, signingFlags())

    @Suppress("DEPRECATION")
    private fun archivePackageInfo(path: String): PackageInfo? =
        packageManager.getPackageArchiveInfo(path, signingFlags())

    @Suppress("DEPRECATION")
    private fun signingFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }

    @Suppress("DEPRECATION")
    private fun signingSha256(info: PackageInfo): String? {
        val signatures =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.signingInfo?.apkContentsSigners
            } else {
                info.signatures
            }
        val certificate = signatures?.firstOrNull()?.toByteArray() ?: return null
        return MessageDigest.getInstance("SHA-256")
            .digest(certificate)
            .joinToString("") { byte -> "%02x".format(byte) }
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
}
