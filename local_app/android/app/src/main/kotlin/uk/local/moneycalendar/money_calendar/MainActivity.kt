package uk.local.moneycalendar.money_calendar

import android.Manifest
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import kotlin.concurrent.thread

class MainActivity : FlutterFragmentActivity() {
    private var permissionAnswer: ((Boolean) -> Unit)? = null
    private val askPermission =
        registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { given ->
            val answer = permissionAnswer
            permissionAnswer = null
            answer?.invoke(given.isNotEmpty() && given.values.all { it })
        }

    private fun ask(permissions: Array<String>, result: MethodChannel.Result) {
        if (permissionAnswer != null) {
            result.success(false)
            return
        }
        permissionAnswer = { result.success(it) }
        askPermission.launch(permissions)
    }

    private fun inBackground(result: MethodChannel.Result, work: () -> Boolean) {
        thread {
            val done = try {
                work()
            } catch (_: Exception) {
                false
            }
            runOnUiThread { result.success(done) }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /** What a widget asked for. Given once, and not again from recent apps. */
    private fun takeOpenRequest(): String? {
        val request = intent?.getStringExtra(HomeWidgets.EXTRA_OPEN) ?: return null
        intent.removeExtra(HomeWidgets.EXTRA_OPEN)
        val fromRecents = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        return if (fromRecents) null else request
    }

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
            "money_calendar/phone",
        ).setMethodCallHandler { call, result ->
            val app = applicationContext
            val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
            when (call.method) {
                "askNotifications" ->
                    if (BillReminders.hasPermission(app)) {
                        result.success(true)
                    } else {
                        ask(arrayOf(Manifest.permission.POST_NOTIFICATIONS), result)
                    }
                "askCalendar" ->
                    if (PhoneCalendar.hasPermission(app)) {
                        result.success(true)
                    } else {
                        ask(PhoneCalendar.permissions, result)
                    }
                "setReminders" -> inBackground(result) {
                    BillReminders.save(app, items)
                    true
                }
                "testReminder" -> result.success(
                    BillReminders.show(
                        app,
                        "Reminders are working",
                        "BudgetMate will remind you about your bills here.",
                    ),
                )
                "listCalendars" -> thread {
                    val found = try {
                        SharedCalendar.list(app)
                    } catch (_: Exception) {
                        emptyList()
                    }
                    runOnUiThread { result.success(found) }
                }
                "setCalendar" -> {
                    val account = call.argument<String>("account")
                    val owner = call.argument<String>("owner")
                    val from = call.argument<Number>("from")?.toLong() ?: 0L
                    inBackground(result) {
                        // Only one of the two is ever in use.
                        if (account != null && owner != null) {
                            PhoneCalendar.remove(app) &&
                                SharedCalendar.sync(app, account, owner, from, items)
                        } else {
                            SharedCalendar.remove(app) && PhoneCalendar.replace(app, items)
                        }
                    }
                }
                "takeOpenRequest" -> result.success(takeOpenRequest())
                "widgetsInUse" -> result.success(HomeWidgets.inUse(app))
                "setWidgets" -> inBackground(result) {
                    HomeWidgets.save(app, call.argument<String>("data") ?: "{}")
                }
                "pinWidget" ->
                    result.success(HomeWidgets.pin(app, call.argument<String>("kind") ?: ""))
                "removeCalendar" -> inBackground(result) {
                    val shared = SharedCalendar.remove(app)
                    PhoneCalendar.remove(app) && shared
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
                    "currentVersionCode" -> {
                        val info = packageInfo(packageName)
                        result.success(info?.let(::versionCode))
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
