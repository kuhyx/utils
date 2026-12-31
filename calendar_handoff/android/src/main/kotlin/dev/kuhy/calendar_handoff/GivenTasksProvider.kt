package dev.kuhy.calendar_handoff

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process
import java.io.ByteArrayOutputStream
import java.util.zip.GZIPOutputStream
import org.json.JSONObject

/**
 * Gives what this app has for kuhy to do to his Tasks app (repo universal-todo-lock), which finds it by the action
 * `com.kuhy.TASKS`. The app need not run: this answers with what the Dart side handed over last, as it is.
 *
 * `call("tasks")`: `events` = what the app keeps in the calendar, `others` and `othersAt` = what something else puts
 * there, `tasks` = what is not in the calendar; each only if the app ever gave it. `chosen` = the days he chose for
 * those `tasks`, `{id: {"starts": "2027-01-11", "deadline": null}}`, null for the day of the app again.
 * With `{"zip": true}` each comes as gzip bytes, not as text: Android lets an answer have 1 MB, and the plan of years
 * has more (kuhy's PhD: 3.3 MB as text, 70 kB as bytes).
 * `call("choose", id, {"days": ...})` adds to those. Only apps signed with the same key get in.
 */
class GivenTasksProvider : ContentProvider() {
    override fun onCreate() = true

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        val here = checkNotNull(context)
        val same = here.packageManager.checkSignatures(Binder.getCallingUid(), Process.myUid())
        if (same < 0) throw SecurityException("Not signed with the key of this app")
        val days = extras?.getString("days")
        return when {
            method == "tasks" -> Bundle().apply {
                val zip = extras?.getBoolean("zip") == true
                given(here).all.forEach { (what, text) ->
                    if (zip) putByteArray(what, zipped(text as String)) else putString(what, text as String)
                }
            }
            method == "choose" && arg != null && days != null -> {
                choose(here, arg, JSONObject(days))
                Bundle().apply { putBoolean(CHOSEN, true) }
            }
            else -> null
        }
    }

    private fun choose(here: Context, id: String, days: JSONObject) = synchronized(GivenTasksProvider) {
        val all = JSONObject(given(here).getString(CHOSEN, null) ?: "{}")
        val mine = all.optJSONObject(id) ?: JSONObject()
        days.keys().forEach { mine.put(it, days.get(it)) }
        given(here).edit().putString(CHOSEN, all.put(id, mine).toString()).apply()
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ) = null

    override fun getType(uri: Uri) = null

    override fun insert(uri: Uri, values: ContentValues?) = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ) = 0

    companion object {
        private const val CHOSEN = "chosen"

        private fun given(context: Context) =
            context.getSharedPreferences("calendar_handoff.tasks", Context.MODE_PRIVATE)

        private fun zipped(text: String) = ByteArrayOutputStream()
            .also { bytes -> GZIPOutputStream(bytes).use { it.write(text.toByteArray()) } }
            .toByteArray()

        /** Keeps [texts], each by its name, until they are given anew. */
        internal fun give(context: Context, texts: Map<String, String>) =
            given(context).edit().apply { texts.forEach(::putString) }.apply()
    }
}
