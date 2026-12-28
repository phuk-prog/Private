package uk.local.moneycalendar.money_calendar

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentProviderOperation
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.CalendarContract
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale

/** Local bill reminders. Only the next alarm is ever set. */
object BillReminders {
    private const val PREFS = "bill_reminders"
    private const val KEY = "items"
    private const val CHANNEL = "bill_reminders"
    const val ACTION_FIRE = "uk.local.moneycalendar.REMINDER"
    private const val LATE_LIMIT_MS = 12L * 60 * 60 * 1000

    fun hasPermission(context: Context): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    fun save(context: Context, items: List<Map<String, Any?>>) {
        val array = JSONArray()
        for (item in items) array.put(JSONObject(item))
        store(context, array)
        scheduleNext(context)
    }

    private fun store(context: Context, items: JSONArray) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, items.toString()).commit()
    }

    private fun load(context: Context): List<JSONObject> {
        val text = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, null) ?: return emptyList()
        return try {
            val array = JSONArray(text)
            (0 until array.length()).map { array.getJSONObject(it) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    // Stored as local clock time, so it is worked out again after a clock or
    // time zone change.
    private fun timeOf(item: JSONObject): Long =
        try {
            SimpleDateFormat("yyyy-MM-dd'T'HH:mm", Locale.US)
                .parse(item.getString("at"))?.time ?: 0L
        } catch (_: Exception) {
            0L
        }

    private fun alarmIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_FIRE),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    fun scheduleNext(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = alarmIntent(context)
        alarms.cancel(pending)
        val next = load(context).map(::timeOf).filter { it > 0 }.minOrNull() ?: return
        // Inexact on purpose: a bill reminder does not need the exact-alarm
        // permission.
        alarms.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP,
            maxOf(next, System.currentTimeMillis() + 1000),
            pending,
        )
    }

    fun fireDue(context: Context) {
        val now = System.currentTimeMillis()
        val later = JSONArray()
        for (item in load(context)) {
            val time = timeOf(item)
            if (time > now) {
                later.put(item)
            } else if (now - time < LATE_LIMIT_MS) {
                show(context, item.optString("title"), item.optString("body"))
            }
        }
        store(context, later)
        scheduleNext(context)
    }

    fun show(context: Context, title: String, body: String): Boolean {
        if (!hasPermission(context)) return false
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    "Bill reminders",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
        }
        val open = PendingIntent.getActivity(
            context,
            1,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        // A locked screen shows no names or amounts.
        val hidden = builder(context)
            .setContentTitle("BudgetMate")
            .setContentText("You have a reminder")
            .build()
        val notification = builder(context)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(hidden)
            .build()
        manager.notify((title + body).hashCode(), notification)
        return true
    }

    @Suppress("DEPRECATION")
    private fun builder(context: Context): Notification.Builder =
        (if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CHANNEL)
        } else {
            Notification.Builder(context)
        }).setSmallIcon(R.drawable.money_calendar_icon_monochrome)
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            BillReminders.ACTION_FIRE -> BillReminders.fireDue(context)
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            -> BillReminders.scheduleNext(context)
        }
    }
}

/**
 * A separate calendar on this phone, owned by this app. It uses Android's local
 * account type, so it is never uploaded, and no other calendar is touched.
 */
object PhoneCalendar {
    // Identifies the calendar already on people's phones, so it keeps its old name.
    private const val ACCOUNT = "Money Calendar"
    private const val DISPLAY_NAME = "Bills"
    private const val PREFS = "phone_calendar"
    private const val LAST = "last"
    private const val BLUE = 0xFF3A45D6.toInt()
    private const val GREEN = 0xFF0B7A5B.toInt()
    private const val ORANGE = 0xFFD9552B.toInt()

    val permissions = arrayOf(
        Manifest.permission.READ_CALENDAR,
        Manifest.permission.WRITE_CALENDAR,
    )

    fun hasPermission(context: Context): Boolean = permissions.all {
        context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
    }

    private fun owned(uri: Uri): Uri = uri.buildUpon()
        .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
        .appendQueryParameter(Calendars.ACCOUNT_NAME, ACCOUNT)
        .appendQueryParameter(Calendars.ACCOUNT_TYPE, CalendarContract.ACCOUNT_TYPE_LOCAL)
        .build()

    private fun find(context: Context): Long? =
        context.contentResolver.query(
            Calendars.CONTENT_URI,
            arrayOf(Calendars._ID),
            "${Calendars.ACCOUNT_NAME}=? AND ${Calendars.ACCOUNT_TYPE}=?",
            arrayOf(ACCOUNT, CalendarContract.ACCOUNT_TYPE_LOCAL),
            null,
        )?.use { if (it.moveToFirst()) it.getLong(0) else null }

    private fun create(context: Context): Long? {
        val values = ContentValues().apply {
            put(Calendars.ACCOUNT_NAME, ACCOUNT)
            put(Calendars.ACCOUNT_TYPE, CalendarContract.ACCOUNT_TYPE_LOCAL)
            put(Calendars.NAME, ACCOUNT)
            put(Calendars.CALENDAR_DISPLAY_NAME, DISPLAY_NAME)
            put(Calendars.CALENDAR_COLOR, BLUE)
            put(Calendars.CALENDAR_ACCESS_LEVEL, Calendars.CAL_ACCESS_READ)
            put(Calendars.OWNER_ACCOUNT, ACCOUNT)
            put(Calendars.VISIBLE, 1)
            put(Calendars.SYNC_EVENTS, 1)
        }
        return context.contentResolver.insert(owned(Calendars.CONTENT_URI), values)
            ?.let(ContentUris::parseId)
    }

    @Synchronized
    fun replace(context: Context, items: List<Map<String, Any?>>): Boolean {
        if (!hasPermission(context)) return false
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val fingerprint = items.joinToString { "${it["day"]}${it["title"]}" }.hashCode()
        val existing = find(context)
        if (existing != null && prefs.getInt(LAST, 0) == fingerprint) return true
        val calendar = existing ?: create(context) ?: return false
        context.contentResolver.update(
            ContentUris.withAppendedId(owned(Calendars.CONTENT_URI), calendar)
                .buildUpon().build(),
            ContentValues().apply { put(Calendars.CALENDAR_DISPLAY_NAME, DISPLAY_NAME) },
            null,
            null,
        )
        val events = owned(Events.CONTENT_URI)
        context.contentResolver.delete(
            events,
            "${Events.CALENDAR_ID}=?",
            arrayOf(calendar.toString()),
        )
        for (chunk in items.chunked(100)) {
            val batch = ArrayList<ContentProviderOperation>()
            for (item in chunk) {
                val start = (item["day"] as Number).toLong()
                batch.add(
                    ContentProviderOperation.newInsert(events)
                        .withValue(Events.CALENDAR_ID, calendar)
                        .withValue(Events.TITLE, item["title"] as? String ?: "")
                        .withValue(Events.DTSTART, start)
                        .withValue(Events.DTEND, start + 24L * 60 * 60 * 1000)
                        .withValue(Events.ALL_DAY, 1)
                        .withValue(Events.EVENT_TIMEZONE, "UTC")
                        .withValue(Events.AVAILABILITY, Events.AVAILABILITY_FREE)
                        .withValue(
                            Events.EVENT_COLOR,
                            if (item["moneyIn"] == true) GREEN else ORANGE,
                        )
                        .build(),
                )
            }
            context.contentResolver.applyBatch(CalendarContract.AUTHORITY, batch)
        }
        prefs.edit().putInt(LAST, fingerprint).commit()
        return true
    }

    fun remove(context: Context): Boolean {
        if (!hasPermission(context)) return false
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().commit()
        val calendar = find(context) ?: return true
        context.contentResolver.delete(
            ContentUris.withAppendedId(owned(Calendars.CONTENT_URI), calendar),
            null,
            null,
        )
        return true
    }
}
