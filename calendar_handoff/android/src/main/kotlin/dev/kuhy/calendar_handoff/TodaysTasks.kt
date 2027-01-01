package dev.kuhy.calendar_handoff

import android.content.Context
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject

/** A task of this app that kuhy's Tasks app has for today; [step] is what to do first, [minutes] at most. */
data class TodaysTask(val id: String, val title: String, val step: String?, val minutes: Int)

/**
 * What kuhy's Tasks app (repo universal-todo-lock) has for today. An app that reminds him of something to do asks here
 * first and names only that (kuhy, 2027-01-01: two apps told him of two tasks while Tasks had exactly one).
 */
object TodaysTasks {
    private val tasks = Uri.parse("content://com.kuhy.universal_todo.today")

    /**
     * The tasks of this app, in their order, by the ids it gave them. Empty when none is for today, null when Tasks
     * can't tell. It makes the plan for this, up to a minute: never on the main thread.
     */
    fun of(context: Context): List<TodaysTask>? {
        val rows = try {
            context.contentResolver.call(tasks, "today", null, null)?.getString("rows")
        } catch (_: IllegalArgumentException) {
            null // It is not on this phone, or from before it could say.
        } catch (_: SecurityException) {
            null // It is signed with another key.
        }
        return rows?.let { read(it, context.packageName) }
    }

    /** Those of [rows] that [app] gave. */
    internal fun read(rows: String, app: String): List<TodaysTask> {
        val all = JSONArray(rows)
        return (0 until all.length()).map(all::getJSONObject).filter { it.getString("app") == app }.map { row ->
            val step: JSONObject? = row.optJSONArray("steps")?.optJSONObject(0)
            TodaysTask(
                id = row.getString("id").removePrefix("$app/"),
                title = row.getString("title"),
                step = step?.getString("title"),
                minutes = step?.getInt("minutes") ?: 0,
            )
        }
    }
}
