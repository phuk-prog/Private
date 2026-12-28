package uk.local.moneycalendar.money_calendar

import android.content.ContentProviderOperation
import android.content.ContentUris
import android.content.Context
import android.provider.CalendarContract
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import org.json.JSONArray
import org.json.JSONObject

/**
 * Puts bills in a calendar that belongs to an account on this phone, such as a
 * shared Google calendar. The account's own app does the syncing, so BudgetMate
 * needs no internet access.
 *
 * Other people's events live in the same calendar, so nothing here ever works
 * on the calendar as a whole. Only entries on BudgetMate's own list are changed,
 * and only while they still look like the ones it added.
 */
object SharedCalendar {
    private const val PREFS = "shared_calendar"
    private const val KEY = "entries"
    private const val DAY_MS = 24L * 60 * 60 * 1000

    private data class Entry(val id: Long, val title: String, val day: Long)

    private data class Saved(val account: String, val owner: String, val entries: List<Entry>)

    /** Calendars from an account on this phone that can be added to. */
    fun list(context: Context): List<Map<String, String>> {
        if (!PhoneCalendar.hasPermission(context)) return emptyList()
        val out = mutableListOf<Map<String, String>>()
        context.contentResolver.query(
            Calendars.CONTENT_URI,
            arrayOf(
                Calendars.ACCOUNT_NAME,
                Calendars.OWNER_ACCOUNT,
                Calendars.CALENDAR_DISPLAY_NAME,
            ),
            "${Calendars.CALENDAR_ACCESS_LEVEL}>=? AND ${Calendars.ACCOUNT_TYPE}<>?",
            arrayOf(
                Calendars.CAL_ACCESS_CONTRIBUTOR.toString(),
                CalendarContract.ACCOUNT_TYPE_LOCAL,
            ),
            null,
        )?.use {
            while (it.moveToNext()) {
                out.add(
                    mapOf(
                        "account" to (it.getString(0) ?: ""),
                        "owner" to (it.getString(1) ?: ""),
                        "name" to (it.getString(2) ?: ""),
                    ),
                )
            }
        }
        return out.filter { it["owner"] != "" }
    }

    private fun find(context: Context, account: String, owner: String): Long? =
        context.contentResolver.query(
            Calendars.CONTENT_URI,
            arrayOf(Calendars._ID),
            "${Calendars.ACCOUNT_NAME}=? AND ${Calendars.OWNER_ACCOUNT}=? " +
                "AND ${Calendars.CALENDAR_ACCESS_LEVEL}>=?",
            arrayOf(account, owner, Calendars.CAL_ACCESS_CONTRIBUTOR.toString()),
            null,
        )?.use { if (it.moveToFirst()) it.getLong(0) else null }

    private fun load(context: Context): Saved? =
        try {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY, null)?.let(::JSONObject)?.let { saved ->
                    val list = saved.getJSONArray("entries")
                    Saved(
                        saved.getString("account"),
                        saved.getString("owner"),
                        (0 until list.length()).map { list.getJSONObject(it) }.map {
                            Entry(it.getLong("id"), it.getString("title"), it.getLong("day"))
                        },
                    )
                }
        } catch (_: Exception) {
            null
        }

    private fun store(context: Context, saved: Saved?) {
        val edit = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        if (saved == null) {
            edit.clear().commit()
            return
        }
        val list = JSONArray()
        for (e in saved.entries) {
            list.put(JSONObject().put("id", e.id).put("title", e.title).put("day", e.day))
        }
        edit.putString(
            KEY,
            JSONObject().put("account", saved.account).put("owner", saved.owner)
                .put("entries", list).toString(),
        ).commit()
    }

    /** All-day entries in one calendar from [from] onwards. */
    private fun entriesIn(context: Context, calendar: Long, from: Long): List<Pair<Entry, Boolean>> {
        val out = mutableListOf<Pair<Entry, Boolean>>()
        context.contentResolver.query(
            Events.CONTENT_URI,
            arrayOf(Events._ID, Events.TITLE, Events.DTSTART, Events.CUSTOM_APP_PACKAGE),
            "${Events.CALENDAR_ID}=? AND ${Events.ALL_DAY}=1 AND ${Events.DELETED}=0 " +
                "AND ${Events.DTSTART}>=?",
            arrayOf(calendar.toString(), from.toString()),
            null,
        )?.use {
            while (it.moveToNext()) {
                out.add(
                    Entry(it.getLong(0), it.getString(1) ?: "", it.getLong(2)) to
                        (it.getString(3) == context.packageName),
                )
            }
        }
        return out
    }

    /**
     * The entries on our list that are still ours. An id alone is not proof:
     * Android can hand ids out afresh if its calendar storage is cleared.
     */
    private fun stillOurs(
        saved: Saved?,
        present: List<Pair<Entry, Boolean>>,
    ): List<Entry> {
        val known = saved?.entries.orEmpty().associateBy { it.id }
        return present.mapNotNull { (entry, marked) ->
            entry.takeIf { known[it.id] != null && (marked || known[it.id]?.title == it.title) }
        }
    }

    private fun apply(context: Context, operations: List<ContentProviderOperation>) =
        operations.chunked(100).flatMap {
            context.contentResolver
                .applyBatch(CalendarContract.AUTHORITY, ArrayList(it)).toList()
        }

    /**
     * Makes our entries from [from] onwards match [items]. Entries that have not
     * changed are left alone, so nobody's calendar flickers or re-notifies.
     */
    @Synchronized
    fun sync(
        context: Context,
        account: String,
        owner: String,
        from: Long,
        items: List<Map<String, Any?>>,
    ): Boolean {
        if (!PhoneCalendar.hasPermission(context)) return false
        var saved = load(context)
        if (saved != null && (saved.account != account || saved.owner != owner)) {
            if (!remove(context)) return false
            saved = null
        }
        val calendar = find(context, account, owner) ?: return false
        val present = entriesIn(context, calendar, from)
        val spare = stillOurs(saved, present).toMutableList()
        val kept = mutableListOf<Entry>()
        val wanted = items
            .map { (it["title"] as? String ?: "") to (it["day"] as Number).toLong() }
            .distinct().toMutableList()

        // Already right.
        for (want in wanted.toList()) {
            val match = spare.firstOrNull { it.title == want.first && it.day == want.second }
                // The same entry, but no longer on our list, for example after the
                // account was removed and added again. Adding it twice helps nobody.
                ?: present.map { it.first }.firstOrNull {
                    it.title == want.first && it.day == want.second
                }
                ?: continue
            spare.remove(match)
            kept.add(match)
            wanted.remove(want)
        }

        val operations = mutableListOf<ContentProviderOperation>()
        // The same payment on another day is moved rather than replaced.
        for (want in wanted.toList()) {
            val match = spare.filter { it.title == want.first }
                .minByOrNull { kotlin.math.abs(it.day - want.second) } ?: continue
            spare.remove(match)
            wanted.remove(want)
            kept.add(match.copy(day = want.second))
            operations.add(
                ContentProviderOperation
                    .newUpdate(ContentUris.withAppendedId(Events.CONTENT_URI, match.id))
                    .withValue(Events.DTSTART, want.second)
                    .withValue(Events.DTEND, want.second + DAY_MS)
                    .build(),
            )
        }
        for (old in spare) operations.add(delete(old.id))
        apply(context, operations)

        // Earlier months are finished with, but stay on the list so that turning
        // this off can still take them away.
        val past = saved?.entries.orEmpty().filter { it.day < from }
        // Saved after every batch, so an interruption cannot lose track of any.
        store(context, Saved(account, owner, past + kept))
        for (chunk in wanted.chunked(100)) {
            val results = apply(context, chunk.map { insert(context, calendar, it.first, it.second) })
            chunk.zip(results).forEach { (want, result) ->
                result.uri?.let { kept.add(Entry(ContentUris.parseId(it), want.first, want.second)) }
            }
            store(context, Saved(account, owner, past + kept))
        }
        return true
    }

    private fun insert(context: Context, calendar: Long, title: String, day: Long) =
        ContentProviderOperation.newInsert(Events.CONTENT_URI)
            .withValue(Events.CALENDAR_ID, calendar)
            .withValue(Events.TITLE, title)
            .withValue(Events.DTSTART, day)
            .withValue(Events.DTEND, day + DAY_MS)
            .withValue(Events.ALL_DAY, 1)
            .withValue(Events.EVENT_TIMEZONE, "UTC")
            .withValue(Events.AVAILABILITY, Events.AVAILABILITY_FREE)
            .withValue(Events.CUSTOM_APP_PACKAGE, context.packageName)
            .build()

    private fun delete(id: Long) = ContentProviderOperation
        .newDelete(ContentUris.withAppendedId(Events.CONTENT_URI, id)).build()

    /** Takes away everything we added, and nothing else. */
    @Synchronized
    fun remove(context: Context): Boolean {
        val saved = load(context) ?: return true
        if (!PhoneCalendar.hasPermission(context)) return false
        val calendar = find(context, saved.account, saved.owner)
        // With the calendar gone, so are its entries on this phone.
        if (calendar != null) {
            val ours = stillOurs(saved, entriesIn(context, calendar, 0))
            apply(context, ours.map { delete(it.id) })
        }
        store(context, null)
        return true
    }
}
