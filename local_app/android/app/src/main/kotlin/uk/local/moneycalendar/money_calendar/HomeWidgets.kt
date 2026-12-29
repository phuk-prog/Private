package uk.local.moneycalendar.money_calendar

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * The widgets on the phone's home screen. They cannot open the encrypted
 * database, so the app leaves them a small copy of what they show. Amounts are
 * only in that copy when the user has chosen to show them.
 */
object HomeWidgets {
    private const val PREFS = "home_widgets"
    private const val KEY = "data"
    private const val HIDDEN = "••••"
    const val EXTRA_OPEN = "open"

    private val providers = mapOf(
        "safe" to SafeToSpendWidget::class.java,
        "add" to QuickAddWidget::class.java,
        "coming" to ComingUpWidget::class.java,
    )

    private fun ids(context: Context, provider: Class<*>): IntArray =
        AppWidgetManager.getInstance(context)
            ?.getAppWidgetIds(ComponentName(context, provider)) ?: IntArray(0)

    /** Whether any widget that shows figures is on the home screen. */
    fun inUse(context: Context): Boolean =
        listOf(SafeToSpendWidget::class.java, ComingUpWidget::class.java)
            .any { ids(context, it).isNotEmpty() }

    fun save(context: Context, data: String): Boolean {
        val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, data).commit()
        refresh(context)
        return saved
    }

    /** Nothing is kept for widgets that are no longer there. */
    fun clearIfUnused(context: Context) {
        if (inUse(context)) return
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
    }

    fun load(context: Context): JSONObject? =
        try {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY, null)?.let(::JSONObject)
        } catch (_: Exception) {
            null
        }

    private fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context) ?: return
        for (id in ids(context, SafeToSpendWidget::class.java)) {
            manager.updateAppWidget(id, safeViews(context, load(context), height(context, manager, id)))
        }
        for (id in ids(context, ComingUpWidget::class.java)) {
            manager.updateAppWidget(id, comingViews(context, load(context), height(context, manager, id)))
        }
    }

    /** Asks the home screen to add a widget. False when it cannot. */
    fun pin(context: Context, kind: String): Boolean {
        val provider = providers[kind] ?: return false
        if (Build.VERSION.SDK_INT < 26) return false
        val manager = AppWidgetManager.getInstance(context) ?: return false
        return manager.isRequestPinAppWidgetSupported &&
            manager.requestPinAppWidget(ComponentName(context, provider), null, null)
    }

    /** Opens the app at 'home', 'out' or 'in'. */
    private fun open(context: Context, where: String, code: Int): PendingIntent =
        PendingIntent.getActivity(
            context,
            code,
            Intent(context, MainActivity::class.java)
                .setAction("uk.local.moneycalendar.OPEN_$where")
                .putExtra(EXTRA_OPEN, where)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun dayText(date: Date): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date)

    private fun today(offset: Int = 0): String =
        dayText(Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, offset) }.time)

    private fun readable(day: String): String = when (day) {
        today() -> "Today"
        today(1) -> "Tomorrow"
        else -> try {
            SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(day)
                ?.let { SimpleDateFormat("EEE d MMM", Locale.UK).format(it) } ?: day
        } catch (_: Exception) {
            day
        }
    }

    /** The day and date over a group of payments. */
    private fun heading(day: String): String {
        val near = when (day) {
            today() -> "Today, "
            today(1) -> "Tomorrow, "
            else -> ""
        }
        return try {
            SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(day)
                ?.let { near + SimpleDateFormat("EEE d MMM", Locale.UK).format(it) } ?: day
        } catch (_: Exception) {
            day
        }
    }

    fun safeViews(context: Context, data: JSONObject?, height: Int = 0): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_safe)
        views.setOnClickPendingIntent(R.id.widget_root, open(context, "home", 10))
        val (amount, note) = when {
            data == null -> HIDDEN to "Tap to open BudgetMate"
            !data.optBoolean("hasBalance") -> "–" to "Tap to add your balance"
            !data.has("safe") -> HIDDEN to "Tap to open BudgetMate"
            // Bills may have gone since, so an old figure says when it is from.
            data.optString("day") != today() ->
                data.optString("safe") to "On ${readable(data.optString("day"))}. Tap to update"
            else -> data.optString("safe") to data.optString("safeNote")
        }
        views.setTextViewText(R.id.widget_amount, amount)
        views.setTextViewText(R.id.widget_note, note)
        // The amount matters most, so the note gives way when space is tight.
        val tight = height in 1..(100 * textScale(context)).toInt()
        views.setInt(R.id.widget_note, "setMaxLines", if (tight) 1 else 2)
        if (amount == HIDDEN) {
            views.setContentDescription(R.id.widget_amount, "Amount hidden")
        }
        return views
    }

    fun addViews(context: Context): RemoteViews =
        RemoteViews(context.packageName, R.layout.widget_add).apply {
            setOnClickPendingIntent(R.id.widget_out, open(context, "out", 11))
            setOnClickPendingIntent(R.id.widget_in, open(context, "in", 12))
        }

    private fun textScale(context: Context): Float =
        maxOf(1f, context.resources.configuration.fontScale)

    /** The height in dp the home screen gave this widget, or 0 if unknown. */
    fun height(context: Context, manager: AppWidgetManager, id: Int): Int =
        manager.getAppWidgetOptions(id).getInt(
            if (context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE) {
                AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
            } else {
                AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
            },
        )

    /** Payments under the day they fall on, as many as fit in the height. */
    fun comingViews(context: Context, data: JSONObject?, height: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_coming)
        views.setOnClickPendingIntent(R.id.widget_root, open(context, "home", 10))
        views.removeAllViews(R.id.widget_rows)
        val bills = data?.optJSONArray("bills")
        val now = today()
        val coming = (0 until (bills?.length() ?: 0))
            .mapNotNull { bills?.optJSONObject(it) }
            .filter { it.optString("day") >= now }
        if (coming.isEmpty()) {
            val empty = RemoteViews(context.packageName, R.layout.widget_empty)
            empty.setTextViewText(
                R.id.widget_note,
                if (data == null) "Tap to open BudgetMate" else "Nothing coming up",
            )
            views.addView(R.id.widget_rows, empty)
            return views
        }
        // These follow the sizes in widget_day.xml and widget_row.xml.
        val scale = textScale(context)
        val dayHeight = 8 + 19 * scale
        val rowHeight = maxOf(28f, 19 * scale + 4)
        var left = (if (height > 0) height else 110) - 20f
        var day = ""
        for ((index, bill) in coming.withIndex()) {
            val date = bill.optString("day")
            val needed = rowHeight + if (date != day) dayHeight else 0f
            if (index > 0 && needed > left) break
            left -= needed
            if (date != day) {
                day = date
                val title = RemoteViews(context.packageName, R.layout.widget_day)
                title.setTextViewText(R.id.widget_day, heading(date))
                views.addView(R.id.widget_rows, title)
            }
            views.addView(R.id.widget_rows, billView(context, bill))
        }
        return views
    }

    private fun billView(context: Context, bill: JSONObject): RemoteViews {
        val row = RemoteViews(context.packageName, R.layout.widget_row)
        val name = bill.optString("name")
        row.setTextViewText(R.id.widget_initial, name.trim().take(1).uppercase(Locale.UK))
        row.setInt(R.id.widget_chip, "setColorFilter", bill.optInt("colour"))
        row.setTextColor(R.id.widget_initial, bill.optInt("ink"))
        row.setTextViewText(R.id.widget_name, name)
        val amount = bill.optString("amount")
        row.setTextViewText(R.id.widget_amount, amount)
        // Hidden amounts take no room, so the name gets all of it.
        row.setViewVisibility(
            R.id.widget_amount,
            if (amount.isEmpty()) View.GONE else View.VISIBLE,
        )
        return row
    }
}

class SafeToSpendWidget : AppWidgetProvider() {
    private fun show(context: Context, manager: AppWidgetManager, id: Int) =
        manager.updateAppWidget(
            id,
            HomeWidgets.safeViews(
                context,
                HomeWidgets.load(context),
                HomeWidgets.height(context, manager, id),
            ),
        )

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) show(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = show(context, manager, id)

    override fun onDisabled(context: Context) = HomeWidgets.clearIfUnused(context)
}

class QuickAddWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, HomeWidgets.addViews(context))
    }
}

class ComingUpWidget : AppWidgetProvider() {
    private fun show(context: Context, manager: AppWidgetManager, id: Int) =
        manager.updateAppWidget(
            id,
            HomeWidgets.comingViews(
                context,
                HomeWidgets.load(context),
                HomeWidgets.height(context, manager, id),
            ),
        )

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) show(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = show(context, manager, id)

    override fun onDisabled(context: Context) = HomeWidgets.clearIfUnused(context)
}
